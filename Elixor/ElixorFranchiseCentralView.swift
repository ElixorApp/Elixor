import SwiftUI

/// Franchise Central is a metadata-led destination. Franchise membership is
/// seeded from Elixor's curated catalog; title results are fetched from TMDB.
struct ElixorFranchiseCentralView: View {
    @ObservedObject private var theme = ElixorThemeManager.shared
    @State private var selected: ElixorFranchise?
    @State private var titles: [TMDBTitle] = []
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var artwork: [String: URL] = [:]
    @State private var selectedSection = "Overview"
    @State private var titleToOpen: TMDBTitle?
    @GestureState private var detailDragOffset: CGFloat = 0

    private var palette: ElixorThemePalette { theme.palette }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            // Keep the collection grid mounted beneath the detail screen.
            // Replacing the grid with a different branch destroys its scroll
            // state and sends users back to the top when they tap All Collections.
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Collections")
                            .font(.system(size: 34, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.primaryText)
                    }
                    if !TMDBService.shared.hasSavedAccessToken {
                        contentNotice("Connect TMDB in Settings to populate franchise titles.")
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 18) {
                        ForEach(ElixorFranchiseCatalog.featured) { franchise in
                            Button { open(franchise) } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    ZStack(alignment: .bottomLeading) {
                                        RoundedRectangle(cornerRadius: 16).fill(palette.elevatedSurface)
                                        if let url = artwork[franchise.id] {
                                            GeometryReader { proxy in
                                                AsyncImage(url: url) { phase in
                                                    if let image = phase.image {
                                                        image.resizable().scaledToFill().frame(width: proxy.size.width, height: proxy.size.height).clipped()
                                                    } else { franchiseArtworkPlaceholder(franchise) }
                                                }
                                            }
                                        } else { franchiseArtworkPlaceholder(franchise) }
                                        LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom)
                                        Text("EXPLORE UNIVERSE").font(.system(size: 8, weight: .bold)).tracking(1.2)
                                            .foregroundStyle(.white).padding(11)
                                    }.frame(height: 132).clipShape(RoundedRectangle(cornerRadius: 16))
                                    Text(franchise.name).font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(palette.primaryText).lineLimit(1)
                                    Text(franchise.summary).font(.system(size: 10))
                                        .foregroundStyle(palette.secondaryText).lineLimit(2).frame(height: 28, alignment: .top)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 40)
            }
            if let selected {
                franchiseDetail(selected)
                    .background(palette.background.ignoresSafeArea())
                    .zIndex(1)
                    .transition(.move(edge: .trailing))
                    // The detail page tracks an edge swipe continuously instead
                    // of waiting until the gesture ends to navigate back.
                    .offset(x: max(0, detailDragOffset))
                    // Keep the back recognizer on a narrow leading-edge hit area.
                    // A simultaneous gesture across the entire ScrollView lets
                    // vertical scrolling compete with the horizontal pop gesture,
                    // producing diagonal drift and delayed finger tracking.
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(.clear)
                            .frame(width: 30)
                            .contentShape(Rectangle())
                            .highPriorityGesture(
                                DragGesture(minimumDistance: 8, coordinateSpace: .local)
                                    .updating($detailDragOffset) { value, state, transaction in
                                        guard value.translation.width > 0,
                                              abs(value.translation.width) > abs(value.translation.height) else { return }
                                        state = value.translation.width
                                        transaction.animation = nil
                                    }
                                    .onEnded { value in
                                        guard value.translation.width > 90,
                                              abs(value.translation.width) > abs(value.translation.height) else { return }
                                        withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.92)) {
                                            self.selected = nil
                                            titles = []
                                            errorMessage = nil
                                        }
                                    }
                            )
                    }
            }
        }
        .task { await preloadFeaturedArtwork() }
        .fullScreenCover(item: $titleToOpen) { title in
            ElixorTitleDetailView(title: title)
        }
    }

    private func franchiseDetail(_ franchise: ElixorFranchise) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Button { selected = nil; titles = []; errorMessage = nil } label: {
                    Label("All Collections", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.accent)
                }.buttonStyle(.plain)
                Text(franchise.name).font(.system(size: 32, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)
                Text(franchise.summary).font(.system(size: 13)).foregroundStyle(palette.secondaryText)
                if let url = artwork[franchise.id] {
                    GeometryReader { proxy in
                        AsyncImage(url: url) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill().frame(width: proxy.size.width, height: proxy.size.height).clipped()
                            } else { RoundedRectangle(cornerRadius: 18).fill(palette.elevatedSurface) }
                        }
                    }.frame(height: 190).clipShape(RoundedRectangle(cornerRadius: 18))
                }
                HStack(spacing: 8) {
                    ForEach(["Overview", "Movies", "TV Shows", "Watch Order"], id: \.self) { section in
                        Button { selectedSection = section } label: {
                            Text(section).font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(selectedSection == section ? .white : palette.secondaryText)
                                .padding(.horizontal, 11).padding(.vertical, 9)
                                .background(selectedSection == section ? palette.accent : palette.elevatedSurface, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, 4)
                if selectedSection == "Overview" {
                    overviewSummary(for: franchise)
                }
                HStack {
                    Text(selectedSection == "Overview" ? "START HERE" : selectedSection == "Watch Order" ? "WATCH ORDER" : selectedSection == "Movies" ? "MOVIES" : "TV SHOWS")
                        .font(.system(size: 9, weight: .bold)).tracking(1.8)
                    Spacer()
                    if loading { ProgressView().tint(palette.accent) }
                }.foregroundStyle(palette.accent)
                if let errorMessage { contentNotice(errorMessage) }
                if selectedSection == "Watch Order" {
                    let ordered = ElixorFranchiseCatalog.verifiedWatchOrder(for: franchise.id)
                    if ordered.isEmpty {
                        contentNotice("A verified watch order is not available for this universe yet. We are withholding an order rather than presenting an unreliable sort.")
                    } else {
                        Text("VERIFIED RELEASE ORDER").font(.system(size: 9, weight: .bold)).tracking(1.5).foregroundStyle(palette.accent)
                        ForEach(Array(ordered.enumerated()), id: \.offset) { index, titleName in
                            Button {
                                Task { await openWatchOrderTitle(titleName) }
                            } label: {
                                HStack(spacing: 12) {
                                    Text(String(format: "%02d", index + 1)).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(palette.accent)
                                    Text(titleName).font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.primaryText)
                                    Spacer()
                                    Text("Details").font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.accent)
                                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.accent)
                                }.padding(11).background(palette.surface, in: RoundedRectangle(cornerRadius: 10))
                                .contentShape(RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                if titles.isEmpty && !loading && selectedSection != "Watch Order" {
                    contentNotice(TMDBService.shared.hasSavedAccessToken
                        ? "No matching titles were returned. Try again when your TMDB connection is available."
                        : "Add your TMDB Read Access Token in Settings to load this franchise.")
                }
                LazyVStack(spacing: 10) {
                    ForEach(titles.filter { title in
                        selectedSection == "Movies" ? !title.isTV : selectedSection == "TV Shows" ? title.isTV : false
                    }) { title in
                        Button { titleToOpen = title } label: {
                            HStack(spacing: 12) {
                                AsyncImage(url: title.posterURL) { image in image.resizable().scaledToFill() }
                                    placeholder: { RoundedRectangle(cornerRadius: 8).fill(palette.elevatedSurface) }
                                    .frame(width: 62, height: 92).clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(title.displayTitle).font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(palette.primaryText)
                                    Text("\(title.isTV ? "TV SERIES" : "MOVIE")  ·  \(title.releaseYear)")
                                        .font(.system(size: 8, weight: .bold)).tracking(1)
                                        .foregroundStyle(palette.secondaryText)
                                    if !title.rating.isEmpty {
                                        Label(title.rating, systemImage: "star.fill")
                                            .font(.system(size: 10)).foregroundStyle(palette.accent)
                                    }
                                    Text(title.overview ?? "").font(.system(size: 10))
                                        .foregroundStyle(palette.secondaryText).lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                VStack(spacing: 4) {
                                    Image(systemName: "info.circle").font(.system(size: 14))
                                    Text("Details").font(.system(size: 9, weight: .semibold))
                                }.foregroundStyle(palette.accent)
                            }.padding(10).background(palette.surface, in: RoundedRectangle(cornerRadius: 13))
                            .contentShape(RoundedRectangle(cornerRadius: 13))
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(18)
        }.task(id: franchise.id) { await load(franchise) }
    }

    private func overviewSummary(for franchise: ElixorFranchise) -> some View {
        let movieCount = titles.filter { !$0.isTV }.count
        let showCount = titles.filter { $0.isTV }.count
        let startingTitle = ElixorFranchiseCatalog.verifiedWatchOrder(for: franchise.id).first.flatMap { name in
            titles.first { $0.displayTitle.localizedCaseInsensitiveCompare(name) == .orderedSame }
        } ?? titles.first
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                countTile(value: movieCount, label: "MOVIES")
                countTile(value: showCount, label: "TV SHOWS")
                countTile(value: titles.count, label: "TOTAL")
            }
            if let startingTitle {
                Button { titleToOpen = startingTitle } label: {
                    HStack(spacing: 12) {
                        AsyncImage(url: startingTitle.posterURL) { image in image.resizable().scaledToFill() }
                            placeholder: { RoundedRectangle(cornerRadius: 8).fill(palette.elevatedSurface) }
                            .frame(width: 54, height: 80).clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 5) {
                            Text("SUGGESTED STARTING POINT").font(.system(size: 8, weight: .bold)).tracking(1).foregroundStyle(palette.accent)
                            Text(startingTitle.displayTitle).font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.primaryText)
                            Text("\(startingTitle.releaseYear) · \(startingTitle.isTV ? "TV series" : "Movie")")
                                .font(.system(size: 10)).foregroundStyle(palette.secondaryText)
                        }
                        Spacer()
                        Text("Details").font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.accent)
                    }.padding(11).background(palette.surface, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
            }
            HStack(spacing: 10) {
                Button { selectedSection = "Movies" } label: {
                    Label("Browse Movies", systemImage: "film").font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(12)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).foregroundStyle(palette.primaryText)
                Button { selectedSection = "TV Shows" } label: {
                    Label("Browse Shows", systemImage: "tv").font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(12)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).foregroundStyle(palette.primaryText)
            }
        }
    }

    private func countTile(value: Int, label: String) -> some View {
        VStack(spacing: 5) {
            Text(String(value)).font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(palette.primaryText)
            Text(label).font(.system(size: 8, weight: .bold)).tracking(1).foregroundStyle(palette.secondaryText)
        }.frame(maxWidth: .infinity).padding(.vertical, 13)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 11))
    }

    @MainActor private func openWatchOrderTitle(_ name: String) async {
        if let existing = titles.first(where: { $0.displayTitle.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            titleToOpen = existing
            return
        }
        do {
            let results = try await TMDBService.shared.searchTitles(name)
            let exact = results.filter { $0.displayTitle.localizedCaseInsensitiveCompare(name) == .orderedSame }
            guard exact.count == 1, let match = exact.first else {
                errorMessage = exact.isEmpty
                    ? "TMDB could not find \(name) yet. This watch-order entry is not available to open."
                    : "TMDB returned multiple versions of \(name). We need to verify the correct one before opening it."
                return
            }
            titleToOpen = match
        } catch {
            errorMessage = "Could not load \(name): \(error.localizedDescription)"
        }
    }

    /// Populate collection-card art before a universe is opened. Previously
    /// artwork was fetched only by the detail screen, leaving every landing
    /// card stuck on its symbol until the user tapped it.
    @MainActor private func preloadFeaturedArtwork() async {
        guard TMDBService.shared.hasSavedAccessToken else { return }
        await withTaskGroup(of: (String, URL?).self) { group in
            for franchise in ElixorFranchiseCatalog.featured where artwork[franchise.id] == nil {
                group.addTask {
                    do {
                        let query = franchise.id == "marvel" ? "Marvel Studios" : (franchise.searchAliases.first ?? franchise.name)
                        let matches = try await TMDBService.shared.searchTitles(query)
                        let url = matches.first(where: { $0.backdropURL != nil })?.backdropURL
                        return (franchise.id, url)
                    } catch {
                        return (franchise.id, nil)
                    }
                }
            }
            for await (id, url) in group {
                if let url { artwork[id] = url }
            }
        }
    }

    private func open(_ franchise: ElixorFranchise) { selectedSection = "Overview"; selected = franchise }

    @ViewBuilder private func franchiseArtworkPlaceholder(_ franchise: ElixorFranchise) -> some View {
        ZStack {
            LinearGradient(colors: [palette.accent.opacity(0.38), palette.surface, palette.background], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: icon(for: franchise.id)).font(.system(size: 38, weight: .light)).foregroundStyle(palette.accent.opacity(0.9))
        }
    }

    @MainActor private func load(_ franchise: ElixorFranchise) async {
        guard TMDBService.shared.hasSavedAccessToken else { return }
        loading = true; errorMessage = nil
        defer { loading = false }
        do {
            let found: [TMDBTitle]
            if franchise.id == "marvel" {
                // Search/multi("marvel") is far too broad: it mixes unrelated
                // matches (and can surface adult titles). Use TMDB's Marvel
                // Studios company relationship instead.
                found = try await TMDBService.shared.fetchMarvelFranchiseTitles()
            } else {
                // Treat each TMDB lookup as an independent source. One missing
                // collection endpoint (HTTP 404, for example) must not discard
                // successful results from the other franchise searches.
                var verifiedCollectionParts: [TMDBTitle] = []
                var lookupFailures: [String] = []
                for collectionQuery in ElixorFranchiseCatalog.collectionSearchTerms(for: franchise.id) {
                    do {
                        verifiedCollectionParts.append(contentsOf:
                            try await TMDBService.shared.fetchCollectionParts(matching: collectionQuery)
                        )
                    } catch {
                        lookupFailures.append("\(collectionQuery): \(error.localizedDescription)")
                    }
                }

                // Aliases discover candidates only. They do not establish
                // membership; the shared franchise matcher must approve each
                // candidate before it enters the library.
                var candidates: [TMDBTitle] = []
                for alias in franchise.searchAliases {
                    do {
                        candidates.append(contentsOf:
                            try await TMDBService.shared.searchFranchiseCandidates(alias)
                        )
                    } catch {
                        lookupFailures.append("\(alias): \(error.localizedDescription)")
                    }
                }
                let verifiedSearchMatches = candidates.filter {
                    ElixorFranchiseCatalog.matches($0, franchise: franchise)
                }
                found = verifiedCollectionParts + verifiedSearchMatches
                if found.isEmpty, !lookupFailures.isEmpty {
                    errorMessage = "TMDB could not load this collection. " + lookupFailures.prefix(2).joined(separator: " · ")
                } else if !lookupFailures.isEmpty {
                    errorMessage = "Some TMDB sources were unavailable; showing the verified titles that loaded."
                }
            }
            var seen = Set<String>()
            let today = Calendar(identifier: .gregorian).startOfDay(for: Date())
            titles = found.filter {
                // A franchise library is a catalog of released titles, not a
                // slate of announced projects. Require a real release/air date.
                // Shrek search aliases can also match unrelated legacy titles;
                // the Shrek universe begins with the 2001 feature film.
                guard $0.poster_path != nil,
                      let releaseDate = $0.releaseDateValue,
                      releaseDate <= today,
                      (franchise.id != "shrek" || (Int($0.releaseYear) ?? 0) >= 2001),
                      seen.insert("\($0.mediaType):\($0.id)").inserted else {
                    return false
                }
                return true
            }
                .sorted {
                    let left = $0.releaseDateValue ?? .distantPast
                    let right = $1.releaseDateValue ?? .distantPast
                    return left == right ? $0.displayTitle < $1.displayTitle : left < right
                }
            if let backdrop = titles.first(where: { $0.backdropURL != nil })?.backdropURL { artwork[franchise.id] = backdrop }
        } catch { errorMessage = error.localizedDescription }
    }

    private func contentNotice(_ message: String) -> some View {
        Text(message).font(.system(size: 11)).foregroundStyle(palette.secondaryText)
            .padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func icon(for id: String) -> String {
        switch id {
        case "marvel": return "shield.lefthalf.filled"
        case "dc": return "bolt.fill"
        case "star-wars": return "sparkles"
        case "wizarding-world": return "wand.and.stars"
        case "middle-earth": return "mountain.2.fill"
        case "jurassic": return "pawprint.fill"
        case "fast-saga": return "car.fill"
        case "transformers": return "gearshape.2.fill"
        case "mission-impossible": return "scope"
        case "avatar": return "sparkles"
        case "sonic": return "bolt.fill"
        case "super-mario": return "gamecontroller.fill"
        case "monsterverse": return "pawprint.fill"
        case "toy-story": return "figure.2"
        case "shrek": return "leaf.fill"
        case "despicable-me": return "face.smiling.fill"
        case "ice-age": return "snowflake"
        case "kung-fu-panda": return "figure.martial.arts"
        case "how-to-train-your-dragon": return "bird.fill"
        case "hunger-games": return "flame.fill"
        case "john-wick": return "target"
        case "rocky-creed": return "figure.boxing"
        case "james-bond", "bourne": return "eye.fill"
        case "twilight": return "moon.stars.fill"
        case "dune": return "sun.max.fill"
        case "scream", "final-destination": return "theatermasks.fill"
        case "alien", "predator": return "moon.fill"
        case "matrix": return "terminal.fill"
        case "terminator": return "cpu.fill"
        case "avatar-last-airbender": return "wind"
        default: return "globe.americas.fill"
        }
    }
}
