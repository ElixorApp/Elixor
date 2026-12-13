#import "EXLibtorrentBridge.h"

#include <libtorrent/session.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/torrent_handle.hpp>
#include <libtorrent/torrent_status.hpp>
#include <libtorrent/settings_pack.hpp>
#include <libtorrent/alert_types.hpp>
#include <libtorrent/error_code.hpp>

#include <atomic>
#include <chrono>
#include <memory>
#include <mutex>
#include <thread>
#include <string>
#include <vector>
#include <algorithm>

namespace lt = libtorrent;

namespace {
struct EngineState {
    std::unique_ptr<lt::session> session;
    lt::torrent_handle handle;
    std::atomic_bool stopped{false};
    std::atomic_bool paused{false};
    std::mutex mutex;
};

NSError *engineError(NSInteger code, const std::string &message) {
    NSString *description = [NSString stringWithUTF8String:message.c_str()] ?: @"Unknown libtorrent error.";
    return [NSError errorWithDomain:@"com.elixor.libtorrent" code:code
                           userInfo:@{NSLocalizedDescriptionKey: description}];
}

bool isVideoFile(const std::string &path) {
    auto dot = path.find_last_of('.');
    if (dot == std::string::npos) return false;
    std::string ext = path.substr(dot);
    std::transform(ext.begin(), ext.end(), ext.begin(), [](unsigned char c) { return char(std::tolower(c)); });
    return ext == ".mkv" || ext == ".mp4" || ext == ".m4v" || ext == ".mov" || ext == ".avi" || ext == ".webm";
}
}

@implementation EXLibtorrentBridge {
    std::shared_ptr<EngineState> _state;
}

- (NSString *)startMagnet:(NSString *)magnetURI
                 savePath:(NSString *)savePath
                fileIndex:(NSInteger)requestedFileIndex
                  timeout:(NSTimeInterval)timeout
                    error:(NSError **)error {
    std::string magnet([magnetURI UTF8String] ?: "");
    std::string destination([savePath fileSystemRepresentation] ?: "");
    if (magnet.rfind("magnet:?", 0) != 0 || destination.empty()) {
        if (error) *error = engineError(1, "A valid magnet URI and destination folder are required.");
        return nil;
    }

    lt::error_code ec;
    lt::settings_pack settings;
    settings.set_bool(lt::settings_pack::enable_dht, true);
    settings.set_bool(lt::settings_pack::enable_lsd, true);
    settings.set_bool(lt::settings_pack::enable_upnp, true);
    settings.set_bool(lt::settings_pack::enable_natpmp, true);
    settings.set_str(lt::settings_pack::listen_interfaces, "0.0.0.0:0,[::]:0");

    auto state = std::make_shared<EngineState>();
    state->session = std::make_unique<lt::session>(settings);
    auto params = lt::parse_magnet_uri(magnet, ec);
    if (ec) {
        if (error) *error = engineError(2, ec.message());
        return nil;
    }
    params.save_path = destination;
    params.storage_mode = lt::storage_mode_t::storage_mode_sparse;
    params.flags |= lt::torrent_flags::default_flags;
    NSLog(@"[ElixorP2P] MAGNET_ACCEPTING");
    state->handle = state->session->add_torrent(std::move(params), ec);
    if (ec) {
        if (error) *error = engineError(3, ec.message());
        return nil;
    }
    {
        std::lock_guard<std::mutex> lock(_state ? _state->mutex : state->mutex);
        _state = state;
    }

    const auto deadline = std::chrono::steady_clock::now() +
        std::chrono::seconds(static_cast<int>(std::max<NSTimeInterval>(10, timeout)));
    auto lastStatusLog = std::chrono::steady_clock::now() - std::chrono::seconds(10);
    int selectedIndex = -1;
    std::string selectedRelativePath;
    bool metadataLogged = false;
    bool startupDeadlinesApplied = false;
    int lastLoggedContiguousReady = -1;
    auto lastReadinessLog = std::chrono::steady_clock::now() - std::chrono::seconds(5);
    auto emitDiagnostic = [self](NSString *message) {
        if (self.diagnosticHandler) self.diagnosticHandler(message);
    };

    while (std::chrono::steady_clock::now() < deadline) {
        if (state->stopped.load()) {
            if (error) *error = engineError(4, "Torrent operation was stopped.");
            return nil;
        }
        if (state->paused.load()) {
            std::this_thread::sleep_for(std::chrono::milliseconds(200));
            continue;
        }

        // Emit a compact snapshot while startup is waiting. A timeout alone
        // cannot distinguish a dead info hash from tracker/DHT connectivity
        // problems or peers that connect without supplying the selected pieces.
        const auto now = std::chrono::steady_clock::now();
        if (now - lastStatusLog >= std::chrono::seconds(10)) {
            const lt::torrent_status status = state->handle.status();
            NSString *snapshot = [NSString stringWithFormat:
                @"P2P_TORRENT_STATUS state=%d metadata=%d peers=%d seeds=%d progress=%.3f down=%dBps received=%lld error=%@",
                static_cast<int>(status.state), state->handle.torrent_file() ? 1 : 0,
                status.num_peers, status.num_seeds, status.progress, status.download_rate,
                (long long)status.total_wanted_done,
                [NSString stringWithUTF8String:status.errc.message().c_str()] ?: @"none"];
            emitDiagnostic(snapshot);
            NSLog(@"[ElixorP2P] %@", snapshot);
            lastStatusLog = now;
        }

        auto metadata = state->handle.torrent_file();
        if (metadata) {
            if (!metadataLogged) {
                emitDiagnostic(@"P2P_METADATA_RECEIVED");
                NSLog(@"[ElixorP2P] METADATA_RECEIVED");
                metadataLogged = true;
            }
            const auto &files = metadata->files();
            const int count = files.num_files();
            if (count <= 0) {
                if (error) *error = engineError(5, "Torrent metadata contains no files.");
                return nil;
            }

            if (selectedIndex < 0) {
                if (requestedFileIndex >= 0 && requestedFileIndex < count) {
                    selectedIndex = static_cast<int>(requestedFileIndex);
                } else {
                    std::int64_t largestVideoSize = -1;
                    for (int i = 0; i < count; ++i) {
                        const auto path = files.file_path(lt::file_index_t(i));
                        const auto size = files.file_size(lt::file_index_t(i));
                        if (isVideoFile(path) && size > largestVideoSize) {
                            largestVideoSize = size;
                            selectedIndex = i;
                        }
                    }
                    if (selectedIndex < 0) selectedIndex = 0;
                }

                std::vector<lt::download_priority_t> priorities(
                    static_cast<size_t>(count), lt::download_priority_t{0});
                priorities[static_cast<size_t>(selectedIndex)] = lt::download_priority_t{7};
                state->handle.prioritize_files(priorities);
                selectedRelativePath = files.file_path(lt::file_index_t(selectedIndex));
                NSString *selectedName = [NSString stringWithUTF8String:selectedRelativePath.c_str()] ?: @"unknown";
                NSString *selectionLog = [NSString stringWithFormat:@"P2P_FILE_SELECTED index=%d name=%@ bytes=%lld", selectedIndex, selectedName, (long long)files.file_size(lt::file_index_t(selectedIndex))];
                emitDiagnostic(selectionLog);
                NSLog(@"[ElixorP2P] %@", selectionLog);
            }

            // Prioritize a small opening window instead of requiring the final
            // piece of every video before MPV can even open the file. MKV/WebM/AVI
            // headers are at the beginning; MP4-family files may need the tail
            // piece because their moov atom can be stored at the end.
            const int pieceLength = metadata->piece_length();
            const auto fileOffset = files.file_offset(lt::file_index_t(selectedIndex));
            const auto fileSize = files.file_size(lt::file_index_t(selectedIndex));
            if (pieceLength <= 0 || fileSize <= 0) {
                if (error) *error = engineError(7, "Selected torrent file has no readable data.");
                return nil;
            }
            const int firstPiece = static_cast<int>(fileOffset / pieceLength);
            const int lastPiece = static_cast<int>((fileOffset + fileSize - 1) / pieceLength);
            const int availablePieces = lastPiece - firstPiece + 1;
            const int startupWindowPieces = std::min(4, availablePieces);
            const std::string lowerPath = [&selectedRelativePath]() {
                std::string value = selectedRelativePath;
                std::transform(value.begin(), value.end(), value.begin(),
                    [](unsigned char c) { return char(std::tolower(c)); });
                return value;
            }();
            const bool requiresTailMetadata =
                lowerPath.size() >= 4 &&
                (lowerPath.rfind(".mp4") == lowerPath.size() - 4 ||
                 lowerPath.rfind(".m4v") == lowerPath.size() - 4 ||
                 lowerPath.rfind(".mov") == lowerPath.size() - 4);

            state->handle.set_sequential_download(false);
            for (int offset = 0; offset < std::min(8, availablePieces); ++offset) {
                state->handle.piece_priority(
                    lt::piece_index_t(firstPiece + offset), lt::download_priority_t{7});
            }
            if (requiresTailMetadata && lastPiece > firstPiece + 7) {
                state->handle.piece_priority(
                    lt::piece_index_t(lastPiece), lt::download_priority_t{7});
            }

            // libtorrent's streaming deadlines make the opening pieces time-critical.
            // Piece priority alone is only a preference and can lose to other queued
            // requests; deadlines cause libtorrent to schedule these pieces first.
            if (!startupDeadlinesApplied) {
                const int deadlineStepMs = 500;
                for (int offset = 0; offset < startupWindowPieces; ++offset) {
                    state->handle.set_piece_deadline(
                        lt::piece_index_t(firstPiece + offset), offset * deadlineStepMs);
                }
                startupDeadlinesApplied = true;
                NSString *deadlineLog = [NSString stringWithFormat:
                    @"P2P_STARTUP_DEADLINES_SET first=%d count=%d stepMs=%d",
                    firstPiece, startupWindowPieces, deadlineStepMs];
                emitDiagnostic(deadlineLog);
                NSLog(@"[ElixorP2P] %@", deadlineLog);
            }

            int contiguousReady = 0;
            for (int offset = 0; offset < startupWindowPieces; ++offset) {
                if (state->handle.have_piece(lt::piece_index_t(firstPiece + offset))) {
                    ++contiguousReady;
                } else {
                    break;
                }
            }
            const bool headReady = contiguousReady == startupWindowPieces;
            const bool tailReady = !requiresTailMetadata ||
                state->handle.have_piece(lt::piece_index_t(lastPiece));
            const auto readinessNow = std::chrono::steady_clock::now();
            if (contiguousReady != lastLoggedContiguousReady ||
                readinessNow - lastReadinessLog >= std::chrono::seconds(5)) {
                emitDiagnostic([NSString stringWithFormat:
                    @"P2P_PIECE_READINESS first=%d contiguous=%d required=%d headReady=%d tailRequired=%d tailReady=%d last=%d",
                    firstPiece, contiguousReady, startupWindowPieces, headReady ? 1 : 0,
                    requiresTailMetadata ? 1 : 0, tailReady ? 1 : 0, lastPiece]);
                lastLoggedContiguousReady = contiguousReady;
                lastReadinessLog = readinessNow;
            }
            if (headReady && tailReady) {
                emitDiagnostic(@"P2P_STARTUP_WINDOW_READY");
                NSLog(@"[ElixorP2P] STARTUP_WINDOW_READY first=%d pieces=%d tailRequired=%d",
                      firstPiece, startupWindowPieces, requiresTailMetadata ? 1 : 0);
                state->handle.set_sequential_download(true);
                std::string fullPath = destination + "/" + selectedRelativePath;
                NSString *result = [NSString stringWithUTF8String:fullPath.c_str()];
                if (result) {
                    emitDiagnostic([NSString stringWithFormat:@"P2P_LOCAL_FILE_READY name=%@", result.lastPathComponent]);
                    NSLog(@"[ElixorP2P] LOCAL_FILE_READY path=%s", fullPath.c_str());
                    return result;
                }
            }
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(250));
    }

    const lt::torrent_status finalStatus = state->handle.status();
    NSString *timeoutLog = [NSString stringWithFormat:
        @"P2P_START_TIMEOUT metadata=%d state=%d peers=%d seeds=%d progress=%.3f down=%dBps received=%lld error=%@",
        state->handle.torrent_file() ? 1 : 0, static_cast<int>(finalStatus.state),
        finalStatus.num_peers, finalStatus.num_seeds, finalStatus.progress,
        finalStatus.download_rate, (long long)finalStatus.total_wanted_done,
        [NSString stringWithUTF8String:finalStatus.errc.message().c_str()] ?: @"none"];
    emitDiagnostic(timeoutLog);
    NSLog(@"[ElixorP2P] %@", timeoutLog);
    if (error) *error = engineError(6, "Timed out waiting for torrent metadata and the selected file's startup window.");
    return nil;
}

- (void)pause {
    auto state = _state;
    if (!state) return;
    state->paused.store(true);
    state->handle.pause();
}

- (void)resume {
    auto state = _state;
    if (!state) return;
    state->paused.store(false);
    state->handle.resume();
}

- (void)stop {
    auto state = _state;
    if (!state) return;
    state->stopped.store(true);
    state->handle.pause();
    state->session->pause();
    _state.reset();
}

@end
