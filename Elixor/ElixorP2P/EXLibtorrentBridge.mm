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
#include <condition_variable>
#include <unordered_set>
#include <string>
#include <vector>
#include <algorithm>
#include <functional>
#include <unordered_map>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cerrno>
#include <sstream>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <fcntl.h>

namespace lt = libtorrent;

namespace {
struct EngineState {
    std::unique_ptr<lt::session> session;
    lt::torrent_handle handle;
    std::atomic_bool stopped{false};
    std::atomic_bool paused{false};
    std::mutex mutex;
    // Serializes deadline-window changes from concurrent MPV HTTP range workers.
    std::mutex schedulerMutex;
    // Track detached HTTP workers so cache teardown waits for all file readers.
    std::mutex clientMutex;
    std::condition_variable clientCondition;
    std::unordered_set<int> activeClients;
    // Reference-count active HTTP readers per piece. A cancelled MPV range may
    // release its demand, but must not clear a deadline still needed by another
    // concurrent range reader.
    std::unordered_map<int, int> activePieceDemands;
    // Each live MPV HTTP reader owns a bounded forward window. Reference counts
    // let overlapping range requests share pieces without one seek cancelling
    // another reader's useful prefetch work.
    std::unordered_map<int, std::vector<int>> clientReadAheadPieces;
    std::unordered_map<int, int> readAheadPieceDemands;
    void (^diagnosticHandler)(NSString *) = nil;
    int scheduledFirstPiece{-1};
    int scheduledLastPiece{-1};
    // Small MPV byte-range probes (notably MP4 tail-index reads) are exact
    // demand only. They must not create a competing forward read-ahead window.
    std::atomic_int playbackAnchorPiece{-1};
    std::atomic_int httpListener{-1};
    std::thread httpThread;
};

void emitP2PDiagnostic(const std::shared_ptr<EngineState> &state, NSString *message) {
    if (!message) return;
    NSLog(@"[ElixorP2P] %@", message);
    if (state && state->diagnosticHandler) state->diagnosticHandler(message);
}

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

bool sendAll(int fd, const char *data, size_t length) {
    while (length > 0) {
        const auto sent = ::send(fd, data, length, 0);
        if (sent <= 0) return false;
        data += sent;
        length -= static_cast<size_t>(sent);
    }
    return true;
}


bool waitForVerifiedRange(const std::shared_ptr<EngineState> &state,
                          std::int64_t absoluteStart, std::int64_t absoluteEnd,
                          int pieceLength, int fileFirstPiece, int clientFD) {
    // MPV routinely cancels broad probe/read-ahead ranges when it seeks or
    // replaces a request. Do not keep scheduling a stale range after its
    // HTTP client has gone away; that can starve the new playback position.
    auto clientConnected = [&]() {
        char probe = 0;
        const auto result = ::recv(clientFD, &probe, 1, MSG_PEEK | MSG_DONTWAIT);
        if (result == 0) return false;
        if (result > 0) return true;
        return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR;
    };
    if (!clientConnected()) return false;
    const int first = static_cast<int>(absoluteStart / pieceLength);
    const int last = static_cast<int>(absoluteEnd / pieceLength);
    std::vector<int> demandedPieces;
    demandedPieces.reserve(static_cast<size_t>(last - first + 1));
    {
        std::lock_guard<std::mutex> lock(state->schedulerMutex);
        if (state->stopped.load()) return false;
        for (int piece = first; piece <= last; ++piece) {
            ++state->activePieceDemands[piece];
            demandedPieces.push_back(piece);
        }
    }
    // Every HTTP range owns one demand reference per piece. When MPV cancels a
    // probe/read-ahead request, only deadlines with no remaining readers clear.
    auto releaseDemand = [&]() {
        std::lock_guard<std::mutex> lock(state->schedulerMutex);
        for (const int piece : demandedPieces) {
            auto found = state->activePieceDemands.find(piece);
            if (found == state->activePieceDemands.end()) continue;
            if (--found->second <= 0) {
                state->activePieceDemands.erase(found);
                if (!state->stopped.load() &&
                    state->readAheadPieceDemands.find(piece) == state->readAheadPieceDemands.end() &&
                    !state->handle.have_piece(lt::piece_index_t(piece))) {
                    state->handle.piece_priority(lt::piece_index_t(piece), lt::download_priority_t{4});
                    state->handle.reset_piece_deadline(lt::piece_index_t(piece));
                }
            }
        }
        demandedPieces.clear();
    };
    struct DemandCleanup {
        std::function<void()> cleanup;
        ~DemandCleanup() { if (cleanup) cleanup(); }
    } demandCleanup{releaseDemand};

    auto refreshUrgentRange = [&]() {
        // Keep the active read at the front of libtorrent's time-critical queue.
        // Other HTTP workers may share these pieces; their demand references
        // prevent one cancelled range from clearing another reader's deadlines.
        std::lock_guard<std::mutex> lock(state->schedulerMutex);
        if (state->stopped.load()) return;
        int offset = 0;
        for (int piece = first; piece <= last; ++piece, ++offset) {
            if (!state->handle.have_piece(lt::piece_index_t(piece))) {
                state->handle.piece_priority(lt::piece_index_t(piece), lt::download_priority_t{7});
                state->handle.set_piece_deadline(lt::piece_index_t(piece), std::min(1500, offset * 100));
            }
        }
    };
    refreshUrgentRange();
    // Apply the urgent deadline once when this HTTP range becomes active.
    // Re-stamping it every 500 ms lets concurrent MPV range workers continually
    // overwrite one another's deadlines and can keep libtorrent chasing the
    // newest request instead of completing pieces already in flight.
    const auto waitStarted = std::chrono::steady_clock::now();
    while (!state->stopped.load()) {
        if (!clientConnected()) {
            NSLog(@"[ElixorP2P] P2P_HTTP_RANGE_CLIENT_CANCELLED");
            return false;
        }
        bool ready = true;
        int firstMissingPiece = -1;
        for (int piece = first; piece <= last; ++piece) {
            if (!state->handle.have_piece(lt::piece_index_t(piece))) {
                ready = false;
                firstMissingPiece = piece;
                break;
            }
        }
        if (ready) return true;
        const auto waited = std::chrono::steady_clock::now() - waitStarted;
        // A sparse swarm can take longer than one short HTTP request window to
        // deliver a sought-to piece. Closing at 12 seconds makes MPV see a
        // truncated response, reconnect, and repeat the same wait. Keep the
        // active range alive while libtorrent continues requesting its pieces.
        if (waited >= std::chrono::seconds(45)) {
            const auto status = state->handle.status();
            const auto waitedMs = std::chrono::duration_cast<std::chrono::milliseconds>(waited).count();
            NSString *message = [NSString stringWithFormat:
                @"P2P_HTTP_RANGE_WAIT_TIMEOUT piece=%d waitMs=%lld peers=%d seeds=%d down=%dBps",
                firstMissingPiece, (long long)waitedMs, status.num_peers,
                status.num_seeds, status.download_rate];
            emitP2PDiagnostic(state, message);
            return false;
        }
        // Keep this range's original deadline stable while libtorrent downloads
        // it. Demand references prevent another worker's cleanup from clearing it.
        std::this_thread::sleep_for(std::chrono::milliseconds(40));
    }
    return false;
}


void releaseReadAheadWindow(const std::shared_ptr<EngineState> &state, int clientFD) {
    std::lock_guard<std::mutex> lock(state->schedulerMutex);
    auto window = state->clientReadAheadPieces.find(clientFD);
    if (window == state->clientReadAheadPieces.end()) return;
    for (const int piece : window->second) {
        auto demand = state->readAheadPieceDemands.find(piece);
        if (demand == state->readAheadPieceDemands.end()) continue;
        if (--demand->second <= 0) {
            state->readAheadPieceDemands.erase(demand);
            if (!state->stopped.load() &&
                state->activePieceDemands.find(piece) == state->activePieceDemands.end() &&
                !state->handle.have_piece(lt::piece_index_t(piece))) {
                state->handle.piece_priority(lt::piece_index_t(piece), lt::download_priority_t{4});
                state->handle.reset_piece_deadline(lt::piece_index_t(piece));
            }
        }
    }
    state->clientReadAheadPieces.erase(window);
}

void updateReadAheadWindow(const std::shared_ptr<EngineState> &state, int clientFD,
                           std::int64_t absoluteStart, int pieceLength,
                           int fileFirstPiece, int fileLastPiece,
                           const std::function<void(const std::string &)> &diagnostic) {
    if (pieceLength <= 0 || fileLastPiece < fileFirstPiece) return;
    const int first = std::max(fileFirstPiece,
        static_cast<int>(absoluteStart / pieceLength));
    // Keep a useful but bounded runway ahead of the live playhead. A short
    // eight-piece window repeatedly fell to one verified piece on 4 MiB-piece
    // torrents; sixteen pieces provide up to 64 MiB without prioritizing the
    // entire file or turning sparse storage into a sequential download.
    const int windowPieces = std::max(1, std::min(16, (64 * 1024 * 1024) / pieceLength));
    const int last = std::min(fileLastPiece, first + windowPieces - 1);
    std::vector<int> next;
    next.reserve(static_cast<size_t>(std::max(0, last - first + 1)));
    for (int piece = first; piece <= last; ++piece) next.push_back(piece);

    bool changed = false;
    int verifiedAheadPieces = 0;
    {
        std::lock_guard<std::mutex> lock(state->schedulerMutex);
        if (state->stopped.load()) return;
        auto current = state->clientReadAheadPieces.find(clientFD);
        const std::vector<int> previous = current == state->clientReadAheadPieces.end()
            ? std::vector<int>{} : current->second;
        if (previous == next) return;

        for (const int piece : previous) {
            if (std::find(next.begin(), next.end(), piece) != next.end()) continue;
            auto demand = state->readAheadPieceDemands.find(piece);
            if (demand == state->readAheadPieceDemands.end()) continue;
            if (--demand->second <= 0) {
                state->readAheadPieceDemands.erase(demand);
                if (state->activePieceDemands.find(piece) == state->activePieceDemands.end() &&
                    !state->handle.have_piece(lt::piece_index_t(piece))) {
                    state->handle.piece_priority(lt::piece_index_t(piece), lt::download_priority_t{4});
                    state->handle.reset_piece_deadline(lt::piece_index_t(piece));
                }
            }
        }
        for (const int piece : next) {
            if (std::find(previous.begin(), previous.end(), piece) != previous.end()) continue;
            ++state->readAheadPieceDemands[piece];
            if (!state->handle.have_piece(lt::piece_index_t(piece))) {
                state->handle.piece_priority(lt::piece_index_t(piece), lt::download_priority_t{7});
                // Give future pieces staggered deadlines so the near edge
                // stays ahead of distant look-ahead pieces. The active HTTP
                // range can still override its current piece immediately.
                const int windowOffset = piece - first;
                state->handle.set_piece_deadline(
                    lt::piece_index_t(piece), windowOffset * 1000);
            }
        }
        for (const int piece : next) {
            if (state->handle.have_piece(lt::piece_index_t(piece))) ++verifiedAheadPieces;
        }
        state->clientReadAheadPieces[clientFD] = std::move(next);
        changed = true;
    }

    if (changed && diagnostic) {
        const int reportedLast = std::min(fileLastPiece, first + windowPieces - 1);
        const auto status = state->handle.status();
        diagnostic("P2P_READAHEAD_WINDOW first=" + std::to_string(first) +
                   " last=" + std::to_string(reportedLast) +
                   " pieces=" + std::to_string(reportedLast - first + 1) +
                   " verifiedAhead=" + std::to_string(verifiedAheadPieces) +
                   " peers=" + std::to_string(status.num_peers) +
                   " seeds=" + std::to_string(status.num_seeds) +
                   " downBps=" + std::to_string(status.download_rate) +
                   " maxBytes=67108864");
    }
}

int startVerifiedHTTPServer(const std::shared_ptr<EngineState> &state,
                            const std::string &filePath, std::int64_t torrentFileOffset,
                            std::int64_t fileSize, int pieceLength, int totalPieces, int *portOut,
                            std::function<void(const std::string &)> diagnostic) {
    int listener = ::socket(AF_INET, SOCK_STREAM, 0);
    if (listener < 0) return -1;
    int reuse = 1;
    setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    address.sin_port = 0;
    if (::bind(listener, reinterpret_cast<sockaddr *>(&address), sizeof(address)) != 0 ||
        ::listen(listener, 8) != 0) {
        ::close(listener);
        return -1;
    }
    socklen_t addressLength = sizeof(address);
    if (getsockname(listener, reinterpret_cast<sockaddr *>(&address), &addressLength) != 0) {
        ::close(listener);
        return -1;
    }
    *portOut = ntohs(address.sin_port);
    state->httpListener.store(listener);
    state->httpThread = std::thread([state, listener, filePath, torrentFileOffset, fileSize, pieceLength, totalPieces, diagnostic]() {
        while (!state->stopped.load()) {
            sockaddr_in clientAddress{};
            socklen_t clientLength = sizeof(clientAddress);
            int client = ::accept(listener, reinterpret_cast<sockaddr *>(&clientAddress), &clientLength);
            if (client < 0) {
                if (state->stopped.load()) break;
                continue;
            }
            {
                std::lock_guard<std::mutex> lock(state->clientMutex);
                state->activeClients.insert(client);
            }
            std::thread([state, client, filePath, torrentFileOffset, fileSize, pieceLength, totalPieces, diagnostic]() {
                struct ClientCleanup {
                    std::shared_ptr<EngineState> state;
                    int fd;
                    ~ClientCleanup() {
                        ::shutdown(fd, SHUT_RDWR);
                        {
                            std::lock_guard<std::mutex> lock(state->clientMutex);
                            state->activeClients.erase(fd);
                        }
                        ::close(fd);
                        state->clientCondition.notify_all();
                    }
                } clientCleanup{state, client};
                struct ReadAheadCleanup {
                    std::function<void()> cleanup;
                    ~ReadAheadCleanup() { if (cleanup) cleanup(); }
                } readAheadCleanup{[state, client]() {
                    releaseReadAheadWindow(state, client);
                }};
                timeval timeout{60, 0};
                setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
                setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
                int noSigPipe = 1;
                setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, sizeof(noSigPipe));
                char request[8192]{};
                size_t used = 0;
                std::string headers;
                while (used < sizeof(request) - 1) {
                    const auto received = ::recv(client, request + used, sizeof(request) - 1 - used, 0);
                    if (received <= 0) break;
                    used += static_cast<size_t>(received);
                    request[used] = '\0';
                    headers.assign(request, used);
                    if (headers.find("\r\n\r\n") != std::string::npos) break;
                }
                if (used == 0) return;
                headers.assign(request, used);
                const bool headOnly = headers.rfind("HEAD ", 0) == 0;
                std::int64_t start = 0, end = fileSize - 1;
                const auto lowerHeaders = [&]() {
                    std::string value = headers;
                    std::transform(value.begin(), value.end(), value.begin(),
                        [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
                    return value;
                }();
                const auto rangePos = lowerHeaders.find("range: bytes=");
                if (rangePos != std::string::npos) {
                    const auto valueStart = rangePos + std::strlen("range: bytes=");
                    const auto valueEnd = headers.find_first_of("\r\n", valueStart);
                    std::string value = headers.substr(valueStart,
                        valueEnd == std::string::npos ? std::string::npos : valueEnd - valueStart);
                    const auto dash = value.find('-');
                    try {
                        if (dash == std::string::npos) {
                            start = 0;
                            end = -1;
                        } else if (dash == 0) {
                            // RFC 7233 suffix range: bytes=-N means the final N bytes.
                            const auto suffixLength = std::stoll(value.substr(1));
                            if (suffixLength <= 0) {
                                start = 0;
                                end = -1;
                            } else {
                                start = std::max<std::int64_t>(0, fileSize - suffixLength);
                                end = fileSize - 1;
                            }
                        } else {
                            start = std::stoll(value.substr(0, dash));
                            if (dash + 1 < value.size()) end = std::stoll(value.substr(dash + 1));
                        }
                    } catch (...) {
                        start = 0;
                        end = -1;
                    }
                }
                if (fileSize <= 0 || start < 0 || end < start || start >= fileSize) {
                    const char *bad = "HTTP/1.1 416 Range Not Satisfiable\r\nConnection: close\r\n\r\n";
                    sendAll(client, bad, std::strlen(bad)); return;
                }
                end = std::min(end, fileSize - 1);
                // MPV can probe with an open-ended/full-file Range request
                // (for example bytes=0-<file-size>). Treating that as one HTTP
                // response makes a single client monopolize the worker and
                // continually drag the scheduler toward a multi-gigabyte span.
                // Return a valid bounded 206 response instead; MPV can request
                // the next byte window when it actually needs it. This preserves
                // HTTP Range semantics and prevents speculative full-file reads.
                constexpr std::int64_t maxHTTPRangeBytes = 8 * 1024 * 1024;
                const std::int64_t requestedEnd = end;
                if (rangePos != std::string::npos && end - start + 1 > maxHTTPRangeBytes) {
                    end = start + maxHTTPRangeBytes - 1;
                    const std::string cappedEvent = "P2P_HTTP_RANGE_CAPPED requestedEnd=" +
                        std::to_string(requestedEnd) + " servedEnd=" + std::to_string(end) +
                        " maxBytes=" + std::to_string(maxHTTPRangeBytes);
                    if (diagnostic) diagnostic(cappedEvent);
                    NSLog(@"[ElixorP2P] %@", [NSString stringWithUTF8String:cappedEvent.c_str()]);
                }
                // Request the active playback edge plus a bounded look-ahead
                // window before MPV waits for the requested bytes.
                // The active HTTP range is the source of truth for time-critical
                // demand. Do not also move a separate global look-ahead deadline
                // window here: it can reset deadlines belonging to other live
                // MPV range workers. libtorrent 2.0.11's native time-critical
                // scheduler services the explicit per-range piece deadlines below.
                const auto length = end - start + 1;
                const int requestFirstPiece = static_cast<int>((torrentFileOffset + start) / pieceLength);
                const int requestLastPiece = static_cast<int>((torrentFileOffset + end) / pieceLength);
                const std::string requestEvent = "P2P_HTTP_RANGE_REQUEST method=" + std::string(headOnly ? "HEAD" : "GET") +
                    " range=" + std::to_string(start) + "-" + std::to_string(end) +
                    " absolutePieces=" + std::to_string(requestFirstPiece) + "-" + std::to_string(requestLastPiece);
                if (diagnostic) diagnostic(requestEvent);
                NSLog(@"[ElixorP2P] %@", [NSString stringWithUTF8String:requestEvent.c_str()]);
                std::ostringstream response;
                response << (rangePos == std::string::npos ? "HTTP/1.1 200 OK\r\n" : "HTTP/1.1 206 Partial Content\r\n")
                         << "Content-Type: video/x-matroska\r\nAccept-Ranges: bytes\r\n"
                         << "Content-Length: " << length << "\r\n";
                if (rangePos != std::string::npos)
                    response << "Content-Range: bytes " << start << "-" << end << "/" << fileSize << "\r\n";
                response << "Connection: close\r\n\r\n";
                const auto responseText = response.str();
                if (!sendAll(client, responseText.data(), responseText.size()) || headOnly) {
                    return;
                }
    
                int fileFD = ::open(filePath.c_str(), O_RDONLY);
                if (fileFD < 0) return;
                bool ok = true;
                std::vector<char> buffer(256 * 1024);
                std::int64_t cursor = start;
                std::int64_t lastReportedCursor = start;
                while (cursor <= end && !state->stopped.load()) {
                    const auto chunkEnd = std::min(end, cursor + static_cast<std::int64_t>(buffer.size()) - 1);
                    const auto absoluteStart = torrentFileOffset + cursor;
                    const auto absoluteEnd = torrentFileOffset + chunkEnd;
                    const int firstFilePiece = static_cast<int>(torrentFileOffset / pieceLength);
                    const int lastFilePiece = static_cast<int>((torrentFileOffset + fileSize - 1) / pieceLength);
                    // Slide the forward window as bytes are actually delivered,
                    // not just once at the beginning of an MPV range. MPV's
                    // bounded 8 MiB responses can span several pieces; advancing
                    // here keeps the runway attached to the live read position.
                    constexpr std::int64_t minReadAheadTriggerBytes = 256 * 1024;
                    if (length > minReadAheadTriggerBytes) {
                        state->playbackAnchorPiece.store(static_cast<int>(absoluteStart / pieceLength));
                        updateReadAheadWindow(state, client, absoluteStart, pieceLength,
                                              firstFilePiece, lastFilePiece, diagnostic);
                    }
                    // MPV issues tiny isolated reads for headers, index atoms and
                    // stream inspection. Scheduling a 64 MiB runway from one of
                    // those probes (especially a tail probe) competes with the
                    // actual playback head. Exact range demand is still handled
                    // below by waitForVerifiedRange; only substantive reads move
                    // the adaptive forward window.
                    constexpr std::int64_t minReadAheadTriggerBytes = 256 * 1024;
                    if (length <= minReadAheadTriggerBytes && diagnostic) {
                        const int anchor = state->playbackAnchorPiece.load();
                        if (anchor >= 0 && std::abs(static_cast<int>(absoluteStart / pieceLength) - anchor) > 2) {
                            diagnostic("P2P_METADATA_PROBE_ISOLATED piece=" +
                                       std::to_string(static_cast<int>(absoluteStart / pieceLength)) +
                                       " playbackAnchor=" + std::to_string(anchor) +
                                       " bytes=" + std::to_string(length));
                        }
                    }
                    const auto waitStarted = std::chrono::steady_clock::now();
                    if (!waitForVerifiedRange(state, absoluteStart, absoluteEnd, pieceLength, firstFilePiece, client)) { ok = false; break; }
                    const auto waitMs = std::chrono::duration_cast<std::chrono::milliseconds>(
                        std::chrono::steady_clock::now() - waitStarted).count();
                    if (waitMs >= 250) {
                        const std::string waitEvent = "P2P_HTTP_RANGE_WAIT_COMPLETE start=" + std::to_string(cursor) +
                            " end=" + std::to_string(chunkEnd) + " waitMs=" + std::to_string(waitMs);
                        if (diagnostic) diagnostic(waitEvent);
                    }
                    const auto chunkSize = static_cast<size_t>(chunkEnd - cursor + 1);
                    const auto count = ::pread(fileFD, buffer.data(), chunkSize, cursor);
                    if (count != static_cast<ssize_t>(chunkSize) || !sendAll(client, buffer.data(), chunkSize)) {
                        NSLog(@"[ElixorP2P] HTTP_RANGE_SEND_FAILED offset=%lld expected=%zu actual=%lld",
                              (long long)cursor, chunkSize, (long long)count);
                        ok = false; break;
                    }
                    cursor += static_cast<std::int64_t>(chunkSize);
                    // Avoid flooding the bounded diagnostic history with one event
                    // per 256 KiB socket write. Report meaningful 4 MiB progress
                    // intervals and always report the final delivered position.
                    if (cursor - lastReportedCursor >= 4 * 1024 * 1024 || cursor > end) {
                        const std::string deliveredEvent = "P2P_HTTP_RANGE_DELIVERED through=" + std::to_string(cursor) +
                            " total=" + std::to_string(length);
                        if (diagnostic) diagnostic(deliveredEvent);
                        NSLog(@"[ElixorP2P] %@", [NSString stringWithUTF8String:deliveredEvent.c_str()]);
                        lastReportedCursor = cursor;
                    }
                }
                ::close(fileFD);
                if (!ok) {
                    if (diagnostic) diagnostic("P2P_HTTP_RANGE_ABORTED");
                    NSLog(@"[ElixorP2P] HTTP_RANGE_ABORTED");
                }
            }).detach();
        }
    });
    return listener;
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
    // Magnet descriptors include fallback trackers. Announce to every supplied
    // tracker/tier instead of relying on libtorrent's single-tracker default;
    // sparse swarms can otherwise remain connected to only a handful of peers.
    settings.set_bool(lt::settings_pack::announce_to_all_trackers, true);
    settings.set_bool(lt::settings_pack::announce_to_all_tiers, true);
    settings.set_bool(lt::settings_pack::prefer_udp_trackers, true);
    settings.set_int(lt::settings_pack::connections_limit, 40);
    settings.set_int(lt::settings_pack::max_peerlist_size, 3000);
    settings.set_str(lt::settings_pack::listen_interfaces, "0.0.0.0:0,[::]:0");

    auto state = std::make_shared<EngineState>();
    state->session = std::make_unique<lt::session>(settings);
    emitP2PDiagnostic(state, @"P2P_PEER_DISCOVERY_POLICY announceAllTrackers=1 announceAllTiers=1 preferUDPTrackers=1 connectionLimit=40 peerListLimit=3000");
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

    // Metadata and first-piece verification are separate startup phases.
    const auto startupStartedAt = std::chrono::steady_clock::now();
    const auto metadataDeadline = startupStartedAt +
        std::chrono::seconds(std::min(15, static_cast<int>(std::max<NSTimeInterval>(3, timeout))));
    auto startupDeadline = metadataDeadline;
    bool startupDeadlineSet = false;
    auto lastStatusLog = std::chrono::steady_clock::now() - std::chrono::seconds(10);
    int selectedIndex = -1;
    std::string selectedRelativePath;
    bool metadataLogged = false;
    bool pieceMapLogged = false;
    bool startupDeadlinesApplied = false;
    auto metadataReceivedAt = std::chrono::steady_clock::time_point{};
    auto lastDownloadProgressAt = std::chrono::steady_clock::time_point{};
    std::int64_t highestDownloadedBytes = 0;
    auto lastContiguousProgressAt = std::chrono::steady_clock::time_point{};
    int highestContiguousReady = 0;
    int lastLoggedContiguousReady = -1;
    auto lastReadinessLog = std::chrono::steady_clock::now() - std::chrono::seconds(5);
    state->diagnosticHandler = [self.diagnosticHandler copy];
    auto emitDiagnostic = [state](NSString *message) {
        emitP2PDiagnostic(state, message);
    };

    while (true) {
        const auto loopNow = std::chrono::steady_clock::now();
        if (!metadataLogged && loopNow >= metadataDeadline) break;
        if (metadataLogged && startupDeadlineSet && loopNow >= startupDeadline) break;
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
                metadataReceivedAt = std::chrono::steady_clock::now();
                startupDeadline = metadataReceivedAt + std::chrono::seconds(25);
                startupDeadlineSet = true;
                lastContiguousProgressAt = metadataReceivedAt;
                lastDownloadProgressAt = metadataReceivedAt;
                emitDiagnostic(@"P2P_STARTUP_PHASE metadata=complete pieceBudgetSeconds=25");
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
                // Keep the selected file wanted, but reserve top priority for
                // startup and the bounded playback window managed by HTTP readers.
                priorities[static_cast<size_t>(selectedIndex)] = lt::download_priority_t{4};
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
            // Open MPV after the first verified piece at the playback head.
            // The loopback HTTP server verifies every subsequent range on demand
            // and its time-critical deadlines pull the next bytes as MPV requests
            // them. Requiring a multi-piece startup buffer delays first frame
            // without guaranteeing that later seek/read ranges will be available.
            if (pieceLength > 16 * 1024 * 1024) {
                emitDiagnostic([NSString stringWithFormat:
                    @"P2P_CANDIDATE_REJECTED reason=piece-too-large pieceLength=%d maxPieceLength=%d",
                    pieceLength, 16 * 1024 * 1024]);
                if (error) *error = engineError(10,
                    "This torrent uses pieces that are too large for reliable streaming.");
                return nil;
            }
            // Startup readiness is intentionally one verified piece at the
            // selected file's first byte. Requiring a 1 MiB window silently
            // becomes a two-piece gate on common 512 KiB torrents; the second
            // piece can be unavailable even while the first is streamable.
            // MPV's verified HTTP range reader requests and verifies every
            // subsequent piece on demand, so startup must not wait for it.
            const int startupWindowPieces = std::min(availablePieces, 1);
            const int startupTargetBytes = std::min(pieceLength, 1 * 1024 * 1024);
            NSString *mappingLog = [NSString stringWithFormat:
                @"P2P_FILE_PIECE_MAP index=%d offset=%lld size=%lld pieceLength=%d firstPiece=%d lastPiece=%d totalPieces=%d",
                selectedIndex, (long long)fileOffset, (long long)fileSize, pieceLength,
                firstPiece, lastPiece, metadata->num_pieces()];
            if (!pieceMapLogged) {
                emitDiagnostic(mappingLog);
                pieceMapLogged = true;
            }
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
            // Keep startup urgency tightly bounded. A 32-piece priority window
            // could mark up to 512 MiB urgent for 16 MiB-piece torrents even
            // though readiness only requires the first verified piece.
            const int startupPriorityPieces = startupWindowPieces;
            for (int offset = 0; offset < startupPriorityPieces; ++offset) {
                state->handle.piece_priority(
                    lt::piece_index_t(firstPiece + offset), lt::download_priority_t{7});
            }
            emitDiagnostic([NSString stringWithFormat:
                @"P2P_STARTUP_PRIORITY_WINDOW first=%d count=%d maxBytes=%lld",
                firstPiece, startupPriorityPieces,
                (long long)startupPriorityPieces * pieceLength]);
            // MPV's exact tail-index range is verified on demand. Do not let
            // an eager tail priority compete with the initial playback window.

            // libtorrent's streaming deadlines make the opening pieces time-critical.
            // Piece priority alone is only a preference and can lose to other queued
            // requests; deadlines cause libtorrent to schedule these pieces first.
            if (!startupDeadlinesApplied) {
                const int pieceSizeMiB = std::max(1, pieceLength / (1024 * 1024));
                const int deadlineStepMs = std::max(250, std::min(1500, pieceSizeMiB * 175));
                for (int offset = 0; offset < startupWindowPieces; ++offset) {
                    state->handle.set_piece_deadline(
                        lt::piece_index_t(firstPiece + offset), offset * deadlineStepMs);
                }
                startupDeadlinesApplied = true;
                NSString *deadlineLog = [NSString stringWithFormat:
                    @"P2P_STARTUP_DEADLINES_SET first=%d count=%d targetBytes=%d actualBytes=%lld readiness=first-verified-piece stepMs=%d",
                    firstPiece, startupWindowPieces, startupTargetBytes,
                    (long long)startupWindowPieces * pieceLength, deadlineStepMs];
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
            const auto readinessNow = std::chrono::steady_clock::now();
            const auto startupElapsed = metadataReceivedAt.time_since_epoch().count() == 0
                ? std::chrono::seconds(0)
                : std::chrono::duration_cast<std::chrono::seconds>(
                    readinessNow - metadataReceivedAt);
            const auto currentStatus = state->handle.status();
            if (currentStatus.total_download > highestDownloadedBytes) {
                const auto delta = currentStatus.total_download - highestDownloadedBytes;
                highestDownloadedBytes = currentStatus.total_download;
                lastDownloadProgressAt = readinessNow;
                emitDiagnostic([NSString stringWithFormat:
                    @"P2P_STARTUP_DOWNLOAD_PROGRESS bytes=%lld delta=%lld peers=%d down=%dBps",
                    (long long)highestDownloadedBytes, (long long)delta,
                    currentStatus.num_peers, currentStatus.download_rate]);
            }
            // Payload arriving anywhere in the torrent is not useful startup
            // progress. Only verified contiguous pieces at the selected file's
            // playback head count. Fast rejection here lets the Swift fallback
            // queue move to the next ranked swarm instead of waiting 14 seconds.
            if (contiguousReady > highestContiguousReady) {
                highestContiguousReady = contiguousReady;
                lastContiguousProgressAt = readinessNow;
            }
            const auto noContiguousProgress = readinessNow - lastContiguousProgressAt;
            const bool startupWindowIncomplete = contiguousReady < startupWindowPieces;

            // A connected swarm can still be useless for streaming when no peer
            // owns the selected file's first piece. Detect that explicitly instead
            // of spending the full probe timeout waiting for impossible progress.
            std::vector<int> pieceAvailability;
            state->handle.piece_availability(pieceAvailability);
            const int firstPieceAvailability =
                firstPiece >= 0 && firstPiece < static_cast<int>(pieceAvailability.size())
                    ? pieceAvailability[static_cast<size_t>(firstPiece)] : -1;
            if (startupWindowIncomplete &&
                startupElapsed >= std::chrono::seconds(3) &&
                currentStatus.num_peers > 0 &&
                firstPieceAvailability == 0) {
                emitDiagnostic([NSString stringWithFormat:
                    @"P2P_STARTUP_PIECE_UNAVAILABLE piece=%d peers=%d availability=0 downloaded=%lld",
                    firstPiece, currentStatus.num_peers, (long long)currentStatus.total_download]);
                if (error) *error = engineError(11,
                    "Connected peers do not have the selected file's opening piece; trying another source.");
                return nil;
            }
            if (startupElapsed.count() == 0 || startupElapsed.count() % 2 == 0) {
                emitDiagnostic([NSString stringWithFormat:
                    @"P2P_STARTUP_PIECE_AVAILABILITY piece=%d peersWithPiece=%d peers=%d",
                    firstPiece, firstPieceAvailability, currentStatus.num_peers]);
            }

            const auto noPayloadProgress = readinessNow - lastDownloadProgressAt;
            const bool stalledStartup = startupWindowIncomplete &&
                startupElapsed >= std::chrono::seconds(10) &&
                noPayloadProgress >= std::chrono::seconds(10);
            const bool startupHardLimit = startupWindowIncomplete &&
                startupElapsed >= std::chrono::seconds(25);
            if (stalledStartup || startupHardLimit) {
                emitDiagnostic([NSString stringWithFormat:
                    @"P2P_STARTUP_STALLED contiguous=%d required=%d elapsed=%lld noPayloadProgress=%lld downloaded=%lld peers=%d seeds=%d down=%dBps hardLimit=%d",
                    contiguousReady, startupWindowPieces, (long long)startupElapsed.count(),
                    (long long)std::chrono::duration_cast<std::chrono::seconds>(noPayloadProgress).count(),
                    (long long)currentStatus.total_download,
                    currentStatus.num_peers, currentStatus.num_seeds, currentStatus.download_rate,
                    startupHardLimit ? 1 : 0]);
                if (error) *error = engineError(9,
                    "Torrent peers stopped supplying sequential startup pieces; trying another source.");
                return nil;
            }
            const bool headReady = contiguousReady == startupWindowPieces;
            // The HTTP range worker verifies MP4 tail metadata when MPV asks
            // for it; waiting for it here delays player startup unnecessarily.
            const bool tailReady = true;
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
                // Startup priorities are temporary. Once MPV takes over, its
                // live range readers own the high-priority sliding window.
                for (int offset = 0; offset < std::min(32, availablePieces); ++offset) {
                    state->handle.piece_priority(
                        lt::piece_index_t(firstPiece + offset), lt::download_priority_t{4});
                }
                NSLog(@"[ElixorP2P] STARTUP_WINDOW_READY first=%d pieces=%d tailRequired=%d",
                      firstPiece, startupWindowPieces, requiresTailMetadata ? 1 : 0);
                // Startup deadlines only exist to make the initial verified
                // buffer available. Remove them before MPV begins issuing its
                // own byte-range reads, so expired startup deadlines cannot
                // compete with the live playback window.
                {
                    std::lock_guard<std::mutex> schedulerLock(state->schedulerMutex);
                    state->handle.clear_piece_deadlines();
                }
                emitDiagnostic(@"P2P_STARTUP_DEADLINES_CLEARED");
                // MPV must never read the sparse torrent file directly: bytes from
                // pieces that have not passed libtorrent verification are not media.
                // Serve byte ranges only after every backing piece is verified.
                const std::string fullPath = destination + "/" + selectedRelativePath;
                int httpPort = 0;
                void (^diagnosticHandler)(NSString *) = [self.diagnosticHandler copy];
                auto httpDiagnostic = [diagnosticHandler](const std::string &message) {
                    if (diagnosticHandler) {
                        NSString *value = [NSString stringWithUTF8String:message.c_str()] ?: @"";
                        diagnosticHandler(value);
                    }
                };
                if (startVerifiedHTTPServer(state, fullPath, fileOffset, fileSize, pieceLength,
                                            metadata->num_pieces(), &httpPort, httpDiagnostic) >= 0) {
                    NSString *streamURL = [NSString stringWithFormat:@"http://127.0.0.1:%d/stream", httpPort];
                    emitDiagnostic([NSString stringWithFormat:@"P2P_VERIFIED_HTTP_READY port=%d bytes=%lld", httpPort, (long long)fileSize]);
                    NSLog(@"[ElixorP2P] VERIFIED_HTTP_READY %@", streamURL);
                    return streamURL;
                }
                if (error) *error = engineError(8, "Could not start the verified-piece local streaming server.");
                return nil;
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
    if (error) *error = engineError(6, metadataLogged ? "Timed out waiting for the selected file's first verified piece." : "Timed out waiting for torrent metadata.");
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
    const int listener = state->httpListener.exchange(-1);
    if (listener >= 0) { ::shutdown(listener, SHUT_RDWR); ::close(listener); }
    if (state->httpThread.joinable()) state->httpThread.join();
    // Detached range workers must exit before the cache directory is removed.
    // Shutting down their sockets interrupts a stalled write or request read.
    {
        std::unique_lock<std::mutex> lock(state->clientMutex);
        for (const int client : state->activeClients) {
            ::shutdown(client, SHUT_RDWR);
        }
        state->clientCondition.wait(lock, [&]() {
            return state->activeClients.empty();
        });
    }
    state->handle.pause();
    state->session->pause();
    _state.reset();
}

@end
