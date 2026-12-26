import SwiftUI

/// Elixor Assistant always has a useful offline intelligence path. Gemma is an
/// optional local runtime; no cloud inference or paid API is used.
struct ElixorGuideView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var theme = ElixorThemeManager.shared
    @ObservedObject private var history = WatchHistoryStore.shared
    @State private var prompt = ""
    @AppStorage("ElixorGuideTranscript.v1") private var savedTranscript = ""
    @AppStorage("ElixorGuideActiveTitle.v1") private var savedActiveTitle = ""
    @State private var messages: [(String, Bool)] = [
        ("Hey! I'm Gemma, your Elixor Guide. I love talking movies and shows, helping you find your next watch, and I'm happy to chat about anything else too.", false)
    ]
    @State private var recommendations: [TMDBTitle] = []
    @State private var routedTitle: TMDBTitle?
    @State private var routeShouldPlay = false
    @State private var routeError: String?
    @State private var isGenerating = false
    @State private var isLoadingRecommendations = false
    @State private var showClearConfirmation = false
    @ObservedObject private var model = ElixorGemmaModelManager.shared

    private var palette: ElixorThemePalette { theme.palette }

    private var guideHeader: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.primaryText).frame(width: 38, height: 38).background(palette.surface, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("Back")
            VStack(alignment: .leading, spacing: 3) {
                Text("ASSISTANT").font(.system(size: 9, weight: .bold)).tracking(2).foregroundStyle(palette.accent)
                Text("Your cinema companion").font(.system(size: 11)).foregroundStyle(palette.secondaryText)
            }
            Spacer()
            Button { showClearConfirmation = true } label: {
                Image(systemName: "trash").font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.secondaryText).frame(width: 38, height: 38).background(palette.surface, in: Circle())
            }.buttonStyle(.plain).disabled(isGenerating || messages.count <= 1).accessibilityLabel("Clear chat")
        }
        .padding(.horizontal, 18).padding(.vertical, 10).background(palette.background)
    }

    var body: some View {
        VStack(spacing: 0) {
            guideHeader
            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        Image(systemName: "cpu").foregroundStyle(palette.accent)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Gemma 4 E2B · On-device AI").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.primaryText)
                            Text("Optional model download · approximately 2.5 GB")
                                .font(.system(size: 9)).foregroundStyle(palette.secondaryText)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 5) {
                            Text(model.isDownloading ? "\(Int(model.progress * 100))%" : (model.isReady ? "READY" : model.modelURLOnDevice == nil ? "DOWNLOAD" : "START"))
                                .font(.system(size: 7, weight: .bold)).tracking(1).foregroundStyle(palette.accent)
                            if model.isDownloading {
                                Button("Cancel") { model.cancelDownload() }.font(.system(size: 8))
                            } else if model.modelURLOnDevice == nil {
                                Button("Get model") { model.download() }.font(.system(size: 9, weight: .semibold)).foregroundStyle(palette.accent)
                            } else if !model.isReady {
                                Button(model.isInitializing ? "Starting…" : "Start Gemma") { Task { await model.initializeRuntime() } }
                                    .disabled(model.isInitializing).font(.system(size: 9, weight: .semibold)).foregroundStyle(palette.accent)
                            }
                        }
                    }.padding(13).background(palette.surface, in: RoundedRectangle(cornerRadius: 14))
                    Text(model.status).font(.system(size: 9)).foregroundStyle(palette.secondaryText)
                    Text(model.inferenceStatus).font(.system(size: 9)).foregroundStyle(palette.accent)
                    if model.isDownloading { ProgressView(value: model.progress).tint(palette.accent) }
                    ForEach(Array(messages.enumerated()), id: \.offset) { _, message in
                        HStack {
                            if message.1 { Spacer(minLength: 35) }
                            Text((try? AttributedString(markdown: message.0)) ?? AttributedString(message.0))
                                .font(.system(size: 12))
                                .foregroundStyle(palette.primaryText)
                                .padding(13).background(message.1 ? palette.accent.opacity(0.22) : palette.surface,
                                                       in: RoundedRectangle(cornerRadius: 14))
                            if !message.1 { Spacer(minLength: 35) }
                        }
                    }
                    Color.clear.frame(height: 1).id("guide-conversation-bottom")
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("PICK UP WHERE YOU LEFT OFF").font(.system(size: 8, weight: .bold)).tracking(1.5)
                            Spacer()
                            Button("Refresh") { Task { await loadRecommendations() } }
                                .font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.accent)
                        }.foregroundStyle(palette.secondaryText)
                        if isLoadingRecommendations { ProgressView().tint(palette.accent) }
                        ForEach(recommendations) { title in
                            HStack(spacing: 10) {
                                AsyncImage(url: title.posterURL) { $0.resizable().scaledToFill() }
                                    placeholder: { RoundedRectangle(cornerRadius: 6).fill(palette.elevatedSurface) }
                                    .frame(width: 42, height: 62).clipShape(RoundedRectangle(cornerRadius: 6))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(title.displayTitle).font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.primaryText)
                                    Text(title.isTV ? "SERIES" : "MOVIE").font(.system(size: 8, weight: .bold)).foregroundStyle(palette.secondaryText)
                                }
                                Spacer()
                            }
                        }
                    }
                }.padding(18)
                }
                .onChange(of: messages.last?.0) { _ in
                    withAnimation(.easeOut(duration: 0.2)) {
                        scrollProxy.scrollTo("guide-conversation-bottom", anchor: .bottom)
                    }
                }
            }
            HStack(spacing: 9) {
                TextField("Ask Assistant…", text: $prompt, axis: .vertical)
                    .font(.system(size: 12)).lineLimit(1...4).padding(11)
                    .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 14))
                Button { send() } label: {
                    Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white).frame(width: 40, height: 40)
                        .background(palette.accent, in: Circle())
                }.disabled(isGenerating || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(.horizontal, 16).padding(.vertical, 10)
            .background(palette.background)
        }.background(palette.background)
        .fullScreenCover(item: $routedTitle) { title in
            ElixorTitleDetailView(title: title, autoPlay: routeShouldPlay)
        }
        .task {
            restoreConversationIfNeeded()
            await loadRecommendations()
        }
        .confirmationDialog("Clear this conversation?", isPresented: $showClearConfirmation, titleVisibility: .visible) {
            Button("Clear chat", role: .destructive) { clearConversation() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This clears the saved Assistant conversation on this device.")
        }
    }

    private func parseTitleCommand(_ raw: String) -> (query: String, play: Bool)? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = cleaned.lowercased()
        let playPrefixes = ["play ", "start ", "watch "]
        let openPrefixes = ["take me to ", "open ", "show me ", "go to ", "find "]
        for prefix in playPrefixes where normalized.hasPrefix(prefix) {
            let query = String(cleaned.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return query.isEmpty ? nil : (query, true)
        }
        for prefix in openPrefixes where normalized.hasPrefix(prefix) {
            let query = String(cleaned.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return query.isEmpty ? nil : (query, false)
        }
        return nil
    }

    /// Detect factual cast questions so Guide can answer from TMDB credits
    /// instead of asking a small local model to recall filmography from memory.
    private func lastDiscussedMovieTitle() -> String? {
        if !savedActiveTitle.isEmpty {
            let parts = savedActiveTitle.components(separatedBy: "|")
            if let title = parts.first, !title.isEmpty { return title }
        }
        // Legacy transcript fallback for older saved conversations.
        let yearPattern = #"(?i)([A-Z][A-Za-z0-9:&'’!., -]{1,55}?)\s*\((19|20)\d{2}\)"#
        guard let regex = try? NSRegularExpression(pattern: yearPattern) else { return nil }
        for (text, _) in messages.reversed() {
            let range = NSRange(text.startIndex..., in: text)
            guard let match = regex.matches(in: text, range: range).last,
                  let titleRange = Range(match.range(at: 1), in: text) else { continue }
            let title = text[titleRange].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            if !title.isEmpty { return title }
        }
        return nil
    }

    /// Route cast questions to TMDB rather than asking the small local model
    /// to recall factual credits. Supports both explicit titles and follow-ups.
    private func parseCastRequest(_ raw: String) -> (title: String?, full: Bool)? {
        let cleaned = raw.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"(?i)^(?:who(?:['’]?s| is)\s+(?:in|the cast of)|what(?:['’]?s| is)\s+(?:the\s+)?(?:full\s+)?cast of|(?:show|list)\s+(?:me\s+)?(?:the\s+)?(?:full\s+)?cast of|(?:the\s+)?(?:full\s+)?cast of|cast for|actors? in|who stars in)\s+(.+?)[?!.]*$"#,
            #"(?i)^who plays in\s+(.+?)[?!.]*$"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)), let range = Range(match.range(at: 1), in: cleaned) else { continue }
            let title = String(cleaned[range]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !title.isEmpty else { return nil }
            return (title, cleaned.localizedCaseInsensitiveContains("full cast"))
        }
        let normalized = cleaned.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let full: Set<String> = [
            "full cast", "the full cast", "show me the full cast", "list the full cast",
            "what's the full cast", "what is the full cast", "full cast list", "the full cast list",
            "what about the full cast", "what about full cast"
        ]
        let main: Set<String> = [
            "cast", "the cast", "main cast", "the main cast", "show me the main cast",
            "list the main cast", "who's in it", "who is in it", "who's in that",
            "who is in that", "who else is in it", "who else is in that",
            "what about the main cast", "what about the cast"
        ]
        if full.contains(normalized) { return (lastDiscussedMovieTitle(), true) }
        if main.contains(normalized) { return (lastDiscussedMovieTitle(), false) }
        return nil
    }

    private func restoreConversationIfNeeded() {
        guard messages.count == 1, !savedTranscript.isEmpty else { return }
        let restored = savedTranscript.split(separator: "\n").compactMap { line -> (String, Bool)? in
            guard line.count > 2 else { return nil }
            let role = line.prefix(2)
            let text = String(line.dropFirst(2))
            guard role == "U:" || role == "G:" else { return nil }
            return (text, role == "U:")
        }
        if !restored.isEmpty { messages.append(contentsOf: restored.suffix(30)) }
    }

    private func send() {
        let value = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        messages.append((value, true))
        appendTranscript("U:", value)

        if let castRequest = parseCastRequest(value), let castTitle = castRequest.title {
            messages.append(("Checking verified cast credits for \(castTitle)…", false))
            let responseIndex = messages.count - 1
            prompt = ""
            isGenerating = true
            Task { @MainActor in
                defer { isGenerating = false }
                do {
                    let yearRegex = try? NSRegularExpression(pattern: #"\\s*\\(((?:19|20)\\d{2})\\)\\s*$"#)
                    let castRange = NSRange(castTitle.startIndex..., in: castTitle)
                    let yearMatch = yearRegex?.firstMatch(in: castTitle, range: castRange)
                    let requestedYear = yearMatch.flatMap { Range($0.range(at: 1), in: castTitle).map { String(castTitle[$0]) } }
                    let queryTitle: String
                    if let yearMatch, let range = Range(yearMatch.range, in: castTitle) {
                        queryTitle = String(castTitle[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    } else { queryTitle = castTitle }
                    let results = try await TMDBService.shared.searchTitles(queryTitle)
                    let normalized = queryTitle.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let stored = savedActiveTitle.components(separatedBy: "|")
                    let preferredYear = requestedYear ?? (castRequest.title == nil && stored.count > 1 ? stored[1] : nil)
                    let preferredType = castRequest.title == nil && stored.count > 2 ? stored[2] : nil
                    let exactMatches = results.filter {
                        $0.displayTitle.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) == normalized
                    }
                    let ranked = exactMatches.sorted { lhs, rhs in
                        let ly = preferredYear != nil && lhs.releaseYear == preferredYear
                        let ry = preferredYear != nil && rhs.releaseYear == preferredYear
                        if ly != ry { return ly }
                        let lt = preferredType != nil && lhs.mediaType == preferredType
                        let rt = preferredType != nil && rhs.mediaType == preferredType
                        if lt != rt { return lt }
                        return (lhs.popularity ?? 0) > (rhs.popularity ?? 0)
                    }
                    guard let match = ranked.first else {
                        let answer = "I couldn't find an exact movie or TV match for “\(castTitle)” in TMDB. Try the title with its year, for example “Iron Man (2008)”."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    savedActiveTitle = "\(match.displayTitle)|\(match.releaseYear)|\(match.mediaType)"
                    let cast = try await TMDBService.shared.fetchCast(for: match)
                    guard !cast.isEmpty else {
                        let answer = "I found \(match.displayTitle) (\(match.releaseYear)), but TMDB didn't return cast credits."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    let displayedCast = castRequest.full ? cast : Array(cast.prefix(12))
                    let names = displayedCast.map { member in
                        if let character = member.character, !character.isEmpty {
                            return "- **\(member.name)** as \(character)"
                        }
                        return "- **\(member.name)**"
                    }.joined(separator: "\n\n")
                    let heading = castRequest.full ? "full cast" : "main cast"
                    let note = castRequest.full ? "" : "\n\n*Showing the first \(displayedCast.count) billed cast members. Ask for “full cast” for everyone returned by TMDB.*"
                    let answer = "**\(match.displayTitle) (\(match.releaseYear)) — \(heading)**\n\n\(names)\(note)\n\n*Cast data: TMDB.*"
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                    model.recordVerifiedTurn(user: value, assistant: answer)
                } catch {
                    let answer = "I couldn't retrieve verified cast credits for \(castTitle) right now. Please try again. (\(error.localizedDescription))"
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                }
            }
            return
        }

        if let request = parseTitleCommand(value) {
            messages.append(("Searching Elixor for \(request.query)…", false))
            let responseIndex = messages.count - 1
            prompt = ""
            isGenerating = true
            Task { @MainActor in
                defer { isGenerating = false }
                do {
                    let results = try await TMDBService.shared.searchTitles(request.query)
                    let normalized = request.query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let ranked = results.sorted { lhs, rhs in
                        let left = lhs.displayTitle.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                        let right = rhs.displayTitle.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                        let leftExact = left == normalized
                        let rightExact = right == normalized
                        if leftExact != rightExact { return leftExact }
                        return (lhs.popularity ?? 0) > (rhs.popularity ?? 0)
                    }
                    guard let match = ranked.first else {
                        let answer = "I couldn't find “\(request.query)” in Elixor's catalog. Try another title or spelling."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    savedActiveTitle = "\(match.displayTitle)|\(match.releaseYear)|\(match.mediaType)"
                    let answer = request.play
                        ? "Found \(match.displayTitle). Opening it and starting Elixor playback now."
                        : "Found \(match.displayTitle) in Elixor. Opening its details."
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                    routeShouldPlay = request.play
                    routedTitle = match
                } catch {
                    let answer = "I couldn't search Elixor's catalog right now: \(error.localizedDescription)"
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                }
            }
            return
        }

        messages.append(("", false))
        let responseIndex = messages.count - 1
        prompt = ""
        let matches = ElixorIntelligence.matchingFranchises(for: value)
        let franchiseContext = matches.first.map { "Matching franchise hub: \($0.name). \($0.summary)" } ?? ""
        // LiteRT-LM already retains the active conversation in its native KV
        // cache. Do not replay the persisted display transcript into every turn;
        // the model manager maintains a bounded handoff summary when it rolls sessions.
        let recentWatchHistory = history.recentlyWatched.prefix(5).map { entry in
            let progress = entry.isCompleted ? "completed" : "started"
            return "- \(entry.title.displayTitle) (\(entry.title.releaseYear)); \(progress)"
        }.joined(separator: "\n")
        let watchContext = recentWatchHistory.isEmpty ? "" :
            "Recent viewing history (use only when relevant):\n\(recentWatchHistory)"
        let context = [
            franchiseContext,
            watchContext
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")
        isGenerating = true
        Task { @MainActor in
            defer { isGenerating = false }
            do {
                let answer = try await model.generateResponse(
                    to: value,
                    verifiedContext: context
                ) { partial in
                    guard messages.indices.contains(responseIndex) else { return }
                    messages[responseIndex] = (partial, false)
                }
                if messages.indices.contains(responseIndex) {
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                }
            } catch {
                let fallback = matches.first.map {
                    "I found the \($0.name) hub in Collections. \($0.summary) Gemma runtime: \(error.localizedDescription)"
                } ?? "Gemma couldn't complete this response. Check the model status above and try again. Runtime: \(error.localizedDescription)"
                if messages.indices.contains(responseIndex) {
                    messages[responseIndex] = (fallback, false)
                    appendTranscript("G:", fallback)
                }
            }
        }
    }

    private func appendTranscript(_ role: String, _ text: String) {
        let line = role + text.replacingOccurrences(of: "\n", with: " ") + "\n"
        savedTranscript = String((savedTranscript + line).suffix(12_000))
    }

    private func clearConversation() {
        savedTranscript = ""
        savedActiveTitle = ""
        Task { await model.clearConversationState() }
        prompt = ""
        messages = [
            ("Hey! I'm Gemma, your Elixor Guide. I love talking movies and shows, helping you find your next watch, and I'm happy to chat about anything else too.", false)
        ]
    }

    @MainActor private func loadRecommendations() async {
        guard TMDBService.shared.hasSavedAccessToken else { return }
        isLoadingRecommendations = true; defer { isLoadingRecommendations = false }
        do {
            let trending = try await TMDBService.shared.fetchTrending()
            recommendations = ElixorIntelligence.rank(
                candidates: trending,
                history: history.recentlyWatched,
                weight: { history.recommendationWeight(for: $0) },
                limit: 5
            )
        } catch { recommendations = [] }
    }
}
