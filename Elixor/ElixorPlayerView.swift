import SwiftUI
import AVFoundation
import UIKit
import MediaPlayer

private struct ElixorLanguageOption: Identifiable {
    let name: String
    let code: String
    var id: String { code }
}

struct ElixorPlayerView: View {
    let url: URL
    let title: String
    let historyTitle: TMDBTitle?
    let resumePosition: Double
    let historySeasonNumber: Int?
    let historyEpisodeNumber: Int?
    let historyEpisodeName: String?
    let startupStartedAt: Date?
    let onPlaybackStarted: (() -> Void)?
    @Binding var streams: [ElixorStreamCandidate]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var watchHistory = WatchHistoryStore.shared
    @State private var didApplyResumePosition = false
    @State private var pendingResumePosition: Double
    @State private var didLogStartupCompletion = false
    @State private var didSignalPlaybackStarted = false
    @State private var didRecordPlaybackActivity = false
    @State private var handoffLoadedFileCountBaseline = 0
    @StateObject private var controller = MPVVideoController()
    @State private var activeURL: URL
    @State private var activeSourceLabel: String
    private var isNativeP2PStream: Bool {
        guard let host = activeURL.host?.lowercased() else { return false }
        return host == "127.0.0.1" || host == "localhost"
    }
    private var activeURLIsPlayable: Bool {
        guard let scheme = activeURL.scheme?.lowercased() else { return false }
        return ["http", "https", "file"].contains(scheme)
    }
    @State private var attemptedSourceURLs: Set<String>
    @State private var waitingForAutomaticFallback = false
    @State private var automaticFallbackPendingLoad = false
    @State private var fallbackNotice: String?
    @State private var fallbackNoticeTask: Task<Void, Never>?
    @State private var p2pSourceSelectionTask: Task<Void, Never>?
    @State private var p2pSourceSelectionID = UUID()
    @State private var isReplacingNativeSource = false
    @State private var sourceReplacementTimeoutTask: Task<Void, Never>?
    @State private var p2pSelectingSourceID: String?
    @State private var closeSourcesAfterP2PLoad = false
    @State private var p2pSourceLoadedFileCountBaseline = 0
    @State private var p2pSourceSelectionStartedAt: Date?
    @State private var showSources = false
    @State private var showAudioPanel = false
    @State private var showSubtitles = false
    @State private var showSubtitleSettings = false
    @State private var showSubtitleTracks = false
    @State private var showPlayerSettings = false
    @State private var subtitleStyle = SubtitlePreferences.shared.style
    @StateObject private var subtitlePreferences = SubtitlePreferences.shared
    @AppStorage("com.elixor.player.showTimeRemaining") private var showTimeRemaining = false
    @AppStorage("com.elixor.player.hideProviderName") private var hideProviderName = false
    @AppStorage("com.elixor.player.rewindAfterPause") private var rewindAfterPause = false
    @StateObject private var audioPreferences = AudioPreferences.shared
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0
    @State private var controlsVisible = false
    @State private var systemVolume = AVAudioSession.sharedInstance().outputVolume
    @State private var hideControlsTask: Task<Void, Never>?
    @State private var nextEpisodeCountdown = 60
    @State private var nextEpisodeTask: Task<Void, Never>?
    @State private var shouldShowNextEpisodeCard = false
    @State private var nextEpisodeWasCancelled = false
    @State private var didRequestNextEpisode = false
    @State private var isEpisodeHandoffLoading = false
    @State private var introSegment: IntroDBTimeSegment?
    @State private var creditsSegment: IntroDBTimeSegment?
    @State private var isIntroSkipVisible = false
    @State private var isCreditsSkipVisible = false
    @State private var didSkipCredits = false
    @State private var introLookupStarted = false
    @State private var introLookupTask: Task<Void, Never>?
    let nextEpisode: TMDBEpisode?
    let onPlayNextEpisode: ((TMDBEpisode) -> Void)?
    private let accent = Color(red: 0.84, green: 0.70, blue: 0.43)

    init(
        url: URL,
        title: String,
        streams: Binding<[ElixorStreamCandidate]>,
        historyTitle: TMDBTitle? = nil,
        resumePosition: Double = 0,
        historySeasonNumber: Int? = nil,
        historyEpisodeNumber: Int? = nil,
        historyEpisodeName: String? = nil,
        startupStartedAt: Date? = nil,
        onPlaybackStarted: (() -> Void)? = nil,
        nextEpisode: TMDBEpisode? = nil,
        onPlayNextEpisode: ((TMDBEpisode) -> Void)? = nil
    ) {
        self.url = url
        self.title = title
        self.historyTitle = historyTitle
        self.resumePosition = resumePosition
        _pendingResumePosition = State(initialValue: resumePosition)
        self.historySeasonNumber = historySeasonNumber
        self.historyEpisodeNumber = historyEpisodeNumber
        self.historyEpisodeName = historyEpisodeName
        self.startupStartedAt = startupStartedAt
        self.onPlaybackStarted = onPlaybackStarted
        self.nextEpisode = nextEpisode
        self.onPlayNextEpisode = onPlayNextEpisode
        self._streams = streams
        let initial = streams.wrappedValue.first { $0.url == url }
        _activeURL = State(initialValue: url)
        _activeSourceLabel = State(initialValue: initial.map {
            "\($0.providerName) — \($0.streamName)"
        } ?? "Current stream")
        _attemptedSourceURLs = State(initialValue: [url.absoluteString])
    }

    private var playbackIdentity: String {
        "\(historyTitle?.id ?? 0):\(historySeasonNumber ?? 0):\(historyEpisodeNumber ?? 0):\(title)"
    }

    private var audioTracks: [MPVVideoTrack] {
        controller.tracks.filter { $0.type == "audio" }
    }

    /// Tracks exposed to the viewer for manual selection. Forced tracks remain
    /// available to MPV internally, but are hidden from both subtitle pickers
    /// while forced-track playback is under investigation.
    private var subtitleTracks: [MPVVideoTrack] {
        controller.tracks.filter { track in
            guard track.type == "sub" else { return false }
            let title = track.title.lowercased()
            return !track.forced && !title.contains("forced")
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if activeURLIsPlayable {
                MPVMetalSurface(url: url, controller: controller)
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 10) {
                    ProgressView().tint(accent)
                    Text("WAITING FOR A VERIFIED STREAM")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.8)
                        .foregroundStyle(.white.opacity(0.68))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
            }

            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { toggleControls() }

            overlay

            if isIntroSkipVisible || isCreditsSkipVisible {
                Button {
                    if isCreditsSkipVisible {
                        didSkipCredits = true
                        ElixorDiagnostics.shared.log("CREDITS_SKIP_TAP current=\(String(format: "%.1f", controller.position)) duration=\(String(format: "%.1f", controller.duration)) next=\(nextEpisode?.displayCode ?? "none") requested=\(didRequestNextEpisode)")
                        if nextEpisode != nil {
                            // Credits skip is an explicit handoff, not a seek to the
                            // outro marker followed by a second end-of-file event.
                            requestNextEpisode()
                        } else {
                            // Always move to the end, even if the viewer has already
                            // scrubbed past IntroDB's outro marker. A target behind the
                            // playhead made the old button appear to do absolutely nothing.
                            let current = controller.position
                            let duration = controller.duration
                            let destination = duration > 1 ? max(0, duration - 0.5) : current
                            if duration > 1 && destination > current + 0.25 {
                                controller.seek(to: destination)
                                ElixorDiagnostics.shared.log("CREDITS_SKIP_SEEK target=\(String(format: "%.1f", destination)) current=\(String(format: "%.1f", current))")
                            } else {
                                ElixorDiagnostics.shared.log("CREDITS_SKIP_ALREADY_AT_END current=\(String(format: "%.1f", current)) duration=\(String(format: "%.1f", duration))")
                            }
                            withAnimation(.easeInOut(duration: 0.18)) {
                                isCreditsSkipVisible = false
                            }
                            revealControls()
                        }
                    } else {
                        if let target = introSegment?.endSeconds {
                            controller.seek(to: target + 0.25)
                        }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isIntroSkipVisible = false
                        }
                        revealControls()
                    }
                } label: {
                    Label(
                        isIntroSkipVisible ? "Skip Intro" : (nextEpisode == nil ? "Skip Credits" : "Skip Credits · Play Next"),
                        systemImage: "forward.end.fill"
                    )
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 17)
                        .padding(.vertical, 11)
                        .background(.black.opacity(0.82), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
                }
                .accessibilityLabel(isIntroSkipVisible ? "Skip intro" : (nextEpisode == nil ? "Skip credits" : "Skip credits and play next episode"))
                .padding(.trailing, 22)
                .padding(.bottom, 112)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(15)
            }

            GeometryReader { geometry in
                if showSources {
                    sourcePanel(in: geometry.size)
                        .zIndex(20)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else if showSubtitles {
                    subtitlePanel(in: geometry.size)
                        .zIndex(20)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else if showSubtitleSettings {
                    subtitleSettingsPanel(in: geometry.size)
                        .zIndex(20)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else if showSubtitleTracks {
                    subtitleTracksPanel(in: geometry.size)
                        .zIndex(20)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else if showPlayerSettings {
                    playerSettingsPanel(in: geometry.size)
                        .zIndex(20)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else if showAudioPanel {
                    audioPanel(in: geometry.size)
                        .zIndex(20)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: showSources)
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: showSubtitles)
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: showSubtitleSettings)
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: showAudioPanel)
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: showSubtitleTracks)
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: showPlayerSettings)
        .preferredColorScheme(.dark)
        .onAppear {
            controlsVisible = false
            signalPlaybackStartedIfNeeded(position: controller.position)
            if controller.loadedFileCount > 0 {
                recordPlaybackActivityIfNeeded()
                startIntroLookupIfNeeded()
            }
        }
        .onChange(of: controller.didReachEnd) { reachedEnd in
            if reachedEnd && !nextEpisodeWasCancelled && !didRequestNextEpisode { beginNextEpisodeCountdownIfReady() }
        }
        .onChange(of: controller.error) { error in
            guard error != nil else { return }
            guard !isReplacingNativeSource else {
                ElixorDiagnostics.shared.log("PLAYBACK_ERROR_IGNORED reason=native_source_replacement")
                return
            }
            waitingForAutomaticFallback = true
            attemptAutomaticFallback()
        }
        .onChange(of: streams.map(\.id)) { _ in
            if waitingForAutomaticFallback {
                attemptAutomaticFallback()
            }
        }
        .onChange(of: controller.loadedFileCount) { count in
            if count > 0 {
                if let startupStartedAt {
                    ElixorDiagnostics.shared.log("PLAYBACK_STARTUP_FILE_LOADED elapsed=\(String(format: "%.1f", Date().timeIntervalSince(startupStartedAt)))s")
                }

                // A new file-loaded event after an episode identity change confirms
                // MPV has accepted the replacement media. Unlock the new timeline
                // even when it resumes beyond five seconds.
                if isEpisodeHandoffLoading && count > handoffLoadedFileCountBaseline {
                    isEpisodeHandoffLoading = false
                    didRequestNextEpisode = false
                    nextEpisodeWasCancelled = false
                    shouldShowNextEpisodeCard = false
                    ElixorDiagnostics.shared.log("PLAYER_HANDOFF_READY fileLoadedCount=\(count)")
                }

                recordPlaybackActivityIfNeeded()
                startIntroLookupIfNeeded()
                applyPendingResumeIfReady()
                if isReplacingNativeSource && count > p2pSourceLoadedFileCountBaseline {
                    finishSourceReplacementSuppression()
                }
                if closeSourcesAfterP2PLoad && count > p2pSourceLoadedFileCountBaseline {
                    if let sourceStartedAt = p2pSourceSelectionStartedAt {
                        ElixorDiagnostics.shared.log(
                            "P2P_SOURCE_FILE_LOADED elapsed=\(String(format: "%.2f", Date().timeIntervalSince(sourceStartedAt)))"
                        )
                    }
                    p2pSourceSelectionStartedAt = nil
                    closeSourcesAfterP2PLoad = false
                    p2pSelectingSourceID = nil
                    showSources = false
                    showFallbackNotice("Torrent source loaded")
                }
            }
            guard automaticFallbackPendingLoad else { return }
            automaticFallbackPendingLoad = false
            showFallbackNotice("Source switched automatically")
        }
        .onChange(of: controller.position) { position in
            // The handoff is unlocked by the replacement file-loaded event,
            // not by the old episode's position resetting to zero. That prevents
            // a stale tail/end-of-file callback from reopening the previous card.
            guard !isEpisodeHandoffLoading else { return }

            // Resume is applied once MPV knows the media duration, just like
            // HTTP/debrid playback. Never issue a delayed seek after playback
            // has already begun; that restart was disrupting native P2P streams.
            signalPlaybackStartedIfNeeded(position: position)
            if position >= 0.25, !didLogStartupCompletion, let startupStartedAt {
                didLogStartupCompletion = true
                ElixorDiagnostics.shared.log("PLAYBACK_STARTUP_POSITION_PROGRESS elapsed=\(String(format: "%.1f", Date().timeIntervalSince(startupStartedAt)))s position=\(String(format: "%.2f", position))")
            }
            updateSkipSegmentVisibility(for: position)
            guard pendingResumePosition <= 15 || didApplyResumePosition else { return }
            if let historyTitle {
                watchHistory.recordProgress(
                    for: historyTitle,
                    position: position,
                    duration: controller.duration,
                    seasonNumber: historySeasonNumber,
                    episodeNumber: historyEpisodeNumber,
                    episodeName: historyEpisodeName
                )
            }
            let remaining = max(0, controller.duration - position)
            if remaining <= 60 && !controller.didReachEnd && !didRequestNextEpisode {
                beginNextEpisodeCountdownIfReady()
            }
        }
        .onChange(of: controller.duration) { _ in
            applyPendingResumeIfReady()
        }
        .onChange(of: url) { newURL in
            // Episode handoff: keep the player mounted and replace its media in place.
            ElixorDiagnostics.shared.log("PLAYER_MEDIA_HANDOFF urlChanged=true")
            activeURL = newURL
            attemptedSourceURLs = [newURL.absoluteString]
            waitingForAutomaticFallback = false
            automaticFallbackPendingLoad = false
            didApplyResumePosition = false
            pendingResumePosition = resumePosition
            introLookupStarted = false
            introSegment = nil
            creditsSegment = nil
            isIntroSkipVisible = false
            isCreditsSkipVisible = false
            didSkipCredits = false
            nextEpisodeTask?.cancel()
            nextEpisodeTask = nil
            shouldShowNextEpisodeCard = false
            nextEpisodeCountdown = 60
            nextEpisodeWasCancelled = false
            didRequestNextEpisode = false
            // Keep the previous episode's autoplay state locked until MPV confirms
            // that the replacement media has loaded. This prevents stale end-of-file
            // state from reopening the old Play Next card during the handoff.
            isEpisodeHandoffLoading = true
            handoffLoadedFileCountBaseline = controller.loadedFileCount
            controller.load(url: newURL)
            startIntroLookupIfNeeded()
        }
        .onChange(of: playbackIdentity) { _ in
            // Lock the previous timeline as soon as a new episode is selected.
            // The new URL arrives later, so waiting for onChange(url) can let the
            // previous episode's credits state trigger another Play Next card.
            isEpisodeHandoffLoading = true
            handoffLoadedFileCountBaseline = controller.loadedFileCount
            pendingResumePosition = resumePosition
            didApplyResumePosition = false
            didSignalPlaybackStarted = false
            didRecordPlaybackActivity = false
            didLogStartupCompletion = false
            nextEpisodeTask?.cancel()
            nextEpisodeTask = nil
            shouldShowNextEpisodeCard = false
            nextEpisodeCountdown = 60
            nextEpisodeWasCancelled = false
            didRequestNextEpisode = false
            isIntroSkipVisible = false
            isCreditsSkipVisible = false
            didSkipCredits = false
            introLookupTask?.cancel()
            introLookupTask = nil
            introLookupStarted = false
            introSegment = nil
            creditsSegment = nil
            ElixorDiagnostics.shared.log("PLAYER_EPISODE_IDENTITY_CHANGED identity=\(playbackIdentity)")
        }
        .onDisappear {
            hideControlsTask?.cancel()
            fallbackNoticeTask?.cancel()
            p2pSourceSelectionTask?.cancel()
            p2pSourceSelectionID = UUID()
            sourceReplacementTimeoutTask?.cancel()
            nextEpisodeTask?.cancel()
            introLookupTask?.cancel()
            if let historyTitle,
               pendingResumePosition <= 15 || didApplyResumePosition {
                if controller.error == nil,
                   !controller.didReachEnd,
                   controller.duration > 0,
                   controller.position >= 30,
                   controller.position / controller.duration < 0.20 {
                    watchHistory.recordEarlyExit(for: historyTitle)
                }
                let exitPosition = controller.currentPlaybackPosition()
                let exitDuration = controller.currentPlaybackDuration()
                ElixorDiagnostics.shared.log(
                    "WATCH_HISTORY_EXIT_SNAPSHOT position=\(String(format: "%.2f", exitPosition)) duration=\(String(format: "%.2f", exitDuration)) pendingResume=\(String(format: "%.2f", pendingResumePosition)) resumeApplied=\(didApplyResumePosition)"
                )
                watchHistory.recordProgress(
                    for: historyTitle,
                    position: exitPosition,
                    duration: exitDuration,
                    seasonNumber: historySeasonNumber,
                    episodeNumber: historyEpisodeNumber,
                    episodeName: historyEpisodeName,
                    force: true
                )
                let persistedPosition = watchHistory.resumePosition(
                    for: historyTitle,
                    seasonNumber: historySeasonNumber,
                    episodeNumber: historyEpisodeNumber
                )
                ElixorDiagnostics.shared.log(
                    "WATCH_HISTORY_EXIT_VERIFIED persistedPosition=\(String(format: "%.2f", persistedPosition))"
                )
            }
            controller.stop()
            ElixorP2PPlaybackSession.shared.stop()
        }
    }

    private func capturePlaybackPositionForSourceReplacement() {
        if controller.position > 15 {
            pendingResumePosition = controller.position
        }
        didApplyResumePosition = false
    }

    private func applyPendingResumeIfReady() {
        guard !didApplyResumePosition,
              pendingResumePosition > 15,
              controller.duration > 0 else { return }
        didApplyResumePosition = true
        let target = min(pendingResumePosition, max(0, controller.duration - 5))
        guard target > 10 else { return }
        let source = isNativeP2PStream ? "native_p2p" : "non_p2p"
        ElixorDiagnostics.shared.log(
            "RESUME_SEEK source=\(source) on_file_ready target=\(String(format: "%.1f", target))"
        )
        controller.seek(to: target)
    }

    private func recordPlaybackActivityIfNeeded() {
        guard !didRecordPlaybackActivity else { return }
        didRecordPlaybackActivity = true

        // The file-loaded event is the playback-start event for recommendations.
        // It has no watch-time or completion threshold: a short session counts.
        if let historyTitle {
            if let seasonNumber = historySeasonNumber,
               let episodeNumber = historyEpisodeNumber {
                watchHistory.recordPlaybackStarted(
                    for: historyTitle,
                    seasonNumber: seasonNumber,
                    episodeNumber: episodeNumber,
                    episodeName: historyEpisodeName
                )
            } else {
                watchHistory.recordMoviePlaybackStarted(for: historyTitle)
            }
        }

        ElixorDiagnostics.shared.log("PLAYBACK_ACTIVITY_RECORDED title=\(historyTitle?.displayTitle ?? title) event=file_loaded")
    }

    private func signalPlaybackStartedIfNeeded(position: Double) {
        guard position >= 0.25, !didSignalPlaybackStarted else { return }
        didSignalPlaybackStarted = true
        ElixorDiagnostics.shared.log("NOW_PLAYING_DISMISSED reason=mpv_position_progress position=\(String(format: "%.2f", position))")
        onPlaybackStarted?()
    }

    private func attemptAutomaticFallback() {
        guard waitingForAutomaticFallback else { return }

        let nextSource = streams
            .filter { !attemptedSourceURLs.contains($0.url.absoluteString) }
            .sorted {
                let leftIsP2P = $0.p2pInfoHash != nil
                let rightIsP2P = $1.p2pInfoHash != nil
                if leftIsP2P != rightIsP2P { return !leftIsP2P }
                if $0.p2pReportedSeeders != $1.p2pReportedSeeders {
                    return ($0.p2pReportedSeeders ?? -1) > ($1.p2pReportedSeeders ?? -1)
                }
                return $0.qualityRank > $1.qualityRank
            }
            .first

        guard let nextSource else {
            // Provider discovery may still be running. Retry when new sources arrive.
            return
        }

        attemptedSourceURLs.insert(nextSource.url.absoluteString)
        waitingForAutomaticFallback = false
        automaticFallbackPendingLoad = true
        activeSourceLabel = "\(nextSource.providerName) — \(nextSource.streamName)"
        showFallbackNotice("Source failed — trying another")

        if nextSource.p2pInfoHash != nil && nextSource.url.scheme?.lowercased() == "elixor-p2p" {
            beginP2PSourceSelection(nextSource, automatic: true)
        } else {
            let replacingP2P = isNativeP2PStream
            capturePlaybackPositionForSourceReplacement()
            if replacingP2P { beginSourceReplacementSuppression(timeoutSeconds: 30) }
            resetNativeP2PStreamURLs()
            activeURL = nextSource.url
            controller.load(url: nextSource.url)
            ElixorP2PPlaybackSession.shared.stop()
        }
        revealControls()
    }

    private func resetNativeP2PStreamURLs(except candidateID: String? = nil) {
        for index in streams.indices {
            guard streams[index].id != candidateID,
                  streams[index].p2pInfoHash != nil else { continue }
            let host = streams[index].url.host?.lowercased()
            guard host == "127.0.0.1" || host == "localhost" else { continue }
            guard let hash = streams[index].p2pInfoHash,
                  let placeholder = URL(string: "elixor-p2p://\(hash)") else { continue }
            streams[index].url = placeholder
        }
    }

    private func beginSourceReplacementSuppression(timeoutSeconds: UInt64) {
        isReplacingNativeSource = true
        p2pSourceLoadedFileCountBaseline = controller.loadedFileCount
        sourceReplacementTimeoutTask?.cancel()
        sourceReplacementTimeoutTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: timeoutSeconds * 1_000_000_000)
            guard !Task.isCancelled, isReplacingNativeSource else { return }
            isReplacingNativeSource = false
            sourceReplacementTimeoutTask = nil
            if controller.error != nil {
                waitingForAutomaticFallback = true
                attemptAutomaticFallback()
            }
        }
    }

    private func finishSourceReplacementSuppression() {
        isReplacingNativeSource = false
        sourceReplacementTimeoutTask?.cancel()
        sourceReplacementTimeoutTask = nil
    }

    private func beginP2PSourceSelection(_ stream: ElixorStreamCandidate, automatic: Bool) {
        guard let infoHash = stream.p2pInfoHash else { return }
        p2pSourceSelectionTask?.cancel()
        let selectionID = UUID()
        p2pSourceSelectionID = selectionID
        p2pSelectingSourceID = stream.id
        closeSourcesAfterP2PLoad = true
        activeSourceLabel = "\(stream.providerName) — \(stream.streamName)"
        resetNativeP2PStreamURLs(except: stream.id)
        capturePlaybackPositionForSourceReplacement()

        // Keep the MPV instance alive. stop() destroys its context, so a later
        // loadfile command would be ignored and source switching could never play.
        // Suppress the expected error while replacing the old P2P HTTP server.
        beginSourceReplacementSuppression(timeoutSeconds: 90)
        p2pSourceSelectionStartedAt = Date()

        ElixorDiagnostics.shared.log(
            "P2P_SOURCE_VERIFY_BEGIN hash=\(infoHash.prefix(8)) reportedSeeders=\(stream.p2pReportedSeeders.map(String.init) ?? "unknown") trackerHints=\(stream.p2pSources.filter { $0.lowercased().hasPrefix("tracker:") }.count)"
        )
        p2pSourceSelectionTask = Task { @MainActor in
            do {
                let localURL = try await ElixorP2PPlaybackSession.shared.start(
                    infoHash: infoHash,
                    displayName: stream.streamName,
                    fileIndex: stream.p2pFileIndex,
                    sources: stream.p2pSources
                )
                let verificationElapsed = p2pSourceSelectionStartedAt.map {
                    Date().timeIntervalSince($0)
                }
                ElixorDiagnostics.shared.log(
                    "P2P_SOURCE_VERIFY_READY hash=\(infoHash.prefix(8)) elapsed=\(verificationElapsed.map { String(format: "%.2f", $0) } ?? "unknown")"
                )
                guard !Task.isCancelled, p2pSourceSelectionID == selectionID else {
                    ElixorDiagnostics.shared.log("P2P_SOURCE_RESULT_IGNORED hash=\(infoHash.prefix(8)) reason=stale-selection")
                    return
                }
                if let index = streams.firstIndex(where: { $0.id == stream.id }) {
                    streams[index].url = localURL
                }
                attemptedSourceURLs.insert(localURL.absoluteString)
                activeURL = localURL
                activeSourceLabel = "\(stream.providerName) — \(stream.streamName)"
                controller.load(url: localURL)
                ElixorDiagnostics.shared.log("P2P_SOURCE_VERIFIED hash=\(infoHash.prefix(8))")
                if !automatic { showFallbackNotice("Torrent ready — opening source") }
            } catch {
                guard p2pSourceSelectionID == selectionID else {
                    ElixorDiagnostics.shared.log("P2P_SOURCE_ERROR_IGNORED hash=\(infoHash.prefix(8)) reason=stale-selection")
                    return
                }
                finishSourceReplacementSuppression()
                closeSourcesAfterP2PLoad = false
                p2pSelectingSourceID = nil
                streams.removeAll { $0.id == stream.id }
                ElixorDiagnostics.shared.log("P2P_SOURCE_VERIFICATION_FAILED hash=\(infoHash.prefix(8)) error=\(error.localizedDescription)")
                waitingForAutomaticFallback = true
                automaticFallbackPendingLoad = false
                attemptAutomaticFallback()
                if !automatic { showFallbackNotice("Torrent unavailable — trying the next source") }
            }
        }
    }

    private func showFallbackNotice(_ message: String) {
        fallbackNoticeTask?.cancel()
        fallbackNotice = message
        fallbackNoticeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_700_000_000)
            guard !Task.isCancelled else { return }
            fallbackNotice = nil
        }
    }

    private func sourcePanel(in size: CGSize) -> some View {
        let torrentCandidates = streams.filter {
            $0.p2pInfoHash != nil && $0.url.scheme?.lowercased() == "elixor-p2p"
        }.count
        let verifiedP2P = streams.filter {
            guard $0.p2pInfoHash != nil else { return false }
            let host = $0.url.host?.lowercased()
            return host == "127.0.0.1" || host == "localhost"
        }.count
        let directSources = streams.filter { $0.p2pInfoHash == nil }.count
        return floatingSettingsPanel(
            title: "Sources",
            subtitle: "\(directSources) direct/debrid · \(verifiedP2P) active P2P · \(torrentCandidates) unverified",
            size: size
        ) {
            VStack(spacing: 8) {
                if let selectingID = p2pSelectingSourceID,
                   let selecting = streams.first(where: { $0.id == selectingID }) {
                    HStack(spacing: 10) {
                        ProgressView().tint(accent)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("CHECKING TORRENT SOURCE")
                                .font(.system(size: 9, weight: .bold)).tracking(1.1)
                                .foregroundStyle(accent)
                            Text(selecting.streamName)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                        }
                        Spacer()
                        Text("VERIFYING")
                            .font(.system(size: 8, weight: .bold)).tracking(0.7)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .padding(12)
                    .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                }
                ForEach(streams, id: \.id) { stream in
                    HStack(spacing: 8) {
                        sourceRow(stream)
                            .frame(maxWidth: .infinity)
                        Button {
                            ElixorDownloadManager.shared.enqueue(
                                url: stream.url,
                                title: historyTitle,
                                displayTitle: title,
                                seasonNumber: historySeasonNumber,
                                episodeNumber: historyEpisodeNumber,
                                episodeName: historyEpisodeName
                            )
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: "arrow.down.to.line")
                                    .font(.system(size: 15, weight: .semibold))
                                Text("SAVE")
                                    .font(.system(size: 8, weight: .bold))
                                    .tracking(0.6)
                            }
                            .foregroundStyle(accent)
                            .frame(width: 58, height: 72)
                            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(accent.opacity(0.28), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Download \(stream.streamName)")
                    }
                }
                if streams.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 18, weight: .light))
                            .foregroundStyle(accent)
                        Text("Finding more playable sources")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("Additional providers may still be checking availability.")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.52))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                }
            }
        }
    }

    private func subtitlePanel(in size: CGSize) -> some View {
        floatingSettingsPanel(title: "Subtitles", subtitle: "Your subtitle experience", size: size) {
            VStack(spacing: 12) {
                Button { showSubtitles = false; showSubtitleTracks = true } label: {
                    settingsDestination(icon: "captions.bubble", title: "Subtitle Tracks", detail: subtitleTracks.first(where: { $0.selected })?.name ?? "Off")
                }.buttonStyle(.plain)
                Button { showSubtitles = false; showSubtitleSettings = true } label: {
                    settingsDestination(icon: "slider.horizontal.3", title: "Subtitle Options", detail: "Appearance, position, delay and sync")
                }.buttonStyle(.plain)
            }
        }
    }

    private func settingsDestination(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40).background(accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) { Text(title).font(.system(size: 14, weight: .semibold)); Text(detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.58)).lineLimit(1) }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.5))
        }.foregroundStyle(.white).padding(13).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
    }

    private func subtitleTracksPanel(in size: CGSize) -> some View {
        floatingSettingsPanel(title: "Subtitle Tracks", subtitle: "Select a track for this stream", size: size) {
            VStack(spacing: 0) {
                subtitleTrackRow(title: "Off", detail: "Disable subtitles", selected: controller.selectedSubtitleID == nil) { controller.selectSubtitle(nil) }
                ForEach(subtitleTracks) { track in
                    Divider().overlay(.white.opacity(0.08))
                    subtitleTrackRow(title: track.name, detail: track.detail, selected: track.selected) { controller.selectSubtitle(track.id) }
                }
                if subtitleTracks.isEmpty { Text("No subtitle tracks were found in this video.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).frame(maxWidth: .infinity, alignment: .leading).padding(14) }
                Button { showSubtitleTracks = false; showSubtitles = true } label: { Label("Back to subtitles", systemImage: "chevron.left").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.78)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 16) }.buttonStyle(.plain)
            }.background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func playerSettingsPanel(in size: CGSize) -> some View {
        floatingSettingsPanel(title: "Player Settings", subtitle: "Playback, diagnostics and on-screen display", size: size) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("VIDEO DISPLAY")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.6)
                        .foregroundStyle(.white.opacity(0.55))
                    HStack(spacing: 7) {
                        ForEach(["fit", "fill", "stretch"], id: \.self) { mode in
                            Button {
                                controller.setVideoDisplayMode(mode)
                            } label: {
                                Text(mode.capitalized)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(controller.videoDisplayMode == mode ? Color.black : .white.opacity(0.78))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(
                                        controller.videoDisplayMode == mode
                                            ? Color(red: 0.84, green: 0.70, blue: 0.43)
                                            : Color.white.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: 9)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Toggle("Show time remaining", isOn: $showTimeRemaining).tint(accent)
                Toggle("Hide provider name", isOn: $hideProviderName).tint(accent)
                Toggle("Rewind 5 seconds after pause", isOn: $rewindAfterPause).tint(accent)
            }
        }
    }

    private func subtitleSettingsPanel(in size: CGSize) -> some View {
        floatingSettingsPanel(title: "Subtitle Settings", subtitle: "Customize how subtitles appear", size: size) {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    showSubtitleSettings = false
                    showSubtitles = true
                } label: {
                    Label("Back to subtitle tracks", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78)).padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 16) {
                    Text("LANGUAGE & BEHAVIOR")
                        .font(.system(size: 10, weight: .bold)).tracking(1.2)
                        .foregroundStyle(.white.opacity(0.52))
                    Toggle("Keep subtitles enabled", isOn: Binding(
                        get: { subtitlePreferences.preferences.enabled },
                        set: { value in
                            updateSubtitlePreferences { $0.enabled = value }
                            controller.applySubtitlePreferences(subtitlePreferences.preferences)
                        }
                    )).tint(accent)
                    Text("When enabled, Elixor remembers these choices and applies them automatically to every stream.")
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.52))
                    subtitleLanguagePicker(
                        title: "Preferred language",
                        selection: Binding(
                            get: { subtitlePreferences.preferences.primaryLanguage },
                            set: { value in
                                updateSubtitlePreferences { $0.primaryLanguage = value }
                                controller.applySubtitlePreferences(subtitlePreferences.preferences)
                            }
                        )
                    )
                    subtitleLanguagePicker(
                        title: "Fallback language",
                        selection: Binding(
                            get: { subtitlePreferences.preferences.secondaryLanguage },
                            set: { value in
                                updateSubtitlePreferences { $0.secondaryLanguage = value }
                                controller.applySubtitlePreferences(subtitlePreferences.preferences)
                            }
                        ),
                        includeNone: true
                    )
                    Toggle("Prefer full subtitles over forced", isOn: Binding(
                        get: { subtitlePreferences.preferences.preferFull },
                        set: { value in
                            updateSubtitlePreferences { $0.preferFull = value }
                            controller.applySubtitlePreferences(subtitlePreferences.preferences)
                        }
                    )).tint(accent)
                    Toggle("Allow forced-only fallback", isOn: Binding(
                        get: { subtitlePreferences.preferences.allowForcedFallback },
                        set: { value in
                            updateSubtitlePreferences { $0.allowForcedFallback = value }
                            controller.applySubtitlePreferences(subtitlePreferences.preferences)
                        }
                    )).tint(accent)
                    Divider().overlay(.white.opacity(0.1))
                    Text("APPEARANCE & SYNC")
                        .font(.system(size: 10, weight: .bold)).tracking(1.2)
                        .foregroundStyle(.white.opacity(0.52))
                    SubtitleSettingsPanel(style: $subtitleStyle, onChange: { value in
                        SubtitlePreferences.shared.style = value
                        controller.applySubtitleSettings(value)
                    })
                }
            }
        }
    }

    private func audioPanel(in size: CGSize) -> some View {
        floatingSettingsPanel(title: "Audio & Subtitles", subtitle: "Choose tracks, languages and subtitle appearance", size: size) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("LANGUAGE PREFERENCES")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.5))
                    audioLanguagePicker(title: "Primary language", selection: Binding(
                        get: { audioPreferences.preferences.primaryLanguage },
                        set: { newValue in updateAudioPreferences { $0.primaryLanguage = newValue } }
                    ))
                    audioLanguagePicker(title: "Secondary language", selection: Binding(
                        get: { audioPreferences.preferences.secondaryLanguage },
                        set: { newValue in updateAudioPreferences { $0.secondaryLanguage = newValue } }
                    ), includeNone: true)
                    Text("Elixor will try your primary language first, then your secondary language when the preferred language is unavailable.")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.52))
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("AUDIO PREFERENCES")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.5))
                    Toggle(isOn: Binding(
                        get: { audioPreferences.preferences.preferSurround },
                        set: { newValue in updateAudioPreferences { $0.preferSurround = newValue } }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Prefer surround sound").font(.system(size: 14, weight: .semibold))
                            Text("Favor 5.1 / 7.1 tracks when available.")
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                    .tint(accent)
                    Toggle(isOn: Binding(
                        get: { audioPreferences.preferences.preferLossless },
                        set: { newValue in updateAudioPreferences { $0.preferLossless = newValue } }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Prefer lossless audio").font(.system(size: 14, weight: .semibold))
                            Text("Favor TrueHD, DTS-HD, FLAC, and PCM tracks.")
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                    .tint(accent)
                }

                VStack(alignment: .leading, spacing: 9) {
                    Text("AVAILABLE AUDIO TRACKS")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.5))
                    VStack(spacing: 0) {
                        ForEach(audioTracks) { track in
                            audioTrackRow(track)
                            if track.id != audioTracks.last?.id {
                                Divider().overlay(.white.opacity(0.08))
                            }
                        }
                        if audioTracks.isEmpty {
                            Text("Waiting for MPV to detect audio tracks.")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.55))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                        }
                    }
                    .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("SUBTITLE TRACKS").font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(.white.opacity(0.5))
                    VStack(spacing: 0) {
                        subtitleTrackRow(title: "Off", detail: "Disable subtitles", selected: controller.selectedSubtitleID == nil) { controller.selectSubtitle(nil) }
                        ForEach(subtitleTracks) { track in
                            Divider().overlay(.white.opacity(0.08))
                            subtitleTrackRow(title: track.name, detail: track.detail, selected: track.selected) { controller.selectSubtitle(track.id) }
                        }
                        if subtitleTracks.isEmpty { Text("No subtitle tracks found.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).padding(14) }
                    }.background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                    Button { showAudioPanel = false; showSubtitleSettings = true } label: {
                        settingsDestination(icon: "captions.bubble", title: "Subtitle Appearance", detail: "Position, size, delay and sync")
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func floatingSettingsPanel<Content: View>(
        title: String,
        subtitle: String,
        size: CGSize,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let landscape = size.width > size.height
        let panelWidth = landscape ? min(max(size.width * 0.42, 320), 440) : min(size.width - 36, 520)
        let panelHeight = landscape ? max(240, size.height - 28) : min(size.height * 0.78, 720)

        return ZStack(alignment: landscape ? .trailing : .center) {
            Color.black.opacity(landscape ? 0.035 : 0.62)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { closeSettingsPanels() }

            HStack(spacing: 0) {
                if landscape { Spacer(minLength: 0) }
                VStack(spacing: 0) {
                    Capsule()
                        .fill(Color.white.opacity(0.28))
                        .frame(width: 38, height: 5)
                        .padding(.top, 12)
                        .padding(.bottom, 15)

                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title).font(.system(size: 22, weight: .bold))
                            Text(subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.58))
                        }
                        Spacer()
                        Button { closeSettingsPanels() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 32, height: 32)
                                .background(.white.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)

                    ScrollView(showsIndicators: false) {
                        content()
                            .padding(.horizontal, 20)
                            .padding(.bottom, 20)
                    }
                }
                .frame(width: panelWidth, height: panelHeight)
                .background {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.085, green: 0.077, blue: 0.065).opacity(0.99),
                                    Color(red: 0.045, green: 0.052, blue: 0.072).opacity(0.99),
                                    Color.black.opacity(0.98)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [accent.opacity(0.48), Color.white.opacity(0.12), accent.opacity(0.10)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1
                                )
                        }
                        .shadow(color: .black.opacity(0.52), radius: 32, y: 16)
                }
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .onTapGesture {}
                if !landscape { EmptyView() }
            }
            .padding(.horizontal, landscape ? 14 : 18)
            .padding(.vertical, landscape ? 14 : 0)
        }
        .preferredColorScheme(.dark)
    }

    private var availableAudioLanguages: [ElixorLanguageOption] {
        var options: [ElixorLanguageOption] = [
            .init(name: "English", code: "en"), .init(name: "Spanish", code: "es"),
            .init(name: "French", code: "fr"), .init(name: "German", code: "de"),
            .init(name: "Japanese", code: "ja"), .init(name: "Italian", code: "it"),
            .init(name: "Portuguese", code: "pt"), .init(name: "Korean", code: "ko"),
            .init(name: "Chinese", code: "zh"), .init(name: "Russian", code: "ru"),
            .init(name: "Hindi", code: "hi"), .init(name: "Arabic", code: "ar")
        ]
        for track in audioTracks where !track.language.isEmpty {
            let code = track.language.lowercased().split(separator: "-").first.map(String.init) ?? track.language.lowercased()
            if !options.contains(where: { $0.code == code }) {
                options.append(.init(name: track.language.uppercased(), code: code))
            }
        }
        return options
    }

    private func audioLanguagePicker(
        title: String,
        selection: Binding<String>,
        includeNone: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Menu {
                if includeNone {
                    Button("None") { selection.wrappedValue = "none" }
                }
                ForEach(availableAudioLanguages) { language in
                    Button(language.name) { selection.wrappedValue = language.code }
                }
            } label: {
                HStack {
                    Text(languageName(for: selection.wrappedValue))
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
        }
    }

    private func subtitleLanguagePicker(
        title: String,
        selection: Binding<String>,
        includeNone: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Menu {
                if includeNone { Button("None") { selection.wrappedValue = "none" } }
                ForEach(availableAudioLanguages) { language in
                    Button(language.name) { selection.wrappedValue = language.code }
                }
            } label: {
                HStack {
                    Text(selection.wrappedValue == "none" ? "None" : languageName(for: selection.wrappedValue))
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 12).padding(.vertical, 11)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
        }
    }

    private func updateSubtitlePreferences(_ update: (inout ElixorSubtitlePreferences) -> Void) {
        var value = subtitlePreferences.preferences
        update(&value)
        subtitlePreferences.preferences = value
    }

    private func languageName(for code: String) -> String {
        if code == "none" { return "None" }
        return availableAudioLanguages.first(where: { $0.code == code })?.name ?? code.uppercased()
    }

    private func updateAudioPreferences(_ update: (inout ElixorAudioPreferences) -> Void) {
        var value = audioPreferences.preferences
        update(&value)
        audioPreferences.preferences = value
        controller.applyAudioPreferences(value)
    }

    private func audioTrackRow(_ track: MPVVideoTrack) -> some View {
        Button {
            controller.selectAudio(track.id)
            revealControls()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    if !track.detail.isEmpty {
                        Text(track.detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                    }
                }
                Spacer()
                if track.id == controller.selectedAudioID {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(accent)
                }
            }
            .padding(13)
            .contentShape(Rectangle())
            .background(
                track.id == controller.selectedAudioID ? accent.opacity(0.13) : Color.white.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        track.id == controller.selectedAudioID ? accent.opacity(0.48) : Color.white.opacity(0.075),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
    }

    private func closeSettingsPanels() {
        showSources = false
        showSubtitles = false
        showSubtitleSettings = false
        showAudioPanel = false
        showSubtitleTracks = false
        showPlayerSettings = false
    }

    private var overlay: some View {
        ZStack {
            VStack(spacing: 0) {
                // Elixor's compact cinematic header. Keep source details human-readable;
                // never expose the full torrent filename in the primary title area.
                HStack(spacing: 13) {
                    Button {
                        hideControlsTask?.cancel()
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(accent.opacity(0.42), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close player")

                    VStack(alignment: .leading, spacing: 5) {
                        Text(title)
                            .font(.system(size: 17, weight: .semibold, design: .serif))
                            .foregroundStyle(Color(red: 0.97, green: 0.95, blue: 0.90))
                            .lineLimit(1)
                        HStack(spacing: 7) {
                            Circle().fill(accent).frame(width: 5, height: 5)
                            Text(isNativeP2PStream ? "P2P STREAM" : "STREAMING")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(1.35)
                                .foregroundStyle(accent)
                            Text("·")
                                .foregroundStyle(.white.opacity(0.35))
                            Text(hideProviderName ? "ELIXOR PLAYER" : (activeSourceLabel.components(separatedBy: " — ").first ?? "CURRENT SOURCE"))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 3)

                    Spacer(minLength: 12)

                    Button { revealControls(); showSources = true } label: {
                        Label("Sources", systemImage: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 15)
                            .frame(height: 40)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(accent.opacity(0.38), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button { revealControls(); showPlayerSettings = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Player settings")
                }
                .padding(.horizontal, 22)
                .padding(.top, 18)

                if let fallbackNotice {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(accent)
                        Text(fallbackNotice)
                            .foregroundStyle(.white)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.black.opacity(0.72), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
                    .padding(.top, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Spacer(minLength: 12)

                if shouldShowNextEpisodeCard, let nextEpisode, !isCreditsSkipVisible {
                    nextEpisodeCard(nextEpisode)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(.trailing, 22)
                        .padding(.bottom, 22)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                        .zIndex(10)
                } else if let error = controller.error {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title2)
                            .foregroundStyle(accent)
                        Text("MPV couldn't play this source")
                            .font(.headline)
                        Text(error)
                            .font(.caption)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    .padding(22)
                    .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.14), lineWidth: 1))
                    .padding(.horizontal, 28)
                } else {
                    HStack(spacing: 27) {
                        Button {
                            controller.seek(to: max(0, controller.position - 10))
                            revealControls()
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "gobackward.10")
                                    .font(.system(size: 23, weight: .medium))
                                Text("10 SEC")
                                    .font(.system(size: 7, weight: .bold))
                                    .tracking(1.0)
                            }
                            .foregroundStyle(.white.opacity(0.94))
                            .frame(width: 58, height: 58)
                            .background(.white.opacity(0.075), in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Rewind 10 seconds")

                        Button {
                            let wasPaused = controller.paused
                            controller.togglePause()
                            if wasPaused && rewindAfterPause {
                                controller.seek(to: max(0, controller.position - 5))
                            }
                            revealControls()
                        } label: {
                            Image(systemName: controller.paused ? "play.fill" : "pause.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.96))
                                .frame(width: 54, height: 54)
                                .background(.black.opacity(0.48), in: Circle())
                                .overlay(Circle().fill(.ultraThinMaterial.opacity(0.36)))
                                .overlay(Circle().stroke(accent.opacity(0.48), lineWidth: 1))
                                .overlay(Circle().stroke(.white.opacity(0.10), lineWidth: 0.7).padding(3))
                                .shadow(color: .black.opacity(0.30), radius: 12, y: 4)
                                .shadow(color: accent.opacity(0.13), radius: 8)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(controller.paused ? "Play" : "Pause")

                        Button {
                            controller.seek(to: controller.position + 10)
                            if let historyTitle { watchHistory.recordForwardSkip(for: historyTitle) }
                            revealControls()
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "goforward.10")
                                    .font(.system(size: 23, weight: .medium))
                                Text("10 SEC")
                                    .font(.system(size: 7, weight: .bold))
                                    .tracking(1.0)
                            }
                            .foregroundStyle(.white.opacity(0.94))
                            .frame(width: 58, height: 58)
                            .background(.white.opacity(0.075), in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Forward 10 seconds")
                    }
                    .padding(.horizontal, 21)
                    .padding(.vertical, 11)
                    .background(.black.opacity(0.22), in: Capsule())
                    .overlay(Capsule().stroke(
                        LinearGradient(colors: [accent.opacity(0.34), .white.opacity(0.10), accent.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1
                    ))
                    .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                Spacer(minLength: 12)

                // Cinematic control rail: timeline, timecodes and actions share one compact surface.
                VStack(spacing: 7) {
                    HStack(spacing: 12) {
                        Text(time(controller.position))
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.76))
                            .frame(minWidth: 42, alignment: .leading)

                        CinematicTimeline(
                            value: isScrubbing ? scrubValue : controller.position,
                            duration: max(controller.duration, 1),
                            isScrubbing: $isScrubbing,
                            onPreview: { scrubValue = $0 },
                            onSeek: { target in
                                scrubValue = target
                                controller.seek(to: target)
                                revealControls()
                            }
                        )
                        .frame(height: 16)

                        Text(showTimeRemaining
                             ? "−" + time(max(0, controller.duration - controller.position))
                             : time(controller.duration))
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.76))
                            .frame(minWidth: 48, alignment: .trailing)
                    }

                    HStack(spacing: 12) {
                        HStack(spacing: 7) {
                            Image(systemName: systemVolume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(accent)
                            SystemVolumeSlider(value: $systemVolume)
                                .frame(width: 58, height: 18)
                                .accessibilityLabel("iPhone volume")
                        }

                        Spacer(minLength: 8)

                        Button { revealControls(); showAudioPanel = true } label: {
                            Label("Audio & Subs", systemImage: "waveform")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 29)
                                .background(.white.opacity(0.055), in: Capsule())
                                .overlay(Capsule().stroke(accent.opacity(0.28), lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Button {
                            let nextMode: String
                            switch controller.videoDisplayMode {
                            case "fit": nextMode = "fill"
                            case "fill": nextMode = "stretch"
                            default: nextMode = "fit"
                            }
                            controller.setVideoDisplayMode(nextMode)
                            revealControls()
                        } label: {
                            Label(controller.videoDisplayMode.capitalized, systemImage: "aspectratio")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .frame(height: 29)
                                .background(.white.opacity(0.055), in: Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.13), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Aspect ratio: \(controller.videoDisplayMode). Tap to cycle Fit, Fill, Stretch")

                        Button {
                            ElixorOrientation.set(
                                ElixorOrientation.currentMask == .landscape ? .portrait : .landscape
                            )
                            revealControls()
                        } label: {
                            Image(systemName: ElixorOrientation.currentMask == .landscape
                                  ? "iphone.landscape" : "iphone")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 29, height: 29)
                                .background(.white.opacity(0.055), in: Circle())
                                .overlay(Circle().stroke(.white.opacity(0.13), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            ElixorOrientation.currentMask == .landscape
                                ? "Switch to Portrait" : "Switch to Landscape"
                        )
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .frame(maxWidth: 760)
                .background {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(.black.opacity(0.24))
                        .background(.ultraThinMaterial.opacity(0.38), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(.white.opacity(0.13), lineWidth: 0.8)
                        }
                        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .opacity((controller.error != nil || (controlsVisible && controller.loadedFileCount > 0)) && !showSources && !showSubtitles && !showSubtitleSettings && !showSubtitleTracks && !showPlayerSettings && !showAudioPanel ? 1 : 0)
        .allowsHitTesting((controller.error != nil || (controlsVisible && controller.loadedFileCount > 0)) && !showSources && !showSubtitles && !showSubtitleSettings && !showSubtitleTracks && !showPlayerSettings && !showAudioPanel)
        .background {
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [.black.opacity(0.72), .black.opacity(0.16), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 190)
                Spacer()
                LinearGradient(
                    colors: [.clear, .black.opacity(0.12), .black.opacity(0.56)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 205)
            }
            .ignoresSafeArea()
            .opacity(controlsVisible ? 1 : 0)
        }
        .animation(.easeInOut(duration: 0.22), value: controlsVisible)
    }

    private func startIntroLookupIfNeeded() {
        guard !introLookupStarted,
              historyTitle?.isTV == true,
              historySeasonNumber != nil,
              historyEpisodeNumber != nil else { return }
        introLookupStarted = true
        introLookupTask?.cancel()
        introLookupTask = Task { @MainActor in
            // Let the stream establish playback before making timestamp requests.
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            await loadIntroSegment()
        }
    }

    private func loadIntroSegment() async {
        guard let historyTitle,
              historyTitle.isTV,
              let season = historySeasonNumber,
              let episode = historyEpisodeNumber else { return }

        do {
            guard let imdbID = try await TMDBService.shared.fetchIMDbID(for: historyTitle) else { return }
            let segments = try await TMDBService.shared.fetchIntroDBSegments(
                imdbID: imdbID,
                season: season,
                episode: episode
            )
            guard !Task.isCancelled else { return }
            introSegment = segments.intro
            creditsSegment = segments.outro
            print("ELIXOR INTRO: S\(season)E\(episode) intro=\(String(describing: segments.intro?.startSeconds))...\(String(describing: segments.intro?.endSeconds)) credits=\(String(describing: segments.outro?.startSeconds))...\(String(describing: segments.outro?.endSeconds))")
            updateSkipSegmentVisibility(for: controller.position)
        } catch {
            // Intro timestamps are optional community data. Playback continues normally
            // when a title or episode has not been indexed or the service is unavailable.
        }
    }

    private func updateSkipSegmentVisibility(for position: Double) {
        func contains(_ segment: IntroDBTimeSegment?, minimumDuration: Double = 0) -> Bool {
            guard let start = segment?.startSeconds,
                  let end = segment?.endSeconds,
                  end > start,
                  end - start >= minimumDuration else { return false }
            // Position updates are not frame-perfect; a wider early window prevents late prompts.
            return position >= max(0, start - 8) && position < end
        }

        // Tiny community timestamp matches are usually false positives, not useful intros.
        let showIntro = contains(introSegment, minimumDuration: 30)
        let showCredits = !showIntro && !didSkipCredits && !didRequestNextEpisode && contains(creditsSegment)
        if showIntro || showCredits {
            print("ELIXOR SKIP: position=\(String(format: "%.1f", position)) intro=\(showIntro) credits=\(showCredits)")
        }
        guard showIntro != isIntroSkipVisible || showCredits != isCreditsSkipVisible else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            isIntroSkipVisible = showIntro
            isCreditsSkipVisible = showCredits
        }
    }

    private func beginNextEpisodeCountdownIfReady() {
        guard nextEpisode != nil,
              controller.duration > 0,
              !didRequestNextEpisode,
              !isEpisodeHandoffLoading,
              nextEpisodeTask == nil,
              !shouldShowNextEpisodeCard,
              !nextEpisodeWasCancelled else { return }
        shouldShowNextEpisodeCard = true
        hideControlsTask?.cancel()
        controlsVisible = true
        nextEpisodeCountdown = max(0, Int(ceil(controller.duration - controller.position)))
        nextEpisodeTask = Task { @MainActor in
            while !Task.isCancelled && !controller.didReachEnd {
                if !controller.paused {
                    let remaining = max(0, controller.duration - controller.position)
                    nextEpisodeCountdown = Int(ceil(remaining))
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard !Task.isCancelled, !nextEpisodeWasCancelled else { return }
            requestNextEpisode()
        }
    }

    private func requestNextEpisode() {
        guard !didRequestNextEpisode, let targetEpisode = nextEpisode else { return }
        didRequestNextEpisode = true
        ElixorDiagnostics.shared.log("NEXT_EPISODE_HANDOFF target=\(targetEpisode.displayCode)")
        nextEpisodeTask?.cancel()
        nextEpisodeTask = nil
        shouldShowNextEpisodeCard = false
        isCreditsSkipVisible = false
        isIntroSkipVisible = false
        onPlayNextEpisode?(targetEpisode)
    }

    private func nextEpisodeCard(_ episode: TMDBEpisode) -> some View {
        HStack(spacing: 10) {
            Group {
                if let url = episode.stillURL {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.1))
                        }
                    }
                } else {
                    RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.1))
                }
            }
            .frame(width: 82, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text("UP NEXT")
                    .font(.system(size: 8, weight: .heavy)).tracking(1.2)
                    .foregroundStyle(.white.opacity(0.62))
                Text(episode.displayCode)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.68))
                Text(episode.name)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(nextEpisodeWasCancelled ? "Autoplay canceled" : "Starting in \(nextEpisodeCountdown)s")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 6) {
                Button {
                    requestNextEpisode()
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 30, height: 27)
                        .background(.white, in: Capsule())
                }
                .accessibilityLabel("Play next episode now")

                Button {
                    nextEpisodeTask?.cancel()
                    nextEpisodeTask = nil
                    nextEpisodeWasCancelled = true
                    shouldShowNextEpisodeCard = false
                    revealControls()
                } label: {
                    Text("Cancel")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                }
                .accessibilityLabel("Cancel autoplay")
            }
        }
        .padding(10)
        .frame(width: 292)
        .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 16, x: 0, y: 6)
    }

    private func sourceRow(_ stream: ElixorStreamCandidate) -> some View {
        let selected = stream.url == activeURL
        let qualityLabel: String = {
            switch stream.qualityRank {
            case 5: return "4K"
            case 4: return "1080P"
            case 3: return "720P"
            case 1: return "480P"
            default: return ""
            }
        }()

        let isP2PCandidate = stream.p2pInfoHash != nil && stream.url.scheme?.lowercased() == "elixor-p2p"
        let isP2PConnecting = p2pSelectingSourceID == stream.id
        return Button {
            guard stream.url != activeURL else {
                showSources = false
                revealControls()
                return
            }
            if isP2PCandidate {
                guard p2pSelectingSourceID == nil else { return }
                attemptedSourceURLs.insert(stream.url.absoluteString)
                waitingForAutomaticFallback = false
                automaticFallbackPendingLoad = false
                beginP2PSourceSelection(stream, automatic: false)
            } else {
                showSources = false
                p2pSourceSelectionTask?.cancel()
                p2pSourceSelectionID = UUID()
                p2pSelectingSourceID = nil
                closeSourcesAfterP2PLoad = false
                attemptedSourceURLs.insert(stream.url.absoluteString)
                waitingForAutomaticFallback = false
                automaticFallbackPendingLoad = false
                let replacingP2P = isNativeP2PStream
                capturePlaybackPositionForSourceReplacement()
                if replacingP2P { beginSourceReplacementSuppression(timeoutSeconds: 30) }
                resetNativeP2PStreamURLs()
                activeURL = stream.url
                activeSourceLabel = "\(stream.providerName) — \(stream.streamName)"
                controller.load(url: stream.url)
                ElixorP2PPlaybackSession.shared.stop()
            }
            revealControls()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(stream.providerName.uppercased())
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.white.opacity(0.62))
                        if !qualityLabel.isEmpty {
                            Text(qualityLabel)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(accent.opacity(0.22), in: Capsule())
                        }
                        if selected {
                            Text("PLAYING")
                                .font(.system(size: 8, weight: .heavy))
                                .tracking(0.7)
                                .foregroundStyle(accent.opacity(0.98))
                        } else if isP2PConnecting {
                            Text("CONNECTING")
                                .font(.system(size: 8, weight: .heavy))
                                .tracking(0.7)
                                .foregroundStyle(accent)
                        } else if isP2PCandidate {
                            Text("UNVERIFIED · TRY")
                                .font(.system(size: 8, weight: .heavy))
                                .tracking(0.5)
                                .foregroundStyle(.white.opacity(0.62))
                        }
                    }
                    Text(stream.streamName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    if let seeders = stream.p2pReportedSeeders {
                        Text("\(seeders) reported seeders · not a live speed test")
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.44))
                            .lineLimit(1)
                    }
                    if let host = stream.url.host, !isP2PCandidate {
                        Text(host)
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.42))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if isP2PConnecting {
                    ProgressView().tint(accent)
                } else if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(accent)
                } else {
                    Image(systemName: isP2PCandidate ? "antenna.radiowaves.left.and.right" : "play.circle")
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.38))
                }
            }
            .padding(14)
            .contentShape(Rectangle())
            .background(
                selected ? accent.opacity(0.13) : Color.white.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(selected ? accent.opacity(0.48) : Color.white.opacity(0.075), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(isP2PCandidate && p2pSelectingSourceID != nil && !isP2PConnecting)
    }

    private func subtitleTrackRow(title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            revealControls()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    if !detail.isEmpty {
                        Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                    }
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(accent)
                }
            }
            .padding(14)
            .contentShape(Rectangle())
            .background(
                selected ? accent.opacity(0.13) : Color.white.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(selected ? accent.opacity(0.48) : Color.white.opacity(0.075), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func option(_ icon: String, _ label: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button {
            revealControls()
            action()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(label).font(.system(size: 9, weight: .semibold))
                Text(detail).font(.system(size: 8)).foregroundStyle(.white.opacity(0.65))
            }
            .foregroundStyle(.white)
            .frame(minWidth: 58)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private func toggleControls() {
        guard controller.loadedFileCount > 0 else { return }
        if controlsVisible {
            hideControlsTask?.cancel()
            withAnimation(.easeInOut(duration: 0.18)) { controlsVisible = false }
        } else {
            revealControls()
        }
    }

    private func revealControls() {
        hideControlsTask?.cancel()
        guard controller.loadedFileCount > 0 else {
            controlsVisible = false
            return
        }
        withAnimation(.easeInOut(duration: 0.18)) { controlsVisible = true }
        guard !controller.paused, controller.error == nil else { return }
        hideControlsTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled, !controller.paused,
                  !showSources, !showAudioPanel, !showSubtitles, !showSubtitleSettings, !showSubtitleTracks, !showPlayerSettings else { return }
            withAnimation(.easeInOut(duration: 0.28)) { controlsVisible = false }
        }
    }

    private func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}


private struct CinematicTimeline: View {
    let value: Double
    let duration: Double
    @Binding var isScrubbing: Bool
    let onPreview: (Double) -> Void
    let onSeek: (Double) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmerPhase: CGFloat = -1.2

    private var progress: CGFloat { CGFloat(min(1, max(0, value / max(duration, 1)))) }

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22)).frame(height: 3)
                Capsule().fill(LinearGradient(
                    colors: [Color(red: 0.62, green: 0.45, blue: 0.23), Color(red: 0.94, green: 0.80, blue: 0.54)],
                    startPoint: .leading, endPoint: .trailing
                )).frame(width: max(0, width * progress), height: 3)
                if !reduceMotion && !isScrubbing && progress > 0.025 {
                    Capsule()
                        .fill(LinearGradient(colors: [.clear, .white.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 30, height: 3)
                        .offset(x: (width * progress + 30) * shimmerPhase - 30)
                        .mask(alignment: .leading) { Capsule().frame(width: width * progress, height: 5) }
                }
                Circle().fill(Color(red: 0.96, green: 0.84, blue: 0.61))
                    .frame(width: isScrubbing ? 11 : 8, height: isScrubbing ? 11 : 8)
                    .shadow(color: Color(red: 0.84, green: 0.70, blue: 0.43).opacity(0.55), radius: 5)
                    .offset(x: min(width - 4, max(0, width * progress - 4)))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    isScrubbing = true
                    onPreview(min(1, max(0, gesture.location.x / width)) * duration)
                }
                .onEnded { gesture in
                    let target = min(1, max(0, gesture.location.x / width)) * duration
                    isScrubbing = false
                    onSeek(target)
                })
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.7).repeatForever(autoreverses: false)) { shimmerPhase = 1.2 }
        }
        .onChange(of: reduceMotion) { reduced in
            shimmerPhase = -1.2
            if !reduced {
                withAnimation(.linear(duration: 1.7).repeatForever(autoreverses: false)) { shimmerPhase = 1.2 }
            }
        }
    }
}

private struct SystemVolumeSlider: UIViewRepresentable {
    @Binding var value: Float
    func makeCoordinator() -> Coordinator { Coordinator(value: $value) }

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsRouteButton = false
        DispatchQueue.main.async {
            guard let slider = view.subviews.compactMap({ $0 as? UISlider }).first else { return }
            slider.minimumTrackTintColor = UIColor(red: 0.84, green: 0.70, blue: 0.43, alpha: 1)
            slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.24)
            slider.thumbTintColor = UIColor(red: 0.96, green: 0.84, blue: 0.61, alpha: 1)
            let thumbSize = CGSize(width: 14, height: 14)
            let renderer = UIGraphicsImageRenderer(size: thumbSize)
            let thumb = renderer.image { context in
                UIColor(red: 0.96, green: 0.84, blue: 0.61, alpha: 1).setFill()
                context.cgContext.fillEllipse(in: CGRect(origin: .zero, size: thumbSize))
            }
            view.setVolumeThumbImage(thumb, for: .normal)
            view.setVolumeThumbImage(thumb, for: .highlighted)
            slider.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
            slider.value = value
        }
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {
        if let slider = view.subviews.compactMap({ $0 as? UISlider }).first, abs(slider.value - value) > 0.015 {
            slider.value = value
        }
    }

    final class Coordinator: NSObject {
        @Binding var value: Float
        private var observation: NSKeyValueObservation?
        init(value: Binding<Float>) {
            _value = value
            super.init()
            observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.initial, .new]) { [weak self] session, _ in
                DispatchQueue.main.async { self?.value = session.outputVolume }
            }
        }
        @objc func changed(_ sender: UISlider) { value = sender.value }
    }
}


// MARK: - Elixor Now Playing

private struct ElixorNowPlayingView: View {
    let title: String
    let backdropURL: URL?
    let statusText: String
    let streams: [ElixorStreamCandidate]
    let isConnecting: Bool
    let onSkip: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasRevealed = false
    @State private var titleRuleRevealed = false
    @State private var displayedStreamCount = 0
    @State private var discoveryPulse = false
    @State private var secondaryDiscoveryPulse = false
    @State private var signalWave = false
    @State private var orbitRotation = 0.0
    @State private var providerBarWave = false
    @State private var ambientDrift = false
    @State private var stageTravel = false
    @State private var scanSweep = false
    @State private var countAnimationTask: Task<Void, Never>?

    private let gold = Color(red: 0.84, green: 0.70, blue: 0.43)
    private let ivory = Color(red: 0.96, green: 0.94, blue: 0.88)

    private var providerNames: [String] {
        Array(Set(streams.map { $0.providerName }.filter { !$0.isEmpty })).sorted()
    }

    private var providerCount: Int { providerNames.count }

    private var activeStage: Int {
        if isConnecting { return 2 }
        return streams.isEmpty ? 0 : 1
    }

    private let stages: [(String, String)] = [
        ("SEARCH", "magnifyingglass"),
        ("SELECT", "square.stack.3d.up"),
        ("CONNECT", "link"),
        ("PLAY", "play.fill")
    ]

    private func animateSourceCount(to target: Int) {
        countAnimationTask?.cancel()
        let start = displayedStreamCount
        guard target != start else { return }
        countAnimationTask = Task { @MainActor in
            if target < start {
                withAnimation(.easeOut(duration: 0.18)) { displayedStreamCount = target }
                return
            }
            let distance = target - start
            let steps = min(distance, 48)
            for step in 1...steps {
                guard !Task.isCancelled else { return }
                let value = start + Int((Double(distance) * Double(step) / Double(steps)).rounded())
                withAnimation(.easeOut(duration: 0.12)) {
                    displayedStreamCount = value
                }
                try? await Task.sleep(nanoseconds: 18_000_000)
            }
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black

                if let backdropURL {
                    AsyncImage(url: backdropURL) { phase in
                        if let image = phase.image {
                            image.resizable()
                                .scaledToFill()
                                .scaleEffect(ambientDrift && !reduceMotion ? 1.075 : (hasRevealed || reduceMotion ? 1.018 : 1.06))
                                .offset(x: ambientDrift && !reduceMotion ? -16 : 16, y: ambientDrift && !reduceMotion ? 8 : -8)
                                .transition(.opacity)
                        } else {
                            Color.black
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                }

                // Layered cinema-grade scrims keep artwork atmospheric and text legible.
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.78), location: 0),
                        .init(color: .black.opacity(0.40), location: 0.42),
                        .init(color: .black.opacity(0.82), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                LinearGradient(
                    colors: [.black.opacity(0.58), .clear, .black.opacity(0.30)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                RadialGradient(
                    colors: [gold.opacity(0.09), .clear],
                    center: .init(x: 0.76, y: 0.48),
                    startRadius: 12,
                    endRadius: geometry.size.width * 0.62
                )

                // Sparse, slow-moving gold motes add depth without competing with artwork.
                GeometryReader { particleGeometry in
                    ZStack {
                        ForEach(0..<7, id: \.self) { index in
                            Circle()
                                .fill(gold.opacity([0.10, 0.07, 0.12, 0.08, 0.09, 0.06, 0.11][index]))
                                .frame(width: CGFloat([2.0, 2.5, 1.8, 2.2, 1.7, 2.4, 1.9][index]))
                                .position(
                                    x: particleGeometry.size.width * [0.12, 0.28, 0.48, 0.63, 0.76, 0.88, 0.94][index],
                                    y: particleGeometry.size.height * [0.32, 0.71, 0.22, 0.78, 0.38, 0.62, 0.27][index]
                                )
                                .offset(y: ambientDrift ? -13 : 13)
                                .blur(radius: 0.6)
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                VStack(spacing: 0) {
                    // Brand rail.
                    HStack(alignment: .center) {
                        HStack(spacing: 12) {
                            Image("ElixorWordmark")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 132, height: 34)
                                .blendMode(.screen)
                                .accessibilityLabel("Elixor")
                            Rectangle()
                                .fill(.white.opacity(0.22))
                                .frame(width: 1, height: 23)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("CINEMA")
                                    .font(.system(size: 9, weight: .bold))
                                    .tracking(2.0)
                                    .foregroundStyle(ivory.opacity(0.86))
                                Text("YOUR NEXT FRAME")
                                    .font(.system(size: 7, weight: .medium))
                                    .tracking(1.3)
                                    .foregroundStyle(ivory.opacity(0.48))
                            }
                        }

                        Spacer()

                        Button(action: onSkip) {
                            HStack(spacing: 9) {
                                Text("SKIP")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(1.6)
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundStyle(ivory)
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(.black.opacity(0.36), in: Capsule())
                            .overlay(Capsule().stroke(gold.opacity(0.68), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Skip opening screen")
                    }
                    .padding(.top, max(geometry.safeAreaInsets.top + 13, 26))

                    Spacer(minLength: 18)

                    HStack(alignment: .center, spacing: max(geometry.size.width * 0.045, 28)) {
                        // Title block.
                        VStack(alignment: .leading, spacing: 15) {
                            HStack(spacing: 9) {
                                Capsule().fill(gold).frame(width: 23, height: 2)
                                Text("NOW PLAYING")
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(3.1)
                                    .foregroundStyle(gold)
                            }

                            Text(title)
                                .font(.system(size: min(max(geometry.size.width * 0.039, 35), 54), weight: .regular, design: .serif))
                                .foregroundStyle(ivory)
                                .lineLimit(3)
                                .minimumScaleFactor(0.68)
                                .fixedSize(horizontal: false, vertical: true)
                                .shadow(color: .black.opacity(0.34), radius: 18, y: 5)
                                .opacity(hasRevealed || reduceMotion ? 1 : 0)
                                .offset(y: hasRevealed || reduceMotion ? 0 : 12)

                            HStack(spacing: 9) {
                                Circle()
                                    .fill(gold)
                                    .frame(width: 7, height: 7)
                                    .shadow(color: gold.opacity(0.75), radius: 7)
                                Text(statusText.uppercased())
                                    .font(.system(size: 10, weight: .semibold))
                                    .tracking(1.0)
                                    .foregroundStyle(ivory.opacity(0.86))
                                    .lineLimit(1)
                                    .contentTransition(.opacity)
                            }
                            .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, 12)

                        // Connected four-stage journey and live discovery summary.
                        VStack(spacing: 18) {
                            VStack(spacing: 13) {
                                HStack(spacing: 0) {
                                    ForEach(Array(stages.enumerated()), id: \.offset) { index, stage in
                                        VStack(spacing: 8) {
                                            ZStack {
                                                Circle()
                                                    .fill(index == activeStage ? gold.opacity(0.18) : .black.opacity(0.32))
                                                if index == activeStage && !reduceMotion {
                                                    Circle()
                                                        .stroke(gold.opacity(0.42), lineWidth: 1)
                                                        .scaleEffect(discoveryPulse ? 1.55 : 0.92)
                                                        .opacity(discoveryPulse ? 0 : 0.72)
                                                }
                                                Circle()
                                                    .stroke(
                                                        index <= activeStage ? gold.opacity(index == activeStage ? 1 : 0.78) : .white.opacity(0.22),
                                                        lineWidth: index == activeStage ? 1.8 : 1
                                                    )
                                                if index < activeStage {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 12, weight: .bold))
                                                        .foregroundStyle(gold)
                                                } else {
                                                    Image(systemName: stage.1)
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundStyle(index == activeStage ? gold : ivory.opacity(0.48))
                                                }
                                            }
                                            .frame(width: 39, height: 39)
                                            .scaleEffect(index == activeStage && stageTravel && !reduceMotion ? 1.045 : 1)
                                            .shadow(color: index == activeStage ? gold.opacity(0.22) : .clear, radius: 14)
                                            .animation(.easeInOut(duration: 0.55), value: activeStage)
                                            .animation(.easeInOut(duration: 1.25), value: stageTravel)

                                            Text(stage.0)
                                                .font(.system(size: 8, weight: .bold))
                                                .tracking(1.25)
                                                .foregroundStyle(index == activeStage ? gold : ivory.opacity(0.48))
                                        }
                                        .frame(maxWidth: .infinity)

                                        if index < stages.count - 1 {
                                            ZStack(alignment: .leading) {
                                                Capsule()
                                                    .fill(index < activeStage ? gold.opacity(0.62) : .white.opacity(0.18))
                                                    .frame(height: 1)
                                                if index == activeStage && !reduceMotion {
                                                    Capsule()
                                                        .fill(
                                                            LinearGradient(
                                                                colors: [.clear, ivory, gold, .clear],
                                                                startPoint: .leading,
                                                                endPoint: .trailing
                                                            )
                                                        )
                                                        .frame(width: 15, height: 2)
                                                        .offset(x: scanSweep ? 25 : -15)
                                                        .shadow(color: gold.opacity(0.8), radius: 4)
                                                }
                                            }
                                            .frame(height: 2)
                                            .frame(maxWidth: 28)
                                            .clipped()
                                            .offset(y: -11)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 5)
                            .animation(.spring(response: 0.48, dampingFraction: 0.78), value: activeStage)

                            VStack(alignment: .leading, spacing: 14) {
                                HStack(alignment: .top, spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 13)
                                            .fill(
                                                LinearGradient(
                                                    colors: [gold.opacity(0.22), gold.opacity(0.045)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                        RoundedRectangle(cornerRadius: 13)
                                            .stroke(gold.opacity(0.28), lineWidth: 1)
                                        if isConnecting {
                                            // Elixor Signal Core: a small connected network, not a generic spinner.
                                            Path { path in
                                                path.move(to: CGPoint(x: 22, y: 22))
                                                path.addLine(to: CGPoint(x: 10, y: 11))
                                                path.move(to: CGPoint(x: 22, y: 22))
                                                path.addLine(to: CGPoint(x: 34, y: 11))
                                                path.move(to: CGPoint(x: 22, y: 22))
                                                path.addLine(to: CGPoint(x: 10, y: 33))
                                                path.move(to: CGPoint(x: 22, y: 22))
                                                path.addLine(to: CGPoint(x: 34, y: 33))
                                            }
                                            .stroke(gold.opacity(0.72), style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
                                            .frame(width: 44, height: 44)

                                            Circle()
                                                .fill(gold.opacity(0.12))
                                                .frame(width: 29, height: 29)
                                                .overlay(Circle().stroke(gold.opacity(0.30), lineWidth: 1))
                                                .scaleEffect(signalWave && !reduceMotion ? 1.12 : 0.92)

                                            Circle()
                                                .fill(
                                                    RadialGradient(colors: [ivory, gold, gold.opacity(0.72)], center: .center, startRadius: 0, endRadius: 6)
                                                )
                                                .frame(width: 8, height: 8)
                                                .shadow(color: gold.opacity(0.95), radius: signalWave ? 11 : 5)

                                            ForEach(0..<4, id: \.self) { node in
                                                Circle()
                                                    .fill(gold)
                                                    .frame(width: 5, height: 5)
                                                    .overlay(Circle().stroke(ivory.opacity(0.75), lineWidth: 0.7))
                                                    .shadow(color: gold.opacity(0.8), radius: 4)
                                                    .offset(
                                                        x: node.isMultiple(of: 2) ? -12 : 12,
                                                        y: node < 2 ? -11 : 11
                                                    )
                                            }

                                            if !reduceMotion {
                                                Circle()
                                                    .fill(ivory)
                                                    .frame(width: 3, height: 3)
                                                    .shadow(color: ivory, radius: 5)
                                                    .offset(x: signalWave ? 8 : -8, y: signalWave ? -7 : 7)
                                                    .opacity(0.95)
                                                Circle()
                                                    .fill(gold)
                                                    .frame(width: 2.5, height: 2.5)
                                                    .offset(x: signalWave ? -8 : 8, y: signalWave ? 7 : -7)
                                                    .opacity(0.85)
                                            }
                                        } else {
                                            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
                                                let time = timeline.date.timeIntervalSinceReferenceDate
                                                ZStack {
                                                    ForEach(0..<3, id: \.self) { ring in
                                                        let cycle = (time / (ring == 0 ? 1.75 : (ring == 1 ? 2.25 : 2.8)) + Double(ring) / 3.0).truncatingRemainder(dividingBy: 1.0)
                                                        Circle()
                                                            .stroke(ring == 1 ? ivory.opacity(0.36) : gold.opacity(ring == 0 ? 0.62 : 0.34), style: StrokeStyle(lineWidth: ring == 2 ? 0.8 : 1.15, dash: ring == 2 ? [2, 3] : []))
                                                            .scaleEffect(0.72 + cycle * 1.48)
                                                            .opacity(0.92 * (1.0 - cycle))
                                                    }
                                                }
                                                .frame(width: 44, height: 44)
                                            }
                                            .frame(width: 44, height: 44)
                                            .allowsHitTesting(false)
                                            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
                                                let time = timeline.date.timeIntervalSinceReferenceDate
                                                Image(systemName: "magnifyingglass")
                                                    .font(.system(size: 17, weight: .semibold))
                                                    .foregroundStyle(gold)
                                                    .scaleEffect(reduceMotion ? 1.0 : 1.0 + (sin(time * 2.4) + 1.0) * 0.055)
                                                    .shadow(color: gold.opacity(0.92), radius: reduceMotion ? 6 : 9 + (sin(time * 2.4) + 1.0) * 4)
                                            }
                                                .font(.system(size: 17, weight: .semibold))
                                                .foregroundStyle(gold)
                                                .scaleEffect(discoveryPulse && !reduceMotion ? 1.12 : 1.0)
                                                .shadow(color: gold.opacity(discoveryPulse ? 0.95 : 0.48), radius: discoveryPulse ? 13 : 6)
                                        }

                                        if !reduceMotion {
                                            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
                                                let angle = timeline.date.timeIntervalSinceReferenceDate * 1.15
                                                ZStack {
                                                    Circle()
                                                        .stroke(gold.opacity(0.42), style: StrokeStyle(lineWidth: 0.8, dash: [2, 3]))
                                                        .frame(width: 35, height: 35)
                                                    Circle()
                                                        .fill(ivory)
                                                        .frame(width: 4, height: 4)
                                                        .shadow(color: gold, radius: 4)
                                                        .offset(y: -17.5)
                                                }
                                                .rotationEffect(.radians(angle))
                                            }
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                                    .shadow(color: gold.opacity(discoveryPulse ? 0.34 : 0.16), radius: discoveryPulse ? 18 : 9)

                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(isConnecting ? "ESTABLISHING CONNECTION" : (streams.isEmpty ? "DISCOVERING SOURCES" : "SOURCES READY"))
                                            .font(.system(size: 9, weight: .bold))
                                            .tracking(1.35)
                                            .foregroundStyle(gold)
                                        Text(statusText)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(ivory.opacity(0.70))
                                            .lineLimit(2)
                                    }

                                    Spacer(minLength: 4)

                                    VStack(alignment: .trailing, spacing: 1) {
                                        Text("FOUND")
                                            .font(.system(size: 8, weight: .bold))
                                            .tracking(1.3)
                                            .foregroundStyle(ivory.opacity(0.48))
                                        Text(displayedStreamCount == 0 ? "—" : "\(displayedStreamCount)")
                                            .font(.system(size: 29, weight: .medium, design: .serif))
                                            .foregroundStyle(gold)
                                            .contentTransition(.numericText())
                                    }
                                }

                                Rectangle().fill(.white.opacity(0.12)).frame(height: 1)

                                HStack(spacing: 7) {
                                    Image(systemName: "server.rack")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(gold.opacity(0.9))
                                    Text(providerCount > 0 ? "\(providerCount) providers returned results" : "Contacting enabled providers")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(ivory.opacity(0.66))
                                    Spacer()
                                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
                                        let time = timeline.date.timeIntervalSinceReferenceDate
                                        HStack(alignment: .center, spacing: 4) {
                                            ForEach(0..<5, id: \.self) { index in
                                                let wave = reduceMotion ? 0.35 : (sin(time * 5.2 - Double(index) * 0.78) + 1.0) / 2.0
                                                Capsule()
                                                    .fill(gold.opacity(0.24 + wave * 0.76))
                                                    .frame(width: 2.5, height: 4 + wave * 11)
                                                    .shadow(color: gold.opacity(wave * 0.62), radius: 1 + wave * 4)
                                            }
                                        }
                                        .frame(height: 15)
                                    }
                                    .frame(height: 15)
                                    Text(isConnecting ? "CONNECTING" : (streams.isEmpty ? "SEARCHING" : "AVAILABLE"))
                                        .font(.system(size: 8, weight: .bold))
                                        .tracking(1.0)
                                        .foregroundStyle(isConnecting ? gold : ivory.opacity(0.48))
                                }

                                if !providerNames.isEmpty {
                                    HStack(spacing: 6) {
                                        ForEach(Array(providerNames.prefix(4).enumerated()), id: \.offset) { _, name in
                                            Text(name.uppercased())
                                                .font(.system(size: 7, weight: .bold))
                                                .tracking(0.7)
                                                .foregroundStyle(ivory.opacity(0.78))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 5)
                                                .background(gold.opacity(0.10), in: Capsule())
                                                .overlay(Capsule().stroke(gold.opacity(0.20), lineWidth: 1))
                                        }
                                        if providerNames.count > 4 {
                                            Text("+\(providerNames.count - 4)")
                                                .font(.system(size: 7, weight: .bold))
                                                .foregroundStyle(gold)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                            .padding(.horizontal, 17)
                            .padding(.vertical, 15)
                            .background {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.black.opacity(0.70), Color(red: 0.055, green: 0.052, blue: 0.045).opacity(0.78)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .stroke(
                                                LinearGradient(
                                                    colors: [gold.opacity(0.48), .white.opacity(0.13), gold.opacity(0.16)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                ),
                                                lineWidth: 1
                                            )
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .fill(
                                                RadialGradient(
                                                    colors: [gold.opacity(0.055), .clear],
                                                    center: .topLeading,
                                                    startRadius: 4,
                                                    endRadius: 230
                                                )
                                            )
                                            .allowsHitTesting(false)
                                    }
                            }
                            .shadow(color: .black.opacity(0.24), radius: 24, y: 12)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, max(geometry.size.width * 0.075, 42))

                    Spacer(minLength: max(geometry.safeAreaInsets.bottom + 18, 28))

                    HStack {
                        Text("ELIXOR")
                            .font(.system(size: 8, weight: .bold))
                            .tracking(2.4)
                            .foregroundStyle(ivory.opacity(0.34))
                        Spacer()
                        Text("A BETTER WAY TO WATCH")
                            .font(.system(size: 8, weight: .medium))
                            .tracking(1.7)
                            .foregroundStyle(ivory.opacity(0.30))
                    }
                    .padding(.bottom, max(geometry.safeAreaInsets.bottom + 8, 14))
                }
                .padding(.leading, max(geometry.safeAreaInsets.leading, 24) + 18)
                .padding(.trailing, max(geometry.safeAreaInsets.trailing, 24) + 18)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture(perform: onSkip)
            .onAppear {
                displayedStreamCount = 0
                if reduceMotion {
                    hasRevealed = true
                    titleRuleRevealed = true
                    displayedStreamCount = streams.count
                } else {
                    withAnimation(.easeOut(duration: 1.0)) { hasRevealed = true }
                    withAnimation(.easeOut(duration: 0.7).delay(0.25)) { titleRuleRevealed = true }
                    withAnimation(.easeInOut(duration: 1.65).repeatForever(autoreverses: true)) {
                        discoveryPulse = true
                    }
                    withAnimation(.easeInOut(duration: 2.1).delay(0.48).repeatForever(autoreverses: false)) {
                        secondaryDiscoveryPulse = true
                    }
                    withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                        signalWave = true
                    }
                    withAnimation(.linear(duration: 5.2).repeatForever(autoreverses: false)) {
                        orbitRotation = 360
                    }
                    withAnimation(.easeInOut(duration: 0.52).repeatForever(autoreverses: true)) {
                        providerBarWave = true
                    }
                    withAnimation(.easeInOut(duration: 11.0).repeatForever(autoreverses: true)) {
                        ambientDrift = true
                    }
                    withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                        stageTravel = true
                    }
                    animateSourceCount(to: streams.count)
                }
            }
            .onChange(of: streams.count) { newCount in
                if reduceMotion {
                    displayedStreamCount = newCount
                } else {
                    animateSourceCount(to: newCount)
                }
            }
            .onDisappear {
                countAnimationTask?.cancel()
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
    }
}

// Presents the Now Playing opening immediately, then hands off to the MPV player.
struct ElixorPlaybackLaunchView: View {
    let url: URL?
    let title: String
    let historyTitle: TMDBTitle?
    let resumePosition: Double
    let historySeasonNumber: Int?
    let historyEpisodeNumber: Int?
    let historyEpisodeName: String?
    let startupStartedAt: Date?
    var openingArtworkURL: URL? = nil
    let nextEpisode: TMDBEpisode?
    let onPlayNextEpisode: ((TMDBEpisode) -> Void)?
    @Binding var streams: [ElixorStreamCandidate]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openingVisible = true
    @State private var orientationReady = false

    /// Offline playback waits for the landscape transition, then gets a full
    /// uninterrupted opening before MPV takes over.
    var minimumOpeningDuration: TimeInterval = 0

    var body: some View {
        ZStack {
            if let url {
                ElixorPlayerView(
                    url: url,
                    title: title,
                    streams: $streams,
                    historyTitle: historyTitle,
                    resumePosition: resumePosition,
                    historySeasonNumber: historySeasonNumber,
                    historyEpisodeNumber: historyEpisodeNumber,
                    historyEpisodeName: historyEpisodeName,
                    startupStartedAt: startupStartedAt,
                    onPlaybackStarted: { finishOpening() },
                    nextEpisode: nextEpisode,
                    onPlayNextEpisode: onPlayNextEpisode
                )
            } else {
                Color.black.ignoresSafeArea()
            }

            if openingVisible && (minimumOpeningDuration <= 0 || orientationReady) {
                ElixorNowPlayingView(
                    title: title,
                    backdropURL: historyTitle?.backdropURL ?? openingArtworkURL,
                    statusText: url == nil ? "Finding your stream" : "Connecting to your stream",
                    streams: streams,
                    isConnecting: url != nil,
                    onSkip: { finishOpening(force: true) }
                )
                .transition(.opacity)
                .zIndex(40)
            } else if url == nil {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(Color(red: 0.84, green: 0.70, blue: 0.43))
                    Text("PREPARING YOUR STREAM")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(2.2)
                        .foregroundStyle(.white.opacity(0.68))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.ignoresSafeArea())
                .transition(.opacity)
                .zIndex(30)
            }
        }
        .task {
            // Wait for the device itself to finish rotating before revealing
            // the offline Now Playing animation. This prevents its opening
            // from being consumed by the portrait-to-landscape transition.
            await ElixorOrientation.setAndWait(.landscape)
            orientationReady = true

            if minimumOpeningDuration > 0 {
                try? await Task.sleep(nanoseconds: UInt64(minimumOpeningDuration * 1_000_000_000))
                guard !Task.isCancelled else { return }
                finishOpening(force: true)
            }
        }
        .onDisappear {
            // Give the full-screen cover time to dismiss before restoring the app orientation.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                ElixorOrientation.set(.portrait)
            }
        }
        .statusBarHidden(true)
    }

    private func finishOpening(force: Bool = false) {
        // MPV can report its file-loaded event before the 3.5-second offline
        // opening has finished. Only the timer or an explicit Skip may end it.
        guard force || minimumOpeningDuration <= 0 else { return }
        withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.55)) {
            openingVisible = false
        }
    }
}

enum ElixorOrientation {
    case portrait
    case landscape

    // The app is portrait-locked outside playback. Playback switches this
    // policy to landscape so device rotation cannot dismiss the player layout.
    static private(set) var currentMask: UIInterfaceOrientationMask = .portrait

    @MainActor
    static func setAndWait(_ orientation: ElixorOrientation) async {
        set(orientation)
        guard orientation == .landscape else { return }

        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard !scenes.isEmpty else {
            try? await Task.sleep(nanoseconds: 300_000_000)
            return
        }

        // Geometry updates are asynchronous. Wait until UIKit reports the
        // requested orientation so the SwiftUI full-screen cover is first
        // laid out at its final landscape size rather than rotating mid-transition.
        for _ in 0..<24 {
            if scenes.contains(where: { $0.interfaceOrientation.isLandscape }) {
                return
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        ElixorDiagnostics.shared.log("ORIENTATION_WAIT_TIMEOUT requested=landscape")
    }

    static func set(_ orientation: ElixorOrientation) {
        let mask: UIInterfaceOrientationMask = orientation == .landscape
            ? .landscape
            : .portrait
        // Ignore duplicate policy requests during a single handoff. Multiple
        // geometry updates while SwiftUI is presenting the full-screen player
        // can make the rotation visibly stutter.
        guard currentMask != mask else { return }
        currentMask = mask
        // On iOS 16+, request the geometry from the active scene. Merely setting
        // UIDevice.orientation is not sufficient for every SwiftUI presentation.
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
                print("ELIXOR ORIENTATION: request failed: \\(error.localizedDescription)")
            }
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }

        // Avoid issuing a second, legacy device-orientation mutation here.
        // Competing scene-geometry and UIDevice requests can produce a visibly
        // jerky double-rotation during full-screen presentation.
    }
}