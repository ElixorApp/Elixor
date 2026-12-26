import Foundation
import CryptoKit
import Combine
import LiteRTLM

/// Manages the optional Gemma 4 E2B LiteRT-LM artifact. The model is never
/// bundled in the IPA and no remote inference endpoint is configured.
private struct ElixorGemmaTurn: Codable {
    let user: String
    let assistant: String
}

@MainActor
final class ElixorGemmaModelManager: ObservableObject {
    static let shared = ElixorGemmaModelManager()
    static let modelFileName = "gemma-4-E2B-it.litertlm"
    static let modelURL = URL(string: "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/b3ca0d2f076785a8f4b2219ddbd2bdb99954eae1/gemma-4-E2B-it.litertlm")!
    static let expectedSHA256 = "181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c"
    static let expectedBytes: Int64 = 2_588_147_712

    @Published private(set) var isDownloading = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var status = "Optional model not installed"
    @Published private(set) var modelURLOnDevice: URL?
    @Published private(set) var isInitializing = false
    @Published private(set) var isReady = false
    @Published private(set) var inferenceStatus = "Download Gemma to enable local conversations."

    private var engine: Engine?
    private var conversation: Conversation?
    private var conversationConfig: ConversationConfig?
    private var recentTurns: [(user: String, assistant: String)] = []
    private var needsSessionHandoff = false
    private let recentTurnsStorageKey = "com.elixor.gemma.recent-turns.v1"
    // Engine cache is 2,048 tokens; roll over with room for prompt and output.
    private let rolloverTokenThreshold = 1_400
    private var downloadTask: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?
    private init() {
        refresh()
        restoreRecentTurns()
    }

    private func restoreRecentTurns() {
        guard let data = UserDefaults.standard.data(forKey: recentTurnsStorageKey), let saved = try? JSONDecoder().decode([ElixorGemmaTurn].self, from: data) else { return }
        recentTurns = saved.suffix(8).map { (user: $0.user, assistant: $0.assistant) }
        needsSessionHandoff = !recentTurns.isEmpty
    }

    private func persistRecentTurns() {
        let saved = recentTurns.map { ElixorGemmaTurn(user: $0.user, assistant: $0.assistant) }
        guard let data = try? JSONEncoder().encode(saved) else { return }
        UserDefaults.standard.set(data, forKey: recentTurnsStorageKey)
    }

    /// Persists deterministic TMDB responses alongside ordinary Gemma turns.
    func recordVerifiedTurn(user: String, assistant: String) {
        recentTurns.append((user, assistant))
        if recentTurns.count > 8 { recentTurns.removeFirst(recentTurns.count - 8) }
        persistRecentTurns()
    }

    func clearConversationState() async {
        recentTurns.removeAll()
        needsSessionHandoff = false
        UserDefaults.standard.removeObject(forKey: recentTurnsStorageKey)
        guard isReady else { conversation = nil; return }
        do { try await startFreshConversation() }
        catch { inferenceStatus = "Gemma could not reset the conversation: \(error.localizedDescription)" }
    }

    /// Hashes large model artifacts incrementally so verification does not allocate
    /// another multi-gigabyte Data buffer alongside the downloaded file.
    private nonisolated static func sha256(fileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 8 * 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    var destinationURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Elixor/Models/\(Self.modelFileName)")
    }

    func refresh() {
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            modelURLOnDevice = destinationURL
            status = "Model installed · ready for runtime initialization"
        } else {
            modelURLOnDevice = nil
            status = "Optional model not installed"
        }
    }

    func download() {
        guard !isDownloading else { return }
        // Query the existing app container volume, not the not-yet-created
        // Models directory. Some iOS versions return nil for capacity on a
        // nonexistent destination URL even when the device has ample space.
        let fileSystem = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        let capacity = (fileSystem?[.systemFreeSize] as? NSNumber)?.int64Value
        let required = Self.expectedBytes + 512 * 1024 * 1024
        guard let capacity else {
            status = "Couldn't verify available device storage. Check iPhone Storage and try again."
            return
        }
        guard capacity > required else {
            let availableGB = Double(capacity) / 1_000_000_000
            let requiredGB = Double(required) / 1_000_000_000
            status = String(format: "Gemma needs %.1f GB free; iOS reports %.1f GB available.", requiredGB, availableGB)
            return
        }
        do { try FileManager.default.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true) }
        catch { status = error.localizedDescription; return }
        isDownloading = true; progress = 0; status = "Downloading Gemma 4 E2B…"
        let task = URLSession.shared.downloadTask(with: Self.modelURL) { [weak self] temporaryURL, response, error in
            Task { @MainActor in
                guard let self else { return }
                defer { self.isDownloading = false }
                if let error { self.status = error.localizedDescription; return }
                guard let temporaryURL,
                      let response = response as? HTTPURLResponse,
                      (200...299).contains(response.statusCode) else {
                    self.status = "Model download failed. Please retry."; return
                }
                do {
                    let attributes = try FileManager.default.attributesOfItem(atPath: temporaryURL.path)
                    guard (attributes[.size] as? NSNumber)?.int64Value == Self.expectedBytes else {
                        self.status = "Downloaded model size did not match the verified artifact."; return
                    }
                    let digest = try await Task.detached(priority: .utility) {
                        try Self.sha256(fileAt: temporaryURL)
                    }.value
                    guard digest == Self.expectedSHA256 else {
                        self.status = "Model integrity check failed. The file was discarded."; return
                    }
                    if FileManager.default.fileExists(atPath: self.destinationURL.path) {
                        try FileManager.default.removeItem(at: self.destinationURL)
                    }
                    try FileManager.default.moveItem(at: temporaryURL, to: self.destinationURL)
                    self.refresh()
                } catch { self.status = error.localizedDescription }
            }
        }
        downloadTask = task
        observation = task.progress.observe(\.fractionCompleted) { [weak self] value, _ in
            Task { @MainActor in self?.progress = value.fractionCompleted }
        }
        task.resume()
    }

    func initializeRuntime() async {
        guard let modelURLOnDevice else { inferenceStatus = "Download Gemma before starting the local runtime."; return }
        guard !isInitializing, !isReady else { return }
        isInitializing = true
        inferenceStatus = "Initializing Gemma on this device…"
        defer { isInitializing = false }
        do {
            let cache = destinationURL.deletingLastPathComponent().appendingPathComponent("LiteRTCache", isDirectory: true)
            try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            let systemMessage = Message("""
            You are Gemma, the friendly conversational companion inside Elixor. You are a general-purpose conversational assistant whose strongest specialty is movies and television.
            Be warm, natural, curious, and genuinely conversational. Handle greetings, small talk, everyday questions, and general knowledge just as comfortably as film and TV discussions. Never force an ordinary conversation back to movies.
            Be especially good at personalized movie and show recommendations, explaining films and series, discussing characters and stories, franchise guidance, and helping people decide what to watch next.
            Use supplied watch history only when it helps personalize a recommendation or understand the user's viewing context. Never imply you know a user's preferences beyond the context actually supplied.
            Be clear about uncertainty. Do not invent cast credits, release dates, plot facts, franchise canon, watch history, or streaming availability. Use verified app context as authoritative for the facts it explicitly contains, and otherwise answer general knowledge questions normally without pretending to have checked a database.
            Remember the conversation and resolve natural follow-ups such as "what about the second one?" or "who played him?" using the conversation context. If a reference is genuinely ambiguous, ask one short clarifying question.
            Answer first. Keep ordinary replies to 1–3 short sentences, usually under 60 words. Do not recap the watchlist, repeat the user's question, add filler introductions, or ask a follow-up unless it is genuinely needed. For a direct recommendation, give one clear pick and a brief reason.
            Sound like a helpful person, not a search engine, database, or policy checklist. Avoid repetitive disclaimers and unnecessary refusals.
            """)
            let conversationConfig = ConversationConfig(systemMessage: systemMessage)
            self.conversationConfig = conversationConfig

            // Prefer Metal GPU execution on supported iPhones. If the backend cannot
            // initialize on a device, retry with CPU rather than leaving Guide unusable.
            let gpuConfig = try EngineConfig(
                modelPath: modelURLOnDevice.path,
                backend: .gpu,
                maxNumTokens: 2048,
                cacheDir: cache.path
            )
            let gpuRuntime = Engine(engineConfig: gpuConfig)
            do {
                try await gpuRuntime.initialize()
                let session = try await gpuRuntime.createConversation(with: conversationConfig)
                engine = gpuRuntime
                conversation = session
                inferenceStatus = "Gemma is running locally with Metal GPU acceleration."
            } catch {
                let cpuConfig = try EngineConfig(
                    modelPath: modelURLOnDevice.path,
                    backend: .cpu(),
                    maxNumTokens: 2048,
                    cacheDir: cache.path
                )
                let cpuRuntime = Engine(engineConfig: cpuConfig)
                try await cpuRuntime.initialize()
                let session = try await cpuRuntime.createConversation(with: conversationConfig)
                engine = cpuRuntime
                conversation = session
                inferenceStatus = "Gemma is running locally using CPU fallback."
            }
            isReady = true
            status = "Model installed · local runtime ready"
        } catch {
            isReady = false
            inferenceStatus = "Gemma could not initialize: \(error.localizedDescription)"
            status = "Model installed · runtime initialization failed"
        }
    }

    /// Keeps the native KV cache bounded. LiteRT-LM retains turns inside a
    /// Conversation, so the persisted UI transcript must never be replayed into it.
    private func startFreshConversation() async throws {
        guard let engine, let conversationConfig else {
            throw NSError(domain: "ElixorGemma", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "Gemma's runtime is not available to restart the conversation."
            ])
        }
        conversation = nil
        conversation = try await engine.createConversation(with: conversationConfig)
    }

    private func compactRecentContext() -> String {
        let turns = recentTurns.suffix(4)
        guard !turns.isEmpty else { return "" }
        let text = turns.map { "User: \($0.user)\nGemma: \($0.assistant)" }
            .joined(separator: "\n")
        return String(text.suffix(2_000))
    }

    private func streamResponse(
        using session: Conversation,
        message: String,
        onPartialResponse: ((String) -> Void)?
    ) async throws -> String {
        var answer = ""
        for try await chunk in session.sendMessageStream(Message(message), maxOutputTokens: 160) {
            try Task.checkCancellation()
            for content in chunk.contents {
                if case .text(let text) = content {
                    answer += text
                    onPartialResponse?(answer)
                }
            }
        }
        let completed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !completed.isEmpty else {
            throw NSError(domain: "ElixorGemma", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Gemma returned an empty response."
            ])
        }
        return completed
    }

    func generateResponse(
        to prompt: String,
        verifiedContext: String = "",
        onPartialResponse: ((String) -> Void)? = nil
    ) async throws -> String {
        if !isReady { await initializeRuntime() }
        guard isReady else { throw NSError(domain: "ElixorGemma", code: 1, userInfo: [NSLocalizedDescriptionKey: inferenceStatus]) }
        if conversation == nil { try await startFreshConversation() }
        guard let activeConversation = conversation else { throw NSError(domain: "ElixorGemma", code: 1, userInfo: [NSLocalizedDescriptionKey: inferenceStatus]) }

        // Keep factual app context small; conversational continuity lives in the
        // native session and a bounded handoff summary, never the full UI transcript.
        let safeVerifiedContext = String(verifiedContext.prefix(1_200))
        let continuity = compactRecentContext()
        var message = ""
        if needsSessionHandoff && !continuity.isEmpty {
            message += "Brief context from our earlier conversation:\n\(continuity)\n\n"
        }
        if !safeVerifiedContext.isEmpty {
            message += "Relevant Elixor context:\n\(safeVerifiedContext)\n\n"
        }
        message += prompt

        let tokenCount = (try? activeConversation.getTokenCount()) ?? 0
        if tokenCount >= rolloverTokenThreshold {
            try await startFreshConversation()
            let freshMessage = compactRecentContext().isEmpty
                ? message
                : "Brief context from our earlier conversation:\n\(compactRecentContext())\n\n" +
                  (safeVerifiedContext.isEmpty ? "" : "Relevant Elixor context:\n\(safeVerifiedContext)\n\n") + prompt
            guard let fresh = conversation else {
                throw NSError(domain: "ElixorGemma", code: 4, userInfo: [NSLocalizedDescriptionKey: "Gemma could not refresh its conversation."])
            }
            let answer = try await streamResponse(using: fresh, message: freshMessage, onPartialResponse: onPartialResponse)
            recentTurns.append((prompt, answer))
            if recentTurns.count > 8 { recentTurns.removeFirst(recentTurns.count - 8) }
            persistRecentTurns()
            needsSessionHandoff = false
            return answer
        }

        do {
            let answer = try await streamResponse(using: activeConversation, message: message, onPartialResponse: onPartialResponse)
            recentTurns.append((prompt, answer))
            if recentTurns.count > 8 { recentTurns.removeFirst(recentTurns.count - 8) }
            persistRecentTurns()
            needsSessionHandoff = false
            return answer
        } catch {
            let detail = error.localizedDescription
            let exhausted = detail.contains("RESOURCE_EXHAUSTED")
                || detail.contains("ContextLimitReached")
                || detail.localizedCaseInsensitiveContains("remaining capacity")
            guard exhausted else { throw error }

            // Recover once from a full KV cache by replacing the native session.
            try await startFreshConversation()
            guard let fresh = conversation else { throw error }
            let handoff = compactRecentContext()
            let retryMessage = (handoff.isEmpty ? "" : "Brief context from our earlier conversation:\n\(handoff)\n\n")
                + (safeVerifiedContext.isEmpty ? "" : "Relevant Elixor context:\n\(safeVerifiedContext)\n\n")
                + prompt
            let answer = try await streamResponse(using: fresh, message: retryMessage, onPartialResponse: onPartialResponse)
            recentTurns.append((prompt, answer))
            if recentTurns.count > 8 { recentTurns.removeFirst(recentTurns.count - 8) }
            persistRecentTurns()
            needsSessionHandoff = false
            inferenceStatus = "Gemma is running locally. Conversation context was refreshed."
            return answer
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        observation = nil
        isDownloading = false
        status = "Download cancelled"
    }
}
