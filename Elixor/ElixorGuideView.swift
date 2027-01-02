import SwiftUI

/// Elixor Assistant always has a useful offline intelligence path. Gemma is an
/// optional local runtime; no cloud inference or paid API is used.
struct ElixorGuideView: View {
    var compactPresentation: Bool = false
    var onComposerFocusChange: ((Bool) -> Void)? = nil
    var onClose: (() -> Void)? = nil
    @FocusState private var isComposerFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var theme = ElixorThemeManager.shared
    @ObservedObject private var history = WatchHistoryStore.shared
    @State private var prompt = ""
    @AppStorage("ElixorGuideTranscript.v1") private var savedTranscript = ""
    @AppStorage("ElixorGuideActiveTitle.v1") private var savedActiveTitle = ""
    @AppStorage("ElixorGuideActiveTitleInitialized.v1") private var activeTitleStateInitialized = false
    @AppStorage("ElixorGuidePendingCastClarification.v1") private var pendingCastClarificationRaw = ""
    @AppStorage("ElixorGuideLastRecommendationKey.v1") private var lastRecommendationKey = ""
    @AppStorage("ElixorGuideHasRecommendationContext.v1") private var hasRecommendationContext = false
    @State private var messages: [(String, Bool)] = [
        ("What would you like to know?", false)
    ]
    @State private var recommendations: [TMDBTitle] = []
    @State private var castCardPayloads: [Int: GuideCastCardPayload] = [:]
    @State private var recommendationCardPayloads: [Int: [TMDBTitle]] = [:]
    @State private var recommendedTitleKeys = Set<String>()
    @ObservedObject private var myListStore = MyListStore.shared
    @State private var routedTitle: TMDBTitle?
    @State private var routeShouldPlay = false
    @State private var routeError: String?
    @State private var isGenerating = false
    @State private var isLoadingRecommendations = false
    @State private var showClearConfirmation = false
    @ObservedObject private var model = ElixorGemmaModelManager.shared

    private var palette: ElixorThemePalette { theme.palette }

    private struct GuideCastCardPayload {
        let title: TMDBTitle
        let cast: [TMDBCastMember]
        var showsFullCast: Bool
    }

    private struct PendingCastClarification: Codable {
        let title: String
        let full: Bool
        let character: String?
    }

    private func loadPendingCastClarification() -> PendingCastClarification? {
        guard !pendingCastClarificationRaw.isEmpty,
              let data = pendingCastClarificationRaw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PendingCastClarification.self, from: data)
    }

    private func savePendingCastClarification(_ pending: PendingCastClarification) {
        guard let data = try? JSONEncoder().encode(pending),
              let encoded = String(data: data, encoding: .utf8) else { return }
        pendingCastClarificationRaw = encoded
    }

    private func clearPendingCastClarification() {
        pendingCastClarificationRaw = ""
    }

    private var guideHeader: some View {
        HStack(spacing: 12) {
            Button {
                if compactPresentation {
                    onClose?()
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: compactPresentation ? "xmark" : "chevron.left").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.primaryText).frame(width: 38, height: 38).background(palette.surface, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("Back")
            Text("Assistant")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.primaryText)
            Spacer()
            Button { showClearConfirmation = true } label: {
                Image(systemName: "trash").font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.secondaryText).frame(width: 38, height: 38).background(palette.surface, in: Circle())
            }.buttonStyle(.plain).disabled(isGenerating || messages.count <= 1).accessibilityLabel("Clear chat")
        }
        .padding(.horizontal, 18).padding(.vertical, 10).background(compactPresentation ? Color.clear : palette.background)
    }

    private var guideComposer: some View {
        HStack(spacing: 9) {
            TextField("Ask Assistant…", text: $prompt, axis: .vertical)
                .font(.system(size: 15))
                .lineLimit(1...4)
                .padding(12)
                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 14))
                .focused($isComposerFocused)
                .onChange(of: isComposerFocused) { focused in
                    onComposerFocusChange?(focused)
                }
            Button { send() } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(palette.accent, in: Circle())
            }
            .disabled(isGenerating || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(compactPresentation ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(palette.background))
    }

    @ViewBuilder
    private func guideMessageBubble(_ message: (String, Bool), index: Int) -> some View {
        Group {
            if message.1 {
                Text((try? AttributedString(markdown: message.0)) ?? AttributedString(message.0))
                    .font(.system(size: 15))
                    .foregroundStyle(palette.primaryText)
                    .padding(13)
                    .background(palette.accent.opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if let castPayload = castCardPayloads[index] {
                castResponseCard(castPayload, responseIndex: index)
            } else if let titleCards = recommendationCardPayloads[index] {
                VStack(spacing: 12) {
                    ForEach(titleCards) { title in
                        recommendationResponseCard(title)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Group {
                    if message.0.contains("\n- ") || message.0.contains("\n1. ") {
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(Array(message.0.components(separatedBy: "\n").enumerated()), id: \.offset) { item in
                                let line = item.element
                                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                                    EmptyView()
                                } else if line.hasPrefix("- ") {
                                    HStack(alignment: .top, spacing: 9) {
                                        Circle().fill(palette.accent).frame(width: 6, height: 6).padding(.top, 7)
                                        Text((try? AttributedString(markdown: String(line.dropFirst(2)))) ?? AttributedString(String(line.dropFirst(2))))
                                            .font(.system(size: 14))
                                            .foregroundStyle(palette.primaryText)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                } else if let range = line.range(of: #"^\d+\.\s*"#, options: .regularExpression) {
                                    HStack(alignment: .top, spacing: 9) {
                                        Text(String(line[..<range.upperBound]).trimmingCharacters(in: .whitespaces))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.accent)
                                        Text((try? AttributedString(markdown: String(line[range.upperBound...]))) ?? AttributedString(String(line[range.upperBound...])))
                                            .font(.system(size: 14))
                                            .foregroundStyle(palette.primaryText)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                } else {
                                    Text((try? AttributedString(markdown: line)) ?? AttributedString(line))
                                        .font(.system(size: 13))
                                        .foregroundStyle(palette.primaryText)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(15)
                    } else {
                        Text((try? AttributedString(markdown: message.0)) ?? AttributedString(message.0))
                            .font(.system(size: 15))
                            .foregroundStyle(palette.primaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(13)
                    }
                }
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(palette.separator.opacity(0.8), lineWidth: 1))
            }
                            }
                            .frame(maxWidth: message.1 ? nil : .infinity, alignment: message.1 ? .trailing : .leading)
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
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(palette.separator.opacity(0.8), lineWidth: 1))
                    Text(model.status).font(.system(size: 9)).foregroundStyle(palette.secondaryText)
                    Text(model.inferenceStatus).font(.system(size: 9)).foregroundStyle(palette.accent)
                    if model.isDownloading { ProgressView(value: model.progress).tint(palette.accent) }
                    ForEach(Array(messages.enumerated()), id: \.offset) { index, message in
                        Group {
                            if message.1 {
                                HStack(spacing: 0) {
                                    Spacer(minLength: 35)
                                    guideMessageBubble(message, index: index)
                                }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            } else {
                                guideMessageBubble(message, index: index)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: message.1 ? .trailing : .leading)
                    }
                    Color.clear.frame(height: 1).id("guide-conversation-bottom")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, compactPresentation ? 0 : 18)
                .padding(.vertical, compactPresentation ? 14 : 18)
                .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.last?.0) { _ in
                    withAnimation(.easeOut(duration: 0.2)) {
                        scrollProxy.scrollTo("guide-conversation-bottom", anchor: .bottom)
                    }
                }
            }
        }.background(compactPresentation ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(palette.background))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            guideComposer
        }
        .fullScreenCover(item: $routedTitle) { title in
            ElixorTitleDetailView(title: title, autoPlay: routeShouldPlay)
        }
        .task {
            restoreConversationIfNeeded()
        }
        .confirmationDialog("Clear this conversation?", isPresented: $showClearConfirmation, titleVisibility: .visible) {
            Button("Clear chat", role: .destructive) { clearConversation() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This clears the saved Assistant conversation on this device.")
        }
    }

    @ViewBuilder
    private func castResponseCard(_ payload: GuideCastCardPayload, responseIndex: Int) -> some View {
        let displayedCast = payload.showsFullCast ? payload.cast : Array(payload.cast.prefix(5))
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 13) {
                AsyncImage(url: payload.title.posterURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        RoundedRectangle(cornerRadius: 9).fill(palette.elevatedSurface)
                            .overlay(Image(systemName: "film").foregroundStyle(palette.secondaryText))
                    }
                }
                .frame(width: 82, height: 124)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 9) {
                    Text("\(payload.title.displayTitle) (\(payload.title.releaseYear))")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(payload.showsFullCast ? "FULL CAST" : "MAIN CAST")
                        .font(.system(size: 10, weight: .bold)).tracking(1.5)
                        .foregroundStyle(palette.accent)
                    ForEach(displayedCast) { member in
                        HStack(spacing: 9) {
                            AsyncImage(url: member.profileURL) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    Circle().fill(palette.elevatedSurface)
                                        .overlay(Image(systemName: "person.fill").font(.system(size: 12)).foregroundStyle(palette.secondaryText))
                                }
                            }
                            .frame(width: 38, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(member.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.primaryText)
                                if let character = member.character, !character.isEmpty {
                                    Text(character).font(.system(size: 11)).foregroundStyle(palette.secondaryText)
                                }
                            }
                        }
                    }
                }
            }
            if payload.cast.count > 5 {
                Button {
                    var updated = payload
                    updated.showsFullCast.toggle()
                    castCardPayloads[responseIndex] = updated
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "person.3")
                        Text(payload.showsFullCast ? "Show Main Cast" : "View Full Cast")
                        Spacer()
                        Image(systemName: payload.showsFullCast ? "chevron.up" : "chevron.right")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .padding(12)
                    .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(palette.separator, lineWidth: 1))
    }

    private func genreNames(for title: TMDBTitle) -> [String] {
        let names: [Int: String] = [
            28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy",
            80: "Crime", 99: "Documentary", 18: "Drama", 10751: "Family",
            14: "Fantasy", 36: "History", 27: "Horror", 10402: "Music",
            9648: "Mystery", 10749: "Romance", 878: "Sci-Fi", 10770: "TV Movie",
            53: "Thriller", 10752: "War", 37: "Western", 10759: "Action & Adventure",
            10762: "Kids", 10763: "News", 10764: "Reality", 10765: "Sci-Fi & Fantasy",
            10766: "Soap", 10767: "Talk", 10768: "War & Politics"
        ]
        return (title.genre_ids ?? []).compactMap { names[$0] }.prefix(3).map { $0 }
    }

    @ViewBuilder
    private func recommendationResponseCard(_ title: TMDBTitle) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                AsyncImage(url: title.posterURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        RoundedRectangle(cornerRadius: 9).fill(palette.elevatedSurface)
                            .overlay(Image(systemName: "film").foregroundStyle(palette.secondaryText))
                    }
                }
                .frame(width: 92, height: 138)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 7) {
                    Text("\(title.displayTitle) (\(title.releaseYear))")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    if !title.rating.isEmpty {
                        Label(title.rating, systemImage: "star.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                    let genres = genreNames(for: title)
                    if !genres.isEmpty {
                        Text(genres.joined(separator: " · "))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                    }
                    Text(title.overview?.isEmpty == false ? title.overview! : "A popular pick selected from Elixor's recommendations.")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 7) {
                Button {
                    routedTitle = title
                    routeShouldPlay = true
                } label: {
                    Label("Watch Now", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.plain)
                Button {
                    myListStore.toggle(title)
                } label: {
                    Label(myListStore.contains(title) ? "Added" : "My List",
                          systemImage: myListStore.contains(title) ? "checkmark" : "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
                Button {
                    routedTitle = title
                    routeShouldPlay = false
                } label: {
                    Label("Details", systemImage: "info.circle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(palette.separator, lineWidth: 1))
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
            if let title = parts.first, !title.isEmpty {
                if parts.count >= 2, !parts[1].isEmpty { return "\(title) (\(parts[1]))" }
                return title
            }
        }
        // Recover only legacy conversations that predate explicit active-title state.
        // An initialized empty value is authoritative; never revive stale transcript titles.
        guard !activeTitleStateInitialized else { return nil }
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

    /// Parse character-credit questions; these are answered only from TMDB credits.
    private func parseCharacterQuestion(_ raw: String) -> (character: String, title: String?)? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!."))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.range(of: #"(?i)^who\s+play(?:s|ed)?\s+in\s+"#, options: .regularExpression) != nil { return nil }
        let pattern = #"(?i)^who\s+play(?:s|ed)?\s+(.+?)(?:\s+in\s+(.+?))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
              let characterRange = Range(match.range(at: 1), in: cleaned) else { return nil }
        let character = String(cleaned[characterRange]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let title = Range(match.range(at: 2), in: cleaned).map { String(cleaned[$0]).trimmingCharacters(in: .whitespacesAndNewlines) }
        return character.isEmpty ? nil : (character, title)
    }

    private func activeTMDBTitle() async throws -> TMDBTitle? {
        let parts = savedActiveTitle.components(separatedBy: "|")
        guard parts.count >= 3 else { return nil }
        let year = parts[1]
        let type = parts[2]
        guard
              !parts[0].isEmpty else { return nil }
        let results = try await TMDBService.shared.searchTitles(parts[0])
        return results.first {
            $0.displayTitle.localizedCaseInsensitiveCompare(parts[0]) == .orderedSame &&
            $0.releaseYear == year && $0.mediaType == type
        }
    }

    private func normalizedMatchText(_ raw: String) -> String {
        raw.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whole-phrase, case-insensitive match with letter/number boundaries so
    /// "Iron" alone cannot match an active "Iron Man" title.
    private func containsWholePhrase(_ phrase: String, in text: String) -> Bool {
        let cleaned = normalizedMatchText(phrase)
        guard !cleaned.isEmpty else { return false }
        let escaped = cleaned.split(separator: " ").map {
            NSRegularExpression.escapedPattern(for: String($0))
        }.joined(separator: #"\s+"#)
        let pattern = "(?i)(?<![\\p{L}\\p{N}])" + escaped + "(?![\\p{L}\\p{N}])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }

    /// Protect whole-word abbreviations (Dr., Mr., ...) without modifying
    /// ordinary words such as "best." or "dreams.".
    private func protectingAbbreviations(in text: String) -> String {
        let pattern = #"(?i)\b(Dr|Mr|Mrs|Ms|St|Jr|Sr)\.(?=\s|$|[,;:)\]"”’'])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1<DOT>")
    }

    /// A colon inside a title such as "Iron Man: The Movie (2010)" is kept
    /// intact. A colon that introduces a separate clause stays a boundary.
    private func protectingTitleColons(in text: String) -> String {
        let pattern = #"(?m)^([^.!?\n:]{1,60}):(\s+)([^.!?\n]*?\((?:19|20)\d{2}\)[.!?]*\s*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1<COLON>$2$3")
    }

    /// First sentence boundary: period/exclamation/question mark (optionally
    /// followed by a closing quote), newline, or a clause-separating colon.
    private func openingSentence(of text: String) -> String {
        var protected = protectingAbbreviations(in: text)
        protected = protectingTitleColons(in: protected)
        let boundaryPattern = #"(?:(?<=[.!?])["”’']?\s+)|\n+|:\s+"#
        let opening: String
        if let regex = try? NSRegularExpression(pattern: boundaryPattern),
           let first = regex.firstMatch(in: protected, range: NSRange(protected.startIndex..., in: protected)),
           let range = Range(first.range, in: protected) {
            opening = String(protected[..<range.upperBound])
        } else {
            opening = protected
        }
        return opening
            .replacingOccurrences(of: "<DOT>", with: ".")
            .replacingOccurrences(of: "<COLON>", with: ":")
    }

    /// Candidate titles in the text before a (YYYY) marker. Prefers the trailing
    /// capitalized phrase (for example "The Dark Knight" in "You should watch
    /// The Dark Knight (2008)") and falls back to shorter suffixes.
    private func titleCandidates(from prefix: String) -> [String] {
        let cleanedPrefix = prefix.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\"“”‘’'"))
        let words = cleanedPrefix.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
        let connectors: Set<String> = ["of", "the", "a", "an", "and", "in", "on", "to", "for", "at", "by", "with", "from", "vs", "de", "la", "le", "el"]
        var accepted: [String] = []
        var sawCapitalized = false
        for word in words.reversed() {
            let wordString = String(word)
            let stripped = wordString.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”‘’'()[].,;:!?"))
            guard let first = stripped.first else { break }
            let lower = stripped.lowercased()
            let isCapitalized = first.isUppercase || first.isNumber
            if isCapitalized || connectors.contains(lower) {
                accepted.insert(wordString, at: 0)
                if isCapitalized { sawCapitalized = true }
            } else {
                break
            }
        }
        let leadingSeparators: Set<String> = ["and", "or", "vs"]
        while let first = accepted.first {
            let stripped = first.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”‘’'()[].,;:!?")).lowercased()
            if leadingSeparators.contains(stripped) { accepted.removeFirst() } else { break }
        }
        while let last = accepted.last {
            let stripped = last.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”‘’'()[].,;:!?")).lowercased()
            if connectors.contains(stripped) { accepted.removeLast() } else { break }
        }
        var candidates: [String] = []
        if sawCapitalized, !accepted.isEmpty {
            candidates.append(accepted.joined(separator: " "))
            let firstWord = accepted[0].trimmingCharacters(in: CharacterSet(charactersIn: "\"“”‘’'()[].,;:!?")).lowercased()
            if ["the", "a", "an"].contains(firstWord), accepted.count > 1 {
                candidates.append(accepted.dropFirst().joined(separator: " "))
            }
            if accepted.count > 2 {
                for start in 1..<accepted.count {
                    let suffixPhrase = accepted.dropFirst(start).joined(separator: " ")
                    let firstToken = accepted[start].trimmingCharacters(in: CharacterSet(charactersIn: "\"“”‘’'()[].,;:!?")).lowercased()
                    if ["the", "a", "an"].contains(firstToken) || start == 1 {
                        candidates.append(suffixPhrase)
                    }
                }
            }
        }
        if !cleanedPrefix.isEmpty {
            let suffix = words.suffix(5).joined(separator: " ")
            if !suffix.isEmpty { candidates.append(suffix) }
            if cleanedPrefix.caseInsensitiveCompare(suffix) != .orderedSame {
                candidates.append(cleanedPrefix)
            }
        }
        var unique: [String] = []
        for candidate in candidates {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            if !trimmed.isEmpty, !unique.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                unique.append(trimmed)
            }
        }
        return unique
    }

    /// Preserve the current subject across ordinary replies. Only adopt a title
    /// when it appears in the opening sentence; later recommendations must not
    /// silently replace the subject being discussed.
    @MainActor private func syncActiveTitle(from response: String) async {
        var plain = response.replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "`", with: "")
        activeTitleStateInitialized = true

        // Strip Markdown list prefixes before finding the first real sentence.
        plain = plain.replacingOccurrences(
            of: #"(?m)^\s*(?:[-*+]\s+|\d+[.)]\s+)"#,
            with: "",
            options: .regularExpression
        )
        let opening = openingSentence(of: plain)

        // If the active title is named in the opening sentence (with or without
        // a year), keep it as the subject instead of adopting an incidental
        // recommendation.
        let activeParts = savedActiveTitle.components(separatedBy: "|")
        if activeParts.count >= 3, !activeParts[0].isEmpty,
           containsWholePhrase(activeParts[0], in: opening) {
            return
        }

        // Handle natural factual phrasing such as "Iron Man, released in 2008".
        // The title is not necessarily immediately before the year, so the generic
        // capitalized-title parser below can otherwise miss it.
        let releasePhrase = #"(?i)\b(?:is|was)\s+(.+?),?\s+released\s+in\s+((?:19|20)\d{2})\b"#
        if let regex = try? NSRegularExpression(pattern: releasePhrase),
           let match = regex.firstMatch(in: opening, range: NSRange(opening.startIndex..., in: opening)),
           let titleRange = Range(match.range(at: 1), in: opening),
           let yearRange = Range(match.range(at: 2), in: opening) {
            let query = String(opening[titleRange]).trimmingCharacters(in: CharacterSet(charactersIn: " \"“”‘’'.,:;"))
            let year = String(opening[yearRange])
            let results = (try? await TMDBService.shared.searchTitles(query)) ?? []
            if let exact = results.first(where: {
                $0.displayTitle.localizedCaseInsensitiveCompare(query) == .orderedSame && $0.releaseYear == year
            }) {
                savedActiveTitle = "\(exact.displayTitle)|\(exact.releaseYear)|\(exact.mediaType)"
                return
            }
        }

        let yearPattern = #"\(((?:19|20)\d{2})\)"#
        guard let yearRegex = try? NSRegularExpression(pattern: yearPattern) else { return }
        let yearMatches = yearRegex.matches(in: opening, range: NSRange(opening.startIndex..., in: opening))
        guard !yearMatches.isEmpty else { return }

        var resolvedInMentionOrder: [TMDBTitle] = []
        var previousUpper = opening.startIndex
        for yearMatch in yearMatches {
            guard let yearRange = Range(yearMatch.range(at: 1), in: opening),
                  let fullRange = Range(yearMatch.range, in: opening) else { continue }
            let year = String(opening[yearRange])
            let prefixStart = min(previousUpper, fullRange.lowerBound)
            let prefix = String(opening[prefixStart..<fullRange.lowerBound])
            previousUpper = fullRange.upperBound
            for title in titleCandidates(from: prefix) {
                let results = (try? await TMDBService.shared.searchTitles(title)) ?? []
                let exact = results.filter {
                    $0.displayTitle.localizedCaseInsensitiveCompare(title) == .orderedSame &&
                    $0.releaseYear == year
                }
                guard !exact.isEmpty else { continue }
                for item in exact where !resolvedInMentionOrder.contains(where: { $0.id == item.id && $0.mediaType == item.mediaType }) {
                    resolvedInMentionOrder.append(item)
                }
                break
            }
        }

        if let first = resolvedInMentionOrder.first {
            savedActiveTitle = "\(first.displayTitle)|\(first.releaseYear)|\(first.mediaType)"
        }
    }

    /// Route cast questions to TMDB rather than asking the small local model
    /// to recall factual credits. Supports both explicit titles and follow-ups.
    private func parseCastRequest(_ raw: String) -> (title: String?, full: Bool)? {
        let cleaned = raw.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!."))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"(?i)^who\s+are\s+the\s+(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten)\s+main\s+cast\s+members\s+in\s+(.+?)[?!.]*$"#,
            #"(?i)^(?:who(?:['’]?s| is)\s+(?:in|the cast of)|what(?:['’]?s| is)\s+(?:the\s+)?(?:full\s+)?cast (?:of|in)|what(?:['’]?s| is)\s+(?:the\s+)?(?:main\s+)?cast in|(?:show|list)\s+(?:me\s+)?(?:the\s+)?(?:full\s+)?cast of|(?:the\s+)?(?:full\s+)?cast of|cast for|actors? in|who stars in)\s+(.+?)[?!.]*$"#,
            #"(?i)^who\s+play(?:s|ed)?\s+in\s+(.+?)[?!.]*$"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)), let range = Range(match.range(at: 1), in: cleaned) else { continue }
            let title = String(cleaned[range]).trimmingCharacters(in: .whitespacesAndNewlines)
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
            "what about the main cast", "what about the cast",
            "what is the main cast", "what's the main cast",
            "what is the cast", "what's the cast",
            "who is the main cast", "who's the main cast"
        ]
        if full.contains(normalized) { return (lastDiscussedMovieTitle(), true) }
        if main.contains(normalized) { return (lastDiscussedMovieTitle(), false) }
        return nil
    }

    private func parseYearClarification(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!.,"))
            .lowercased()
        let pattern = #"^(?:(?:the|a|it'?s|it is|i mean|maybe|just)\s+)*((?:19|20)\d{2})(?:\s+(?:one|version|movie|film|show|series|tv|tv show|edition|adaptation))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
              let range = Range(match.range(at: 1), in: cleaned) else { return nil }
        return String(cleaned[range])
    }

    private func isNewestClarification(_ raw: String) -> Bool {
        let value = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!.,"))
        return ["newest", "the newest", "newest one", "the newest one", "latest",
                "the latest", "latest one", "the latest one", "most recent",
                "the most recent", "newest version", "latest version"].contains(value)
    }

    private func isClarificationCancellation(_ raw: String) -> Bool {
        let cleaned = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!.,"))
        let cancels: Set<String> = ["never mind", "nevermind", "cancel", "forget it", "nvm", "no", "no thanks", "nothing", "skip it", "stop"]
        return cancels.contains(cleaned)
    }

    /// A generic recommendation request asks for an open-ended pick. If the
    /// message names a specific title (active title, "(YYYY)" title, or
    /// "after/like <Name>"), keep the existing subject context instead.
    private func isRecommendationRequest(_ raw: String) -> Bool {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!.,"))
            .lowercased()
        if cleaned == "what do you recommend" || cleaned == "what would you recommend" ||
            cleaned.contains("what do you recommend") || cleaned.contains("recommend something") ||
            cleaned.contains("what should i watch") || cleaned.contains("what should we watch") ||
            (cleaned.contains("to watch") && !ElixorIntelligence.recommendationGenreIDs(in: raw, mediaType: "movie").isEmpty) ||
            cleaned.contains("surprise me") || cleaned.contains("list of movies") ||
            cleaned.contains("list of films") || cleaned.contains("list of shows") ||
            cleaned.contains("movies to try") || cleaned.contains("films to try") ||
            cleaned.contains("what movie should i watch") || cleaned.contains("what show should i watch") ||
            cleaned.contains("what film should i watch") || cleaned.contains("what should i watch tonight") ||
            cleaned.contains("what should we watch") { return true }
        if hasRecommendationContext {
            let followUps: Set<String> = ["another", "another one", "something else", "anything else", "any",
                "a different movie", "different movie", "another movie", "another film", "different film",
                "another show", "different show", "what about a different movie", "what about another movie",
                "give me a different one", "try another"]
            if followUps.contains(cleaned) ||
                cleaned.range(of: #"(?i)^(?:what about |how about )?(?:a |another )?(?:different|another) (?:movie|film|show|series|one)$"#, options: .regularExpression) != nil {
                return true
            }
        }
        let pattern = #"(?i)\b(?:(?:give me|got any|any|do you have any|need|want|looking for)?\s*(?:a |some |any )?(?:movie |film |show |series |something )?recommendations?\b|recommend\s+(?:me\s+)?(?:a|an|some|something|anything)\b|recommend\s+(?:me\s+)?(?:a|an|some|any)?\s*(?:movie|film|show|series|title)\b|suggest\s+(?:me\s+)?(?:a|an|some|something|anything)\b|suggest\s+(?:me\s+)?(?:a|an|some|any)?\s*(?:movie|film|show|series|title)\b|suggestions?\b|pick\s+(?:me\s+)?(?:a|an|something|one)\b|pick\s+(?:me\s+)?(?:a|an|some)?\s*(?:movie|film|show|series)\s+for me\b|what should (?:i|we) watch\b|what(?:'s|’s| is)\s+a\s+good\s+(?:movie|film|show|series)\s+to\s+watch\b|help me (?:pick|choose|find)\b|(?:something|anything)\s+to watch\b)\b"#
        return raw.range(of: pattern, options: .regularExpression) != nil
    }

    private func referencesSpecificTitle(_ raw: String) -> Bool {
        let activeParts = savedActiveTitle.components(separatedBy: "|")
        if activeParts.count >= 3, !activeParts[0].isEmpty, containsWholePhrase(activeParts[0], in: raw) {
            return true
        }
        if raw.range(of: #"\(\s*(?:19|20)\d{2}\s*\)"#, options: .regularExpression) != nil { return true }
        if raw.range(of: #"(?i)\b(?:after|before|besides|instead of|other than|similar to|like)\s+(?:\"|“)?[A-Z]"#, options: .regularExpression) != nil { return true }
        return false
    }

    private func formattedCharacterAnswer(title: TMDBTitle, character: String, cast: [TMDBCastMember]) -> String {
        let needle = character.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let matches = cast.filter { member in
            (member.character ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).contains(needle)
        }
        if matches.isEmpty {
            return "TMDB doesn't list a cast member playing \(character) in \(title.displayTitle) (\(title.releaseYear))."
        }
        return "**\(title.displayTitle) (\(title.releaseYear))**\n\n" + matches.prefix(5).map { "- **\($0.name)** as \($0.character ?? character)" }.joined(separator: "\n") + "\n\n*Cast data: TMDB.*"
    }

    private func requestedCastCount(_ raw: String) -> Int? {
        let pattern = #"(?i)\b(?:the\s+)?(\d+|one|two|three|four|five|six|seven|eight|nine|ten)\s+main\s+cast\s+members\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let range = Range(match.range(at: 1), in: raw) else { return nil }
        let token = String(raw[range]).lowercased()
        if let number = Int(token) { return min(max(number, 1), 20) }
        return ["one":1,"two":2,"three":3,"four":4,"five":5,"six":6,"seven":7,"eight":8,"nine":9,"ten":10][token]
    }

    private func formattedCastAnswer(title: TMDBTitle, cast: [TMDBCastMember], full: Bool, count: Int? = nil) -> String {
        let displayedCast = full ? cast : Array(cast.prefix(count ?? 12))
        let names = displayedCast.map { member in
            if let character = member.character, !character.isEmpty {
                return "- **\(member.name)** — \(character)"
            }
            return "- **\(member.name)**"
        }.joined(separator: "\n")
        let heading = full ? "Full cast" : "Main cast"
        let note = full ? "" : "\n\nShowing the first \(displayedCast.count) billed cast members. Ask for “full cast” to see everyone TMDB returns."
        return "**\(title.displayTitle) (\(title.releaseYear)) — \(heading)**\n\n\(names)\(note)\n\n_Source: TMDB._"
    }

    private func parseDirectorRequest(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!.,"))
        let patterns = [
            #"(?i)^who\s+directed\s+(.+)$"#,
            #"(?i)^who\s+is\s+the\s+director\s+of\s+(.+)$"#,
            #"(?i)^director\s+of\s+(.+)$"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
                  let range = Range(match.range(at: 1), in: cleaned) else { continue }
            return String(cleaned[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private func parseComparisonRequest(_ raw: String) -> [String]? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"(?i)^do\s+you\s+recommend\s+(.+?)[?!]*$"#,
            #"(?i)^compare\s+(.+?)[?!]*$"#,
            #"(?i)^which\s+(?:is\s+)?better[,]?\s+(.+?)[?!]*$"#
        ]
        var payload: String?
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
                  let range = Range(match.range(at: 1), in: cleaned) else { continue }
            payload = String(cleaned[range]); break
        }
        guard let payload else { return nil }
        let parts = payload.replacingOccurrences(of: #"(?i)\s+or\s+"#, with: "|", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s+and\s+"#, with: "|", options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: ",|"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }
            .filter { !$0.isEmpty }
        return parts.count >= 2 ? Array(parts.prefix(4)) : nil
    }

    /// Synopsis questions are answered from TMDB's verified overview rather
    /// than delegated to free-form model generation.
    private func parseSynopsisRequest(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"(?i)^what\s+is\s+(?:the\s+)?(?:(?:movie|film|show|series)\s+)?(.+?)\s+about[?!.,]*$"#,
            #"(?i)^what's\s+(?:the\s+)?(?:(?:movie|film|show|series)\s+)?(.+?)\s+about[?!.,]*$"#,
            #"(?i)^what\s+is\s+the\s+(?:plot|story)\s+of\s+(.+?)[?!.,]*$"#,
            #"(?i)^give\s+me\s+(?:a\s+)?(?:synopsis|summary)\s+of\s+(.+?)[?!.,]*$"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
                  let range = Range(match.range(at: 1), in: cleaned) else { continue }
            let query = String(cleaned[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            return query.isEmpty ? nil : query
        }
        return nil
    }

    private func explicitTitleFollowUp(in raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!.,"))
        let patterns = [
            #"(?i)^(?:what\s+about|how\s+about|tell\s+me\s+about|let's\s+talk\s+about)\s+(.+)$"#,
            #"(?i)^is\s+(.+?)\s+worth\s+(?:watching|the\s+watch)$"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
                  let range = Range(match.range(at: 1), in: cleaned) else { continue }
            var query = String(cleaned[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            query = query.replacingOccurrences(of: #"(?i)\s+(?:without\s+spoilers?|without\s+spoiling(?:\s+it)?|spoiler[- ]free(?:\s+overview)?)$"#, with: "", options: .regularExpression)
            query = query.replacingOccurrences(of: #"(?i)^(?:the\s+)?(?:movie|film|show|series)\s+"#, with: "", options: .regularExpression)
            return query.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private func resolveExactTitle(_ query: String) async throws -> TMDBTitle? {
        let results = try await TMDBService.shared.searchTitles(query)
        let normalized = normalizedMatchText(query)
        let exact = results.filter { normalizedMatchText($0.displayTitle) == normalized }
        if exact.count == 1 { return exact[0] }
        // Never silently select a remake, reboot, or same-name TV series.
        // Callers must ask for the year/version when TMDB returns ambiguity.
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

        // Resolve a pending year/version clarification before any other route.
        // Any other input means the user moved on, so the pending state is dropped.
        if let pending = loadPendingCastClarification() {
            if isClarificationCancellation(value) {
                clearPendingCastClarification()
                let answer = "Okay, I cancelled that lookup."
                messages.append((answer, false)); appendTranscript("G:", answer)
                prompt = ""
                return
            }
            if let year = parseYearClarification(value) ?? (isNewestClarification(value) ? "newest" : nil) {
                clearPendingCastClarification()
                messages.append((year == "newest"
                    ? "Finding the newest version of \(pending.title)…"
                    : "Checking verified credits for \(pending.title) (\(year))…", false))
                let responseIndex = messages.count - 1
                prompt = ""
                isGenerating = true
                Task { @MainActor in
                    defer { isGenerating = false }
                    do {
                        let results = try await TMDBService.shared.searchTitles(pending.title)
                        let normalizedTitle = pending.title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        let exact = results.filter {
                            $0.displayTitle.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                                .trimmingCharacters(in: .whitespacesAndNewlines) == normalizedTitle &&
                            (year == "newest" || $0.releaseYear == year)
                        }
                        let selected = year == "newest"
                            ? exact.sorted {
                                if $0.releaseYear != $1.releaseYear { return $0.releaseYear > $1.releaseYear }
                                return ($0.popularity ?? 0) > ($1.popularity ?? 0)
                            }.first
                            : exact.first
                        guard let match = selected else {
                            let answer = year == "newest"
                                ? "I couldn't find a version of “\(pending.title)” in TMDB."
                                : "I couldn't find “\(pending.title)” (\(year)) in TMDB. Check the year and try again."
                            messages[responseIndex] = (answer, false); appendTranscript("G:", answer)
                            return
                        }
                        savedActiveTitle = "\(match.displayTitle)|\(match.releaseYear)|\(match.mediaType)"
                        activeTitleStateInitialized = true
                        let cast = try await TMDBService.shared.fetchCast(for: match)
                        let answer: String
                        if let character = pending.character {
                            answer = formattedCharacterAnswer(title: match, character: character, cast: cast)
                        } else {
                            guard !cast.isEmpty else {
                                let emptyAnswer = "I found \(match.displayTitle) (\(match.releaseYear)), but TMDB didn't return cast credits."
                                messages[responseIndex] = (emptyAnswer, false); appendTranscript("G:", emptyAnswer)
                                return
                            }
                            answer = formattedCastAnswer(title: match, cast: cast, full: pending.full)
                            castCardPayloads[responseIndex] = GuideCastCardPayload(title: match, cast: cast, showsFullCast: pending.full)
                        }
                        messages[responseIndex] = (answer, false); appendTranscript("G:", answer)
                        model.recordVerifiedTurn(user: value, assistant: answer)
                    } catch {
                        let answer = "I couldn't retrieve verified cast credits for \(pending.title) (\(year)) right now. Please try again. (\(error.localizedDescription))"
                        messages[responseIndex] = (answer, false); appendTranscript("G:", answer)
                    }
                }
                return
            }
            clearPendingCastClarification()
        }

        // Open-ended recommendations are selected from verified TMDB results
        // and viewing history instead of asking Gemma to summarize the watchlist.
        if isRecommendationRequest(value) && !referencesSpecificTitle(value) {
            messages.append(("Finding a recommendation for you…", false))
            let responseIndex = messages.count - 1
            // Keep the first displayed recommendation as the active conversational
            // title so follow-ups such as "What's the cast?" resolve to this pick.
            prompt = ""
            isGenerating = true
            Task { @MainActor in
                defer { isGenerating = false }
                do {
                    // Gemma performs general-purpose intent extraction: no hard-coded franchise
                    // allowlist. Its output is treated as untrusted until decoded and validated.
                    let extractionPrompt = """
                    Extract the user's movie/TV recommendation request into ONLY one JSON object.
                    Schema (mediaType must be JSON null, "movie", or "tv"; never the string "null"):
                    {"mediaType":null,"franchise":null,"subject":"named entity or null","genres":[],"year":null,"count":1,"unsupportedConstraints":[]}
                    Understand arbitrary franchises, anime, characters, studios, moods, compound genres,
                    release periods, languages, awards, and conversational phrasing. Preserve every
                    requested constraint. Use canonical genre names such as Horror, Comedy, Thriller,
                    Action, Animation, Documentary, Romance, Mystery, Science Fiction, Family, Crime,
                    Fantasy, Drama, History, Music, War, Western, Adventure.
                    Do not invent metadata. Put constraints that cannot be verified from TMDB title
                    metadata (for example Oscar nominations/wins) in unsupportedConstraints.
                    Return JSON only. User request: \(value)
                    """
                    let extractedIntent: ElixorRecommendationIntent
                    do {
                        let rawIntent = try await model.generateResponse(to: extractionPrompt)
                        extractedIntent = ElixorRecommendationIntent.decode(from: rawIntent)
                            ?? ElixorRecommendationIntent.fallback(for: value)
                    } catch {
                        extractedIntent = ElixorRecommendationIntent.fallback(for: value)
                    }
                    // Always reconcile model output with deterministic signals in
                    // the original request. An incomplete JSON extraction must not
                    // turn a clear genre such as romance into an empty title search.
                    let intent = extractedIntent.incorporatingRequestSignals(value)
                    if !intent.unsupportedConstraints.isEmpty {
                        let constraints = intent.unsupportedConstraints.joined(separator: ", ")
                        let answer = "I understand what you're looking for, but I can't verify \(constraints) with the metadata currently connected to Elixor. I don't want to recommend something and pretend it meets that requirement."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    let targetMedia = intent.mediaType ?? "movie"
                    var candidatePool: [TMDBTitle] = []
                    var hasRequiredSource = false
                    if let query = intent.franchise ?? intent.subject, !query.isEmpty {
                        let matches = try await TMDBService.shared.searchTitles(query)
                        candidatePool = matches.filter { intent.mediaType == nil || $0.mediaType == intent.mediaType }
                        hasRequiredSource = !candidatePool.isEmpty
                    }
                    if !intent.genreIDs.isEmpty {
                        let pages = try await withThrowingTaskGroup(of: [TMDBTitle].self) { group in
                            for genreID in intent.genreIDs {
                                group.addTask {
                                    try await TMDBService.shared.fetchByGenrePage(
                                        genreID, mediaType: targetMedia, page: 1
                                    ).results
                                }
                            }
                            var results: [[TMDBTitle]] = []
                            for try await page in group { results.append(page) }
                            return results
                        }
                        if let first = pages.first {
                            let commonIDs = pages.dropFirst().reduce(
                                Set(first.map { "\($0.mediaType):\($0.id)" })
                            ) { current, page in
                                current.intersection(Set(page.map { "\($0.mediaType):\($0.id)" }))
                            }
                            let genreMatches = first.filter { title in
                                commonIDs.contains("\(title.mediaType):\(title.id)") &&
                                intent.genreIDs.allSatisfy { genreID in
                                    (title.genre_ids ?? []).contains(genreID)
                                }
                            }
                            if hasRequiredSource {
                                let genreIDs = Set(genreMatches.map { "\($0.mediaType):\($0.id)" })
                                candidatePool = candidatePool.filter {
                                    genreIDs.contains("\($0.mediaType):\($0.id)")
                                }
                            } else {
                                candidatePool = genreMatches
                            }
                            // A genre-only request (e.g. "recommend a romantic movie")
                            // is a valid source when TMDB returns matching titles. The
                            // previous flag was only set by title search, so valid genre
                            // results were discarded by the verification guard below.
                            hasRequiredSource = !candidatePool.isEmpty
                        }
                    }
                    if !hasRequiredSource && intent.franchise == nil && intent.subject == nil {
                        candidatePool = try await TMDBService.shared.fetchTrending()
                            .filter { intent.mediaType == nil || $0.mediaType == intent.mediaType }
                        // Trending is a verified fallback for open-ended prompts.
                        hasRequiredSource = !candidatePool.isEmpty
                    }
                    if let year = intent.year {
                        candidatePool = candidatePool.filter { Int($0.releaseYear) == year }
                    }
                    // A named universe/topic plus genres is an intersection, never a
                    // loose union. If metadata cannot verify it, do not silently relax it.
                    guard hasRequiredSource else {
                        let answer = "I couldn't verify enough matching titles for that exact request. Try rephrasing it or loosening one requirement."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    let eligible = candidatePool.filter {
                        $0.poster_path != nil &&
                        !recommendedTitleKeys.contains("\($0.mediaType)-\($0.id)") &&
                        lastRecommendationKey != "\($0.mediaType)-\($0.id)"
                    }
                    let ranked = ElixorIntelligence.rank(
                        candidates: eligible,
                        history: history.recentlyWatched,
                        weight: { history.recommendationWeight(for: $0) },
                        limit: 8
                    )
                    let selections = Array(ranked.prefix(intent.count))
                    guard !selections.isEmpty else {
                        let answer = "I couldn't find a good recommendation right now. Try again in a moment."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    let wantsList = intent.count > 1 || history.recentlyWatched.isEmpty
                    let pick = selections[0]
                    savedActiveTitle = "\(pick.displayTitle)|\(pick.releaseYear)|\(pick.mediaType)"
                    activeTitleStateInitialized = true
                    for title in selections {
                        recommendedTitleKeys.insert("\(title.mediaType)-\(title.id)")
                    }
                    lastRecommendationKey = "\(pick.mediaType)-\(pick.id)"
                    hasRecommendationContext = true
                    let reason = !intent.genres.isEmpty
                        ? "Matched to the genres you asked for."
                        : intent.franchise != nil
                            ? "Matched to the universe you requested."
                            : history.recentlyWatched.isEmpty
                                ? "A popular pick to get you started."
                                : "Selected to fit the kinds of titles you've watched."
                    let answer: String
                    if wantsList {
                        let rows = selections.enumerated().map { index, title in
                            let rating = (title.vote_average ?? 0) > 0
                                ? " · ★ " + String(format: "%.1f", title.vote_average!)
                                : ""
                            return "\(index + 1). **\(title.displayTitle) (\(title.releaseYear))**\(rating)"
                        }.joined(separator: "\n")
                        answer = "Here are a few to try:\n\n\(rows)\n\n\(reason)"
                    } else {
                        let rating = (pick.vote_average ?? 0) > 0
                            ? " · TMDB ★ " + String(format: "%.1f/10", pick.vote_average!)
                            : ""
                        answer = "Try **\(pick.displayTitle) (\(pick.releaseYear))**. \(reason)\(rating)"
                    }
                    recommendationCardPayloads[responseIndex] = selections
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                    model.recordVerifiedTurn(user: value, assistant: answer)
                } catch {
                    let answer = "I couldn't load recommendations right now. Please try again."
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                }
            }
            return
        }

        if let directorTitle = parseDirectorRequest(value) {
            messages.append(("Checking verified director credits…", false))
            let responseIndex = messages.count - 1
            prompt = ""; isGenerating = true
            Task { @MainActor in
                defer { isGenerating = false }
                do {
                    let title = try await resolveExactTitle(directorTitle)
                    guard let title else {
                        let answer = "I couldn't find an exact TMDB match for **\(directorTitle)**. Could you include the release year?"
                        messages[responseIndex] = (answer, false); appendTranscript("G:", answer); return
                    }
                    let directors = try await TMDBService.shared.fetchDirectors(for: title)
                    let answer = directors.isEmpty
                        ? "TMDB doesn't currently list director credits for **\(title.displayTitle) (\(title.releaseYear))**."
                        : "**\(title.displayTitle) (\(title.releaseYear))** was directed by **\(directors.joined(separator: ", "))**.\n\n_Source: TMDB._"
                    savedActiveTitle = "\(title.displayTitle)|\(title.releaseYear)|\(title.mediaType)"
                    activeTitleStateInitialized = true
                    messages[responseIndex] = (answer, false); appendTranscript("G:", answer)
                    model.recordVerifiedTurn(user: value, assistant: answer)
                } catch {
                    let answer = "I couldn't retrieve verified director credits right now. Please try again."
                    messages[responseIndex] = (answer, false); appendTranscript("G:", answer)
                }
            }
            return
        }

        if let comparisonTitles = parseComparisonRequest(value) {
            messages.append(("Comparing the titles…", false))
            let responseIndex = messages.count - 1
            prompt = ""; isGenerating = true
            Task { @MainActor in
                defer { isGenerating = false }
                do {
                    var resolved: [TMDBTitle] = []
                    for query in comparisonTitles {
                        if let title = try await resolveExactTitle(query) { resolved.append(title) }
                    }
                    guard resolved.count == comparisonTitles.count else {
                        let answer = "I couldn't confidently match every title. Try including release years so I compare the right versions."
                        messages[responseIndex] = (answer, false); appendTranscript("G:", answer); return
                    }
                    let ranked = resolved.sorted {
                        let left = $0.vote_average ?? 0, right = $1.vote_average ?? 0
                        if left != right { return left > right }
                        return ($0.popularity ?? 0) > ($1.popularity ?? 0)
                    }
                    let lines = ranked.map { title in
                        let rating = (title.vote_average ?? 0) > 0 ? String(format: " · TMDB %.1f/10", title.vote_average!) : ""
                        return "**\(title.displayTitle) (\(title.releaseYear))**\(rating)"
                    }.joined(separator: "\n")
                    let winner = ranked[0]
                    let answer = "I'd pick **\(winner.displayTitle)** from these based on the strongest TMDB audience rating.\n\n\(lines)"
                    messages[responseIndex] = (answer, false); appendTranscript("G:", answer)
                    savedActiveTitle = "\(winner.displayTitle)|\(winner.releaseYear)|\(winner.mediaType)"
                    activeTitleStateInitialized = true
                    model.recordVerifiedTurn(user: value, assistant: answer)
                } catch {
                    let answer = "I couldn't compare those titles right now. Please try again."
                    messages[responseIndex] = (answer, false); appendTranscript("G:", answer)
                }
            }
            return
        }

        if let characterRequest = parseCharacterQuestion(value) {
            let responseIndex = messages.count
            messages.append(("Checking verified character credits…", false))
            prompt = ""
            isGenerating = true
            Task { @MainActor in
                defer { isGenerating = false }
                do {
                    let title: TMDBTitle?
                    if let explicitTitle = characterRequest.title {
                        let yearRegex = try? NSRegularExpression(pattern: #"\s*\(((?:19|20)\d{2})\)\s*$"#)
                        let explicitRange = NSRange(explicitTitle.startIndex..., in: explicitTitle)
                        let yearMatch = yearRegex?.firstMatch(in: explicitTitle, range: explicitRange)
                        let requestedYear = yearMatch.flatMap { Range($0.range(at: 1), in: explicitTitle).map { String(explicitTitle[$0]) } }
                        let queryTitle: String
                        if let yearMatch, let range = Range(yearMatch.range, in: explicitTitle) {
                            queryTitle = String(explicitTitle[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                        } else { queryTitle = explicitTitle }
                        let results = try await TMDBService.shared.searchTitles(queryTitle)
                        let storedIdentity = savedActiveTitle.components(separatedBy: "|")
                        let matchesStoredTitle = storedIdentity.count >= 3 &&
                            storedIdentity[0].localizedCaseInsensitiveCompare(queryTitle) == .orderedSame
                        let storedYear = matchesStoredTitle ? storedIdentity[1] : nil
                        let yearConflictsWithStored = requestedYear != nil && storedYear != nil && requestedYear != storedYear
                        let preferredYear = requestedYear ?? storedYear
                        let preferredType = (matchesStoredTitle && !yearConflictsWithStored) ? storedIdentity[2] : nil
                        let exact = results.filter {
                            $0.displayTitle.localizedCaseInsensitiveCompare(queryTitle) == .orderedSame &&
                            (preferredYear == nil || $0.releaseYear == preferredYear) &&
                            (preferredType == nil || $0.mediaType == preferredType)
                        }
                        guard exact.count == 1, let only = exact.first else {
                            if exact.count > 1 {
                                savePendingCastClarification(PendingCastClarification(title: queryTitle, full: false, character: characterRequest.character))
                            }
                            let answer = exact.isEmpty
                                ? "I couldn't find an exact match for \(queryTitle) in TMDB. Check the title and year."
                                : "I found more than one version of \(queryTitle). Which year or version do you mean?"
                            messages[responseIndex] = (answer, false); appendTranscript("G:", answer); return
                        }
                        title = only
                    } else {
                        title = try await activeTMDBTitle()
                    }
                    guard let title else {
                        let answer = "Which movie or show are you asking about? I need the title to verify that character's actor."
                        messages[responseIndex] = (answer, false); appendTranscript("G:", answer); return
                    }
                    savedActiveTitle = "\(title.displayTitle)|\(title.releaseYear)|\(title.mediaType)"
                    activeTitleStateInitialized = true
                    let cast = try await TMDBService.shared.fetchCast(for: title)
                    let answer = formattedCharacterAnswer(title: title, character: characterRequest.character, cast: cast)
                    messages[responseIndex] = (answer, false); appendTranscript("G:", answer)
                    model.recordVerifiedTurn(user: value, assistant: answer)
                } catch {
                    let answer = "I couldn't retrieve verified character credits right now: \(error.localizedDescription)"
                    messages[responseIndex] = (answer, false); appendTranscript("G:", answer)
                }
            }
            return
        }

        if let castRequest = parseCastRequest(value) {
            let castTitle = castRequest.title ?? lastDiscussedMovieTitle() ?? ""
            guard !castTitle.isEmpty else {
                let answer = "Which movie or show should I look up? I need a title to verify the cast."
                messages.append((answer, false)); appendTranscript("G:", answer)
                prompt = ""
                return
            }
            messages.append(("Checking verified cast credits for \(castTitle)…", false))
            let responseIndex = messages.count - 1
            prompt = ""
            isGenerating = true
            Task { @MainActor in
                defer { isGenerating = false }
                do {
                    let yearRegex = try? NSRegularExpression(pattern: #"\s*\(((?:19|20)\d{2})\)\s*$"#)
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
                    let sameActiveTitle = stored.count >= 3 && !stored[0].isEmpty &&
                        queryTitle.localizedCaseInsensitiveCompare(stored[0]) == .orderedSame
                    let storedYear = sameActiveTitle ? stored[1] : nil
                    let storedType = sameActiveTitle ? stored[2] : nil
                    let yearConflictsWithStored = requestedYear != nil && storedYear != nil && requestedYear != storedYear
                    let preferredYear = requestedYear ?? storedYear
                    let preferredType = yearConflictsWithStored ? nil : storedType
                    let exactMatches = results.filter {
                        $0.displayTitle.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) == normalized
                    }
                    let identityMatches = exactMatches.filter { item in
                        (preferredYear == nil || item.releaseYear == preferredYear) &&
                        (preferredType == nil || item.mediaType == preferredType)
                    }
                    guard identityMatches.count == 1, let match = identityMatches.first else {
                        if identityMatches.count > 1 {
                            savePendingCastClarification(PendingCastClarification(title: queryTitle, full: castRequest.full, character: nil))
                            let answer = "I found more than one exact match for “\(queryTitle)”. Which year or version do you mean?"
                            messages[responseIndex] = (answer, false)
                            appendTranscript("G:", answer)
                            return
                        }
                        let answer = "I couldn't find an exact movie or TV match for “\(castTitle)” in TMDB. Try the title with its year, for example “Iron Man (2008)”."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    savedActiveTitle = "\(match.displayTitle)|\(match.releaseYear)|\(match.mediaType)"
                    activeTitleStateInitialized = true
                    let cast = try await TMDBService.shared.fetchCast(for: match)
                    guard !cast.isEmpty else {
                        let answer = "I found \(match.displayTitle) (\(match.releaseYear)), but TMDB didn't return cast credits."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    let answer = formattedCastAnswer(title: match, cast: cast, full: castRequest.full, count: requestedCastCount(value))
                    castCardPayloads[responseIndex] = GuideCastCardPayload(title: match, cast: cast, showsFullCast: castRequest.full)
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

        // When Guide asks for a missing title (for example, after "What is the main cast?"),
        // interpret the user's next bare title as the clarification, not as a prompt for Gemma.
        let previousAssistantMessage = messages.last(where: { !$0.1 })?.0.lowercased() ?? ""
        let isAnsweringTitleClarification =
            previousAssistantMessage.contains("specify which movie") ||
            previousAssistantMessage.contains("which movie or tv show") ||
            previousAssistantMessage.contains("which movie or show") ||
            previousAssistantMessage.contains("need a title to verify") ||
            previousAssistantMessage.contains("which movie or show are you asking about")
        if isAnsweringTitleClarification,
           !value.isEmpty,
           value.range(of: #"(?i)^(?:play|watch|open|find|show me)\\b"#, options: .regularExpression) == nil {
            messages.append(("Checking \\(value) in TMDB…", false))
            let responseIndex = messages.count - 1
            prompt = ""
            isGenerating = true
            Task { @MainActor in
                defer { isGenerating = false }
                do {
                    guard let title = try await resolveExactTitle(value) else {
                        let answer = "I couldn't verify an exact TMDB match for \\(value). Please include its release year."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    savedActiveTitle = "\\(title.displayTitle)|\\(title.releaseYear)|\\(title.mediaType)"
                    activeTitleStateInitialized = true
                    let answer = "Got it — **\\(title.displayTitle) (\\(title.releaseYear))**. What would you like to know?"
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                    model.recordVerifiedTurn(user: value, assistant: answer)
                } catch {
                    let answer = "I couldn't verify that title in TMDB right now. Please try again."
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
                    activeTitleStateInitialized = true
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

        if let synopsisQuery = parseSynopsisRequest(value) {
            messages.append(("Checking the verified synopsis…", false))
            let responseIndex = messages.count - 1
            prompt = ""
            isGenerating = true
            Task { @MainActor in
                defer { isGenerating = false }
                do {
                    guard let title = try await resolveExactTitle(synopsisQuery) else {
                        let answer = "I couldn't find an exact TMDB match for **\(synopsisQuery)**. Include the release year and I'll try again."
                        messages[responseIndex] = (answer, false)
                        appendTranscript("G:", answer)
                        return
                    }
                    let details = try await TMDBService.shared.fetchTitleDetails(for: title)
                    let overview = [details.overview, title.overview]
                        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first { !$0.isEmpty }
                    let answer: String
                    if let overview {
                        answer = "**\(title.displayTitle) (\(title.releaseYear))**\n\n\(overview)\n\n_Source: TMDB._"
                    } else {
                        answer = "TMDB doesn't currently provide a synopsis for **\(title.displayTitle) (\(title.releaseYear))**. I don't want to invent one."
                    }
                    savedActiveTitle = "\(title.displayTitle)|\(title.releaseYear)|\(title.mediaType)"
                    activeTitleStateInitialized = true
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                } catch {
                    let answer = "I couldn't retrieve the verified synopsis for **\(synopsisQuery)** right now. Please try again."
                    messages[responseIndex] = (answer, false)
                    appendTranscript("G:", answer)
                }
            }
            return
        }

        messages.append(("", false))
        let responseIndex = messages.count - 1
        prompt = ""
        // Keep unrelated profile and franchise data out of ordinary prompts.
        // The active title is supplied only for a clear conversational follow-up.
        // A recommendation request changes the conversational subject. Do
        // not let a later "Who's in it?" silently reuse the previous title.
        let recommendationIntent = isRecommendationRequest(value) && !referencesSpecificTitle(value)
        if recommendationIntent {
            savedActiveTitle = ""
            activeTitleStateInitialized = true
        }

        let activeTitleContext: String
        let activeParts = savedActiveTitle.components(separatedBy: "|")
        let followUpPattern = #"(?i)\b(it|this|that|he|she|they|him|her|them|there|who played|who is in|what about|how about|the ending|the second one|the first one)\b"#
        let isClearFollowUp = value.range(of: followUpPattern, options: .regularExpression) != nil
        if activeParts.count >= 3 && isClearFollowUp {
            activeTitleContext = "The user is following up about \(activeParts[0]) (\(activeParts[1])), \(activeParts[2]). Use this title only to resolve the current follow-up. Do not invent cast or release facts."
        } else { activeTitleContext = "" }
        var context = activeTitleContext
        isGenerating = true
        Task { @MainActor in
            defer { isGenerating = false }
            do {
                if let titleQuery = explicitTitleFollowUp(in: value) {
                    // An explicitly named title always supersedes the previous
                    // conversation subject, even if TMDB cannot resolve it.
                    context = "The user explicitly changed the subject to \(titleQuery). Do not answer about a previously discussed title."
                    if let explicitTitle = try await resolveExactTitle(titleQuery) {
                        savedActiveTitle = "\(explicitTitle.displayTitle)|\(explicitTitle.releaseYear)|\(explicitTitle.mediaType)"
                        activeTitleStateInitialized = true
                        context = "Verified title for this question: \(explicitTitle.displayTitle) (\(explicitTitle.releaseYear)), media type: \(explicitTitle.mediaType)."
                    } else {
                        savedActiveTitle = ""
                        activeTitleStateInitialized = true
                    }
                }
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
                    await syncActiveTitle(from: answer)
                }
            } catch {
                let fallback = "Gemma couldn't answer that right now. Check the model status and try again. Runtime: \(error.localizedDescription)"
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
        activeTitleStateInitialized = true
        hasRecommendationContext = false
        lastRecommendationKey = ""
        recommendedTitleKeys.removeAll()
        castCardPayloads.removeAll()
        recommendationCardPayloads.removeAll()
        clearPendingCastClarification()
        Task { await model.clearConversationState() }
        prompt = ""
        messages = [
            ("What would you like to know?", false)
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
