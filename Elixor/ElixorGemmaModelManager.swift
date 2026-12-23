import Foundation
import CryptoKit
import Combine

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

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        observation = nil
        isDownloading = false
        status = "Download cancelled"
    }
}
