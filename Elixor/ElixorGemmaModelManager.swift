import Foundation
import CryptoKit
import Combine
import LiteRTLM

/// Manages the optional Gemma 4 E2B LiteRT-LM artifact. The model is never
/// bundled in the IPA and no remote inference endpoint is configured.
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
    private var downloadTask: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?
    private init() { refresh() }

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
        let capacity = try? destinationURL.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        guard let capacity, Int64(capacity) > Self.expectedBytes + 512 * 1024 * 1024 else {
            status = "Free at least 3.1 GB before downloading Gemma 4 E2B."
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
                    let data = try Data(contentsOf: temporaryURL, options: .mappedIfSafe)
                    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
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
            let config = try EngineConfig(modelPath: modelURLOnDevice.path, backend: .gpu(), maxNumTokens: 2048, cacheDir: cache.path)
            let runtime = Engine(engineConfig: config)
            try await runtime.initialize()
            let session = try await runtime.createConversation(with: ConversationConfig(
                systemMessage: Message("You are Elixor Guide, a concise and trustworthy private movie and television assistant. Never invent titles, release dates, franchise canon, watch history, or streaming availability. If verified app context is not provided, say so.")
            ))
            engine = runtime
            conversation = session
            isReady = true
            inferenceStatus = "Gemma is running locally on this device."
            status = "Model installed · local runtime ready"
        } catch {
            isReady = false
            inferenceStatus = "Gemma could not initialize: \(error.localizedDescription)"
            status = "Model installed · runtime initialization failed"
        }
    }

    func generateResponse(to prompt: String, verifiedContext: String = "") async throws -> String {
        if !isReady { await initializeRuntime() }
        guard isReady, let conversation else {
            throw NSError(domain: "ElixorGemma", code: 1, userInfo: [NSLocalizedDescriptionKey: inferenceStatus])
        }
        let contextualPrompt = verifiedContext.isEmpty ? prompt : "Verified Elixor app context:\n\(verifiedContext)\n\nUser: \(prompt)"
        let response = try await conversation.sendMessage(Message(contextualPrompt))
        let answer = response.toString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { throw NSError(domain: "ElixorGemma", code: 2, userInfo: [NSLocalizedDescriptionKey: "Gemma returned an empty response."]) }
        return answer
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        observation = nil
        isDownloading = false
        status = "Download cancelled"
    }
}
