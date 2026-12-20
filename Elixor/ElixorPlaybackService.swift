
import Foundation

enum ElixorPlaybackError: LocalizedError {
    case noPlayableSources
    case noIMDbID
    case searchTimedOut
    case torboxUnavailable

    var errorDescription: String? {
        switch self {
        case .noPlayableSources:
            return "No playable streams were found. Check your enabled providers and TorBox cached availability."
        case .noIMDbID:
            return "Elixor couldn't find an IMDb ID for this title."
        case .searchTimedOut:
            return "The stream search took too long. Please try again."
        case .torboxUnavailable:
            return "TorBox couldn't prepare a playable cached stream."
        }
    }
}

final class ElixorPlaybackService {
    static let shared = ElixorPlaybackService()

    private init() {}

    private let maximumCandidates = 15
    private let readinessAttempts = 4
    // Probe a broader, ranked shortlist. Availability tests run two at a time
    // and fail quickly when the playback-head pieces are not arriving.
    private let maximumAutomaticP2PAttempts = 8
    private let p2pProbeTimeout: TimeInterval = 42

    // MARK: - Main Playback Search

    @discardableResult
    func findStreams(
        for title: TMDBTitle,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        onStream: @escaping @MainActor (ElixorStreamCandidate) -> Void
    ) async -> [ElixorStreamCandidate] {

        let startedAt = Date()

        var deliveredStreams: [ElixorStreamCandidate] = []
        var deliveredIDs = Set<String>()
        var processedHashes = Set<String>()
        var torrentCandidates: [ElixorTorrentCandidate] = []
        var deferredTorrentCandidates: [ElixorTorrentCandidate] = []
        var earlyTorrentTask: Task<[ElixorStreamCandidate], Never>?
        var earlyTorrentCandidateCount = 0

        print("======================================")
        print("ELIXOR: Starting optimized playback search")
        print("ELIXOR: Title: \(title.displayTitle)")
        print("======================================")

        // MARK: IMDb Lookup

        print("ELIXOR: Looking up IMDb ID...")

        let imdbID: String

        do {
            guard let result = try await TMDBService.shared.fetchIMDbID(
                for: title
            ), !result.isEmpty else {
                print("ELIXOR: IMDb ID unavailable")
                return []
            }

            imdbID = result

        } catch {
            print("ELIXOR: IMDb lookup failed: \(error.localizedDescription)")
            return []
        }

        print("ELIXOR: IMDb ID: \(imdbID)")

        let contentType = title.isTV ? "series" : "movie"
        let contentID = {
            if let seasonNumber, let episodeNumber, title.isTV {
                return "\(imdbID):\(seasonNumber):\(episodeNumber)"
            }
            return imdbID
        }()

        if let seasonNumber, let episodeNumber {
            print("ELIXOR: Episode request S\(String(format: "%02d", seasonNumber))E\(String(format: "%02d", episodeNumber))")
            ElixorDiagnostics.shared.log("STREAM_SEARCH_REQUEST title=\(title.displayTitle) season=\(seasonNumber) episode=\(episodeNumber)")
        }

        // MARK: Parallel Provider Search

        print("ELIXOR: Starting all enabled providers in parallel...")

        let providerStartedAt = Date()

        let providerBatches = StreamProviderService.shared.streamProviderResults(
            contentType: contentType,
            contentID: contentID
        )

        var providerBatchCount = 0

        for await batch in providerBatches {

            providerBatchCount += 1

            let providerSummary = Dictionary(grouping: batch, by: { $0.0.name })
                .map { "\($0.key):\($0.value.count)" }
                .sorted()
                .joined(separator: ", ")
            print(
                "ELIXOR: Provider batch \(providerBatchCount) received (\(batch.count) results) [\(providerSummary)]"
            )
            ElixorDiagnostics.shared.log(
                "PROVIDER_BATCH index=\(providerBatchCount) results=\(batch.count) providers=\(providerSummary)"
            )

            // MARK: Direct HTTP Streams

            let directStreams = batch.compactMap {
                addon, stream -> ElixorStreamCandidate? in

                guard !stream.isPlaceholderResult else {
                    ElixorDiagnostics.shared.log(
                        "PROVIDER_PLACEHOLDER_IGNORED provider=\(addon.name) stream=\(stream.displayName)"
                    )
                    return nil
                }

                guard let url = stream.directURL else {
                    return nil
                }

                // Stremio add-ons can return their own resolver endpoint in
                // "url" while also supplying an infoHash. That endpoint is
                // metadata/resolution, not necessarily a media file. Sending
                // it to MPV can produce HTTP 200 followed by "unrecognized
                // file format" and incorrectly suppress native P2P fallback.
                if let addonHost = URL(string: addon.manifestURL)?.host?.lowercased(),
                   url.host?.lowercased() == addonHost {
                    ElixorDiagnostics.shared.log(
                        "PROVIDER_RESOLVER_URL_IGNORED provider=\(addon.name) host=\(addonHost) hasInfoHash=\(stream.normalizedInfoHash != nil)"
                    )
                    return nil
                }

                return ElixorStreamCandidate(
                    providerName: addon.name,
                    streamName: stream.displayName,
                    url: url
                )
            }
            .sorted {
                qualityScore($0.streamName) > qualityScore($1.streamName)
            }

            for stream in directStreams {

                guard deliveredIDs.insert(stream.id).inserted else {
                    continue
                }

                deliveredStreams.append(stream)

                print("ELIXOR: Direct source ready: \(stream.streamName)")

                await onStream(stream)
            }

            // MARK: Collect Torrent Candidates

            let newCandidates = batch.compactMap {
                addon, stream -> ElixorTorrentCandidate? in

                guard !stream.isPlaceholderResult else {
                    ElixorDiagnostics.shared.log(
                        "PROVIDER_PLACEHOLDER_IGNORED provider=\(addon.name) stream=\(stream.displayName)"
                    )
                    return nil
                }

                guard let hash = stream.normalizedInfoHash else {
                    return nil
                }

                return ElixorTorrentCandidate(
                    providerName: addon.name,
                    streamName: stream.displayName,
                    infoHash: hash,
                    fileIndex: stream.fileIndex,
                    sources: stream.sources ?? [],
                    reportedSeeders: stream.reportedSeeders
                )
            }

            let duplicateHashCount = newCandidates.filter { processedHashes.contains($0.infoHash.lowercased()) }.count
            let uniqueBatchCandidates = newCandidates
                .filter { processedHashes.insert($0.infoHash.lowercased()).inserted }
                .sorted { qualityScore($0.streamName) > qualityScore($1.streamName) }
            torrentCandidates.append(contentsOf: uniqueBatchCandidates)
            let batchDirectCount = directStreams.count
            let batchPlaceholderCount = batch.filter { $0.1.isPlaceholderResult }.count
            let batchHashlessCount = batch.filter { !$0.1.isPlaceholderResult && $0.1.normalizedInfoHash == nil && $0.1.directURL == nil }.count
            ElixorDiagnostics.shared.log(
                "SOURCE_DISCOVERY_BATCH index=\(providerBatchCount) raw=\(batch.count) direct=\(batchDirectCount) hashCandidates=\(newCandidates.count) uniqueHashes=\(uniqueBatchCandidates.count) duplicateHashes=\(duplicateHashCount) placeholders=\(batchPlaceholderCount) unusable=\(batchHashlessCount)"
            )
            for candidate in uniqueBatchCandidates {
                ElixorDiagnostics.shared.log(
                    "SOURCE_DISCOVERY_CANDIDATE hash=\(candidate.infoHash.prefix(10)) provider=\(candidate.providerName) fileIndex=\(candidate.fileIndex.map(String.init) ?? "none") seeders=\(candidate.reportedSeeders.map(String.init) ?? "unknown") audioPreference=\(audioLanguagePreferenceScore(candidate.streamName)) title=\(candidate.streamName.prefix(100))"
                )
            }

            // Wait for all provider batches before choosing native P2P candidates.
            // This prevents the first fast scraper's collection pack from winning
            // before better exact-title results arrive from the other providers.

            // Don't wait for every slower scraper before starting TorBox cache
            // resolution. Kick off a small first wave as soon as the first
            // torrent batch arrives; remaining hashes are resolved afterward.
            if earlyTorrentTask == nil, !uniqueBatchCandidates.isEmpty {
                let firstWave = Array(uniqueBatchCandidates.prefix(5))
                earlyTorrentCandidateCount = firstWave.count
                ElixorDiagnostics.shared.log("TORBOX_EARLY_RESOLUTION_BEGIN candidates=\(firstWave.count)")
                earlyTorrentTask = Task {
                    await self.resolveCachedTorrents(
                        firstWave,
                        title: title,
                        seasonNumber: seasonNumber,
                        episodeNumber: episodeNumber,
                        onStream: onStream
                    )
                }
                deferredTorrentCandidates.append(contentsOf: uniqueBatchCandidates.dropFirst(firstWave.count))
            } else {
                deferredTorrentCandidates.append(contentsOf: uniqueBatchCandidates)
            }

            print(
                "ELIXOR: Total unique torrent candidates collected: \(torrentCandidates.count)"
            )
        }

        let providerElapsed = Date().timeIntervalSince(providerStartedAt)

        print(
            "ELIXOR: Provider discovery completed in \(String(format: "%.1f", providerElapsed)) seconds"
        )

        // MARK: Early and Deferred TorBox Resolution

        if let earlyTorrentTask {
            let earlyStreams = await earlyTorrentTask.value
            for stream in earlyStreams {
                if deliveredIDs.insert(stream.id).inserted {
                    deliveredStreams.append(stream)
                }
            }
            ElixorDiagnostics.shared.log("TORBOX_EARLY_RESOLUTION_COMPLETE sources=\(earlyStreams.count)")
        }

        let deferredLimit = earlyTorrentTask == nil
            ? maximumCandidates
            : max(0, maximumCandidates - earlyTorrentCandidateCount)
        let orderedDeferredCandidates = deferredTorrentCandidates.sorted {
            qualityScore($0.streamName) > qualityScore($1.streamName)
        }
        let deferredBatch = Array(orderedDeferredCandidates.prefix(deferredLimit))
        if !deferredBatch.isEmpty {
            ElixorDiagnostics.shared.log("TORBOX_DEFERRED_RESOLUTION_BEGIN candidates=\(deferredBatch.count)")
            let deferredStreams = await resolveCachedTorrents(
                deferredBatch,
                title: title,
                seasonNumber: seasonNumber,
                episodeNumber: episodeNumber,
                onStream: onStream
            )
            for stream in deferredStreams {
                if deliveredIDs.insert(stream.id).inserted {
                    deliveredStreams.append(stream)
                }
            }
            ElixorDiagnostics.shared.log("TORBOX_DEFERRED_RESOLUTION_COMPLETE sources=\(deferredStreams.count)")
        }

        // MARK: Native P2P discovery
        // Rank only after every provider has returned so a fast provider cannot
        // lock startup onto a poor first-batch candidate.
        let p2pCandidates = torrentCandidates
            .filter { !title.isTV || $0.fileIndex != nil }
            .sorted {
                let relevanceA = titleRelevanceScore($0.streamName, requestedTitle: title.displayTitle)
                let relevanceB = titleRelevanceScore($1.streamName, requestedTitle: title.displayTitle)
                if relevanceA != relevanceB { return relevanceA > relevanceB }
                let languageA = audioLanguagePreferenceScore($0.streamName)
                let languageB = audioLanguagePreferenceScore($1.streamName)
                if languageA != languageB { return languageA > languageB }
                let seedersA = $0.reportedSeeders ?? -1
                let seedersB = $1.reportedSeeders ?? -1
                if seedersA != seedersB { return seedersA > seedersB }
                let qualityA = qualityScore($0.streamName)
                let qualityB = qualityScore($1.streamName)
                return qualityA > qualityB
            }
        // Do not collapse candidates into synthetic "release families": provider
        // release strings contain inconsistent group/edition tokens, so the old
        // normalizer treated virtually every hash as a different family anyway.
        // Keep the complete ranked list for fallback and cap only the startup probes.
        let automaticCandidates = p2pCandidates
        ElixorDiagnostics.shared.log(
            "P2P_RANKING_COMPLETE discovered=\(p2pCandidates.count) shortlist=\(min(maximumAutomaticP2PAttempts, automaticCandidates.count)) ordering=title-audio-language-seeders-quality preferredAudio=\(AudioPreferences.shared.preferences.primaryLanguage)"
        )

        let ineligibleP2PCount = torrentCandidates.count - p2pCandidates.count
        ElixorDiagnostics.shared.log(
            "P2P_CANDIDATES_READY unique=\(torrentCandidates.count) eligible=\(p2pCandidates.count) ineligible=\(ineligibleP2PCount) debridSources=\(deliveredStreams.count)"
        )

        var startedP2PHash: String?
        let fallbackCandidates = Array(automaticCandidates.prefix(maximumAutomaticP2PAttempts))
        if !fallbackCandidates.isEmpty {
            for batchStart in stride(from: 0, to: fallbackCandidates.count, by: 2) {
                let batchEnd = min(batchStart + 2, fallbackCandidates.count)
                let batch = Array(fallbackCandidates[batchStart..<batchEnd])
                let attemptStart = batchStart + 1
                ElixorDiagnostics.shared.log(
                    "P2P_AUTO_FALLBACK_BATCH startAttempt=\(attemptStart) count=\(batch.count) totalCap=\(maximumAutomaticP2PAttempts) timeout=\(Int(p2pProbeTimeout))s"
                )

                if let stream = await raceP2PCandidates(batch) {
                    if deliveredIDs.insert(stream.id).inserted {
                        deliveredStreams.append(stream)
                        await onStream(stream)
                    }
                    startedP2PHash = stream.p2pInfoHash
                    ElixorDiagnostics.shared.log(
                        "P2P_AUTO_FALLBACK_WINNER hash=\(stream.p2pInfoHash?.prefix(8) ?? "unknown") attemptsThrough=\(attemptStart + batch.count - 1)"
                    )
                    break
                }
                ElixorDiagnostics.shared.log(
                    "P2P_AUTO_FALLBACK_BATCH_FAILED attempted=\(attemptStart + batch.count - 1) remaining=\(max(0, automaticCandidates.count - attemptStart - batch.count + 1))"
                )
            }
        }

        if startedP2PHash == nil {
            ElixorDiagnostics.shared.log(
                "P2P_AUTO_FALLBACK_EXHAUSTED attempted=\(fallbackCandidates.count) eligible=\(p2pCandidates.count) families=\(automaticCandidates.count)"
            )
        }

        // Expose the other discovered torrent releases in Sources without
        // starting their downloads. A user selection starts only that one
        // session, preserving the single-session cache and scheduler model.
        var publishedPlaceholderCount = 0
        for candidate in p2pCandidates.prefix(50) where candidate.infoHash != startedP2PHash {
            guard let placeholderURL = URL(string: "elixor-p2p://\(candidate.infoHash)") else { continue }
            var stream = ElixorStreamCandidate(
                providerName: "P2P · \(candidate.providerName)",
                streamName: candidate.streamName,
                url: placeholderURL
            )
            stream.p2pInfoHash = candidate.infoHash
            stream.p2pFileIndex = candidate.fileIndex
            stream.p2pSources = candidate.sources
            stream.p2pReportedSeeders = candidate.reportedSeeders
            guard deliveredIDs.insert(stream.id).inserted else { continue }
            deliveredStreams.append(stream)
            publishedPlaceholderCount += 1
            // Keep unverified candidates visible in the Sources list, but never
            // publish them as the initial playback URL. The elixor-p2p scheme is
            // an internal selection token, not a protocol MPV can open.
            ElixorDiagnostics.shared.log("P2P_CANDIDATE_PLACEHOLDER hash=\(candidate.infoHash.prefix(8)) provider=\(candidate.providerName) reportedSeeders=\(candidate.reportedSeeders.map(String.init) ?? "unknown") trackerHints=\(candidate.sources.filter { $0.lowercased().hasPrefix("tracker:") }.count)")
        }

        // MARK: Final Results

        ElixorDiagnostics.shared.log(
            "SOURCE_DISCOVERY_COMPLETE title=\(title.displayTitle) providerBatches=\(providerBatchCount) uniqueHashes=\(torrentCandidates.count) eligibleHashes=\(p2pCandidates.count) publishedP2PPlaceholders=\(publishedPlaceholderCount) deliveredTotal=\(deliveredStreams.count) playable=\(deliveredStreams.filter { $0.isPlayableSource }.count)"
        )

        let sortedStreams = deliveredStreams.sorted {
            qualityScore($0.streamName) > qualityScore($1.streamName)
        }

        let elapsed = Date().timeIntervalSince(startedAt)

        print("======================================")
        print("ELIXOR: Playback search finished")
        print("ELIXOR: Provider batches: \(providerBatchCount)")
        print("ELIXOR: Torrent candidates: \(torrentCandidates.count)")
        print("ELIXOR: Playable sources: \(sortedStreams.count)")
        print("ELIXOR: Total time: \(String(format: "%.1f", elapsed)) seconds")
        print("======================================")

        return sortedStreams
    }

    @MainActor
    private func raceP2PCandidates(_ candidates: [ElixorTorrentCandidate]) async -> ElixorStreamCandidate? {
        // Two probes preserve a small fallback chance without creating the teardown
        // cost of five independent native sessions on the startup critical path.
        let ordered = Array(candidates.prefix(2))
        guard !ordered.isEmpty else { return nil }
        let sessions = ordered.map { _ in ElixorP2PPlaybackSession() }
        var ready: [Int] = []
        var graceStarted = false
        ElixorDiagnostics.shared.log("P2P_RACE_LAUNCH candidates=\(ordered.count) probeTimeout=\(Int(p2pProbeTimeout))s maxConcurrent=2")

        await withTaskGroup(of: Int.self) { group in
            for (index, candidate) in ordered.enumerated() {
                let session = sessions[index]
                group.addTask { @MainActor in
                    do {
                        _ = try await session.start(infoHash: candidate.infoHash, displayName: candidate.streamName, fileIndex: candidate.fileIndex, sources: candidate.sources, startupTimeout: self.p2pProbeTimeout)
                        ElixorDiagnostics.shared.log("P2P_RACE_PROBE_READY index=\(index) hash=\(candidate.infoHash.prefix(8))")
                        return index
                    } catch {
                        ElixorDiagnostics.shared.log("P2P_RACE_PROBE_FAILED index=\(index) error=\(error.localizedDescription)")
                        return -1
                    }
                }
            }
            // Hard cap the probe phase after the native metadata + first-piece budget, with a small teardown margin.
            group.addTask {
                try? await Task.sleep(nanoseconds: 43_000_000_000)
                return -2
            }

            while let result = await group.next() {
                if result >= 0 {
                    ready.append(result)
                    if !graceStarted {
                        graceStarted = true
                        group.addTask {
                            try? await Task.sleep(nanoseconds: 300_000_000)
                            return -3
                        }
                    }
                }
                if result == -2 || result == -3 {
                    // Stop unfinished probes before leaving the task group;
                    // otherwise structured concurrency would wait for the
                    // bounded native startup timeout.
                    for (index, session) in sessions.enumerated() where !ready.contains(index) {
                        session.stop()
                    }
                    break
                }
            }
            group.cancelAll()
        }

        guard let winnerIndex = ready.sorted(by: {
            let l = qualityScore(ordered[$0].streamName), r = qualityScore(ordered[$1].streamName)
            if l != r { return l > r }
            return (ordered[$0].reportedSeeders ?? -1) > (ordered[$1].reportedSeeders ?? -1)
        }).first else {
            sessions.forEach { $0.stop() }
            ElixorDiagnostics.shared.log("P2P_RACE_NO_WINNER candidates=\(ordered.count)")
            return nil
        }

        ElixorP2PPlaybackSession.shared.adopt(sessions[winnerIndex])
        for (index, session) in sessions.enumerated() where index != winnerIndex {
            session.stop()
            ElixorDiagnostics.shared.log("P2P_RACE_LOSER_CANCELLED index=\(index)")
        }
        let candidate = ordered[winnerIndex]
        guard let url = ElixorP2PPlaybackSession.shared.activeURL else {
            ElixorP2PPlaybackSession.shared.stop()
            return nil
        }
        var stream = ElixorStreamCandidate(providerName: "P2P", streamName: candidate.streamName, url: url)
        stream.p2pInfoHash = candidate.infoHash
        stream.p2pFileIndex = candidate.fileIndex
        stream.p2pSources = candidate.sources
        stream.p2pReportedSeeders = candidate.reportedSeeders
        ElixorDiagnostics.shared.log("P2P_RACE_WINNER hash=\(candidate.infoHash.prefix(8)) ready=\(ready.count)")
        return stream
    }

    @MainActor
    private func startP2PCandidate(_ candidate: ElixorTorrentCandidate) async -> ElixorStreamCandidate? {
        let startedAt = Date()
        ElixorDiagnostics.shared.log(
            "P2P_CANDIDATE_START provider=\(candidate.providerName) hash=\(candidate.infoHash.prefix(8))"
        )
        do {
            let localURL = try await ElixorP2PPlaybackSession.shared.start(
                infoHash: candidate.infoHash,
                displayName: candidate.streamName,
                fileIndex: candidate.fileIndex,
                sources: candidate.sources
            )
            var stream = ElixorStreamCandidate(
                providerName: "P2P",
                streamName: candidate.streamName,
                url: localURL
            )
            stream.p2pInfoHash = candidate.infoHash
            stream.p2pFileIndex = candidate.fileIndex
            stream.p2pSources = candidate.sources
            stream.p2pReportedSeeders = candidate.reportedSeeders
            ElixorDiagnostics.shared.log(
                "P2P_CANDIDATE_READY hash=\(candidate.infoHash.prefix(8)) elapsed=\(String(format: "%.2f", Date().timeIntervalSince(startedAt)))"
            )
            return stream
        } catch {
            ElixorDiagnostics.shared.log(
                "P2P_CANDIDATE_FAILED hash=\(candidate.infoHash.prefix(8)) elapsed=\(String(format: "%.2f", Date().timeIntervalSince(startedAt))) error=\(error.localizedDescription)"
            )
            return nil
        }
    }

    // MARK: - Combined TorBox Resolution

    private func resolveCachedTorrents(
        _ candidates: [ElixorTorrentCandidate],
        title: TMDBTitle,
        seasonNumber: Int?,
        episodeNumber: Int?,
        onStream: @escaping @MainActor (ElixorStreamCandidate) -> Void
    ) async -> [ElixorStreamCandidate] {

        guard !candidates.isEmpty else {
            return []
        }

        let sortedCandidates = candidates.sorted {
            qualityScore($0.streamName) > qualityScore($1.streamName)
        }

        let selectedCandidates = Array(
            sortedCandidates.prefix(maximumCandidates)
        )

        // Prepare shared stream state before resolving any provider.
        var playableStreams: [ElixorStreamCandidate] = []
        var deliveredIDs = Set<String>()
        var additionalStreams: [ElixorStreamCandidate] = []

        // Resolve hashes through every configured non-TorBox debrid account
        // independently. A missing credential or provider outage must not block
        // TorBox, and successful URLs are delivered directly to the existing MPV path.
        for candidate in selectedCandidates {
            let resolved = await AdditionalDebridService.shared.resolveTorrent(
                hash: candidate.infoHash,
                fileIndex: candidate.fileIndex
            )
            for (provider, url) in resolved {
                let stream = ElixorStreamCandidate(
                    providerName: provider.rawValue,
                    streamName: "\(candidate.providerName) — \(candidate.streamName)",
                    url: url
                )
                if deliveredIDs.insert(stream.id).inserted {
                    additionalStreams.append(stream)
                    playableStreams.append(stream)
                    print("ELIXOR: Additional debrid source ready: \(provider.rawValue)")
                    await onStream(stream)
                }
            }
        }

        let hashes = selectedCandidates.map {
            $0.infoHash.lowercased()
        }

        // MARK: Parallel Cache and Existing-Library Lookups

        print("ELIXOR: Checking \(hashes.count) hashes in TorBox")

        let cacheCheckStartedAt = Date()

        // Cache availability is the only prerequisite for a TorBox add.
        // Do not make playback wait for a full account-library download before
        // asking TorBox to expose files for the matching cached hashes.
        let cachedHashes: Set<String>
        do {
            cachedHashes = try await TorBoxService.shared.checkCachedHashes(hashes)
        } catch {
            print("ELIXOR: TorBox cache check failed; retaining additional-provider results: \(error.localizedDescription)")
            return additionalStreams
        }

        let cacheElapsed = Date().timeIntervalSince(cacheCheckStartedAt)
        print("ELIXOR: Cache check completed in \(String(format: "%.1f", cacheElapsed)) seconds")
        print("ELIXOR: \(cachedHashes.count) candidates are cached")

        guard !cachedHashes.isEmpty else {
            print("ELIXOR: No TorBox cached candidates; retaining additional-provider results")
            return additionalStreams
        }

        // MARK: Prepare Cached Sources

        let cachedCandidates = selectedCandidates.filter {
            cachedHashes.contains($0.infoHash.lowercased())
        }

        func makePlayableStream(
            candidate: ElixorTorrentCandidate,
            torrent: TorBoxTorrent
        ) throws -> ElixorStreamCandidate? {
            guard let files = torrent.files, !files.isEmpty else { return nil }
            guard let selectedFile = selectVideoFile(
                files: files,
                fileIndex: candidate.fileIndex,
                seasonNumber: seasonNumber,
                episodeNumber: episodeNumber
            ) else { return nil }
            let url = try TorBoxService.shared.makeStreamingURL(
                torrentID: torrent.id,
                fileID: selectedFile.id
            )
            return ElixorStreamCandidate(
                providerName: "TorBox",
                streamName: "\(candidate.providerName) — \(selectedFile.displayName)",
                url: url
            )
        }

        // Treat all cached candidates as pending. TorBox handles duplicate hashes
        // when a cached torrent is already in the account; the readiness lookup
        // below retrieves its existing files. This avoids a slow, files=true
        // account-library request before the first add can even begin.
        var pendingCandidates = cachedCandidates
        var existingTorrents: [TorBoxTorrent] = []

        // Ask TorBox to prepare every remaining cached hash concurrently. The
        // previous implementation added one hash, polled the entire library up
        // to four times, then repeated that wait serially for each candidate.
        // Keep the request fan-out bounded to avoid flooding TorBox with
        // a burst of 15 simultaneous add requests on slower networks.
        for batchStart in stride(from: 0, to: pendingCandidates.count, by: 5) {
            let batchEnd = min(batchStart + 5, pendingCandidates.count)
            let addBatch = Array(pendingCandidates[batchStart..<batchEnd])
            await withTaskGroup(of: (String, Bool).self) { group in
                for candidate in addBatch {
                    group.addTask {
                        do {
                            try await TorBoxService.shared.addTorrentIfCached(
                                infoHash: candidate.infoHash.lowercased(),
                                name: "\(title.displayTitle) - \(candidate.streamName)"
                            )
                            return (candidate.infoHash.lowercased(), true)
                        } catch {
                            print("ELIXOR: TorBox add failed for \(candidate.streamName): \(error.localizedDescription)")
                            return (candidate.infoHash.lowercased(), false)
                        }
                    }
                }
                for await result in group {
                    ElixorDiagnostics.shared.log("TORBOX_ADD_RESULT hash=\(result.0.prefix(8)) success=\(result.1)")
                }
            }
        }

        // Poll the library once per interval for the whole pending set. As soon
        // as any file is ready, deliver that source without waiting for the
        // slowest candidate to finish preparing.
        for attempt in 1...readinessAttempts where !pendingCandidates.isEmpty {
            try? await Task.sleep(nanoseconds: 500_000_000)
            do {
                existingTorrents = try await TorBoxService.shared.getTorrents(bypassCache: true)
            } catch {
                print("ELIXOR: TorBox readiness poll \(attempt) failed: \(error.localizedDescription)")
                continue
            }

            var stillPending: [ElixorTorrentCandidate] = []
            for candidate in pendingCandidates {
                guard let torrent = existingTorrents.first(where: {
                    $0.hash?.lowercased() == candidate.infoHash.lowercased()
                }), torrent.files?.isEmpty == false else {
                    stillPending.append(candidate)
                    continue
                }

                do {
                    guard let stream = try makePlayableStream(candidate: candidate, torrent: torrent) else {
                        ElixorDiagnostics.shared.log("TORBOX_FILE_NOT_MATCHED candidate=\(candidate.streamName)")
                        continue
                    }
                    guard deliveredIDs.insert(stream.id).inserted else { continue }
                    playableStreams.append(stream)
                    print("ELIXOR: Playable source ready: \(stream.streamName)")
                    await onStream(stream)
                } catch {
                    print("ELIXOR: Candidate failed: \(error.localizedDescription)")
                }
            }
            pendingCandidates = stillPending
        }

        if !pendingCandidates.isEmpty {
            ElixorDiagnostics.shared.log("TORBOX_READINESS_TIMEOUT remaining=\(pendingCandidates.count)")
        }

        print("ELIXOR: TorBox preparation finished. Playable sources: \(playableStreams.count)")
        return playableStreams.sorted {
            qualityScore($0.streamName) > qualityScore($1.streamName)
        }
    }

    // MARK: - Obtain TorBox Torrent

    private func obtainTorBoxTorrent(
        candidate: ElixorTorrentCandidate,
        title: TMDBTitle,
        existingTorrents: inout [TorBoxTorrent]
    ) async throws -> TorBoxTorrent {

        let hash = candidate.infoHash.lowercased()

        // Reuse an existing torrent whenever possible.
        if let existing = existingTorrents.first(where: {
            $0.hash?.lowercased() == hash
        }), existing.files?.isEmpty == false {

            print("ELIXOR: Reusing existing TorBox torrent")
            return existing
        }

        print("ELIXOR: Adding cached torrent to TorBox")

        try await TorBoxService.shared.addTorrentIfCached(
            infoHash: hash,
            name: "\(title.displayTitle) - \(candidate.streamName)"
        )

        // Wait for TorBox to expose its files.
        for attempt in 1...readinessAttempts {

            // Poll quickly after a cached torrent is added instead of waiting six full seconds.
            try await Task.sleep(
                nanoseconds: 500_000_000
            )

            print(
                "ELIXOR: Waiting for torrent files (\(attempt)/\(readinessAttempts))"
            )

            let refreshed = try await TorBoxService.shared.getTorrents(
                bypassCache: true
            )

            existingTorrents = refreshed

            if let torrent = refreshed.first(where: {
                $0.hash?.lowercased() == hash
            }), torrent.files?.isEmpty == false {

                print("ELIXOR: Torrent files are ready")
                return torrent
            }
        }

        throw ElixorPlaybackError.torboxUnavailable
    }

    // MARK: - Video File Selection

    private func selectVideoFile(
        files: [TorBoxFile],
        fileIndex: Int?,
        seasonNumber: Int?,
        episodeNumber: Int?
    ) -> TorBoxFile? {

        let supportedExtensions: Set<String> = [
            "mp4",
            "m4v",
            "mkv",
            "avi",
            "mov",
            "webm",
            "ts",
            "mpeg",
            "mpg"
        ]

        let videoFiles = files.filter { file in

            let ext = URL(
                fileURLWithPath: file.displayName
            )
            .pathExtension
            .lowercased()

            return supportedExtensions.contains(ext)
        }

        guard !videoFiles.isEmpty else {
            return nil
        }

        // Episode requests must never silently fall back to the largest file in a season pack.
        if let seasonNumber, let episodeNumber {
            let season = String(format: "%02d", seasonNumber)
            let episode = String(format: "%02d", episodeNumber)

            // Prefer explicit season/episode notation for conventional TV releases.
            let patterns = [
                #"(?i)(?:s|season\s*)0*"# + season + #"[ ._-]*e(?:p(?:isode)?)?0*"# + episode + #"(?:\D|$)"#,
                #"(?i)\b"# + String(seasonNumber) + #"x0*"# + episode + #"(?:\D|$)"#
            ]

            for pattern in patterns {
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let match = videoFiles.first(where: {
                        let range = NSRange($0.displayName.startIndex..., in: $0.displayName)
                        return regex.firstMatch(in: $0.displayName, range: range) != nil
                    }) {
                    print("ELIXOR: Matched requested S\(season)E\(episode) file: \(match.displayName)")
                    ElixorDiagnostics.shared.log("TORBOX_FILE_MATCH requested=S\(season)E\(episode) selected=\(match.displayName)")
                    return match
                }
            }

            // Anime commonly uses absolute numbering: "Naruto Shippuuden 001",
            // "Naruto.Shippuden.E001", or "[001]". Season 1 episode N maps safely
            // to absolute episode N. Later seasons are not guessed because their
            // absolute-number offset depends on the show's TMDB season mapping.
            if seasonNumber == 1 {
                let absoluteEpisodePattern =
                    #"(?i)(?:^|[\s._\-\[\(\{])(?:e|ep|episode)?0*"# +
                    String(episodeNumber) +
                    #"(?:[\s._\-\]\)\}]|$)"#

                // Do not mistake a multi-episode pack named "001-079" for episode 001.
                let rangePattern =
                    #"(?i)(?:^|[\s._\-\[\(\{])(?:e|ep|episode)?0*"# +
                    String(episodeNumber) +
                    #"\s*[-~–]\s*0*\d{1,3}(?:\D|$)"#

                if let absoluteRegex = try? NSRegularExpression(pattern: absoluteEpisodePattern),
                   let rangeRegex = try? NSRegularExpression(pattern: rangePattern),
                   let match = videoFiles.first(where: { file in
                        let name = file.displayName
                        let range = NSRange(name.startIndex..., in: name)
                        return absoluteRegex.firstMatch(in: name, range: range) != nil
                            && rangeRegex.firstMatch(in: name, range: range) == nil
                    }) {
                    print("ELIXOR: Matched anime absolute episode S\(season)E\(episode): \(match.displayName)")
                    ElixorDiagnostics.shared.log("TORBOX_ANIME_ABSOLUTE_MATCH requested=S\(season)E\(episode) selected=\(match.displayName)")
                    return match
                }
            }

            // Never trust a provider's fileIndex against a TorBox file list: those
            // identifiers can refer to different orderings. A multi-file pack must
            // name the requested episode explicitly.
            if videoFiles.count == 1 {
                ElixorDiagnostics.shared.log("TORBOX_SINGLE_FILE_ACCEPT requested=S\(season)E\(episode) selected=\(videoFiles[0].displayName)")
                return videoFiles[0]
            }

            let availableNames = videoFiles.prefix(12).map(\.displayName).joined(separator: " | ")
            print("ELIXOR: No filename match for requested S\(season)E\(episode); rejecting multi-file candidate")
            ElixorDiagnostics.shared.log("TORBOX_FILE_REJECT requested=S\(season)E\(episode) files=\(availableNames)")
            return nil
        }
        if let fileIndex, fileIndex >= 0 {
            if let exactMatch = videoFiles.first(where: { $0.id == fileIndex }) {
                return exactMatch
            }
            if fileIndex < videoFiles.count {
                return videoFiles[fileIndex]
            }
        }

        return videoFiles.max { ($0.size ?? 0) < ($1.size ?? 0) }
    }

    // MARK: - Source Quality Ranking

    /// Exact token matching avoids substring false positives and makes title
    /// relevance more important than resolution or reported swarm size.
    private func titleRelevanceScore(_ candidate: String, requestedTitle: String) -> Int {
        let candidateTokens = Set(candidate.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty })
        let requestedTokens = requestedTitle.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 2 }

        guard !requestedTokens.isEmpty else { return 0 }
        let matchedCount = requestedTokens.filter { candidateTokens.contains($0) }.count
        let allTitleTokensMatched = matchedCount == requestedTokens.count
        let collectionTerms: Set<String> = ["collection", "complete", "franchise", "pack", "mcu"]
        let isCollection = !candidateTokens.isDisjoint(with: collectionTerms) ||
            candidateTokens.contains("phase")
        let unrelatedPenalty = matchedCount == 0 ? 250 : 0

        var score = allTitleTokensMatched ? 1_500 : matchedCount > 0 ? 500 : 0
        if isCollection { score -= 2_000 }
        return score - unrelatedPenalty
    }

    /// Prefer the best advertised source quality instead of forcing 1080p.
    /// This is a discovery-time quality score, not a claim about live swarm
    /// health. Once a candidate is started, measured piece delivery and
    /// playback-head progress must determine whether it is actually viable.
    private func qualityScore(_ value: String) -> Int {
        let name = value.lowercased()

        let resolutionScore: Int
        if name.contains("2160") || name.contains("4k") || name.contains("uhd") {
            resolutionScore = 600
        } else if name.contains("1080") {
            resolutionScore = 500
        } else if name.contains("720") {
            resolutionScore = 400
        } else if name.contains("480") {
            resolutionScore = 250
        } else {
            resolutionScore = 300
        }

        let sourceQualityAdjustment: Int
        if name.contains("cam") || name.contains("hdcam") ||
            name.contains("telesync") || name.contains("hdts") ||
            name.contains("telecine") || name.contains("workprint") {
            sourceQualityAdjustment = -500
        } else if name.contains("blu-ray") || name.contains("bluray") ||
                    name.contains("bdrip") || name.contains("brrip") ||
                    name.contains("web-dl") || name.contains("webdl") {
            sourceQualityAdjustment = 60
        } else if name.contains("webrip") || name.contains("web rip") ||
                    name.contains("hdtv") {
            sourceQualityAdjustment = 35
        } else {
            sourceQualityAdjustment = 0
        }

        let codecAdjustment: Int
        if name.contains("av1") {
            codecAdjustment = -100
        } else if name.contains("hevc") || name.contains("h265") ||
                    name.contains("h.265") || name.contains("x265") {
            codecAdjustment = 25
        } else if name.contains("h264") || name.contains("h.264") ||
                    name.contains("x264") || name.contains("avc") {
            codecAdjustment = 15
        } else {
            codecAdjustment = 0
        }

        // Prefer efficient encodes over enormous remuxes at equal source
        // quality, but do not let this override a genuine resolution upgrade.
        let sizePenalty =
            (name.contains("remux") ? 45 : 0) +
            (name.contains("truehd") || name.contains("dts-hd") ||
             name.contains("dts hd") ? 20 : 0)

        return resolutionScore + sourceQualityAdjustment + codecAdjustment - sizePenalty +
            audioLanguagePreferenceScore(value)
    }

    /// Filename language tags are hints, not proof of the actual audio streams.
    /// Prefer releases advertising the user's primary language, then multi-audio
    /// releases. Explicitly non-preferred language releases rank lower, while
    /// untagged/unknown releases remain eligible as fallbacks.
    private func audioLanguagePreferenceScore(_ value: String) -> Int {
        let name = value.lowercased()
        let preferred = AudioPreferences.shared.preferences.primaryLanguage.lowercased()
        let aliases: [String: [String]] = [
            "en": ["english", "eng"],
            "es": ["spanish", "spa", "esp"],
            "fr": ["french", "fra", "fre"],
            "de": ["german", "deu", "ger"],
            "ja": ["japanese", "jpn"],
            "it": ["italian", "ita"],
            "pt": ["portuguese", "por"],
            "ko": ["korean", "kor"],
            "zh": ["chinese", "zho", "chi"],
            "ru": ["russian", "rus", "русский", "рус"],
            "hi": ["hindi", "hin"],
            "ar": ["arabic", "ara"]
        ]
        let markers = aliases[preferred] ?? [preferred]
        let hasPreferredLanguage = markers.contains { containsLanguageMarker($0, in: name) }
        let multiAudioMarkers = [
            "dual audio", "dual-audio", "dual_audio",
            "multi audio", "multi-audio", "multi_audio",
            "multiaudio", "multi language", "multi-language",
            "multi-language audio", "multilingual"
        ]
        let isMultiAudio = multiAudioMarkers.contains { name.contains($0) }

        if hasPreferredLanguage {
            return isMultiAudio ? 520 : 420
        }
        if isMultiAudio {
            return 220
        }

        let knownLanguageMarkers = aliases.values.flatMap { $0 }
        let explicitlyTaggedOtherLanguage = knownLanguageMarkers.contains {
            containsLanguageMarker($0, in: name)
        }
        return explicitlyTaggedOtherLanguage ? -320 : 0
    }

    private func containsLanguageMarker(_ marker: String, in value: String) -> Bool {
        let pattern = "(?i)(?:^|[^a-z0-9])" +
            NSRegularExpression.escapedPattern(for: marker) +
            "(?:$|[^a-z0-9])"
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            return value.contains(marker)
        }
        return expression.firstMatch(
            in: value,
            range: NSRange(value.startIndex..., in: value)
        ) != nil
    }
}
