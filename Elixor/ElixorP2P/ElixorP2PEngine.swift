import Foundation

/// A validated BitTorrent v1 magnet descriptor. P2P accepts explicit hashes only;
/// it does not search for titles or select content on the user's behalf.
struct ElixorMagnetDescriptor: Equatable, Identifiable {
    let infoHash: String
    let displayName: String?
    let sources: [String]
    var id: String { infoHash }

    init(infoHash: String, displayName: String? = nil, sources: [String] = []) throws {
        let normalized = infoHash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.count == 40, normalized.allSatisfy({ $0.isHexDigit }) else {
            throw ElixorP2PError.invalidInfoHash
        }
        self.infoHash = normalized
        self.displayName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sources = sources
    }

    var magnetURI: URL? {
        var components = URLComponents()
        components.scheme = "magnet"
        let trackers = [
            "udp://tracker.opentrackr.org:1337/announce",
            "udp://open.stealth.si:80/announce",
            "udp://tracker.torrent.eu.org:451/announce",
            "udp://tracker.moeking.me:6969/announce",
            "udp://exodus.desync.com:6969/announce",
            "udp://tracker1.bt.moack.co.kr:80/announce",
            "udp://tracker.theoks.net:6969/announce",
            "udp://opentracker.i2p.rocks:6969/announce"
        ]
        var allTrackers = trackers
        for source in sources {
            let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.lowercased().hasPrefix("tracker:") else { continue }
            let tracker = String(trimmed.dropFirst("tracker:".count))
            guard let parsed = URLComponents(string: tracker),
                  let scheme = parsed.scheme?.lowercased(),
                  ["udp", "http", "https"].contains(scheme),
                  let host = parsed.host, !host.isEmpty else { continue }
            if !allTrackers.contains(tracker) { allTrackers.append(tracker) }
        }
        components.queryItems = [
            URLQueryItem(name: "xt", value: "urn:btih:\(infoHash)"),
            displayName.map { URLQueryItem(name: "dn", value: $0) }
        ].compactMap { $0 } + allTrackers.map { URLQueryItem(name: "tr", value: $0) }
        return components.url
    }
}

enum ElixorP2PError: LocalizedError {
    case invalidInfoHash, engineUnavailable, invalidFileSelection, streamingNotReady
    case invalidMagnet, timedOut

    var errorDescription: String? {
        switch self {
        case .invalidInfoHash: return "This torrent has an invalid BitTorrent v1 info hash."
        case .engineUnavailable: return "The native libtorrent engine is not included in this build."
        case .invalidFileSelection: return "The selected torrent file is unavailable."
        case .streamingNotReady: return "The torrent is not ready to stream yet."
        case .invalidMagnet: return "The supplied magnet link is invalid."
        case .timedOut: return "The torrent did not become playable before the startup timeout."
        }
    }
}

enum ElixorP2PState: Equatable {
    case idle, checking, connecting
    case buffering(progress: Double), streaming(progress: Double)
    case paused, stopped, failed(String)
}

@MainActor
protocol ElixorP2PEngine: AnyObject {
    var state: ElixorP2PState { get }
    func start(_ magnet: ElixorMagnetDescriptor, fileIndex: Int?, timeout: TimeInterval) async throws -> URL
    func pause()
    func resume()
    func stop()
}

/// Native libtorrent implementation. It waits for torrent metadata and the first
/// piece of the selected file before returning a local file URL for MPV.
@MainActor
final class NativeLibtorrentEngine: ElixorP2PEngine {
    private let bridge = EXLibtorrentBridge()
    private(set) var state: ElixorP2PState = .idle
    private var activeHash: String?
    private var activeCacheRoot: URL?

    // libtorrent's Objective-C bridge owns one mutable native session. Keep
    // startMagnet calls strictly sequential even when the user changes sources
    // while a previous startup is still unwinding.
    private var startupInProgress = false
    private var startupWaiters: [CheckedContinuation<Void, Never>] = []

    private func acquireStartupSlot() async {
        if !startupInProgress {
            startupInProgress = true
            return
        }
        await withCheckedContinuation { continuation in
            startupWaiters.append(continuation)
        }
    }

    private func releaseStartupSlot() {
        if startupWaiters.isEmpty {
            startupInProgress = false
        } else {
            startupWaiters.removeFirst().resume()
        }
    }

    init() {
        bridge.diagnosticHandler = { message in
            ElixorDiagnostics.shared.log(message)
        }
        // Run orphan cleanup once per process, not once per engine. Candidate
        // probes use independent engines and must never delete one another's
        // sparse torrent payloads while a startup race is in progress.
        ElixorP2PCache.cleanupAtProcessStart
    }

    func start(_ magnet: ElixorMagnetDescriptor, fileIndex: Int?, timeout: TimeInterval) async throws -> URL {
        guard let magnetURL = magnet.magnetURI else { throw ElixorP2PError.invalidMagnet }
        await acquireStartupSlot()
        defer { releaseStartupSlot() }
        try Task.checkCancellation()
        stop()
        bridge.diagnosticHandler = { message in
            ElixorDiagnostics.shared.log(message)
        }
        state = .connecting
        activeHash = magnet.infoHash
        ElixorDiagnostics.shared.log("P2P_ENGINE_START hash=\(magnet.infoHash.prefix(8)) defaultTrackers=8 providerTrackerHints=\(magnet.sources.filter { $0.lowercased().hasPrefix("tracker:") }.count)")

        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ElixorP2P", isDirectory: true)
            .appendingPathComponent(magnet.infoHash, isDirectory: true)
        // Each engine owns the cache directory for its info hash. Do not
        // perform global cleanup here: other candidate probes may be active.
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        activeCacheRoot = root

        do {
            let path = try await Task.detached(priority: .userInitiated) { [bridge] in
                // NSError** is imported by Swift as a throwing method, so the
                // Objective-C error parameter must not be passed explicitly.
                try bridge.startMagnet(
                    magnetURL.absoluteString,
                    savePath: root.path,
                    fileIndex: fileIndex ?? -1,
                    timeout: timeout
                )
            }.value
            guard activeHash == magnet.infoHash else { throw CancellationError() }
            state = .streaming(progress: 0)
            ElixorDiagnostics.shared.log("P2P_ENGINE_FILE_READY hash=\(magnet.infoHash.prefix(8)) path=\(URL(fileURLWithPath: path).lastPathComponent)")
            guard let streamURL = URL(string: path),
                  let scheme = streamURL.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" || scheme == "file" else {
                throw ElixorP2PError.streamingNotReady
            }
            return streamURL
        } catch {
            // stop() may have been called to cancel this startup while a newer
            // source is queued. Never let this stale operation stop that newer
            // bridge session or delete its cache directory.
            if activeHash == magnet.infoHash {
                bridge.stop()
                activeHash = nil
                try? FileManager.default.removeItem(at: root)
                if activeCacheRoot == root { activeCacheRoot = nil }
                ElixorDiagnostics.shared.log("P2P_CACHE_CLEANUP hash=\(magnet.infoHash.prefix(8)) result=failed-session-removed")
                state = .failed(error.localizedDescription)
            } else {
                ElixorDiagnostics.shared.log("P2P_STARTUP_CANCELLED hash=\(magnet.infoHash.prefix(8)) stale=1")
            }
            ElixorDiagnostics.shared.log("P2P_ENGINE_ERROR hash=\(magnet.infoHash.prefix(8)) error=\(error.localizedDescription)")
            throw error
        }
    }

    func pause() { bridge.pause(); state = .paused }
    func resume() { bridge.resume(); state = .connecting }
    func stop() {
        // Stop libtorrent before deleting its files. MPV is stopped by the
        // player before the playback session calls this during teardown.
        bridge.stop()
        activeHash = nil
        if let root = activeCacheRoot {
            let removed = ElixorP2PCache.remove(root)
            ElixorDiagnostics.shared.log("P2P_CACHE_CLEANUP result=\(removed ? "session-removed" : "session-remove-failed")")
            activeCacheRoot = nil
        }
        state = .stopped
    }
}

/// All native torrent payloads are disposable cache data. Never touch app
/// support, documents, downloads, viewing history, lists, or preferences here.
private enum ElixorP2PCache {
    // Static initialization runs once for this process. At that point no
    // libtorrent session from a previous process can still own cached files.
    // Keeping this out of NativeLibtorrentEngine.start() is essential when
    // several independent candidates are probed concurrently.
    static let cleanupAtProcessStart: Void = removeAllInactive(except: nil)

    static var root: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ElixorP2P", isDirectory: true)
    }

    @discardableResult
    static func remove(_ url: URL) -> Bool {
        do {
            guard FileManager.default.fileExists(atPath: url.path) else { return true }
            try FileManager.default.removeItem(at: url)
            return true
        } catch {
            ElixorDiagnostics.shared.log("P2P_CACHE_REMOVE_ERROR path=\(url.lastPathComponent) error=\(error.localizedDescription)")
            return false
        }
    }

    static func removeAllInactive(except active: URL?) {
        let manager = FileManager.default
        guard let folders = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var removedCount = 0
        for folder in folders where folder.standardizedFileURL != active?.standardizedFileURL {
            if remove(folder) { removedCount += 1 }
        }
        if removedCount > 0 {
            ElixorDiagnostics.shared.log("P2P_CACHE_ORPHAN_CLEANUP removed_sessions=\(removedCount)")
        }
    }
}

/// Retains the native torrent session for the lifetime of the active MPV playback.
/// The session is deliberately invisible to the UI: providers supply hashes and Elixor
/// starts P2P automatically only when ordinary playable sources are unavailable.
@MainActor
final class ElixorP2PPlaybackSession {
    static let shared = ElixorP2PPlaybackSession()

    private var engine: ElixorP2PEngine
    private(set) var activeURL: URL?
    private var activeInfoHash: String?
    private var activeFileIndex: Int?

    init() {
        engine = NativeLibtorrentEngine()
    }

    func start(
        infoHash: String,
        displayName: String,
        fileIndex: Int?,
        sources: [String] = [],
        startupTimeout: TimeInterval = 35
    ) async throws -> URL {
        let descriptor = try ElixorMagnetDescriptor(
            infoHash: infoHash,
            displayName: displayName,
            sources: sources
        )
        let normalizedFileIndex = fileIndex ?? -1

        // Multiple providers can return the same torrent. If the selected
        // source resolves to the exact torrent file already being streamed,
        // retain its live libtorrent session and verified-piece cache instead
        // of destroying it and downloading the startup window again.
        if activeInfoHash == descriptor.infoHash,
           activeFileIndex == normalizedFileIndex,
           let activeURL {
            ElixorDiagnostics.shared.log(
                "P2P_SESSION_REUSED hash=\(descriptor.infoHash.prefix(8)) fileIndex=\(fileIndex.map(String.init) ?? "auto")"
            )
            return activeURL
        }

        stop()
        let url = try await engine.start(descriptor, fileIndex: fileIndex, timeout: startupTimeout)
        activeURL = url
        activeInfoHash = descriptor.infoHash
        activeFileIndex = normalizedFileIndex
        ElixorDiagnostics.shared.log("P2P_PLAYBACK_READY hash=\(infoHash.prefix(8)) fileIndex=\(fileIndex.map(String.init) ?? "auto")")
        return url
    }

    func adopt(_ candidate: ElixorP2PPlaybackSession) {
        guard candidate !== self, let url = candidate.activeURL,
              let hash = candidate.activeInfoHash else { return }
        stop()
        engine = candidate.engine
        activeURL = url
        activeInfoHash = hash
        activeFileIndex = candidate.activeFileIndex
        candidate.engine = NativeLibtorrentEngine()
        candidate.activeURL = nil
        candidate.activeInfoHash = nil
        candidate.activeFileIndex = nil
        ElixorDiagnostics.shared.log("P2P_SESSION_ADOPTED hash=\(hash.prefix(8))")
    }

    func stop() {
        engine.stop()
        activeURL = nil
        activeInfoHash = nil
        activeFileIndex = nil
    }
}

/// Explicit fallback for targets that do not link the native framework.
@MainActor
final class UnavailableLibtorrentEngine: ElixorP2PEngine {
    private(set) var state: ElixorP2PState = .idle
    func start(_ magnet: ElixorMagnetDescriptor, fileIndex: Int?, timeout: TimeInterval) async throws -> URL {
        state = .failed(ElixorP2PError.engineUnavailable.localizedDescription)
        throw ElixorP2PError.engineUnavailable
    }
    func pause() { state = .paused }
    func resume() { state = .idle }
    func stop() { state = .stopped }
}
