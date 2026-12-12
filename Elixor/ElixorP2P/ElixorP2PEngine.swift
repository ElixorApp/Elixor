import Foundation

/// A validated BitTorrent v1 magnet descriptor. This model deliberately does not
/// resolve titles or discover content; callers must supply a magnet/hash they are
/// authorized to access.
struct ElixorMagnetDescriptor: Equatable, Identifiable {
    let infoHash: String
    let displayName: String?

    var id: String { infoHash }

    init(infoHash: String, displayName: String? = nil) throws {
        let normalized = infoHash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.count == 40, normalized.allSatisfy({ $0.isHexDigit }) else {
            throw ElixorP2PError.invalidInfoHash
        }
        self.infoHash = normalized
        self.displayName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var magnetURI: URL? {
        var components = URLComponents()
        components.scheme = "magnet"
        components.queryItems = [
            URLQueryItem(name: "xt", value: "urn:btih:\(infoHash)"),
            displayName.map { URLQueryItem(name: "dn", value: $0) }
        ].compactMap { $0 }
        return components.url
    }
}

enum ElixorP2PError: LocalizedError {
    case invalidInfoHash
    case engineUnavailable
    case invalidFileSelection
    case streamingNotReady

    var errorDescription: String? {
        switch self {
        case .invalidInfoHash:
            return "This torrent has an invalid BitTorrent v1 info hash."
        case .engineUnavailable:
            return "The libtorrent engine is not included in this build."
        case .invalidFileSelection:
            return "The selected torrent file is unavailable."
        case .streamingNotReady:
            return "The torrent is not ready to stream yet."
        }
    }
}

/// Lifecycle states shared by the native libtorrent bridge and the player UI.
enum ElixorP2PState: Equatable {
    case idle
    case checking
    case connecting
    case buffering(progress: Double)
    case streaming(progress: Double)
    case paused
    case stopped
    case failed(String)
}

/// The engine boundary keeps BitTorrent state independent from the existing
/// debrid providers and MPV controller. A native libtorrent implementation can
/// be substituted without changing the playback candidate model.
@MainActor
protocol ElixorP2PEngine: AnyObject {
    var state: ElixorP2PState { get }
    func start(_ magnet: ElixorMagnetDescriptor, fileIndex: Int?) async throws -> URL
    func pause()
    func resume()
    func stop()
}

/// Safe default for builds that do not yet ship the native libtorrent XCFramework.
/// It fails explicitly rather than silently pretending a torrent is playable.
@MainActor
final class UnavailableLibtorrentEngine: ElixorP2PEngine {
    private(set) var state: ElixorP2PState = .idle

    func start(_ magnet: ElixorMagnetDescriptor, fileIndex: Int?) async throws -> URL {
        state = .failed(ElixorP2PError.engineUnavailable.localizedDescription)
        throw ElixorP2PError.engineUnavailable
    }

    func pause() { state = .paused }
    func resume() { state = .idle }
    func stop() { state = .stopped }
}
