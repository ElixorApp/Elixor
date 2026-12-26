
import SwiftUI
import UIKit

private struct AmethystDiscoveryShelfSnapshot {
    var weekly: [TMDBTitle] = []
    var trending: [TMDBTitle] = []
    var moviePopular: [TMDBTitle] = []
    var movieNowPlaying: [TMDBTitle] = []
    var movieUpcoming: [TMDBTitle] = []
    var movieTopRated: [TMDBTitle] = []
    var movieTrending: [TMDBTitle] = []
    var showPopular: [TMDBTitle] = []
    var showTrending: [TMDBTitle] = []
    var showAiringToday: [TMDBTitle] = []
    var showOnAir: [TMDBTitle] = []
    var showTopRated: [TMDBTitle] = []
}

struct ElixorDiscoveryView: View {
    let searchMode: Bool
    var initialFilter: String? = nil
    var homeResetToken: Int = 0
    var onDiscoveryFilterChange: ((Bool) -> Void)? = nil
    var onNavigate: ((String) -> Void)? = nil
    var onSearchBack: (() -> Void)? = nil

    @State private var discoveryContentOpacity: Double = 1
    @State private var homeResetTask: Task<Void, Never>?
    @State private var trending: [TMDBTitle] = []
    @State private var movieTrendingFeed: [TMDBTitle] = []
    @State private var showTrendingFeed: [TMDBTitle] = []
    @State private var personalizedRecommendations: [TMDBTitle] = []
    @State private var movies: [TMDBTitle] = []
    @State private var shows: [TMDBTitle] = []
    @State private var searchResults: [TMDBTitle] = []
    @State private var searchText = ""
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedHomeFilter = "For You"
    @Namespace private var categoryNamespace
    @State private var shimmerOffset: CGFloat = -1.8
    @State private var isCategoryMenuPresented = false
    @State private var selectedGenre: (name: String, movieID: Int, tvID: Int)?
    @State private var topMovies: [TMDBTitle] = []
    @State private var topShows: [TMDBTitle] = []
    @State private var nowPlayingMovies: [TMDBTitle] = []
    @State private var upcomingMovies: [TMDBTitle] = []
    @State private var topRatedMovies: [TMDBTitle] = []
    @State private var airingTodayShows: [TMDBTitle] = []
    @State private var onTheAirShows: [TMDBTitle] = []
    @State private var topRatedShows: [TMDBTitle] = []
    @State private var holidayTitles: [TMDBTitle] = []
    @State private var featuredTrendingMovies: [TMDBTitle] = []
    @State private var featuredCriticsMovies: [TMDBTitle] = []
    @State private var featuredPopularMovies: [TMDBTitle] = []
    @State private var amethystShelfSnapshot = AmethystDiscoveryShelfSnapshot()
    @State private var lastAmethystContinueWatchingKeys = Set<String>()
    @State private var genreResults: [TMDBTitle] = []
    @State private var animeTrending: [TMDBTitle] = []
    @State private var animePopular: [TMDBTitle] = []
    @State private var animeTopRated: [TMDBTitle] = []
    @State private var animeAiring: [TMDBTitle] = []
    @State private var animeFilms: [TMDBTitle] = []
    @State private var showCategoriesScreen = false
    @State private var isLoadingGenre = false
    @State private var categoryMediaType = "movie"
    @State private var genreTotalPages = 1
    @State private var genrePage = 1
    @State private var isLoadingGenreMore = false
    @State private var genreMediaType = "movie"
    @State private var spotlightIndex = 0
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var myListStore = MyListStore.shared
    @ObservedObject private var watchHistory = WatchHistoryStore.shared
    @State private var selectedResumePosition: Double = 0
    @State private var selectedResumeEpisode: ElixorWatchHistoryEntry?
    @State private var selectedTitle: TMDBTitle?
    @State private var selectedCollection: DiscoveryCollection?
    @State private var isLoading = true
    @State private var errorMessage: String?

    @ObservedObject private var theme = ElixorThemeManager.shared
    private var accent: Color { theme.palette.accent }
    private var background: Color { theme.palette.background }
    private var isVioletCinema: Bool { theme.composition == .amethyst }

    private var spotlightItems: [TMDBTitle] {
        var items = uniqueDiscoveryTitles(trending, excluding: continueWatchingTitleKeys)
        for candidate in topMovies where !items.contains(where: {
            $0.id == candidate.id && $0.mediaType == candidate.mediaType
        }) && !continueWatchingTitleKeys.contains(discoveryTitleKey(candidate)) {
            items.append(candidate)
            if items.count == 4 { break }
        }
        return Array(items.prefix(4))
    }

    private var spotlightRotationActive: Bool {
        // Amethyst does not render the rotating spotlight. Keep its feed from
        // deriving spotlight candidates or running a timer that invalidates the
        // entire Discovery view every seven seconds.
        !isVioletCinema &&
        !searchMode &&
        selectedHomeFilter == "For You" &&
        spotlightItems.count > 1 &&
        scenePhase == .active
    }

    private var spotlightRotationKey: String {
        "\(spotlightRotationActive)-\(spotlightIndex)"
    }

    var body: some View {
        // Measure the real Discovery viewport once and use that exact width for
        // both the vertical feed and its content. A maxWidth proposal alone can
        // still let wide child layouts (especially nested horizontal shelves)
        // establish an oversized ideal width and get clipped by the parent.
        GeometryReader { viewport in
            VStack(spacing: 0) {
                // Keep primary discovery navigation outside the scrolling content so
                // vertical scroll gesture handling can never swallow its taps.
                if !searchMode && !isVioletCinema {
                    discoveryMasthead
                        .zIndex(11)
                    homeCategoryBar
                        .zIndex(10)
                }

                ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: isVioletCinema ? 30 : 19) {
                    if searchMode {
                        if isVioletCinema {
                            HStack(spacing: 12) {
                                Button {
                                    onSearchBack?()
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(theme.palette.primaryText)
                                        .frame(width: 38, height: 38)
                                        .background(theme.palette.elevatedSurface, in: Circle())
                                        .overlay(Circle().strokeBorder(theme.palette.separator, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Back")

                                Text("Search")
                                    .font(.system(size: 25, weight: .medium, design: .serif))
                                    .foregroundStyle(theme.palette.primaryText)

                                Spacer()
                            }
                            .padding(.horizontal, 20)
                        }
                        searchField
                        searchContent
                    } else if isLoading && trending.isEmpty {
                        loadingView
                    } else if let errorMessage, trending.isEmpty {
                        errorView(errorMessage)
                    } else if isVioletCinema {
                        if selectedHomeFilter == "Movies" || selectedHomeFilter == "Shows" || selectedHomeFilter == "Anime" {
                            violetCinemaCatalogPage
                        } else {
                            violetJournalHome
                        }
                    } else {
                        if selectedHomeFilter == "For You", !spotlightItems.isEmpty {
                            featuredCard(spotlightItems[min(spotlightIndex, spotlightItems.count - 1)])
                                .id(spotlightItems[min(spotlightIndex, spotlightItems.count - 1)].id)
                                .transition(.opacity)
                                .animation(.easeInOut(duration: 0.45), value: spotlightIndex)
                        }
                        if selectedHomeFilter == "For You" {
                            if !watchHistory.continueWatching.isEmpty { continueWatchingRow }
                            featuredCollectionsSection
                            posterRow(title: "Picked For You", items: forYouPickedItems)
                            posterRow(title: "The most watched", items: forYouTopMovieItems, ranked: true)
                            posterRow(title: "Worth your evening", items: forYouTopShowItems, ranked: true)
                            posterRow(title: "Moving through the culture", items: forYouTrendingItems)
                            posterRow(title: "Now on the big screen", items: forYouNowPlayingItems)
                        } else if selectedHomeFilter == "Movies" {
                            posterRow(title: "The current top ten", items: topMovies, ranked: true)
                            posterRow(title: "In the conversation", items: moviePopularItems)
                            posterRow(title: "At the cinema", items: movieNowPlayingItems)
                            posterRow(title: "Coming into view", items: movieUpcomingItems)
                            posterRow(title: "The all-time shelf", items: movieTopRatedItems)
                            posterRow(title: "Trending now", items: movieTrendingItems)
                        } else if selectedHomeFilter == "Shows" {
                            posterRow(title: "The current top ten", items: topShows, ranked: true)
                            posterRow(title: "Everyone is watching", items: showPopularItems)
                            posterRow(title: "New episodes & momentum", items: showTrendingItems)
                            posterRow(title: "On today", items: showAiringTodayItems)
                            posterRow(title: "Still unfolding", items: showOnAirItems)
                            posterRow(title: "The all-time shelf", items: showTopRatedItems)
                        } else if selectedHomeFilter == "Collections" {
                            featuredCollectionsSection
                        } else if selectedGenre != nil {
                            selectedGenreGrid
                        }
                        if !isLoading, trending.isEmpty && movies.isEmpty && shows.isEmpty {
                            errorView(errorMessage ?? "Your discovery feed is empty.")
                        }
                    }
                }
                    .padding(.top, isVioletCinema ? 15 : 8)
                    .padding(.bottom, 42)
                    .frame(width: viewport.size.width, alignment: .leading)
                }
                .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
                .clipped()
                .opacity(discoveryContentOpacity)
            }
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
        .fullScreenCover(item: $selectedCollection) { collection in
            DiscoveryCollectionView(
                title: collection.title,
                items: collection.items,
                genreID: collection.genreID,
                mediaType: collection.mediaType,
                totalPages: collection.totalPages,
                ranked: collection.ranked
            )
        }
        .fullScreenCover(isPresented: $showCategoriesScreen) {
            ZStack {
                theme.palette.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    if selectedGenre != nil {
                        selectedGenreGrid
                            .padding(.top, 12)
                            .padding(.bottom, 36)
                    } else {
                        categoryPickerPanel
                            .padding(.top, 12)
                    }
                }
            }
            .preferredColorScheme(.dark)
        }
        .onAppear {
            if let initialFilter, !searchMode { selectedHomeFilter = initialFilter }
        }
        .task {
            guard !searchMode else { return }
            watchHistory.syncProfile()
            if isVioletCinema && initialFilter == nil {
                await loadVioletLanding()
            } else {
                // Violet Cinema Movies and Shows are editorial discovery pages,
                // not generic all-title grids. Load every feed those pages need.
                await loadDiscovery()
                await loadSeasonalCollections()
                if isVioletCinema && initialFilter == "Anime" {
                    async let animeShows = TMDBService.shared.fetchByGenrePage(
                        16,
                        mediaType: "tv",
                        page: 1,
                        originalLanguage: "ja"
                    )
                    async let animeMovies = TMDBService.shared.fetchByGenrePage(
                        16,
                        mediaType: "movie",
                        page: 1,
                        originalLanguage: "ja"
                    )
                    async let animePopularFeed = TMDBService.shared.fetchAnimeDiscover(mediaType: "tv", sortBy: "popularity.desc")
                    async let animeTrendingFeed = TMDBService.shared.fetchAnimeDiscover(mediaType: "tv", sortBy: "vote_count.desc")
                    async let animeTopRatedFeed = TMDBService.shared.fetchAnimeDiscover(mediaType: "tv", sortBy: "vote_average.desc", minimumVoteCount: 100)
                    async let animeAiringFeed = TMDBService.shared.fetchAnimeDiscover(mediaType: "tv", sortBy: "first_air_date.desc")
                    async let animeFilmFeed = TMDBService.shared.fetchAnimeDiscover(mediaType: "movie", sortBy: "popularity.desc")
                    if let (showsPage, moviesPage) = try? await (animeShows, animeMovies) {
                        genreResults = uniqueDiscoveryTitles(showsPage.results + moviesPage.results)
                    }
                    // Keep each feed isolated so one failed request cannot
                    // hide every other Anime shelf.
                    animePopular = uniqueDiscoveryTitles((try? await animePopularFeed) ?? [])
                    animeTrending = uniqueDiscoveryTitles((try? await animeTrendingFeed) ?? [])
                    animeTopRated = uniqueDiscoveryTitles((try? await animeTopRatedFeed) ?? [])
                    animeAiring = uniqueDiscoveryTitles((try? await animeAiringFeed) ?? [])
                    animeFilms = uniqueDiscoveryTitles((try? await animeFilmFeed) ?? [])
                }
            }

            // Original v1.1 keeps its established full-screen catalog behavior.
            // Violet Cinema stays in its dedicated discovery layout and reveals
            // Top 10, Trending, Popular, and other shelves in-page.
            guard !isVioletCinema, let initialFilter else { return }
            switch initialFilter {
            case "Movies":
                let catalog = uniqueDiscoveryTitles(
                    movies + topMovies + nowPlayingMovies + upcomingMovies + topRatedMovies + movieTrendingFeed
                )
                selectedCollection = DiscoveryCollection(title: "All Movies", items: catalog)
            case "Shows":
                let catalog = uniqueDiscoveryTitles(
                    shows + topShows + showTrendingFeed + airingTodayShows + onTheAirShows + topRatedShows
                )
                selectedCollection = DiscoveryCollection(title: "All TV Shows", items: catalog)
            case "Collections":
                let catalog = uniqueDiscoveryTitles(featuredEditorialCollections.flatMap { $0.2 })
                selectedCollection = DiscoveryCollection(title: "Collections", items: catalog)
            default:
                break
            }
        }
        .task(id: recommendationSeedKey) {
            guard !searchMode else { return }
            await loadPersonalizedRecommendations()
        }
        .task(id: spotlightRotationKey) {
            guard spotlightRotationActive else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 7_000_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled, spotlightRotationActive else { return }
                withAnimation(.easeInOut(duration: 0.45)) {
                    spotlightIndex = (spotlightIndex + 1) % spotlightItems.count
                }
            }
        }
        .onChange(of: homeResetToken) { _ in
            guard !searchMode else { return }
            resetDiscoveryToForYou()
        }
        .onChange(of: selectedHomeFilter) { newValue in
            onDiscoveryFilterChange?(newValue == "For You" && !isCategoryMenuPresented && selectedGenre == nil)
        }
        .onReceive(watchHistory.$entries) { _ in
            guard isVioletCinema else { return }
            let updatedKeys = continueWatchingTitleKeys
            guard updatedKeys != lastAmethystContinueWatchingKeys else { return }
            lastAmethystContinueWatchingKeys = updatedKeys
            rebuildAmethystShelfSnapshot()
        }
        .onChange(of: theme.selectedThemeID) { _ in
            guard isVioletCinema else { return }
            rebuildAmethystShelfSnapshot()
        }
        .onChange(of: scenePhase) { phase in
            guard isVioletCinema, phase == .active else { return }
            // Refresh date-filtered shelves after the app returns from the background.
            rebuildAmethystShelfSnapshot()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            guard isVioletCinema else { return }
            // Refresh date-filtered shelves at local midnight without a repeating timer.
            rebuildAmethystShelfSnapshot()
        }
        .onChange(of: isCategoryMenuPresented) { presented in
            onDiscoveryFilterChange?(selectedHomeFilter == "For You" && !presented && selectedGenre == nil)
        }
        .onDisappear {
            searchTask?.cancel()
            searchTask = nil
            homeResetTask?.cancel()
            homeResetTask = nil
        }
        .fullScreenCover(item: $selectedTitle) { title in
            ElixorTitleDetailView(title: title, resumePosition: selectedResumePosition, resumeEpisode: selectedResumeEpisode)
        }
        .preferredColorScheme(.dark)
    }

    private func resetDiscoveryToForYou() {
        guard selectedHomeFilter != "For You" || isCategoryMenuPresented || selectedGenre != nil else {
            onDiscoveryFilterChange?(true)
            return
        }

        homeResetTask?.cancel()
        withAnimation(.easeOut(duration: 0.11)) {
            discoveryContentOpacity = 0
        }
        homeResetTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: 120_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            selectedHomeFilter = "For You"
            selectedGenre = nil
            isCategoryMenuPresented = false
            spotlightIndex = 0
            onDiscoveryFilterChange?(true)
            withAnimation(.easeIn(duration: 0.20)) {
                discoveryContentOpacity = 1
            }
            homeResetTask = nil
        }
    }

    private var discoveryMasthead: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 5) {
                Text(isVioletCinema ? "ELIXOR  /  JOURNAL" : "YOUR NEXT FAVORITE STARTS HERE")
                    .font(.system(size: 8, weight: .bold)).tracking(2.6)
                    .foregroundStyle(accent)
                Text(isVioletCinema ? "Discover" : "Discover")
                    .font(.system(size: isVioletCinema ? 29 : 18, weight: .medium, design: .serif))
                    .tracking(-0.7)
                    .foregroundStyle(theme.palette.primaryText)
            }
            Spacer()
            if isVioletCinema {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Date.now.formatted(.dateTime.month(.wide).day()).uppercased())
                        .font(.system(size: 8, weight: .semibold)).tracking(1.5)
                    Text("ISSUE NO. 01")
                        .font(.system(size: 7, weight: .medium)).tracking(1.6)
                }.foregroundStyle(theme.palette.secondaryText)
            } else {
                Text("DISCOVER").font(.system(size: 8, weight: .bold)).tracking(2.2).foregroundStyle(theme.palette.secondaryText)
            }
        }
        .padding(.horizontal, isVioletCinema ? 22 : 18)
        .padding(.top, isVioletCinema ? 8 : 3)
        .padding(.bottom, isVioletCinema ? 14 : 7)
    }

    private var violetJournalHome: some View {
        let feature = movieTrendingFeed.first ?? topMovies.first ?? nowPlayingMovies.first
        let weeklyTitles = amethystShelfSnapshot.weekly

        return VStack(alignment: .leading, spacing: 27) {
            if let feature {
                violetCinemaHero(feature, height: min(max(UIScreen.main.bounds.width * 0.74, 260), 320))
            }

            violetJournalIndex

            if !watchHistory.continueWatching.isEmpty {
                violetCinemaContinueWatching
            }

            if weeklyTitles.count >= 3 {
                violetWeeklyFeature(Array(weeklyTitles.prefix(3)))
            }

            if !personalizedRecommendations.isEmpty {
                violetCinemaPosterShelf(personalizedRecommendations, title: "Because You Watched")
            }

            let trendingTitles = amethystShelfSnapshot.trending
            if !trendingTitles.isEmpty {
                violetCinemaPosterShelf(trendingTitles, title: "Trending Now")
            }

            if selectedHomeFilter == "For You" {
                if !topMovies.isEmpty { violetCinemaPosterShelf(Array(topMovies.prefix(10)), title: "Top 10 Movies") }
                if !topShows.isEmpty { violetCinemaPosterShelf(Array(topShows.prefix(10)), title: "Top 10 Series") }
                if !amethystShelfSnapshot.moviePopular.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.moviePopular, title: "Popular Movies") }
                if !amethystShelfSnapshot.showPopular.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.showPopular, title: "Popular Series") }
                if !amethystShelfSnapshot.movieNowPlaying.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.movieNowPlaying, title: "In Theaters") }
                if !amethystShelfSnapshot.movieUpcoming.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.movieUpcoming, title: "Coming Soon") }
                if !amethystShelfSnapshot.movieTopRated.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.movieTopRated, title: "Top Rated Films") }
                if !amethystShelfSnapshot.showTopRated.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.showTopRated, title: "Top Rated Series") }
            }

            if selectedHomeFilter == "Categories" {
                if selectedGenre == nil { categoryPickerPanel } else { selectedGenreGrid }
            } else if selectedHomeFilter == "Collections" {
                featuredCollectionsSection
            } else if selectedHomeFilter == "Anime" {
                if !genreResults.isEmpty {
                    violetCinemaPosterShelf(genreResults, title: "Anime & Animation")
                }
            } else if selectedHomeFilter == "Movies" {
                if !topMovies.isEmpty { violetCinemaPosterShelf(Array(topMovies.prefix(10)), title: "Top 10 Movies") }
                if !amethystShelfSnapshot.movieTrending.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.movieTrending, title: "Trending Movies") }
                if !amethystShelfSnapshot.moviePopular.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.moviePopular, title: "Popular Movies") }
                if !amethystShelfSnapshot.movieNowPlaying.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.movieNowPlaying, title: "In Theaters") }
                if !amethystShelfSnapshot.movieUpcoming.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.movieUpcoming, title: "Coming Soon") }
                if !amethystShelfSnapshot.movieTopRated.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.movieTopRated, title: "Top Rated Movies") }
            } else if selectedHomeFilter == "Shows" {
                if !topShows.isEmpty { violetCinemaPosterShelf(Array(topShows.prefix(10)), title: "Top 10 Shows") }
                if !amethystShelfSnapshot.showTrending.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.showTrending, title: "Trending Shows") }
                if !amethystShelfSnapshot.showPopular.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.showPopular, title: "Popular Shows") }
                if !amethystShelfSnapshot.showAiringToday.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.showAiringToday, title: "Airing Today") }
                if !amethystShelfSnapshot.showOnAir.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.showOnAir, title: "On The Air") }
                if !amethystShelfSnapshot.showTopRated.isEmpty { violetCinemaPosterShelf(amethystShelfSnapshot.showTopRated, title: "Top Rated Shows") }
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 30)
    }

    private func violetWeeklyFeature(_ titles: [TMDBTitle]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("THE EDIT")
                        .font(.system(size: 8, weight: .bold))
                        .tracking(2.1)
                        .foregroundStyle(accent)
                    Text("This Week on Elixor")
                        .font(.system(size: 23, weight: .medium, design: .serif))
                        .foregroundStyle(theme.palette.primaryText)
                }
                Spacer()
                Text("SELECTED FOR YOU")
                    .font(.system(size: 7, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(theme.palette.secondaryText)
            }
            .padding(.horizontal, 18)

            HStack(spacing: 8) {
                ForEach(Array(titles.prefix(3))) { item in
                    Button {
                        selectedResumePosition = 0
                        selectedTitle = item
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            Group {
                                if let url = item.backdropURL ?? item.posterURL {
                                    AsyncImage(url: url) { phase in
                                        if let image = phase.image {
                                            image.resizable().scaledToFill()
                                        } else {
                                            posterPlaceholder
                                        }
                                    }
                                } else {
                                    posterPlaceholder
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 116)
                            .clipped()
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.78)],
                                startPoint: .center,
                                endPoint: .bottom
                            )
                            Text(item.displayTitle)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .padding(8)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private var violetCinemaCatalogPage: some View {
        let isMovies = selectedHomeFilter == "Movies"
        let isAnime = selectedHomeFilter == "Anime"
        let feature = isAnime
            ? genreResults.first
            : (isMovies
                ? (topMovies.first ?? movieTrendingFeed.first ?? nowPlayingMovies.first)
                : (topShows.first ?? showTrendingFeed.first))
        return VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 7) {
                Text(isAnime ? "JAPANESE ANIMATION" : (isMovies ? "THE FILM JOURNAL" : "THE SERIES JOURNAL"))
                    .font(.system(size: 9, weight: .bold)).tracking(2.1)
                    .foregroundStyle(theme.palette.accent)
                Text(isAnime ? "Anime" : (isMovies ? "Movies" : "TV Shows"))
                    .font(.system(size: 34, weight: .medium, design: .serif))
                    .foregroundStyle(theme.palette.primaryText)
                Text(isAnime
                    ? "Japanese animated films and series, selected from the Elixor catalog."
                    : (isMovies
                        ? "The films shaping the conversation, arriving next, and worth discovering."
                        : "The series everyone is watching, the stories still unfolding, and what to start next."))
                    .font(.system(size: 12)).foregroundStyle(theme.palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 18)

            if let feature {
                violetCinemaHero(feature, height: min(max(UIScreen.main.bounds.width * 0.70, 250), 305))
            }

            if isAnime {
                if !animeTrending.isEmpty { violetCinemaPosterShelf(animeTrending, title: "Trending Anime") }
                if !animePopular.isEmpty { violetCinemaPosterShelf(animePopular, title: "Popular Anime") }
                if !animeTopRated.isEmpty { violetCinemaPosterShelf(animeTopRated, title: "Top Rated Anime") }
                if !animeAiring.isEmpty { violetCinemaPosterShelf(animeAiring, title: "Recently Airing") }
                if !animeFilms.isEmpty { violetCinemaPosterShelf(animeFilms, title: "Popular Anime Films") }
                if animeTrending.isEmpty && animePopular.isEmpty && !genreResults.isEmpty {
                    violetCinemaPosterShelf(genreResults, title: "Anime & Animation")
                }
            } else if isMovies {
                violetCinemaPosterShelf(Array(topMovies.prefix(10)), title: "Top 10 Movies")
                violetCinemaPosterShelf(amethystShelfSnapshot.movieTrending, title: "Now Trending")
                violetCinemaPosterShelf(amethystShelfSnapshot.moviePopular, title: "Popular Movies")
                violetCinemaPosterShelf(amethystShelfSnapshot.movieNowPlaying, title: "In Theaters")
                violetCinemaPosterShelf(amethystShelfSnapshot.movieUpcoming, title: "Coming Soon")
                violetCinemaPosterShelf(amethystShelfSnapshot.movieTopRated, title: "Top Rated Movies")
            } else {
                violetCinemaPosterShelf(Array(topShows.prefix(10)), title: "Top 10 TV Shows")
                violetCinemaPosterShelf(amethystShelfSnapshot.showTrending, title: "Now Trending")
                violetCinemaPosterShelf(amethystShelfSnapshot.showPopular, title: "Popular TV Shows")
                violetCinemaPosterShelf(amethystShelfSnapshot.showAiringToday, title: "Airing Today")
                violetCinemaPosterShelf(amethystShelfSnapshot.showOnAir, title: "Currently Airing")
                violetCinemaPosterShelf(amethystShelfSnapshot.showTopRated, title: "Top Rated TV Shows")
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 30)
    }

    private func violetCinemaHero(_ item: TMDBTitle, height: CGFloat = 390) -> some View {
        Button {
            selectedResumePosition = 0
            selectedTitle = item
        } label: {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { proxy in
                    Group {
                        if let url = item.backdropURL ?? item.posterURL {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image {
                                    image.resizable().aspectRatio(contentMode: .fill)
                                } else {
                                    featuredPlaceholder
                                }
                            }
                        } else {
                            featuredPlaceholder
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                }

                // Layered, restrained contrast keeps the artwork dominant while
                // making the title and controls legible across bright backdrops.
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.03), location: 0),
                        .init(color: .black.opacity(0.04), location: 0.34),
                        .init(color: .black.opacity(0.52), location: 0.66),
                        .init(color: .black.opacity(0.94), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 7) {
                        Circle().fill(accent).frame(width: 5, height: 5)
                        Text("ELIXOR PREMIERE")
                            .font(.system(size: 8, weight: .bold))
                            .tracking(2.2)
                        Spacer()
                        Text(item.isTV ? "SERIES" : "FEATURED FILM")
                            .font(.system(size: 7, weight: .bold))
                            .tracking(1.4)
                    }
                    .foregroundStyle(.white.opacity(0.92))

                    Spacer(minLength: 70)

                    Text(item.displayTitle)
                        .font(.system(size: 34, weight: .semibold, design: .serif))
                        .tracking(-0.8)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)
                        .shadow(color: .black.opacity(0.3), radius: 12, y: 3)

                    HStack(spacing: 8) {
                        if !item.releaseYear.isEmpty { Text(item.releaseYear) }
                        Text("·")
                        if !item.rating.isEmpty {
                            Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(accent)
                            Text(item.rating)
                            Text("·")
                        }
                        Text(item.isTV ? "TELEVISION" : "MOTION PICTURE")
                    }
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(1.0)
                    .foregroundStyle(.white.opacity(0.82))

                    HStack(spacing: 10) {
                        Label("Play", systemImage: "play.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .frame(height: 40)
                            .background(accent, in: Capsule())
                        HStack(spacing: 7) {
                            Image(systemName: "info.circle")
                            Text("Details")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 17)
                        .frame(height: 40)
                        .background(.black.opacity(0.28), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.62), lineWidth: 1))
                    }
                    .padding(.top, 3)
                }
                .padding(19)
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(.white.opacity(0.16), lineWidth: 0.8)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private func violetCinemaPosterShelf(_ titles: [TMDBTitle], title: String) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(title).font(.system(size: 19, weight: .bold))
                    .foregroundStyle(theme.palette.primaryText)
                Spacer()
                Button("See All") {
                    if title.localizedCaseInsensitiveContains("series") { selectedHomeFilter = "Shows" }
                    else if title.localizedCaseInsensitiveContains("movie") { selectedHomeFilter = "Movies" }
                    else if title.localizedCaseInsensitiveContains("release") { onNavigate?("Movies") }
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent)
            }
            .padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 11) {
                    ForEach(Array(titles.prefix(12))) { item in
                        Button {
                            selectedResumePosition = 0
                            selectedTitle = item
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Group {
                                    if let url = item.posterURL {
                                        AsyncImage(url: url) { phase in
                                            if let image = phase.image { image.resizable().scaledToFill() }
                                            else { posterPlaceholder }
                                        }
                                    } else { posterPlaceholder }
                                }
                                .frame(width: 112, height: 164).clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                Text(item.displayTitle)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(theme.palette.primaryText)
                                    .lineLimit(2)
                                    .frame(width: 112, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private var violetCinemaContinueWatching: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("Continue Watching").font(.system(size: 19, weight: .bold)).foregroundStyle(theme.palette.primaryText)
                Spacer()
                Button("See All") { onNavigate?("Library") }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
            }.padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 11) {
                    ForEach(Array(watchHistory.continueWatching.prefix(8))) { entry in
                        Button {
                            selectedResumePosition = entry.isEpisode ? 0 : entry.position
                            selectedResumeEpisode = entry.isEpisode ? entry : nil
                            selectedTitle = entry.title
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .bottomLeading) {
                                    Group {
                                        if let url = entry.title.backdropURL ?? entry.title.posterURL {
                                            AsyncImage(url: url) { phase in
                                                if let image = phase.image { image.resizable().scaledToFill() }
                                                else { posterPlaceholder }
                                            }
                                        } else { posterPlaceholder }
                                    }
                                    .frame(width: 205, height: 104).clipped()
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(9)
                                        .background(.black.opacity(0.65), in: Circle())
                                        .padding(9)
                                    GeometryReader { proxy in
                                        Rectangle().fill(accent)
                                            .frame(width: proxy.size.width * CGFloat(min(max(entry.progress, 0), 1)), height: 3)
                                            .frame(maxHeight: .infinity, alignment: .bottomLeading)
                                    }
                                    .frame(width: 205, height: 104)
                                }
                                Text(entry.title.displayTitle)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(theme.palette.primaryText)
                                    .lineLimit(1).frame(width: 205, alignment: .leading)
                            }
                            .frame(width: 205, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }.padding(.horizontal, 18)
            }
        }
    }

    private var violetJournalIndex: some View {
        // A vertical ScrollView can let flexible HStack children claim more
        // than the visible width. Give each navigation tile a measured,
        // equal share of the actual viewport instead of four infinite widths.
        GeometryReader { viewport in
            let spacing: CGFloat = 8
            let tileWidth = max(0, (viewport.size.width - spacing * 3) / 4)

            HStack(spacing: spacing) {
                violetIndexButton("Movies", icon: "film") { onNavigate?("Movies") }
                    .frame(width: tileWidth)
                violetIndexButton("TV Shows", icon: "tv") { onNavigate?("Shows") }
                    .frame(width: tileWidth)
                violetIndexButton("Anime", icon: "play.rectangle") { onNavigate?("Anime") }
                    .frame(width: tileWidth)
                violetIndexButton("Categories", icon: "square.grid.2x2") {
                    categoryMediaType = "movie"
                    selectedHomeFilter = "Categories"
                    selectedGenre = nil
                    showCategoriesScreen = true
                }
                .frame(width: tileWidth)
            }
            .frame(width: viewport.size.width, alignment: .leading)
        }
        .frame(height: 61)
        .padding(.horizontal, 18)
    }

    private func violetIndexButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18), action)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(theme.palette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 61)
            .background(theme.palette.surface)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.palette.separator).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func violetJournalCoverStory(_ item: TMDBTitle) -> some View {
        Button {
            selectedResumePosition = 0
            selectedTitle = item
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    GeometryReader { proxy in
                        Group {
                            if let url = item.backdropURL ?? item.posterURL {
                                AsyncImage(url: url) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                    else { featuredPlaceholder }
                                }
                            } else { featuredPlaceholder }
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                    }
                    LinearGradient(colors: [.clear, .black.opacity(0.12), .black.opacity(0.88)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(selectedHomeFilter == "Movies" ? "COVER STORY  /  FILM" : selectedHomeFilter == "Shows" ? "COVER STORY  /  SERIES" : "THE ELIXOR JOURNAL")
                            .font(.system(size: 8, weight: .bold)).tracking(2.1).foregroundStyle(.white.opacity(0.9))
                        Text(item.displayTitle)
                            .font(.system(size: 36, weight: .medium, design: .serif)).tracking(-0.8)
                            .foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                        HStack(spacing: 8) {
                            if !item.releaseYear.isEmpty { Text(item.releaseYear) }
                            if !item.rating.isEmpty { Text("·"); Image(systemName: "star.fill").foregroundStyle(accent); Text(item.rating) }
                            Text("·"); Text(item.isTV ? "TELEVISION" : "MOTION PICTURE")
                        }
                        .font(.system(size: 8, weight: .semibold)).tracking(1).foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(20)
                }
                .frame(height: 365)
                Rectangle().fill(accent).frame(height: 2)
            }
            .background(theme.palette.surface)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
    }

    private func violetJournalTile(_ item: TMDBTitle, index: Int) -> some View {
        Button {
            selectedResumePosition = 0
            selectedTitle = item
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .topLeading) {
                    Group {
                        if let url = item.posterURL {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() }
                                else { posterPlaceholder }
                            }
                        } else { posterPlaceholder }
                    }
                    .frame(maxWidth: .infinity).frame(height: 222).clipped()
                    Text(String(format: "%02d", index + 1))
                        .font(.system(size: 13, weight: .medium, design: .serif))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.black.opacity(0.55))
                }
                Text(item.displayTitle)
                    .font(.system(size: 14, weight: .medium, design: .serif))
                    .foregroundStyle(theme.palette.primaryText).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    if !item.releaseYear.isEmpty { Text(item.releaseYear) }
                    if !item.rating.isEmpty { Text("·"); Text(item.rating) }
                }
                .font(.system(size: 9, weight: .medium)).foregroundStyle(theme.palette.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private func violetJournalDispatches(_ items: [TMDBTitle], title: String, eyebrow: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(eyebrow).font(.system(size: 8, weight: .bold)).tracking(2).foregroundStyle(accent)
                Text(title).font(.system(size: 25, weight: .medium, design: .serif)).foregroundStyle(theme.palette.primaryText)
            }
            .padding(.horizontal, 20)
            ForEach(Array(items.prefix(4).enumerated()), id: \.element.id) { index, item in
                Button {
                    selectedResumePosition = 0
                    selectedTitle = item
                } label: {
                    HStack(spacing: 13) {
                        Text(String(format: "%02d", index + 1))
                            .font(.system(size: 19, weight: .light, design: .serif)).foregroundStyle(accent)
                            .frame(width: 26, alignment: .leading)
                        Group {
                            if let url = item.posterURL {
                                AsyncImage(url: url) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                    else { posterPlaceholder }
                                }
                            } else { posterPlaceholder }
                        }
                        .frame(width: 57, height: 82).clipped()
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.displayTitle).font(.system(size: 15, weight: .medium, design: .serif))
                                .foregroundStyle(theme.palette.primaryText).lineLimit(2)
                            Text([item.releaseYear, item.isTV ? "SERIES" : "FILM"].filter { !$0.isEmpty }.joined(separator: "  /  "))
                                .font(.system(size: 8, weight: .semibold)).tracking(1).foregroundStyle(theme.palette.secondaryText)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.system(size: 10)).foregroundStyle(accent)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rectangle().fill(theme.palette.separator).frame(height: 1).padding(.leading, 59) }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var violetJournalContinueWatching: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("PICK UP WHERE YOU LEFT OFF").font(.system(size: 8, weight: .bold)).tracking(2).foregroundStyle(accent)
                Text("Your viewing, continued").font(.system(size: 25, weight: .medium, design: .serif)).foregroundStyle(theme.palette.primaryText)
            }.padding(.horizontal, 20)
            ForEach(Array(watchHistory.continueWatching.prefix(3))) { entry in
                Button {
                    selectedResumePosition = entry.isEpisode ? 0 : entry.position
                    selectedResumeEpisode = entry.isEpisode ? entry : nil
                    selectedTitle = entry.title
                } label: {
                    HStack(spacing: 12) {
                        Group {
                            if let url = entry.title.backdropURL ?? entry.title.posterURL {
                                AsyncImage(url: url) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                    else { posterPlaceholder }
                                }
                            } else { posterPlaceholder }
                        }
                        .frame(width: 112, height: 66).clipped()
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.title.displayTitle).font(.system(size: 14, weight: .medium, design: .serif)).foregroundStyle(theme.palette.primaryText).lineLimit(1)
                            Text("CONTINUE WATCHING").font(.system(size: 7, weight: .bold)).tracking(1.3).foregroundStyle(accent)
                        }
                        Spacer()
                        Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(accent)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func violetSectionFeature(_ item: TMDBTitle, eyebrow: String) -> some View {
        Button {
            selectedResumePosition = 0
            selectedTitle = item
        } label: {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { proxy in
                    Group {
                        if let url = item.backdropURL ?? item.posterURL {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() }
                                else { featuredPlaceholder }
                            }
                        } else { featuredPlaceholder }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                }
                LinearGradient(colors: [.clear, .black.opacity(0.25), .black.opacity(0.92)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 7) {
                    Text(eyebrow).font(.system(size: 7, weight: .bold)).tracking(2.3).foregroundStyle(accent)
                    Text(item.displayTitle)
                        .font(.system(size: 31, weight: .medium, design: .serif)).tracking(-0.6)
                        .foregroundStyle(.white).lineLimit(2)
                    HStack(spacing: 7) {
                        if !item.releaseYear.isEmpty { Text(item.releaseYear) }
                        Text("·")
                        Text(item.isTV ? "SERIES" : "FEATURE FILM")
                        if !item.rating.isEmpty { Text("·"); Text("★ (item.rating)") }
                    }.font(.system(size: 8, weight: .semibold)).tracking(0.7).foregroundStyle(.white.opacity(0.78))
                }.padding(19)
            }
            .frame(height: 270)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(alignment: .bottom) { Rectangle().fill(accent.opacity(0.75)).frame(height: 2) }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 22)
    }

    private func violetEditorialLead(eyebrow: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Rectangle().fill(accent).frame(width: 28, height: 2).padding(.bottom, 3)
            Text(eyebrow).font(.system(size: 8, weight: .bold)).tracking(2.4).foregroundStyle(accent)
            Text(title).font(.system(size: 27, weight: .medium, design: .serif)).tracking(-0.6)
                .foregroundStyle(theme.palette.primaryText).fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.system(size: 11)).foregroundStyle(theme.palette.secondaryText)
        }
        .padding(.horizontal, 22)
        .padding(.top, 2)
    }

    /// A quiet editorial index placed beneath the feature artwork. This replaces
    /// the persistent top category bar only in Violet Cinema; Original is untouched.
    private var violetBrowseDestinations: some View {
        HStack(spacing: 0) {
            violetBrowseButton(
                title: "Movies",
                subtitle: "FEATURE FILMS",
                symbol: "film",
                isSelected: selectedHomeFilter == "Movies"
            ) {
                withAnimation(.easeInOut(duration: 0.22)) {
                    selectedHomeFilter = "Movies"
                    selectedGenre = nil
                    isCategoryMenuPresented = false
                }
            }

            Rectangle()
                .fill(theme.palette.separator.opacity(0.8))
                .frame(width: 1, height: 43)

            violetBrowseButton(
                title: "Shows",
                subtitle: "SERIES",
                symbol: "tv",
                isSelected: selectedHomeFilter == "Shows"
            ) {
                withAnimation(.easeInOut(duration: 0.22)) {
                    selectedHomeFilter = "Shows"
                    selectedGenre = nil
                    isCategoryMenuPresented = false
                }
            }

            Rectangle()
                .fill(theme.palette.separator.opacity(0.8))
                .frame(width: 1, height: 43)

            violetBrowseButton(
                title: "Categories",
                subtitle: "BROWSE GENRES",
                symbol: "square.grid.2x2",
                isSelected: isCategoryMenuPresented || selectedGenre != nil
            ) {
                withAnimation(.easeInOut(duration: 0.28)) {
                    if isCategoryMenuPresented && selectedHomeFilter == "Categories" {
                        isCategoryMenuPresented = false
                        selectedHomeFilter = "For You"
                    } else {
                        selectedHomeFilter = "Categories"
                        selectedGenre = nil
                        isCategoryMenuPresented = true
                    }
                }
            }
        }
        .padding(.horizontal, VioletCinemaStyle.compactGutter)
        .padding(.top, 2)
        .padding(.bottom, 5)
        .accessibilityElement(children: .contain)
    }

    private func violetBrowseButton(
        title: String,
        subtitle: String,
        symbol: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .light))
                    .foregroundStyle(isSelected ? accent : theme.palette.primaryText.opacity(0.88))
                    .frame(height: 24)

                Text(title)
                    .font(.system(size: 12, weight: .medium, design: .serif))
                    .foregroundStyle(isSelected ? accent : theme.palette.primaryText)

                Text(subtitle)
                    .font(.system(size: 7, weight: .semibold))
                    .tracking(1.0)
                    .foregroundStyle(theme.palette.secondaryText.opacity(0.78))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 76)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(subtitle)")
    }

    private var homeCategoryBar: some View {
        VStack(spacing: 12) {
            if isVioletCinema { violetCategoryFilterPills } else { categoryFilterPills }
            if isCategoryMenuPresented {
                categoryPickerPanel
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 5)
        .onAppear {
            withAnimation(.linear(duration: 2.8).repeatForever(autoreverses: false)) {
                shimmerOffset = 1.8
            }
        }
    }

    private var violetCategoryFilterPills: some View {
        HStack(spacing: 0) {
            ForEach(["For You", "Movies", "Shows"], id: \.self) { category in
                let selected = selectedHomeFilter == category
                Button {
                    guard selectedHomeFilter != category || selectedGenre != nil || isCategoryMenuPresented else { return }
                    withAnimation(.easeInOut(duration: 0.22)) {
                        selectedHomeFilter = category
                        selectedGenre = nil
                        isCategoryMenuPresented = false
                    }
                } label: {
                    VStack(spacing: 9) {
                        Text(category.uppercased())
                            .font(.system(size: 10, weight: selected ? .bold : .medium))
                            .tracking(1.2)
                            .foregroundStyle(selected ? theme.palette.primaryText : theme.palette.secondaryText)
                        Capsule()
                            .fill(selected ? accent : .clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                    isCategoryMenuPresented.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Text("EXPLORE")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.0)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(isCategoryMenuPresented ? 180 : 0))
                }
                .foregroundStyle(isCategoryMenuPresented ? accent : theme.palette.secondaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 31)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.palette.separator)
                .frame(height: 1)
        }
    }

    private var categoryFilterPills: some View {
        HStack(spacing: 4) {
            ForEach(["For You", "Movies", "Shows"], id: \.self) { category in
                Button {
                    guard selectedHomeFilter != category || selectedGenre != nil || isCategoryMenuPresented else { return }
                    withAnimation(.easeInOut(duration: 0.22)) {
                        selectedHomeFilter = category
                        selectedGenre = nil
                        isCategoryMenuPresented = false
                    }
                } label: {
                    categoryFilterLabel(category)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
            Button {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                    isCategoryMenuPresented.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Explore")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(isCategoryMenuPresented ? 180 : 0))
                }
                .foregroundStyle(isCategoryMenuPresented || selectedGenre != nil ? Color.white : Color.white.opacity(0.72))
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background {
                    Capsule()
                        .fill(Color.white.opacity(isCategoryMenuPresented ? 0.12 : 0.045))
                        .overlay(Capsule().strokeBorder(
                            LinearGradient(colors: [accent.opacity(isCategoryMenuPresented ? 0.65 : 0.28), Color.white.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 1
                        ))
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
        }
        .padding(5)
        .background {
            Capsule().fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Color(red: 0.055, green: 0.065, blue: 0.095).opacity(0.88)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                .shadow(color: .black.opacity(0.28), radius: 15, x: 0, y: 7)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func categoryFilterLabel(_ category: String) -> some View {
        let selected = selectedHomeFilter == category
        ZStack {
            if selected {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(
                        LinearGradient(
                            colors: [
                                Color(red: 1.0, green: 0.91, blue: 0.70).opacity(0.38),
                                Color(red: 0.82, green: 0.65, blue: 0.34).opacity(0.17),
                                Color.white.opacity(0.035)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    ))
                    .overlay(Capsule().strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.72), accent.opacity(0.62), Color.white.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    ))
                    .shadow(color: accent.opacity(0.20), radius: 10, x: 0, y: 3)
                    .matchedGeometryEffect(id: "discovery-active-pill", in: categoryNamespace)
                    .overlay {
                        GeometryReader { geometry in
                            LinearGradient(
                                colors: [.clear, Color.white.opacity(0.42), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: geometry.size.width * 0.48)
                            .offset(x: shimmerOffset * geometry.size.width)
                            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
                            .mask(Capsule())
                        }
                    }
            }
            Text(category)
                .font(.system(size: 12, weight: selected ? .bold : .semibold))
                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.60))
                .padding(.horizontal, 10)
                .frame(height: 34)
        }
    }

    private var categoryPickerPanel: some View {
        VStack(alignment: .leading, spacing: 24) {
            Button {
                selectedHomeFilter = "For You"
                selectedGenre = nil
                showCategoriesScreen = false
                onDiscoveryFilterChange?(true)
            } label: {
                Label("Back to Discovery", systemImage: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 9) {
                Text("THE ELIXOR UNIVERSE")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(2.8)
                    .foregroundStyle(accent)
                Text("The genre index")
                    .font(.system(size: 34, weight: .medium, design: .serif))
                    .tracking(-0.8)
                    .foregroundStyle(theme.palette.primaryText)
                Text("Choose a world. We’ll find the stories.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.palette.secondaryText)
            }
            .padding(.top, 12)

            HStack(spacing: 8) {
                ForEach(["Movies", "TV", "Anime"], id: \.self) { option in
                    let value = option == "Movies" ? "movie" : (option == "TV" ? "tv" : "anime")
                    Button {
                        categoryMediaType = value
                    } label: {
                        Text(option.uppercased())
                            .font(.system(size: 9, weight: categoryMediaType == value ? .bold : .medium))
                            .tracking(1.1)
                            .foregroundStyle(categoryMediaType == value ? theme.palette.primaryText : theme.palette.secondaryText)
                            .padding(.horizontal, 13)
                            .frame(height: 34)
                            .background(categoryMediaType == value ? theme.palette.elevatedSurface : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(alignment: .top, spacing: 22) {
                genreIndexColumn(Array(categoryGenres.enumerated()).filter { $0.offset % 2 == 0 })
                genreIndexColumn(Array(categoryGenres.enumerated()).filter { $0.offset % 2 != 0 })
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 28)
    }

    private var categoryGenres: [(name: String, movieID: Int, tvID: Int)] {
        guard categoryMediaType == "anime" else { return genreOptions }
        let animeRelevantGenres: Set<String> = [
            "Action", "Adventure", "Animation", "Comedy", "Drama",
            "Family", "Fantasy", "Mystery", "Science Fiction"
        ]
        return genreOptions.filter { animeRelevantGenres.contains($0.name) }
    }

    private func genreIndexColumn(_ genres: [(offset: Int, element: (name: String, movieID: Int, tvID: Int))]) -> some View {
        VStack(spacing: 0) {
            ForEach(genres, id: \.element.name) { entry in
                let genre = entry.element
                Button {
                    Task {
                        let mediaType = categoryMediaType == "movie" ? "movie" : "tv"
                        selectedGenre = genre
                        genreMediaType = mediaType
                        genrePage = 1
                        selectedHomeFilter = "Categories"
                        spotlightIndex = 0
                        isCategoryMenuPresented = false
                        onDiscoveryFilterChange?(false)
                        await loadGenre(genre, mediaType: mediaType)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text(String(format: "%02d", entry.offset + 1))
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(accent)
                            Spacer(minLength: 2)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 8, weight: .medium))
                                .foregroundStyle(theme.palette.secondaryText.opacity(0.7))
                        }
                        Text(genre.name == "Science Fiction" ? "Sci-Fi" : genre.name)
                            .font(.system(size: 16, weight: .medium, design: .serif))
                            .tracking(-0.25)
                            .foregroundStyle(theme.palette.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Rectangle()
                            .fill(theme.palette.separator)
                            .frame(height: 1)
                    }
                    .padding(.top, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Explore \\(genre.name)")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func genreSymbol(for name: String) -> String {
        switch name {
        case "Action": return "bolt"
        case "Adventure": return "safari"
        case "Animation": return "wand.and.stars"
        case "Comedy": return "face.smiling"
        case "Crime": return "eye"
        case "Documentary": return "camera"
        case "Drama": return "theatermasks"
        case "Family": return "house"
        case "Fantasy": return "sparkles"
        case "Horror": return "moon.stars"
        case "Mystery": return "magnifyingglass"
        case "Romance": return "heart"
        case "Science Fiction": return "atom"
        case "Thriller": return "waveform.path.ecg"
        case "Holiday": return "snowflake"
        default: return "play.rectangle"
        }
    }

    private func genreTint(for name: String) -> Color {
        switch name {
        case "Action": return Color(red: 0.91, green: 0.61, blue: 0.30)
        case "Adventure": return Color(red: 0.79, green: 0.70, blue: 0.43)
        case "Animation": return Color(red: 0.68, green: 0.63, blue: 0.94)
        case "Comedy": return Color(red: 0.91, green: 0.73, blue: 0.43)
        case "Crime": return Color(red: 0.67, green: 0.73, blue: 0.83)
        case "Documentary": return Color(red: 0.51, green: 0.76, blue: 0.72)
        case "Drama": return Color(red: 0.82, green: 0.62, blue: 0.65)
        case "Family": return Color(red: 0.79, green: 0.75, blue: 0.52)
        case "Fantasy": return Color(red: 0.71, green: 0.61, blue: 0.92)
        case "Horror": return Color(red: 0.69, green: 0.68, blue: 0.77)
        case "Mystery": return Color(red: 0.56, green: 0.68, blue: 0.83)
        case "Romance": return Color(red: 0.91, green: 0.61, blue: 0.69)
        case "Science Fiction": return Color(red: 0.56, green: 0.76, blue: 0.89)
        case "Thriller": return Color(red: 0.79, green: 0.62, blue: 0.48)
        case "Holiday": return Color(red: 0.78, green: 0.83, blue: 0.77)
        default: return accent
        }
    }

    private var genreOptions: [(name: String, movieID: Int, tvID: Int)] {
        [
            ("Action", 28, 10759), ("Adventure", 12, 10759),
            ("Animation", 16, 16), ("Comedy", 35, 35),
            ("Crime", 80, 80), ("Documentary", 99, 99),
            ("Drama", 18, 18), ("Family", 10751, 10751),
            ("Fantasy", 14, 10765), ("Horror", 27, 0),
            ("Mystery", 9648, 9648), ("Romance", 10749, 0),
            ("Science Fiction", 878, 10765), ("Thriller", 53, 0),
            ("Holiday", -1, -1)
        ]
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.gray)

            TextField("Search movies and TV shows", text: $searchText)
                .font(.system(size: 15))
                .tint(accent)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: searchText) { newValue in
                    scheduleSearch(newValue)
                }

            if !searchText.isEmpty {
                Button {
                    searchTask?.cancel()
                    searchTask = nil
                    searchText = ""
                    searchResults = []
                    searchError = nil
                    isSearching = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.gray)
                }
            }
        }
        .padding(15)
        .background(isVioletCinema ? theme.palette.surface : Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: isVioletCinema ? 15 : 14))
        .overlay {
            if isVioletCinema {
                RoundedRectangle(cornerRadius: 15).strokeBorder(theme.palette.separator, lineWidth: 1)
            }
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var searchContent: some View {
        if searchText.isEmpty {
            Text("Search for a movie or series")
                .font(.system(size: 14))
                .foregroundStyle(.gray)
                .frame(maxWidth: .infinity)
                .padding(.top, 35)
        } else if isSearching {
            VStack(spacing: 10) {
                ProgressView().tint(accent)
                Text("Finding your next favorite…")
                    .font(.system(size: 12))
                    .foregroundStyle(.gray)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 35)
        } else if searchError != nil {
            Text("Search couldn't load. Check your connection and try again.")
                .font(.system(size: 13))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 30)
                .padding(.top, 35)
        } else if searchResults.isEmpty {
            Text("No results found for “\(searchText)”")
                .font(.system(size: 14))
                .foregroundStyle(.gray)
                .frame(maxWidth: .infinity)
                .padding(.top, 35)
        } else {
            LazyVGrid(
                columns: [
                    GridItem(.flexible()),
                    GridItem(.flexible()),
                    GridItem(.flexible())
                ],
                spacing: 16
            ) {
                ForEach(searchResults) { item in
                    posterCard(item, width: nil)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(accent)

            Text("Loading your entertainment…")
                .font(.system(size: 12))
                .foregroundStyle(.gray)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 45)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28))
                .foregroundStyle(accent)

            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)

            Button("Try Again") {
                Task {
                    await loadDiscovery()
                }
            }
            .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity)
        .padding(25)
    }

    private var continueWatchingRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Continue Watching")
                    .font(.system(size: 22, weight: .medium, design: .serif))
                    .foregroundStyle(theme.palette.primaryText)
                Spacer()
                Button {
                    selectedCollection = DiscoveryCollection(title: "Continue Watching", items: watchHistory.continueWatching.map(\.title))
                } label: {
                    HStack(spacing: 4) {
                        Text("See All")
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                    }.font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                }.buttonStyle(.plain)
            }.padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 11) {
                    ForEach(watchHistory.continueWatching) { entry in
                        Button {
                            selectedResumePosition = entry.isEpisode ? 0 : entry.position
                            selectedResumeEpisode = entry.isEpisode ? entry : nil
                            selectedTitle = entry.title
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .bottomLeading) {
                                    Group {
                                        if let url = entry.title.backdropURL ?? entry.title.posterURL {
                                            AsyncImage(url: url) { phase in
                                                if let image = phase.image { image.resizable().scaledToFill() }
                                                else { Rectangle().fill(Color.white.opacity(0.08)) }
                                            }
                                        } else {
                                            Rectangle().fill(Color.white.opacity(0.08))
                                        }
                                    }
                                    .frame(width: 226, height: 112).clipped()
                                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                        .padding(8).background(.black.opacity(0.45), in: Circle())
                                        .padding(9)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                                HStack(spacing: 8) {
                                    ProgressView(value: entry.progress).tint(accent).frame(width: 105)
                                    Spacer(minLength: 0)
                                    Text("\(Int(entry.progress * 100))%")
                                        .font(.system(size: 9, weight: .medium, design: .rounded))
                                        .foregroundStyle(.white.opacity(0.62))
                                }
                                Text(entry.isEpisode ? "\(entry.episodeCode ?? "") · \(entry.episodeName ?? entry.title.displayTitle)" : entry.title.displayTitle)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.78)).lineLimit(1)
                                    .frame(width: 226, alignment: .leading)
                            }.frame(width: 226, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 20)
            }
        }
    }

    @ViewBuilder
    private func featuredCard(_ item: TMDBTitle) -> some View {
        if isVioletCinema {
            violetFeaturedCard(item)
        } else {
    
            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    GeometryReader { geometry in
                        Group {
                            if let url = item.backdropURL ?? item.posterURL {
                                AsyncImage(url: url) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                    else { featuredPlaceholder }
                                }
                            } else { featuredPlaceholder }
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                    }
                    LinearGradient(
                        stops: [
                            .init(color: background.opacity(0.97), location: 0),
                            .init(color: background.opacity(0.82), location: 0.38),
                            .init(color: background.opacity(0.12), location: 0.78),
                            .init(color: background.opacity(0.30), location: 1)
                        ],
                        startPoint: .leading, endPoint: .trailing
                    )
                    LinearGradient(colors: [.clear, background.opacity(0.82)], startPoint: .center, endPoint: .bottom)
    
                    VStack(alignment: .leading, spacing: 10) {
                        Text("S P O T L I G H T")
                            .font(.system(size: 9, weight: .bold)).tracking(2.8).foregroundStyle(accent)
                        Text(item.displayTitle)
                            .font(.system(size: 34, weight: .semibold, design: .serif))
                            .foregroundStyle(Color(red: 0.97, green: 0.96, blue: 0.93))
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 235, alignment: .leading)
                        HStack(spacing: 7) {
                            if !item.releaseYear.isEmpty { Text(item.releaseYear) }
                            Text("·")
                            Text(item.isTV ? "SERIES" : "MOVIE")
                            Text("·")
                            if !item.rating.isEmpty {
                                Label(item.rating, systemImage: "star.fill")
                            }
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                        if let overview = item.overview, !overview.isEmpty {
                            Text(overview)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(.white.opacity(0.82))
                                .lineLimit(3).multilineTextAlignment(.leading)
                                .frame(maxWidth: 235, alignment: .leading)
                        }
                        HStack(spacing: 9) {
                            Button {
                                selectedResumePosition = 0
                                selectedTitle = item
                            } label: {
                                Label("Play", systemImage: "play.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 22).padding(.vertical, 11)
                                    .background(accent, in: RoundedRectangle(cornerRadius: 9))
                            }
                            Button {
                                selectedTitle = item
                            } label: {
                                Text("Details")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 20).padding(.vertical, 10)
                                    .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.7), lineWidth: 1))
                            }
                        }.buttonStyle(.plain).padding(.top, 2)
    
                    }
                    .padding(.leading, 22).padding(.vertical, 24)
                }
                .overlay(alignment: .bottom) {
                    HStack(spacing: 8) {
                        ForEach(Array(spotlightItems.indices), id: \.self) { index in
                            Button {
                                withAnimation(.easeInOut(duration: 0.35)) {
                                    spotlightIndex = index
                                }
                            } label: {
                                Capsule()
                                    .fill(index == spotlightIndex ? accent : .white.opacity(0.48))
                                    .frame(width: index == spotlightIndex ? 15 : 6, height: 6)
                                    .contentShape(Rectangle().inset(by: -8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Show spotlight \(index + 1)")
                        }
                    }
                    .padding(.bottom, 18)
                    .frame(maxWidth: .infinity)
                }
                .frame(height: 392)
                .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            .padding(.horizontal, 0)
            // Spotlight owns drag gestures that begin inside its bounds. This
            // prevents diagonal swipes from leaking into the parent Discovery
            // ScrollView and nudging the page vertically.
            .highPriorityGesture(
                DragGesture(minimumDistance: 14, coordinateSpace: .local)
                    .onEnded { value in
                        guard spotlightItems.count > 1 else { return }
                        let horizontal = value.translation.width
                        let vertical = value.translation.height
                        guard abs(horizontal) > 40,
                              abs(horizontal) > abs(vertical) * 1.2 else { return }
    
                        withAnimation(.easeInOut(duration: 0.35)) {
                            if horizontal < 0 {
                                spotlightIndex = (spotlightIndex + 1) % spotlightItems.count
                            } else {
                                spotlightIndex = (spotlightIndex - 1 + spotlightItems.count) % spotlightItems.count
                            }
                        }
                    }
            )
        }
    }

    private func violetFeaturedCard(_ item: TMDBTitle) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                GeometryReader { geometry in
                    Group {
                        if let url = item.backdropURL ?? item.posterURL {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() }
                                else { featuredPlaceholder }
                            }
                        } else { featuredPlaceholder }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                }

                LinearGradient(
                    stops: [
                        .init(color: theme.palette.background.opacity(0.08), location: 0),
                        .init(color: theme.palette.background.opacity(0.20), location: 0.30),
                        .init(color: theme.palette.background.opacity(0.92), location: 0.78),
                        .init(color: theme.palette.background, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                LinearGradient(
                    colors: [accent.opacity(0.18), .clear, .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        HStack(spacing: 6) {
                            Circle().fill(accent).frame(width: 5, height: 5)
                            Text("THE NIGHT'S FEATURE")
                                .font(.system(size: 8, weight: .bold))
                                .tracking(2.0)
                                .foregroundStyle(theme.palette.primaryText)
                        }
                        Spacer()
                        Text("0\(min(spotlightIndex + 1, 4))  /  04")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.palette.primaryText.opacity(0.82))
                    }

                    Spacer()

                    Text(item.displayTitle)
                        .font(.system(size: 37, weight: .medium, design: .serif))
                        .tracking(-0.8)
                        .foregroundStyle(theme.palette.primaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 290, alignment: .leading)

                    HStack(spacing: 8) {
                        if !item.releaseYear.isEmpty { Text(item.releaseYear) }
                        Text("·")
                        Text(item.isTV ? "SERIES" : "FEATURE FILM")
                        if !item.rating.isEmpty {
                            Text("·")
                            Label(item.rating, systemImage: "star.fill")
                                .labelStyle(.titleAndIcon)
                        }
                    }
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.65)
                    .foregroundStyle(theme.palette.secondaryText)

                    if let overview = item.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.palette.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: 300, alignment: .leading)
                            .padding(.top, 9)
                    }

                    HStack(spacing: 10) {
                        Button {
                            selectedResumePosition = 0
                            selectedTitle = item
                        } label: {
                            Label("Watch now", systemImage: "play.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 17)
                                .frame(height: 39)
                                .background(accent, in: Capsule())
                        }

                        Button {
                            selectedTitle = item
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "info.circle")
                                Text("Details")
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.palette.primaryText)
                            .padding(.horizontal, 16)
                            .frame(height: 39)
                            .background(theme.palette.surface.opacity(0.88), in: Capsule())
                            .overlay(Capsule().strokeBorder(theme.palette.separator, lineWidth: 1))
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 15)
                }
                .padding(20)
                .padding(.top, 8)
            }
            .frame(height: 405)
            .clipShape(RoundedRectangle(cornerRadius: VioletCinemaStyle.heroCornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: VioletCinemaStyle.heroCornerRadius, style: .continuous)
                    .strokeBorder(theme.palette.separator, lineWidth: 1)
            }

            HStack(spacing: 6) {
                ForEach(Array(spotlightItems.indices), id: \.self) { index in
                    Button {
                        withAnimation(.easeInOut(duration: 0.35)) { spotlightIndex = index }
                    } label: {
                        Capsule()
                            .fill(index == spotlightIndex ? accent : theme.palette.secondaryText.opacity(0.30))
                            .frame(width: index == spotlightIndex ? 22 : 5, height: 3)
                            .contentShape(Rectangle().inset(by: -8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show spotlight \(index + 1)")
                }
                Spacer()
                Text("CURATED FOR YOU")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(theme.palette.secondaryText.opacity(0.7))
            }
            .padding(.horizontal, 3)
            .padding(.top, 12)
        }
        .padding(.horizontal, VioletCinemaStyle.compactGutter)
        .highPriorityGesture(
            DragGesture(minimumDistance: 14, coordinateSpace: .local)
                .onEnded { value in
                    guard spotlightItems.count > 1 else { return }
                    let horizontal = value.translation.width
                    let vertical = value.translation.height
                    guard abs(horizontal) > 40, abs(horizontal) > abs(vertical) * 1.2 else { return }
                    withAnimation(.easeInOut(duration: 0.35)) {
                        spotlightIndex = horizontal < 0
                            ? (spotlightIndex + 1) % spotlightItems.count
                            : (spotlightIndex - 1 + spotlightItems.count) % spotlightItems.count
                    }
                }
        )
    }

    private func editorialHeading(eyebrow: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow.uppercased()).font(.system(size: 9, weight: .bold)).tracking(2.2).foregroundStyle(accent)
            Text(title).font(.system(size: 27, weight: .medium, design: .serif)).foregroundStyle(Color(red: 0.97, green: 0.96, blue: 0.93))
            Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.48))
        }.padding(.horizontal, 21).padding(.top, 4)
    }

    @MainActor
    private func loadSeasonalCollections() async {
        // Seasonal programming is date-aware and independent of permanent
        // Discovery sections, so removing Worlds does not remove holiday content.
        let month = Calendar.current.component(.month, from: Date())
        guard [11, 12, 1].contains(month) else {
            holidayTitles = []
            return
        }

        do {
            holidayTitles = try await TMDBService.shared.fetchHolidayTitles()
        } catch {
            print("Elixor seasonal collection error: \(error.localizedDescription)")
        }
    }

    private func rebuildAmethystShelfSnapshot() {
        guard isVioletCinema else { return }

        let continueKeys = continueWatchingTitleKeys
        lastAmethystContinueWatchingKeys = continueKeys
        let unique: ([TMDBTitle], Set<String>) -> [TMDBTitle] = { items, excluded in
            var seen = excluded
            return items.filter { seen.insert(self.discoveryTitleKey($0)).inserted }
        }

        let moviePopular = unique(movies.filter { !$0.isTV }, Set(topMovies.map(discoveryTitleKey)))
        let now = Date()
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: now) ?? .distantPast
        let movieNowPlayingEligible = nowPlayingMovies.filter {
            guard !$0.isTV, let date = $0.releaseDateValue else { return false }
            return date >= cutoff && date <= now
        }
        let movieNowPlaying = unique(
            movieNowPlayingEligible,
            Set(topMovies.map(discoveryTitleKey)).union(moviePopular.map(discoveryTitleKey))
        )
        let movieUpcomingEligible = upcomingMovies.filter {
            guard !$0.isTV, let date = $0.releaseDateValue else { return false }
            return date > now
        }
        let movieUpcoming = unique(
            movieUpcomingEligible,
            Set(topMovies.map(discoveryTitleKey))
                .union(moviePopular.map(discoveryTitleKey))
                .union(movieNowPlaying.map(discoveryTitleKey))
        ).sorted {
            ($0.releaseDateValue ?? .distantFuture) < ($1.releaseDateValue ?? .distantFuture)
        }
        let movieTopRated = unique(
            topRatedMovies.filter { !$0.isTV },
            Set(topMovies.map(discoveryTitleKey))
                .union(moviePopular.map(discoveryTitleKey))
                .union(movieNowPlaying.map(discoveryTitleKey))
                .union(movieUpcoming.map(discoveryTitleKey))
        )
        let movieTrending = unique(
            movieTrendingFeed.filter { !$0.isTV },
            Set(topMovies.map(discoveryTitleKey))
                .union(moviePopular.map(discoveryTitleKey))
                .union(movieNowPlaying.map(discoveryTitleKey))
                .union(movieUpcoming.map(discoveryTitleKey))
                .union(movieTopRated.map(discoveryTitleKey))
        )

        let showPopular = unique(shows.filter(\.isTV), Set(topShows.map(discoveryTitleKey)))
        let showTrending = unique(
            showTrendingFeed.filter(\.isTV),
            Set(topShows.map(discoveryTitleKey)).union(showPopular.map(discoveryTitleKey))
        )
        let showAiringToday = unique(
            airingTodayShows.filter(\.isTV),
            Set(topShows.map(discoveryTitleKey))
                .union(showPopular.map(discoveryTitleKey))
                .union(showTrending.map(discoveryTitleKey))
        )
        let showOnAir = unique(
            onTheAirShows.filter(\.isTV),
            Set(topShows.map(discoveryTitleKey))
                .union(showPopular.map(discoveryTitleKey))
                .union(showTrending.map(discoveryTitleKey))
                .union(showAiringToday.map(discoveryTitleKey))
        )
        let showTopRated = unique(
            topRatedShows.filter(\.isTV),
            Set(topShows.map(discoveryTitleKey))
                .union(showPopular.map(discoveryTitleKey))
                .union(showTrending.map(discoveryTitleKey))
                .union(showAiringToday.map(discoveryTitleKey))
                .union(showOnAir.map(discoveryTitleKey))
        )

        let weekly = unique(
            movieTrendingFeed + showTrendingFeed + nowPlayingMovies + topMovies + topShows,
            []
        ).filter { !continueKeys.contains(discoveryTitleKey($0)) }
        let trending = unique(movieTrending + showTrending, [])

        amethystShelfSnapshot = AmethystDiscoveryShelfSnapshot(
            weekly: weekly,
            trending: trending,
            moviePopular: moviePopular,
            movieNowPlaying: movieNowPlaying,
            movieUpcoming: movieUpcoming,
            movieTopRated: movieTopRated,
            movieTrending: movieTrending,
            showPopular: showPopular,
            showTrending: showTrending,
            showAiringToday: showAiringToday,
            showOnAir: showOnAir,
            showTopRated: showTopRated
        )
    }

    private func discoveryTitleKey(_ item: TMDBTitle) -> String {
        "\(item.mediaType)-\(item.id)"
    }

    private func uniqueDiscoveryTitles(_ items: [TMDBTitle], excluding excluded: Set<String> = []) -> [TMDBTitle] {
        var seen = excluded
        return items.filter { seen.insert(discoveryTitleKey($0)).inserted }
    }

    private var continueWatchingTitleKeys: Set<String> {
        Set(watchHistory.continueWatching.map { discoveryTitleKey($0.title) })
    }

    private var forYouPickedItems: [TMDBTitle] {
        let watchedKeys = Set(watchHistory.recentlyWatched.map { discoveryTitleKey($0.title) })
        let savedKeys = Set(myListStore.lists.flatMap(\.titles).map(discoveryTitleKey))
        let source = personalizedRecommendations.isEmpty ? (topRatedMovies + topRatedShows) : personalizedRecommendations
        let excluded = Set(spotlightItems.map(discoveryTitleKey))
            .union(continueWatchingTitleKeys)
            .union(watchedKeys)
            .union(savedKeys)
            .union(forYouTopMovieItems.map(discoveryTitleKey))
            .union(forYouTopShowItems.map(discoveryTitleKey))
        return uniqueDiscoveryTitles(source, excluding: excluded)
    }

    private var forYouTopMovieItems: [TMDBTitle] {
        Array(uniqueDiscoveryTitles(topMovies.filter { !$0.isTV }).prefix(10))
    }

    private var forYouTopShowItems: [TMDBTitle] {
        Array(uniqueDiscoveryTitles(topShows.filter(\.isTV)).prefix(10))
    }

    private var forYouTrendingItems: [TMDBTitle] {
        let used = Set(spotlightItems.map(discoveryTitleKey))
            .union(continueWatchingTitleKeys)
            .union(forYouPickedItems.map(discoveryTitleKey))
            .union(forYouTopMovieItems.map(discoveryTitleKey))
            .union(forYouTopShowItems.map(discoveryTitleKey))
        return uniqueDiscoveryTitles(trending, excluding: used)
    }

    private var forYouNowPlayingItems: [TMDBTitle] {
        let used = Set(spotlightItems.map(discoveryTitleKey))
            .union(continueWatchingTitleKeys)
            .union(forYouPickedItems.map(discoveryTitleKey))
            .union(forYouTopMovieItems.map(discoveryTitleKey))
            .union(forYouTopShowItems.map(discoveryTitleKey))
            .union(forYouTrendingItems.map(discoveryTitleKey))
        return uniqueDiscoveryTitles(nowPlayingMovies.filter { !$0.isTV }, excluding: used)
    }

    private var moviePopularItems: [TMDBTitle] {
        uniqueDiscoveryTitles(movies.filter { !$0.isTV }, excluding: Set(topMovies.map(discoveryTitleKey)))
    }

    private var movieNowPlayingItems: [TMDBTitle] {
        let now = Date()
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: now) ?? .distantPast
        let used = Set(topMovies.map(discoveryTitleKey)).union(moviePopularItems.map(discoveryTitleKey))
        let eligible = nowPlayingMovies.filter {
            guard !$0.isTV, let date = $0.releaseDateValue else { return false }
            return date >= cutoff && date <= now
        }
        return uniqueDiscoveryTitles(eligible, excluding: used)
    }

    private var movieUpcomingItems: [TMDBTitle] {
        let now = Date()
        let used = Set(topMovies.map(discoveryTitleKey))
            .union(moviePopularItems.map(discoveryTitleKey))
            .union(movieNowPlayingItems.map(discoveryTitleKey))
        let eligible = upcomingMovies.filter {
            guard !$0.isTV, let date = $0.releaseDateValue else { return false }
            return date > now
        }
        return uniqueDiscoveryTitles(eligible, excluding: used).sorted {
            ($0.releaseDateValue ?? .distantFuture) < ($1.releaseDateValue ?? .distantFuture)
        }
    }

    private var movieTopRatedItems: [TMDBTitle] {
        let used = Set(topMovies.map(discoveryTitleKey))
            .union(moviePopularItems.map(discoveryTitleKey))
            .union(movieNowPlayingItems.map(discoveryTitleKey))
            .union(movieUpcomingItems.map(discoveryTitleKey))
        return uniqueDiscoveryTitles(topRatedMovies.filter { !$0.isTV }, excluding: used)
    }

    private var movieTrendingItems: [TMDBTitle] {
        let used = Set(topMovies.map(discoveryTitleKey))
            .union(moviePopularItems.map(discoveryTitleKey))
            .union(movieNowPlayingItems.map(discoveryTitleKey))
            .union(movieUpcomingItems.map(discoveryTitleKey))
            .union(movieTopRatedItems.map(discoveryTitleKey))
        return uniqueDiscoveryTitles(movieTrendingFeed.filter { !$0.isTV }, excluding: used)
    }

    private var showPopularItems: [TMDBTitle] {
        uniqueDiscoveryTitles(shows.filter(\.isTV), excluding: Set(topShows.map(discoveryTitleKey)))
    }

    private var showTrendingItems: [TMDBTitle] {
        let used = Set(topShows.map(discoveryTitleKey)).union(showPopularItems.map(discoveryTitleKey))
        return uniqueDiscoveryTitles(showTrendingFeed.filter(\.isTV), excluding: used)
    }

    private var showAiringTodayItems: [TMDBTitle] {
        let used = Set(topShows.map(discoveryTitleKey))
            .union(showPopularItems.map(discoveryTitleKey))
            .union(showTrendingItems.map(discoveryTitleKey))
        return uniqueDiscoveryTitles(airingTodayShows.filter(\.isTV), excluding: used)
    }

    private var showOnAirItems: [TMDBTitle] {
        let used = Set(topShows.map(discoveryTitleKey))
            .union(showPopularItems.map(discoveryTitleKey))
            .union(showTrendingItems.map(discoveryTitleKey))
            .union(showAiringTodayItems.map(discoveryTitleKey))
        return uniqueDiscoveryTitles(onTheAirShows.filter(\.isTV), excluding: used)
    }

    private var showTopRatedItems: [TMDBTitle] {
        let used = Set(topShows.map(discoveryTitleKey))
            .union(showPopularItems.map(discoveryTitleKey))
            .union(showTrendingItems.map(discoveryTitleKey))
            .union(showAiringTodayItems.map(discoveryTitleKey))
            .union(showOnAirItems.map(discoveryTitleKey))
        return uniqueDiscoveryTitles(topRatedShows.filter(\.isTV), excluding: used)
    }

    private var featuredEditorialCollections: [(title: String, detail: String, items: [TMDBTitle])] {
        // Editorial collections are movie-only, deduplicated by TMDB identity rather
        // than backdrop URL. Artwork may be reused or absent without dropping a title.
        var candidates: [(String, String, [TMDBTitle])] = [
            ("Trending Now", "What's finding an audience", featuredTrendingMovies),
            ("Critics' Favorites", "The highest-rated stories", featuredCriticsMovies),
            ("Popular Right Now", "The movies everyone is watching", featuredPopularMovies)
        ]
        if !holidayTitles.isEmpty {
            candidates.append(("Holiday Movie Night", "Seasonal favorites", holidayTitles.filter { !$0.isTV }))
        }

        // Amethyst uses these editorial collections without the Original
        // For You spotlight/shelf exclusions. Keep only personal-history exclusions
        // so Collections does not evaluate unrelated spotlight-derived feeds.
        var usedTitleKeys = Set(continueWatchingTitleKeys)
            .union(watchHistory.recentlyWatched.map { discoveryTitleKey($0.title) })
            .union(myListStore.lists.flatMap { $0.titles }.map(discoveryTitleKey))
        if !isVioletCinema {
            usedTitleKeys.formUnion(spotlightItems.map(discoveryTitleKey))
            usedTitleKeys.formUnion(forYouPickedItems.map(discoveryTitleKey))
            usedTitleKeys.formUnion(forYouTopMovieItems.map(discoveryTitleKey))
            usedTitleKeys.formUnion(forYouTopShowItems.map(discoveryTitleKey))
            usedTitleKeys.formUnion(forYouTrendingItems.map(discoveryTitleKey))
            usedTitleKeys.formUnion(forYouNowPlayingItems.map(discoveryTitleKey))
        }
        var collections: [(title: String, detail: String, items: [TMDBTitle])] = []
        for (title, detail, items) in candidates {
            // Each editorial shelf is filled only from its own source feed.
            // Cross-collection duplicates are removed, never replaced with unrelated titles.
            let collectionItems = Array(uniqueDiscoveryTitles(items, excluding: usedTitleKeys).prefix(20))
            guard collectionItems.count == 20 else { continue }
            usedTitleKeys.formUnion(collectionItems.map(discoveryTitleKey))
            collections.append((title, detail, collectionItems))
        }
        guard collections.count > 1 else { return collections }
        let week = Calendar.current.component(.weekOfYear, from: Date())
        let offset = week % collections.count
        return Array(collections[offset...]) + Array(collections[..<offset])
    }

    private var featuredCollectionsSection: some View {
        let collections = featuredEditorialCollections
        return Group {
            if !collections.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    editorialHeading(eyebrow: "FRESHLY CURATED", title: "Featured collections", detail: "A rotating selection, refreshed with what's popular")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 11) {
                            ForEach(Array(collections.enumerated()), id: \.offset) { entry in
                                let collection = entry.element
                                Button {
                                    selectedCollection = DiscoveryCollection(title: collection.title, items: collection.items)
                                } label: {
                                    ZStack(alignment: .bottomLeading) {
                                        GeometryReader { geometry in
                                            if let url = collection.items.first?.backdropURL {
                                                AsyncImage(url: url) { phase in
                                                    if let image = phase.image {
                                                        image.resizable().scaledToFill()
                                                    } else {
                                                        featuredPlaceholder
                                                    }
                                                }
                                                .frame(width: geometry.size.width, height: geometry.size.height)
                                                .clipped()
                                            } else {
                                                featuredPlaceholder
                                            }
                                        }
                                        LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .center, endPoint: .bottom)
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(collection.title)
                                                .font(.system(size: 16, weight: .medium, design: .serif))
                                                .foregroundStyle(.white)
                                            Text(collection.detail.uppercased())
                                                .font(.system(size: 8, weight: .bold))
                                                .tracking(1)
                                                .foregroundStyle(.white.opacity(0.7))
                                        }
                                        .padding(14)
                                    }
                                    .frame(width: 205, height: 112)
                                    .clipShape(RoundedRectangle(cornerRadius: 15))
                                    .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.14), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
            }
        }
    }

    private func isInMyList(_ item: TMDBTitle) -> Bool {
        myListStore.contains(item)
    }

    private func toggleMyList(_ item: TMDBTitle) {
        myListStore.toggle(item)
    }

    private var selectedGenreGrid: some View {
        let items = selectedGenre?.name == "Holiday" ? holidayTitles : genreResults
        return VStack(alignment: .leading, spacing: 15) {
            Button {
                selectedGenre = nil
                selectedHomeFilter = "Categories"
            } label: {
                Label("All Categories", systemImage: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            HStack(alignment: .firstTextBaseline) {
                Text(selectedGenre?.name ?? "Categories")
                    .font(.system(size: 23, weight: .medium, design: .serif))
                    .foregroundStyle(Color(red: 0.97, green: 0.96, blue: 0.93))
                Spacer()
                Text("\(items.count) titles")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 20)

            if isLoadingGenre {
                ProgressView()
                    .tint(accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12),
                        GridItem(.flexible(), spacing: 12)
                    ],
                    alignment: .center,
                    spacing: 18
                ) {
                    ForEach(items) { item in
                        posterCard(item, width: nil)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .onAppear {
                                if item.id == items.last?.id {
                                    Task { await loadNextGenrePageIfNeeded() }
                                }
                            }
                    }
                }
                .padding(.horizontal, 20)
            }

            if isLoadingGenreMore {
                ProgressView().tint(accent).padding(.vertical, 18)
            } else if selectedGenre?.name != "Holiday", genrePage < genreTotalPages {
                Button("Load More") {
                    Task { await loadNextGenrePageIfNeeded() }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else if items.isEmpty {
                Text("No titles found in this category.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            }
        }
    }

    @MainActor
    private func loadNextGenrePageIfNeeded() async {
        guard let genre = selectedGenre,
              genre.name != "Holiday",
              genrePage < genreTotalPages,
              !isLoadingGenreMore else { return }
        let nextPage = genrePage + 1
        let genreID = genreMediaType == "tv" ? genre.tvID : genre.movieID
        guard genreID > 0 else { return }

        isLoadingGenreMore = true
        defer { isLoadingGenreMore = false }
        do {
            let page = try await TMDBService.shared.fetchByGenrePage(
                genreID,
                mediaType: genreMediaType,
                page: nextPage,
                originalLanguage: categoryMediaType == "anime" ? "ja" : nil
            )
            var existingIDs = Set(genreResults.map { "\($0.mediaType)-\($0.id)" })
            genreResults.append(contentsOf: page.results.filter {
                existingIDs.insert("\($0.mediaType)-\($0.id)").inserted
            })
            genrePage = nextPage
            genreTotalPages = page.totalPages
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadGenre(_ genre: (name: String, movieID: Int, tvID: Int), mediaType: String) async {
        genrePage = 1
        isLoadingGenreMore = false
        isLoadingGenre = true
        defer { isLoadingGenre = false }
        genreResults = []
        holidayTitles = []
        do {
            if genre.name == "Holiday" {
                holidayTitles = try await TMDBService.shared.fetchHolidayTitles()
                return
            }

            let genreID = mediaType == "tv" ? genre.tvID : genre.movieID
            guard genreID > 0 else {
                genreResults = []
                return
            }
            let page = try await TMDBService.shared.fetchByGenrePage(
                genreID,
                mediaType: mediaType,
                page: 1,
                originalLanguage: categoryMediaType == "anime" ? "ja" : nil
            )
            genreResults = uniqueDiscoveryTitles(page.results)
            genrePage = 1
            genreTotalPages = page.totalPages
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var featuredPlaceholder: some View {
        LinearGradient(
            colors: [
                Color(red: 0.16, green: 0.25, blue: 0.48),
                .black
            ],
            startPoint: .topTrailing,
            endPoint: .bottomLeading
        )
    }

    private var recommendationSeeds: [TMDBTitle] {
        // Start from recency, not feedback weight alone. Sorting only by
        // feedback allowed a few repeatedly watched superhero titles to
        // monopolize all seed slots and hide newer interests such as anime.
        var seen = Set<String>()
        let recentTitles = watchHistory.recentlyWatched.compactMap { entry -> TMDBTitle? in
            let title = entry.title
            let key = "\(title.mediaType)-\(title.id)"
            guard seen.insert(key).inserted else { return nil }
            return title
        }

        // Greedily include titles that introduce genres not represented yet.
        // This keeps the profile responsive to different kinds of viewing
        // while preserving recency and using feedback later in ranking.
        var selected: [TMDBTitle] = []
        var representedGenres = Set<Int>()
        for title in recentTitles {
            let genres = Set(title.genre_ids ?? [])
            let addsGenre = !genres.isEmpty && !genres.isSubset(of: representedGenres)
            if selected.count < 10 && (selected.count < 3 || addsGenre) {
                selected.append(title)
                representedGenres.formUnion(genres)
            }
            if selected.count == 10 { break }
        }

        if selected.count < 10 {
            for title in recentTitles where !selected.contains(where: {
                $0.id == title.id && $0.mediaType == title.mediaType
            }) {
                selected.append(title)
                if selected.count == 10 { break }
            }
        }
        return selected
    }

    private var recommendationSeedKey: String {
        // Amethyst does not load personalized recommendations. Keep its task
        // identity constant instead of rebuilding seed/history keys on every
        // Discovery body evaluation.
        guard !isVioletCinema else { return "amethyst-no-personalized-recommendations" }

        let seeds = recommendationSeeds
            .map { "\($0.mediaType)-\($0.id)" }
            .joined(separator: ",")
        let watched = Set(watchHistory.recentlyWatched.map {
            "\($0.title.mediaType)-\($0.title.id)"
        }).sorted().joined(separator: ",")
        let saved = Set(myListStore.lists.flatMap(\.titles).map {
            "\($0.mediaType)-\($0.id)"
        }).sorted().joined(separator: ",")
        // Restart the feed whenever watch history or any saved collection changes.
        return "\(selectedHomeFilter)|\(seeds)|W:\(watched)|S:\(saved)|F:\(watchHistory.feedbackRevision)"
    }

    @MainActor
    private func loadPersonalizedRecommendations() async {
        guard !isVioletCinema, selectedHomeFilter == "For You" else { return }
        let seeds = recommendationSeeds
        guard !seeds.isEmpty else {
            personalizedRecommendations = []
            return
        }

        // Keep the previous shelf visible while the new profile is computed.
        // Watched titles disappear immediately through forYouPickedItems filtering;
        // fresh recommendations replace the shelf as soon as the parallel fetch completes.
        let taskKey = recommendationSeedKey
        let watchedKeys = Set(watchHistory.recentlyWatched.map {
            "\($0.title.mediaType)-\($0.title.id)"
        })
        let savedKeys = Set(myListStore.lists.flatMap(\.titles).map {
            "\($0.mediaType)-\($0.id)"
        })

        var candidates: [String: TMDBTitle] = [:]
        var matchWeights: [String: Double] = [:]
        var rankTotals: [String: Double] = [:]
        var popularityTotals: [String: Double] = [:]
        var firstSeenOrder: [String] = []
        var animeCandidateKeys = Set<String>()
        var genreAffinityTotals: [Int: Double] = [:]
        var genreAffinityCounts: [Int: Int] = [:]

        func addCandidate(_ item: TMDBTitle, weight: Double, rank: Int, anime: Bool = false) {
            let key = "\(item.mediaType)-\(item.id)"
            guard !watchedKeys.contains(key), !savedKeys.contains(key) else { return }
            if candidates[key] == nil {
                candidates[key] = item
                firstSeenOrder.append(key)
            }
            matchWeights[key, default: 0] += weight
            rankTotals[key, default: 0] += Double(rank) * weight
            popularityTotals[key, default: 0] += (item.popularity ?? 0) * weight
            if anime { animeCandidateKeys.insert(key) }
        }

        // Fetch seed recommendations concurrently. The old implementation awaited
        // each title and genre sequentially, so a refresh could sit behind 15–20
        // network round-trips before Picked For You changed.
        // Recent viewing must move the shelf, not merely add a few titles at the end.
        // Seeds are ordered newest-first, so apply a clear recency multiplier while
        // retaining the existing feedback weight and multi-seed affinity blending.
        let weightedSeeds = seeds.enumerated().map { index, seed in
            let recencyMultiplier = 1.0 + Double(seeds.count - index - 1) * 0.45
            let profileWeight = watchHistory.recommendationWeight(for: seed)
            return (index, seed, profileWeight * recencyMultiplier)
        }
        var seedResults: [(Int, [Int], Double, [TMDBTitle])] = []
        await withTaskGroup(of: (Int, [Int], Double, [TMDBTitle]).self) { group in
            for (index, seed, seedWeight) in weightedSeeds {
                group.addTask {
                    var seedGenreIDs = seed.genre_ids ?? []
                    if seedGenreIDs.isEmpty {
                        do {
                            let details = try await TMDBService.shared.fetchTitleDetails(for: seed)
                            seedGenreIDs = details.genres?.map(\.id) ?? []
                        } catch {
                            print("Elixor genre profile error (\(seed.displayTitle)): \(error.localizedDescription)")
                        }
                    }

                    let results: [TMDBTitle]
                    do {
                        results = try await TMDBService.shared.fetchRecommendations(for: seed)
                    } catch {
                        print("Elixor recommendations seed error (\(seed.displayTitle)): \(error.localizedDescription)")
                        results = []
                    }
                    return (index, seedGenreIDs, seedWeight, results)
                }
            }

            for await result in group {
                seedResults.append(result)
            }
        }

        guard !Task.isCancelled, recommendationSeedKey == taskKey else { return }

        for (_, seedGenreIDs, seedWeight, results) in seedResults.sorted(by: { $0.0 < $1.0 }) {
            for genreID in Set(seedGenreIDs) {
                genreAffinityTotals[genreID, default: 0] += seedWeight
                genreAffinityCounts[genreID, default: 0] += 1
            }
            for (rank, item) in results.enumerated() {
                addCandidate(item, weight: seedWeight, rank: rank)
            }
        }

        guard !Task.isCancelled, recommendationSeedKey == taskKey else { return }

        // Discover matching genres in parallel across movies, TV, and anime.
        let discoveredGenres = Array(genreAffinityTotals.keys.sorted {
            let left = genreAffinityTotals[$0, default: 0] / Double(max(1, genreAffinityCounts[$0, default: 1]))
            let right = genreAffinityTotals[$1, default: 0] / Double(max(1, genreAffinityCounts[$1, default: 1]))
            return left > right
        }.prefix(4))

        var genreJobs: [(index: Int, genreID: Int, mediaType: String, weight: Double, anime: Bool, country: String?, language: String?)] = []
        for (genreIndex, genreID) in discoveredGenres.enumerated() {
            let profileWeight = genreAffinityTotals[genreID, default: 0] /
                Double(max(1, genreAffinityCounts[genreID, default: 1]))
            genreJobs.append((genreIndex * 4, genreID, "movie", 0.55 + profileWeight * 0.25, false, nil, nil))
            genreJobs.append((genreIndex * 4 + 1, genreID, "tv", 0.55 + profileWeight * 0.25, false, nil, nil))
            if genreID == 16 {
                genreJobs.append((genreIndex * 4 + 2, 16, "tv", 1.35 + profileWeight * 0.25, true, "JP", "ja"))
                genreJobs.append((genreIndex * 4 + 3, 16, "movie", 1.25 + profileWeight * 0.25, true, "JP", "ja"))
            }
        }

        var genreResults: [(Int, [TMDBTitle], Double, Bool)] = []
        await withTaskGroup(of: (Int, [TMDBTitle], Double, Bool).self) { group in
            for job in genreJobs {
                group.addTask {
                    do {
                        let response = try await TMDBService.shared.fetchByGenrePage(
                            job.genreID,
                            mediaType: job.mediaType,
                            page: 1,
                            originCountry: job.country,
                            originalLanguage: job.language
                        )
                        return (job.index, Array(response.results.prefix(30)), job.weight, job.anime)
                    } catch {
                        print("Elixor genre discovery error genre=\(job.genreID) media=\(job.mediaType): \(error.localizedDescription)")
                        return (job.index, [], job.weight, job.anime)
                    }
                }
            }

            for await result in group {
                genreResults.append(result)
            }
        }

        guard !Task.isCancelled, recommendationSeedKey == taskKey else { return }

        for (_, results, weight, isAnime) in genreResults.sorted(by: { $0.0 < $1.0 }) {
            for (rank, item) in results.enumerated() {
                addCandidate(item, weight: weight, rank: rank, anime: isAnime)
            }
        }

        guard !Task.isCancelled, recommendationSeedKey == taskKey else { return }

        func genreAffinityScore(for key: String) -> Double {
            guard let item = candidates[key],
                  let genreIDs = item.genre_ids,
                  !genreIDs.isEmpty else { return 0 }
            let scores = genreIDs.compactMap { genreID -> Double? in
                guard let total = genreAffinityTotals[genreID],
                      let count = genreAffinityCounts[genreID],
                      count > 0 else { return nil }
                return total / Double(count)
            }
            guard !scores.isEmpty else { return 0 }
            return scores.reduce(0, +) / Double(scores.count)
        }

        let orderIndex = Dictionary(uniqueKeysWithValues: firstSeenOrder.enumerated().map { ($1, $0) })
        let orderedKeys = firstSeenOrder.sorted { lhs, rhs in
            let leftMatches = matchWeights[lhs, default: 0]
            let rightMatches = matchWeights[rhs, default: 0]
            let leftScore = leftMatches + genreAffinityScore(for: lhs) * 0.85
            let rightScore = rightMatches + genreAffinityScore(for: rhs) * 0.85
            if abs(leftScore - rightScore) > 0.0001 { return leftScore > rightScore }
            let leftRank = rankTotals[lhs, default: 0] / max(0.25, leftMatches)
            let rightRank = rankTotals[rhs, default: 0] / max(0.25, rightMatches)
            if leftRank != rightRank { return leftRank < rightRank }
            let leftPopularity = popularityTotals[lhs, default: 0] / max(0.25, leftMatches)
            let rightPopularity = popularityTotals[rhs, default: 0] / max(0.25, rightMatches)
            if leftPopularity != rightPopularity { return leftPopularity > rightPopularity }
            return orderIndex[lhs, default: 0] < orderIndex[rhs, default: 0]
        }

        // Keep the row genuinely mixed. Japanese animation is important when
        // present in the profile, but it must not crowd out the other interests.
        var selectedKeys: [String] = []
        var selectedMediaCounts: [String: Int] = [:]
        var selectedAnimationCount = 0
        var selectedAnimeCount = 0

        for key in orderedKeys {
            guard selectedKeys.count < 12, let item = candidates[key] else { continue }
            let isAnime = animeCandidateKeys.contains(key)
            let isAnimation = item.genre_ids?.contains(16) ?? false
            let mediaType = item.mediaType

            // Cap anime-specific results and general animation separately.
            if isAnime && selectedAnimeCount >= 4 { continue }
            if isAnimation && selectedAnimationCount >= 6 { continue }

            // Prevent either movies or TV from taking the whole row when both exist.
            if selectedMediaCounts[mediaType, default: 0] >= 8 { continue }

            selectedKeys.append(key)
            selectedMediaCounts[mediaType, default: 0] += 1
            if isAnimation { selectedAnimationCount += 1 }
            if isAnime { selectedAnimeCount += 1 }
        }

        // Fill any remaining spaces without the media-type cap, while retaining
        // the animation caps and the global watched/My List exclusions.
        if selectedKeys.count < 12 {
            for key in orderedKeys where !selectedKeys.contains(key) {
                guard selectedKeys.count < 12, let item = candidates[key] else { continue }
                let isAnime = animeCandidateKeys.contains(key)
                let isAnimation = item.genre_ids?.contains(16) ?? false
                if isAnime && selectedAnimeCount >= 4 { continue }
                if isAnimation && selectedAnimationCount >= 6 { continue }
                selectedKeys.append(key)
                if isAnimation { selectedAnimationCount += 1 }
                if isAnime { selectedAnimeCount += 1 }
            }
        }
        personalizedRecommendations = selectedKeys.compactMap { candidates[$0] }
    }

    @ViewBuilder
    private func posterRow(title: String, items: [TMDBTitle], ranked: Bool = false) -> some View {
        if isVioletCinema {
            violetPosterRow(title: title, items: items, ranked: ranked)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    if !items.isEmpty {
                        Button {
                            selectedCollection = DiscoveryCollection(title: title, items: items, ranked: ranked)
                        } label: {
                            HStack(spacing: 4) { Text("See All"); Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)) }
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(items.prefix(ranked ? 10 : min(items.count, 12)).enumerated()), id: \.element.id) { index, item in
                            posterCard(item, width: 125, rank: ranked ? index + 1 : nil)
                        }
                    }.padding(.horizontal, 20)
                }
            }
        }
    }

    private func violetPosterRow(title: String, items: [TMDBTitle], ranked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ranked ? "THE CHART" : "ELIXOR SELECTION")
                        .font(.system(size: 7, weight: .bold)).tracking(2.1).foregroundStyle(accent)
                    Text(title)
                        .font(.system(size: 21, weight: .medium, design: .serif)).tracking(-0.35)
                        .foregroundStyle(theme.palette.primaryText)
                }
                Spacer()
                if !items.isEmpty {
                    Button { selectedCollection = DiscoveryCollection(title: title, items: items, ranked: ranked) } label: {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.palette.primaryText)
                            .frame(width: 29, height: 29)
                            .overlay(Circle().stroke(theme.palette.separator, lineWidth: 1))
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 22)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 15) {
                    ForEach(Array(items.prefix(ranked ? 10 : min(items.count, 12)).enumerated()), id: \.element.id) { index, item in
                        Button {
                            selectedResumePosition = 0
                            selectedTitle = item
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack(alignment: .bottomLeading) {
                                    Group {
                                        if let url = item.posterURL {
                                            AsyncImage(url: url) { phase in
                                                if let image = phase.image { image.resizable().scaledToFill() }
                                                else { posterPlaceholder }
                                            }
                                        } else { posterPlaceholder }
                                    }
                                    .frame(width: 132, height: 198).clipped()
                                    LinearGradient(colors: [.clear, .black.opacity(0.52)], startPoint: .center, endPoint: .bottom)
                                    if ranked {
                                        Text(String(format: "%02d", index + 1))
                                            .font(.system(size: 26, weight: .medium, design: .serif))
                                            .foregroundStyle(.white)
                                            .padding(10)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(accent.opacity(0.75)).frame(height: 1)
                                }
                                Text(item.displayTitle)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(theme.palette.primaryText)
                                    .lineLimit(2).multilineTextAlignment(.leading)
                                    .frame(width: 132, alignment: .leading)
                                HStack(spacing: 5) {
                                    if !item.releaseYear.isEmpty { Text(item.releaseYear) }
                                    if !item.rating.isEmpty {
                                        Text("·")
                                        Image(systemName: "star.fill").font(.system(size: 7)).foregroundStyle(accent)
                                        Text(item.rating)
                                    }
                                }
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(theme.palette.secondaryText)
                            }.frame(width: 132, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 22)
            }
        }
    }

    private func posterCard(_ item: TMDBTitle, width: CGFloat?, rank: Int? = nil) -> some View {
        Button {
            selectedResumePosition = 0
            selectedTitle = item
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Group {
                    if let url = item.posterURL {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image {
                                image
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                posterPlaceholder
                            }
                        }
                    } else {
                        posterPlaceholder
                    }
                }
                .frame(
                    width: width,
                    height: width == nil ? 155 : 187
                )
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topLeading) {
                    if let rank {
                        Text("#\(rank)")
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(.black.opacity(0.80), in: Capsule())
                            .overlay(Capsule().strokeBorder(accent.opacity(0.82), lineWidth: 1))
                            .padding(7)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(.white.opacity(0.10), lineWidth: 1)
                }

                Text(item.displayTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 4) {
                    if !item.rating.isEmpty {
                        Image(systemName: "star.fill")
                            .foregroundStyle(accent)
                        Text(item.rating)
                    }
                    if !item.releaseYear.isEmpty {
                        Text(item.rating.isEmpty ? item.releaseYear : "· " + item.releaseYear)
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(.gray)
            }
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private var posterPlaceholder: some View {
        ZStack {
            Color.white.opacity(0.07)

            Image(systemName: "film")
                .font(.system(size: 25))
                .foregroundStyle(.gray)
        }
    }

    @MainActor
    /// Populate the landing page with independent editorial feeds. The old
    /// one-request shortcut reused Trending as Top 10 and left the remaining
    /// shelves without data.
    private func loadVioletLanding() async {
        await loadDiscovery()
        if animeAiring.isEmpty {
            animeAiring = uniqueDiscoveryTitles(
                (try? await TMDBService.shared.fetchAnimeDiscover(mediaType: "tv", sortBy: "first_air_date.desc")) ?? []
            )
        }
    }

    private func loadDiscovery() async {
        guard !isLoading || trending.isEmpty else { return }

        isLoading = true
        errorMessage = nil
        let discoveryLoadStartedAt = DispatchTime.now().uptimeNanoseconds
        let initialFetchStartedAt = discoveryLoadStartedAt

        // First pages populate the screen quickly. Each category has its own
        // endpoint so Movie and Show shelves never accidentally mix media types.
        async let trendingTask: [TMDBTitle]? = try? await TMDBService.shared.fetchTrending()
        async let movieTrendingTask: [TMDBTitle]? = try? await TMDBService.shared.fetchTrendingMovies(page: 1)
        async let showTrendingTask: [TMDBTitle]? = try? await TMDBService.shared.fetchTrendingTV(page: 1)
        async let moviesTask: [TMDBTitle]? = try? await TMDBService.shared.fetchPopularMovies(page: 1)
        async let showsTask: [TMDBTitle]? = try? await TMDBService.shared.fetchPopularTV(page: 1)
        async let topMoviesTask: [TMDBTitle]? = try? await TMDBService.shared.fetchTopMovies()
        async let topShowsTask: [TMDBTitle]? = try? await TMDBService.shared.fetchTopTV()
        async let nowPlayingTask: [TMDBTitle]? = try? await TMDBService.shared.fetchNowPlayingMovies(page: 1)
        async let upcomingTask: [TMDBTitle]? = try? await TMDBService.shared.fetchUpcomingMovies(page: 1)
        async let topRatedMoviesTask: [TMDBTitle]? = try? await TMDBService.shared.fetchTopRatedMovies(page: 1)
        async let airingTodayTask: [TMDBTitle]? = try? await TMDBService.shared.fetchAiringTodayTV(page: 1)
        async let onTheAirTask: [TMDBTitle]? = try? await TMDBService.shared.fetchOnTheAirTV(page: 1)
        async let topRatedShowsTask: [TMDBTitle]? = try? await TMDBService.shared.fetchTopRatedTV(page: 1)

        let newTrending = await trendingTask ?? []
        let newMovieTrending = await movieTrendingTask ?? []
        let newShowTrending = await showTrendingTask ?? []
        let newMovies = await moviesTask ?? []
        let newShows = await showsTask ?? []
        let newTopMovies = await topMoviesTask ?? []
        let newTopShows = await topShowsTask ?? []
        let newNowPlaying = await nowPlayingTask ?? []
        let newUpcoming = await upcomingTask ?? []
        let newTopRatedMovies = await topRatedMoviesTask ?? []
        let newAiringToday = await airingTodayTask ?? []
        let newOnTheAir = await onTheAirTask ?? []
        let newTopRatedShows = await topRatedShowsTask ?? []
        ElixorPerformanceMetrics.record(
            "discovery.initial_fetch",
            elapsedNanoseconds: DispatchTime.now().uptimeNanoseconds - initialFetchStartedAt,
            itemCount: [newTrending, newMovieTrending, newShowTrending, newMovies, newShows, newTopMovies, newTopShows, newNowPlaying, newUpcoming, newTopRatedMovies, newAiringToday, newOnTheAir, newTopRatedShows].reduce(0) { $0 + $1.count },
            payloadBytes: 0
        )
        let initialAssemblyStartedAt = DispatchTime.now().uptimeNanoseconds

        trending = uniqueDiscoveryTitles(newTrending + newMovieTrending + newShowTrending)
        movieTrendingFeed = uniqueDiscoveryTitles(newMovieTrending)
        showTrendingFeed = uniqueDiscoveryTitles(newShowTrending)
        movies = uniqueDiscoveryTitles(newMovies.filter { !$0.isTV })
        shows = uniqueDiscoveryTitles(newShows.filter(\.isTV))
        topMovies = Array(uniqueDiscoveryTitles(newTopMovies.filter { !$0.isTV }).sorted {
            ($0.popularity ?? 0) > ($1.popularity ?? 0)
        }.prefix(10))
        topShows = Array(uniqueDiscoveryTitles(newTopShows.filter(\.isTV)).sorted {
            ($0.popularity ?? 0) > ($1.popularity ?? 0)
        }.prefix(10))
        print("Elixor Top 10 diagnostics: TMDB returned movies=\(newTopMovies.count), shows=\(newTopShows.count); unique chart entries movies=\(topMovies.count), shows=\(topShows.count)")
        nowPlayingMovies = uniqueDiscoveryTitles(newNowPlaying.filter { !$0.isTV })
        upcomingMovies = uniqueDiscoveryTitles(newUpcoming.filter { !$0.isTV })
        topRatedMovies = uniqueDiscoveryTitles(newTopRatedMovies.filter { !$0.isTV })
        airingTodayShows = uniqueDiscoveryTitles(newAiringToday.filter(\.isTV))
        onTheAirShows = uniqueDiscoveryTitles(newOnTheAir.filter(\.isTV))
        topRatedShows = uniqueDiscoveryTitles(newTopRatedShows.filter(\.isTV))

        featuredTrendingMovies = movieTrendingItems
        featuredPopularMovies = uniqueDiscoveryTitles(newMovies.filter { !$0.isTV })
        featuredCriticsMovies = uniqueDiscoveryTitles(newTopRatedMovies.filter { !$0.isTV })
        rebuildAmethystShelfSnapshot()
        ElixorPerformanceMetrics.record(
            "discovery.initial_assembly",
            elapsedNanoseconds: DispatchTime.now().uptimeNanoseconds - initialAssemblyStartedAt,
            itemCount: trending.count + movies.count + shows.count + topMovies.count + topShows.count + nowPlayingMovies.count + upcomingMovies.count + topRatedMovies.count + airingTodayShows.count + onTheAirShows.count + topRatedShows.count,
            payloadBytes: 0
        )
        isLoading = false

        // Dedicated Movies/Shows destinations should become interactive as soon
        // as their first page is ready. Do not hold tab navigation hostage while
        // the home feed downloads dozens of extra pages.
        if initialFilter != nil {
            ElixorPerformanceMetrics.record(
                "discovery.total_load",
                elapsedNanoseconds: DispatchTime.now().uptimeNanoseconds - discoveryLoadStartedAt,
                itemCount: trending.count + movies.count + shows.count,
                payloadBytes: 0
            )
            return
        }

        // Fetch three pages per feed. A failed page is isolated and cannot
        // erase successful results from another shelf.
        let expandedFetchStartedAt = DispatchTime.now().uptimeNanoseconds
        async let movieTrending2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTrendingMovies(page: 2)
        async let movieTrending3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTrendingMovies(page: 3)
        async let movieTrending4Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTrendingMovies(page: 4)
        async let movieTrending5Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTrendingMovies(page: 5)
        async let showTrending2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTrendingTV(page: 2)
        async let showTrending3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTrendingTV(page: 3)
        async let movies2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchPopularMovies(page: 2)
        async let movies3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchPopularMovies(page: 3)
        async let movies4Task: [TMDBTitle]? = try? await TMDBService.shared.fetchPopularMovies(page: 4)
        async let movies5Task: [TMDBTitle]? = try? await TMDBService.shared.fetchPopularMovies(page: 5)
        async let shows2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchPopularTV(page: 2)
        async let shows3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchPopularTV(page: 3)
        async let nowPlaying2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchNowPlayingMovies(page: 2)
        async let nowPlaying3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchNowPlayingMovies(page: 3)
        async let upcoming2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchUpcomingMovies(page: 2)
        async let upcoming3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchUpcomingMovies(page: 3)
        async let topRatedMovies2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTopRatedMovies(page: 2)
        async let topRatedMovies3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTopRatedMovies(page: 3)
        async let topRatedMovies4Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTopRatedMovies(page: 4)
        async let topRatedMovies5Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTopRatedMovies(page: 5)
        async let airingToday2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchAiringTodayTV(page: 2)
        async let airingToday3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchAiringTodayTV(page: 3)
        async let onTheAir2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchOnTheAirTV(page: 2)
        async let onTheAir3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchOnTheAirTV(page: 3)
        async let topRatedShows2Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTopRatedTV(page: 2)
        async let topRatedShows3Task: [TMDBTitle]? = try? await TMDBService.shared.fetchTopRatedTV(page: 3)

        // Resolve each async page separately so Swift's type checker doesn't
        // have to infer one enormous chained array-concatenation expression.
        let movieTrendingPage2 = (await movieTrending2Task) ?? []
        let movieTrendingPage3 = (await movieTrending3Task) ?? []
        let movieTrendingPage4 = (await movieTrending4Task) ?? []
        let movieTrendingPage5 = (await movieTrending5Task) ?? []
        let showTrendingPage2 = (await showTrending2Task) ?? []
        let showTrendingPage3 = (await showTrending3Task) ?? []

        var movieTrendingPages = newMovieTrending
        movieTrendingPages.append(contentsOf: movieTrendingPage2)
        movieTrendingPages.append(contentsOf: movieTrendingPage3)
        movieTrendingPages.append(contentsOf: movieTrendingPage4)
        movieTrendingPages.append(contentsOf: movieTrendingPage5)
        var showTrendingPages = newShowTrending
        showTrendingPages.append(contentsOf: showTrendingPage2)
        showTrendingPages.append(contentsOf: showTrendingPage3)

        let moviesPage2 = (await movies2Task) ?? []
        let moviesPage3 = (await movies3Task) ?? []
        let moviesPage4 = (await movies4Task) ?? []
        let moviesPage5 = (await movies5Task) ?? []
        var moviePages = newMovies
        moviePages.append(contentsOf: moviesPage2)
        moviePages.append(contentsOf: moviesPage3)
        moviePages.append(contentsOf: moviesPage4)
        moviePages.append(contentsOf: moviesPage5)

        let showsPage2 = (await shows2Task) ?? []
        let showsPage3 = (await shows3Task) ?? []
        var showPages = newShows
        showPages.append(contentsOf: showsPage2)
        showPages.append(contentsOf: showsPage3)

        let topMoviesPage2 = (await topRatedMovies2Task) ?? []
        let topMoviesPage3 = (await topRatedMovies3Task) ?? []
        let topMoviesPage4 = (await topRatedMovies4Task) ?? []
        let topMoviesPage5 = (await topRatedMovies5Task) ?? []
        var topMoviePages = newTopRatedMovies
        topMoviePages.append(contentsOf: topMoviesPage2)
        topMoviePages.append(contentsOf: topMoviesPage3)
        topMoviePages.append(contentsOf: topMoviesPage4)
        topMoviePages.append(contentsOf: topMoviesPage5)

        let nowPlayingPage2 = (await nowPlaying2Task) ?? []
        let nowPlayingPage3 = (await nowPlaying3Task) ?? []
        var nowPlayingPages = newNowPlaying
        nowPlayingPages.append(contentsOf: nowPlayingPage2)
        nowPlayingPages.append(contentsOf: nowPlayingPage3)

        let upcomingPage2 = (await upcoming2Task) ?? []
        let upcomingPage3 = (await upcoming3Task) ?? []
        var upcomingPages = newUpcoming
        upcomingPages.append(contentsOf: upcomingPage2)
        upcomingPages.append(contentsOf: upcomingPage3)

        let airingPage2 = (await airingToday2Task) ?? []
        let airingPage3 = (await airingToday3Task) ?? []
        var airingPages = newAiringToday
        airingPages.append(contentsOf: airingPage2)
        airingPages.append(contentsOf: airingPage3)

        let onAirPage2 = (await onTheAir2Task) ?? []
        let onAirPage3 = (await onTheAir3Task) ?? []
        var onAirPages = newOnTheAir
        onAirPages.append(contentsOf: onAirPage2)
        onAirPages.append(contentsOf: onAirPage3)

        let topShowsPage2 = (await topRatedShows2Task) ?? []
        let topShowsPage3 = (await topRatedShows3Task) ?? []
        var topShowPages = newTopRatedShows
        topShowPages.append(contentsOf: topShowsPage2)
        topShowPages.append(contentsOf: topShowsPage3)

        ElixorPerformanceMetrics.record(
            "discovery.expanded_fetch",
            elapsedNanoseconds: DispatchTime.now().uptimeNanoseconds - expandedFetchStartedAt,
            itemCount: movieTrendingPages.count + showTrendingPages.count + moviePages.count + showPages.count + topMoviePages.count + nowPlayingPages.count + upcomingPages.count + airingPages.count + onAirPages.count + topShowPages.count,
            payloadBytes: 0
        )
        let expandedAssemblyStartedAt = DispatchTime.now().uptimeNanoseconds
        let allMovieTrending = uniqueDiscoveryTitles(movieTrendingPages.filter { !$0.isTV })
        let allShowTrending = uniqueDiscoveryTitles(showTrendingPages.filter(\.isTV))

        movieTrendingFeed = allMovieTrending
        showTrendingFeed = allShowTrending
        movies = uniqueDiscoveryTitles(moviePages.filter { !$0.isTV })
        shows = uniqueDiscoveryTitles(showPages.filter(\.isTV))
        nowPlayingMovies = uniqueDiscoveryTitles(nowPlayingPages)
        upcomingMovies = uniqueDiscoveryTitles(upcomingPages)
        topRatedMovies = uniqueDiscoveryTitles(topMoviePages.filter { !$0.isTV })
        airingTodayShows = uniqueDiscoveryTitles(airingPages)
        onTheAirShows = uniqueDiscoveryTitles(onAirPages)
        topRatedShows = uniqueDiscoveryTitles(topShowPages)

        // Keep the Discovery-wide trending shelf rich while ensuring each
        // dedicated tab uses only its own media type and valid release dates.
        trending = uniqueDiscoveryTitles(newTrending + allMovieTrending + allShowTrending)
        rebuildAmethystShelfSnapshot()
        featuredTrendingMovies = uniqueDiscoveryTitles(allMovieTrending)
        featuredPopularMovies = uniqueDiscoveryTitles(movies.filter { !$0.isTV })
        featuredCriticsMovies = uniqueDiscoveryTitles(topRatedMovies.filter { !$0.isTV })

        if trending.isEmpty && movies.isEmpty && shows.isEmpty {
            errorMessage = "Discovery couldn't load. Check your connection and try again."
        }
        isLoading = false
        ElixorPerformanceMetrics.record(
            "discovery.expanded_assembly",
            elapsedNanoseconds: DispatchTime.now().uptimeNanoseconds - expandedAssemblyStartedAt,
            itemCount: trending.count + movies.count + shows.count + topRatedMovies.count + topRatedShows.count,
            payloadBytes: 0
        )
        ElixorPerformanceMetrics.record(
            "discovery.total_load",
            elapsedNanoseconds: DispatchTime.now().uptimeNanoseconds - discoveryLoadStartedAt,
            itemCount: trending.count + movies.count + shows.count,
            payloadBytes: 0
        )
    }

    @MainActor
    private func scheduleSearch(_ rawQuery: String) {
        searchTask?.cancel()

        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchResults = []
            searchError = nil
            isSearching = false
            return
        }

        isSearching = true
        searchError = nil
        searchTask = Task { @MainActor in
            do {
                // Wait until typing pauses so each keystroke does not trigger a TMDB request.
                try await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }

                let results = try await TMDBService.shared.searchTitles(query)
                guard !Task.isCancelled,
                      searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }

                searchResults = results
                isSearching = false
                searchTask = nil
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
                searchError = error.localizedDescription
                isSearching = false
                searchTask = nil
            }
        }
    }
}

// MARK: - Full Screen Title Details

struct ElixorTitleDetailView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var currentTitle: TMDBTitle
    private let resumePosition: Double
    private let resumeEpisode: ElixorWatchHistoryEntry?
    private let autoPlayOnOpen: Bool
    @State private var selectedEpisodeResumePosition: Double = 0
    @ObservedObject private var myListStore = MyListStore.shared
    @ObservedObject private var watchHistory = WatchHistoryStore.shared
    @State private var details: TMDBTitleDetails?
    @State private var cast: [TMDBCastMember] = []
    @State private var recommendations: [TMDBTitle] = []
    @State private var extras: [TMDBVideo] = []
    @State private var seasons: [TMDBSeasonSummary] = []
    @State private var selectedSeasonNumber: Int?
    @State private var episodes: [TMDBEpisode] = []
    @State private var expandedEpisodeID: Int?
    @State private var isLoadingEpisodes = false
    @State private var loadingEpisodeID: Int?
    @State private var playerDisplayTitle: String?
    @State private var activeEpisodeSeasonNumber: Int?
    @State private var activeEpisodeNumber: Int?
    @State private var activeEpisodeName: String?
    @State private var playbackRequestID = UUID()
    @State private var nextEpisodeForPlayback: TMDBEpisode?
    @State private var didAutoResumeEpisode = false
    @State private var isLoading = true

    @State private var isPreparingPlayback = false
    @State private var playbackStartupDate: Date?
    @State private var playbackError: String?
    @State private var streamURL: URL?
    @State private var availableStreams: [ElixorStreamCandidate] = []
    @State private var showPlayer = false
    @State private var selectedDetailTab = "Overview"
    @State private var showDownloadSources = false
    @State private var isFindingDownloadSources = false
    @State private var downloadStreams: [ElixorStreamCandidate] = []
    @State private var downloadSeasonNumber: Int?
    @State private var downloadEpisodeNumber: Int?
    @State private var downloadEpisodeName: String?
    @State private var downloadError: String?
    @State private var showDownloadConfirmation = false
    @State private var downloadConfirmationTask: Task<Void, Never>?

    @ObservedObject private var theme = ElixorThemeManager.shared
    private var accent: Color { theme.palette.accent }
    private var background: Color { theme.palette.background }
    private var isVioletCinema: Bool { theme.selectedThemeID == ElixorThemeManager.violetCinemaThemeID }

    init(title: TMDBTitle, resumePosition: Double = 0, resumeEpisode: ElixorWatchHistoryEntry? = nil, autoPlay: Bool = false) {
        _currentTitle = State(initialValue: title)
        self.resumePosition = resumePosition
        self.resumeEpisode = resumeEpisode
        self.autoPlayOnOpen = autoPlay
        _selectedEpisodeResumePosition = State(initialValue: resumeEpisode?.position ?? 0)
    }

    private var effectiveResumePosition: Double {
        // The detail screen stays mounted underneath the full-screen player.
        // Its incoming resumePosition can therefore be stale after a playback
        // session updates WatchHistoryStore. Always prefer the live persisted
        // entry, including a completed entry whose resume position is zero.
        let latestEntry = watchHistory.recentlyWatched.first {
            $0.title.id == currentTitle.id &&
            $0.title.mediaType == currentTitle.mediaType &&
            !$0.isEpisode
        }
        return latestEntry?.resumePosition ?? resumePosition
    }

    // Recover the latest saved episode when a show is opened from My List,
    // where no history entry was explicitly passed into this detail view.
    private var effectiveResumeEpisode: ElixorWatchHistoryEntry? {
        if let resumeEpisode { return resumeEpisode }
        guard currentTitle.isTV else { return nil }
        return watchHistory.recentlyWatched.first {
            $0.isEpisode &&
            $0.title.id == currentTitle.id &&
            $0.title.mediaType == currentTitle.mediaType
        }
    }

    var body: some View {
        ZStack {
            background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    heroSection
                    actionButtons.padding(.top, 18)
                    detailTabBar.padding(.top, 26)
                    Group {
                        switch selectedDetailTab {
                        case "Episodes": tvSeasonsSection
                        case "Cast & Crew": castSection
                        case "Trailers": extrasSection
                        case "Related": recommendationsSection
                        default: overviewContent
                        }
                    }
                    .padding(.top, 24)
                    .padding(.bottom, 48)
                }
            }
            .ignoresSafeArea(edges: .top)


        }
        .alert("Unable to play title", isPresented: Binding(
            get: { playbackError != nil },
            set: { if !$0 { playbackError = nil } }
        )) {
            Button("OK", role: .cancel) { playbackError = nil }
        } message: {
            Text(playbackError ?? "Something went wrong.")
        }
        .alert("Unable to find download sources", isPresented: Binding(
            get: { downloadError != nil },
            set: { if !$0 { downloadError = nil } }
        )) {
            Button("OK", role: .cancel) { downloadError = nil }
        } message: {
            Text(downloadError ?? "Try another title or episode.")
        }
        .sheet(isPresented: $showDownloadSources) {
            downloadSourcePicker
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
        .overlay(alignment: .top) {
            if showDownloadConfirmation {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Added to Downloads").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        Text("You can track progress in your Downloads library.").font(.system(size: 10)).foregroundStyle(.white.opacity(0.65))
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(accent.opacity(0.45), lineWidth: 1))
                .padding(.horizontal, 20).padding(.top, 58)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(30)
            }
        }
        .fullScreenCover(isPresented: $showPlayer) {
            ElixorPlaybackLaunchView(
                url: streamURL,
                title: playerDisplayTitle ?? currentTitle.displayTitle,
                historyTitle: currentTitle,
                resumePosition: playerDisplayTitle == nil ? effectiveResumePosition : selectedEpisodeResumePosition,
                historySeasonNumber: playerDisplayTitle == nil ? nil : activeEpisodeSeasonNumber,
                historyEpisodeNumber: playerDisplayTitle == nil ? nil : activeEpisodeNumber,
                historyEpisodeName: playerDisplayTitle == nil ? nil : activeEpisodeName,
                startupStartedAt: playbackStartupDate,
                nextEpisode: playerDisplayTitle == nil ? nil : nextEpisodeForPlayback,
                onPlayNextEpisode: playerDisplayTitle == nil ? nil : { episode in
                    Task { await playEpisode(episode) }
                },
                streams: $availableStreams
            )
        }
        .task(id: currentTitle.id) {
            await loadTitleInformation()
            if autoPlayOnOpen { await playCurrentTitle() }
        }
        .preferredColorScheme(.dark)
    }

    private var detailTabBar: some View {
        let tabs = currentTitle.isTV
            ? ["Episodes", "Overview", "Cast & Crew", "Trailers", "Related"]
            : ["Overview", "Cast & Crew", "Trailers", "Related"]
        return HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selectedDetailTab = tab }
                } label: {
                    VStack(spacing: 12) {
                        Text(tab)
                            .font(.system(size: 13, weight: selectedDetailTab == tab ? .semibold : .medium))
                            .foregroundStyle(selectedDetailTab == tab ? .white : .white.opacity(0.58))
                        Rectangle()
                            .fill(selectedDetailTab == tab ? accent : .clear)
                            .frame(height: 2)
                            .shadow(color: accent.opacity(0.7), radius: 5)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) }
    }

    private var overviewContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let overview = currentTitle.overview, !overview.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    sectionHeading("THE STORY")
                    Text(overview)
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineSpacing(5)
                        .padding(.horizontal, 22)
                }
            }
            ratingsSection
            metadataSection
        }
    }

    private var ratingsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("TMDB COMMUNITY RATING")
            ratingCard(
                title: "TMDB",
                score: currentTitle.rating,
                subtitle: "Community",
                symbol: "star.fill",
                color: accent
            )
            .padding(.horizontal, 22)
        }
    }

    private func ratingCard(title: String, score: String, subtitle: String, symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(score)
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.48))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.white.opacity(0.055))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.10), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 13))
    }

    private var extrasSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeading("OFFICIAL TRAILERS")
            if extras.isEmpty && isLoading {
                ProgressView().tint(accent).padding(.horizontal, 22)
            } else if extras.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("No videos available yet")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Official trailers will appear here when available.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.58))
                }
                .padding(.horizontal, 22)
            } else {
                LazyVStack(spacing: 15) {
                    ForEach(extras) { video in
                        if let url = video.youtubeURL {
                            Link(destination: url) {
                                HStack(spacing: 12) {
                                    ZStack(alignment: .center) {
                                        AsyncImage(url: video.thumbnailURL) { phase in
                                            if let image = phase.image {
                                                image.resizable().scaledToFill()
                                            } else {
                                                Rectangle().fill(Color.white.opacity(0.08))
                                            }
                                        }
                                        Image(systemName: "play.circle.fill")
                                            .font(.system(size: 31))
                                            .foregroundStyle(.white)
                                            .shadow(color: .black.opacity(0.7), radius: 8)
                                    }
                                    .frame(width: 142, height: 82)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(video.type.uppercased())
                                            .font(.system(size: 9, weight: .bold))
                                            .tracking(1.1)
                                            .foregroundStyle(accent)
                                        Text(video.name)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                        Text(video.site)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.white.opacity(0.48))
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                .padding(.horizontal, 22)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var heroSection: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { geometry in
                Group {
                    if let url = currentTitle.backdropURL {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() }
                            else { heroPlaceholder }
                        }
                    } else { heroPlaceholder }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
            .frame(height: 575)

            LinearGradient(stops: [
                .init(color: .black.opacity(0.42), location: 0.0),
                .init(color: .clear, location: 0.28),
                .init(color: background.opacity(0.22), location: 0.52),
                .init(color: background.opacity(0.94), location: 0.82),
                .init(color: background, location: 1.0)
            ], startPoint: .top, endPoint: .bottom)

            VStack(alignment: .leading, spacing: 13) {
                Text(currentTitle.isTV ? "ELIXOR SERIES" : "ELIXOR CINEMA")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(3.4)
                    .foregroundStyle(accent)
                Text(currentTitle.displayTitle.uppercased())
                    .font(.system(size: 34, weight: .light, design: .serif))
                    .tracking(2.5)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .black.opacity(0.55), radius: 12)
                HStack(spacing: 10) {
                    if !currentTitle.releaseYear.isEmpty { Text(currentTitle.releaseYear) }
                    Label(currentTitle.rating, systemImage: "star.fill").foregroundStyle(accent)
                    Text(currentTitle.isTV ? "SERIES" : "FILM")
                    if let runtime = details?.displayRuntime, !runtime.isEmpty { Text(runtime) }
                    if let genres = details?.genreNames, let first = genres.first { Text(first.uppercased()) }
                }
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(0.78))
                if let overview = currentTitle.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineSpacing(4)
                        .lineLimit(3)
                        .frame(maxWidth: 330, alignment: .leading)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)

            VStack {
                HStack(spacing: 15) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.black.opacity(0.38), in: Circle())
                    }
                    Spacer()
                    Text("E L I X O R")
                        .font(.system(size: 17, weight: .regular, design: .serif))
                        .tracking(4)
                        .foregroundStyle(accent)
                    Spacer()
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 19, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                }
                .padding(.horizontal, 20)
                .padding(.top, 54)
                Spacer()
            }
        }
        .frame(height: 575)
    }

    private var heroPlaceholder: some View {
        LinearGradient(
            colors: [
                Color(red: 0.16, green: 0.25, blue: 0.48),
                .black
            ],
            startPoint: .topTrailing,
            endPoint: .bottomLeading
        )
    }

    private var titleInformation: some View {
        HStack(alignment: .top, spacing: 15) {
            if let url = currentTitle.posterURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        posterPlaceholder
                    }
                }
                .frame(width: 105, height: 155)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            VStack(alignment: .leading, spacing: 9) {
                Text(currentTitle.displayTitle)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)

                if let runtime = details?.displayRuntime,
                   !runtime.isEmpty {
                    Label(runtime, systemImage: "clock")
                        .foregroundStyle(.white.opacity(0.65))
                }

                if let genres = details?.genreNames,
                   !genres.isEmpty {
                    Text(genres.joined(separator: "  •  "))
                        .foregroundStyle(.white.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if isLoading {
                    ProgressView()
                        .tint(accent)
                        .scaleEffect(0.8)
                }
            }
            .font(.system(size: 12, weight: .medium))

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
            Button {
                Task {
                    if let effectiveResumeEpisode {
                        await playSavedEpisode(effectiveResumeEpisode)
                    } else if currentTitle.isTV {
                        if episodes.isEmpty,
                           let firstSeason = seasons.first(where: { $0.season_number == 1 }) ?? seasons.first {
                            await loadSeason(firstSeason.season_number)
                        }
                        if let firstEpisode = episodes
                            .filter({ $0.episode_number > 0 })
                            .sorted(by: { $0.episode_number < $1.episode_number })
                            .first {
                            await playEpisode(firstEpisode)
                        } else {
                            playbackError = "Elixor couldn't load the first episode. Try selecting Season 1 manually."
                        }
                    } else {
                        await playCurrentTitle()
                    }
                }
            } label: {
                HStack(spacing: 9) {
                    if isPreparingPlayback {
                        ProgressView()
                            .tint(.black)
                    } else {
                        Image(systemName: "play.fill")
                    }

                    let hasResumePoint = effectiveResumeEpisode != nil
                        ? (effectiveResumeEpisode?.resumePosition ?? 0) > 15
                        : effectiveResumePosition > 15
                    Text(isPreparingPlayback ? "Finding your stream..." : (hasResumePoint ? (effectiveResumeEpisode != nil ? "Resume Episode" : "Resume") : "Play"))
                }
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(LinearGradient(colors: isVioletCinema ? [theme.palette.accent, theme.palette.secondaryAccent] : [Color(red: 1.0, green: 0.86, blue: 0.58), accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(isPreparingPlayback)
            .frame(maxWidth: .infinity)

            if !currentTitle.isTV {
            Button {
                Task { await beginDownloadFlow() }
            } label: {
                VStack(spacing: 6) {
                    if isFindingDownloadSources {
                        ProgressView().tint(accent)
                    } else {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 19, weight: .semibold))
                    }
                    Text("DOWNLOAD").font(.system(size: 8, weight: .bold)).tracking(0.8)
                }
                .foregroundStyle(accent)
                .frame(width: 82, height: 52)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(accent.opacity(0.42), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(isFindingDownloadSources || isPreparingPlayback)
            }
            }

            Menu {
                ForEach(myListStore.lists) { list in
                    Button {
                        if myListStore.contains(currentTitle, in: list.id) {
                            myListStore.remove(currentTitle, from: list.id)
                        } else {
                            myListStore.add(currentTitle, to: list.id)
                        }
                    } label: {
                        Label(list.name, systemImage: myListStore.contains(currentTitle, in: list.id) ? "checkmark.circle.fill" : "plus.circle")
                    }
                }
            } label: {
                let isAlreadyInAList = myListStore.lists.contains { myListStore.contains(currentTitle, in: $0.id) }
            Label(isAlreadyInAList ? "Added to List" : "Add to List", systemImage: isAlreadyInAList ? "checkmark" : "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(accent.opacity(0.38), lineWidth: 0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(.horizontal, 22)
    }

    private var downloadSourcePicker: some View {
        NavigationStack {
            ZStack {
                background.ignoresSafeArea()
                if downloadStreams.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle").font(.system(size: 32)).foregroundStyle(accent)
                        Text("No sources found").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        Text("Try again in a moment or choose another episode.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.58))
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Choose a source to save offline. Some providers only offer streaming links, which may not support direct downloads.")
                                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.58)).padding(.bottom, 4)
                            ForEach(downloadStreams, id: \.id) { stream in
                                Button {
                                    ElixorDownloadManager.shared.enqueue(
                                        url: stream.url,
                                        title: currentTitle,
                                        displayTitle: currentTitle.displayTitle,
                                        seasonNumber: downloadSeasonNumber,
                                        episodeNumber: downloadEpisodeNumber,
                                        episodeName: downloadEpisodeName
                                    )
                                    showDownloadSources = false
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { showDownloadConfirmation = true }
                                    downloadConfirmationTask?.cancel()
                                    downloadConfirmationTask = Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 2_800_000_000)
                                        guard !Task.isCancelled else { return }
                                        withAnimation(.easeInOut(duration: 0.22)) { showDownloadConfirmation = false }
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "arrow.down.circle.fill").font(.system(size: 23)).foregroundStyle(accent)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(stream.streamName).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                                            Text(stream.providerName).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                                        }
                                        Spacer()
                                        Text("DOWNLOAD").font(.system(size: 9, weight: .bold)).tracking(0.7).foregroundStyle(accent)
                                    }
                                    .padding(13)
                                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(18)
                    }
                }
            }
            .navigationTitle("Download Source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { showDownloadSources = false }.foregroundStyle(accent)
                }
            }
        }
    }

    @MainActor
    private func beginDownloadFlow(for requestedEpisode: TMDBEpisode? = nil) async {
        guard !isFindingDownloadSources else { return }
        isFindingDownloadSources = true
        downloadError = nil
        downloadStreams = []
        downloadSeasonNumber = nil
        downloadEpisodeNumber = nil
        downloadEpisodeName = nil
        defer { isFindingDownloadSources = false }

        if currentTitle.isTV {
            let episode: TMDBEpisode?
            if let requestedEpisode {
                episode = requestedEpisode
            } else if let resume = effectiveResumeEpisode {
                if let resumeSeasonNumber = resume.seasonNumber,
                   selectedSeasonNumber != resumeSeasonNumber {
                    await loadSeason(resumeSeasonNumber)
                }
                episode = episodes.first { $0.season_number == resume.seasonNumber && $0.episode_number == resume.episodeNumber }
            } else {
                if episodes.isEmpty, let firstSeason = seasons.first(where: { $0.season_number == 1 }) ?? seasons.first {
                    await loadSeason(firstSeason.season_number)
                }
                episode = episodes.filter { $0.episode_number > 0 }.sorted { $0.episode_number < $1.episode_number }.first
            }
            guard let episode else {
                downloadError = "Elixor couldn't load an episode to download. Open Episodes and choose a season first."
                return
            }
            downloadSeasonNumber = episode.season_number
            downloadEpisodeNumber = episode.episode_number
            downloadEpisodeName = episode.name
            downloadStreams = await ElixorPlaybackService.shared.findStreams(
                for: currentTitle,
                seasonNumber: episode.season_number,
                episodeNumber: episode.episode_number
            ) { stream in
                if !downloadStreams.contains(where: { $0.id == stream.id }) { downloadStreams.append(stream) }
            }
        } else {
            downloadStreams = await ElixorPlaybackService.shared.findStreams(for: currentTitle) { stream in
                if !downloadStreams.contains(where: { $0.id == stream.id }) { downloadStreams.append(stream) }
            }
        }
        if downloadStreams.isEmpty {
            downloadError = "No sources were found for download. Check your enabled providers and try again."
        } else {
            showDownloadSources = true
        }
    }

    private var tvSeasonsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeading("EPISODES")

            if seasons.isEmpty && isLoading {
                ProgressView().tint(accent).padding(.horizontal, 22)
            } else if seasons.isEmpty {
                Text("Season information unavailable.")
                    .font(.system(size: 12))
                    .foregroundStyle(.gray)
                    .padding(.horizontal, 22)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(seasons) { season in
                            Button {
                                Task { await loadSeason(season.season_number) }
                            } label: {
                                Text(season.name.isEmpty ? "Season \(season.season_number)" : season.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(selectedSeasonNumber == season.season_number ? .black : .white)
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 10)
                                    .background(selectedSeasonNumber == season.season_number ? accent : Color.white.opacity(0.10))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 22)
                }

                if isLoadingEpisodes {
                    ProgressView().tint(accent).padding(.vertical, 20)
                } else if episodes.isEmpty {
                    Text("No episodes available for this season.")
                        .font(.system(size: 12))
                        .foregroundStyle(.gray)
                        .padding(.horizontal, 22)
                } else {
                    LazyVStack(spacing: 13) {
                        ForEach(episodes) { episode in
                            HStack(alignment: .top, spacing: 12) {
                                Button {
                                    Task { await playEpisode(episode) }
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.08))
                                        if let url = episode.stillURL {
                                            AsyncImage(url: url) { phase in
                                                if let image = phase.image { image.resizable().scaledToFill() }
                                                else { Image(systemName: "play.rectangle").foregroundStyle(.gray) }
                                            }
                                        } else {
                                            Image(systemName: "play.rectangle").foregroundStyle(.gray)
                                        }
                                        if loadingEpisodeID == episode.id {
                                            ProgressView().tint(.white).padding(8).background(.black.opacity(0.6)).clipShape(Circle())
                                        } else {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(.white)
                                                .padding(10)
                                                .background(.black.opacity(0.65))
                                                .clipShape(Circle())
                                        }
                                    }
                                    .frame(width: 142, height: 82)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                }
                                .buttonStyle(.plain)
                                .disabled(loadingEpisodeID != nil)

                                Button {
                                    withAnimation(.easeInOut(duration: 0.22)) {
                                        expandedEpisodeID = expandedEpisodeID == episode.id ? nil : episode.id
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("\(episode.displayCode)  ·  \(episode.name)")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        HStack(spacing: 8) {
                                            if !episode.displayRuntime.isEmpty { Text(episode.displayRuntime) }
                                            if !episode.rating.isEmpty {
                                                Label(episode.rating, systemImage: "star.fill").foregroundStyle(accent)
                                            }
                                        }
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.55))
                                        if let overview = episode.overview, !overview.isEmpty {
                                            Text(overview)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.white.opacity(0.72))
                                                .lineLimit(expandedEpisodeID == episode.id ? nil : 3)
                                                .multilineTextAlignment(.leading)
                                            HStack(spacing: 4) {
                                                Text(expandedEpisodeID == episode.id ? "Show less" : "Read full description")
                                                Image(systemName: expandedEpisodeID == episode.id ? "chevron.up" : "chevron.down")
                                            }
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(accent)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(loadingEpisodeID != nil)
                                Button {
                                    Task { await beginDownloadFlow(for: episode) }
                                } label: {
                                    Image(systemName: isFindingDownloadSources && downloadSeasonNumber == episode.season_number && downloadEpisodeNumber == episode.episode_number ? "hourglass" : "arrow.down.to.line")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(accent)
                                        .frame(width: 36, height: 36)
                                        .background(accent.opacity(0.12), in: Circle())
                                        .overlay(Circle().stroke(accent.opacity(0.35), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .disabled(isFindingDownloadSources || loadingEpisodeID != nil)
                                .accessibilityLabel("Download \(episode.displayCode)")
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .background(Color.white.opacity(0.055))
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                        }
                    }
                    .padding(.horizontal, 22)
                }
            }
        }
    }

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeading("DETAILS")

            HStack {
                Text("Release year")
                Spacer()
                Text(currentTitle.releaseYear.isEmpty ? "Unknown" : currentTitle.releaseYear)
            }

            HStack {
                Text("Content type")
                Spacer()
                Text(currentTitle.isTV ? "Television" : "Movie")
            }

            HStack {
                Text("TMDB rating")
                Spacer()
                Label(currentTitle.rating, systemImage: "star.fill")
                    .foregroundStyle(accent)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white.opacity(0.7))
        .padding(.horizontal, 22)
    }

    private var castSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionHeading("CAST")

            if cast.isEmpty && isLoading {
                ProgressView()
                    .tint(accent)
                    .padding(.horizontal, 22)
            } else if cast.isEmpty {
                Text("Cast information unavailable.")
                    .font(.system(size: 12))
                    .foregroundStyle(.gray)
                    .padding(.horizontal, 22)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(cast) { member in
                            VStack(alignment: .leading, spacing: 5) {
                                Group {
                                    if let url = member.profileURL {
                                        AsyncImage(url: url) { phase in
                                            if let image = phase.image {
                                                image
                                                    .resizable()
                                                    .scaledToFill()
                                            } else {
                                                castPlaceholder
                                            }
                                        }
                                    } else {
                                        castPlaceholder
                                    }
                                }
                                .frame(width: 92, height: 112)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 10))

                                Text(member.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .frame(width: 92, alignment: .leading)

                                if let character = member.character {
                                    Text(character)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.gray)
                                        .lineLimit(2)
                                        .frame(width: 92, alignment: .leading)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 22)
                }
            }
        }
    }

    private var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionHeading("MORE LIKE THIS")

            if recommendations.isEmpty && isLoading {
                ProgressView()
                    .tint(accent)
                    .padding(.horizontal, 22)
            } else if recommendations.isEmpty {
                Text("No recommendations available.")
                    .font(.system(size: 12))
                    .foregroundStyle(.gray)
                    .padding(.horizontal, 22)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible()),
                        GridItem(.flexible()),
                        GridItem(.flexible())
                    ],
                    spacing: 16
                ) {
                    ForEach(recommendations) { item in
                        Button {
                            currentTitle = item
                            details = nil
                            cast = []
                            recommendations = []
                            extras = []
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Group {
                                    if let url = item.posterURL {
                                        AsyncImage(url: url) { phase in
                                            if let image = phase.image {
                                                image
                                                    .resizable()
                                                    .scaledToFill()
                                            } else {
                                                posterPlaceholder
                                            }
                                        }
                                    } else {
                                        posterPlaceholder
                                    }
                                }
                                .frame(height: 155)
                                .frame(maxWidth: .infinity)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 9))

                                Text(item.displayTitle)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 22)
            }
        }
    }

    private var posterPlaceholder: some View {
        ZStack {
            Color.white.opacity(0.08)
            Image(systemName: "film")
                .font(.system(size: 24))
                .foregroundStyle(.gray)
        }
    }

    private var castPlaceholder: some View {
        ZStack {
            Color.white.opacity(0.08)
            Image(systemName: "person.fill")
                .font(.system(size: 28))
                .foregroundStyle(.gray)
        }
    }

    private func sectionHeading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .tracking(2)
            .foregroundStyle(accent)
            .padding(.horizontal, 22)
    }

    @MainActor
    private func loadSeason(_ seasonNumber: Int, force: Bool = false) async {
        guard force || selectedSeasonNumber != seasonNumber || episodes.isEmpty else { return }
        selectedSeasonNumber = seasonNumber
        episodes = []
        isLoadingEpisodes = true
        defer { isLoadingEpisodes = false }
        do {
            let season = try await TMDBService.shared.fetchTVSeason(
                showID: currentTitle.id,
                seasonNumber: seasonNumber
            )
            guard selectedSeasonNumber == seasonNumber else { return }
            episodes = season.episodes.sorted { $0.episode_number < $1.episode_number }
        } catch {
            print("Elixor season load error: \(error.localizedDescription)")
        }
    }

    @MainActor
    private func presentPlayerImmediately() {
        // Rotate before presenting the full-screen launch animation or beginning source discovery.
        ElixorOrientation.set(.landscape)
        showPlayer = true
    }

    @MainActor
    private func playSavedEpisode(_ entry: ElixorWatchHistoryEntry) async {
        guard !isPreparingPlayback,
              let seasonNumber = entry.seasonNumber,
              let episodeNumber = entry.episodeNumber else { return }

        isPreparingPlayback = true
        defer { isPreparingPlayback = false }

        // Orientation is requested exactly once when playEpisode presents the
        // full-screen player, after any required season lookup has completed.
        let savedEpisodeIsLoaded = episodes.contains {
            $0.season_number == seasonNumber && $0.episode_number == episodeNumber
        }
        if selectedSeasonNumber != seasonNumber || !savedEpisodeIsLoaded {
            // Recents can outlive the in-memory season cache. Reload the exact
            // season rather than trusting a stale episode array from another view.
            await loadSeason(seasonNumber, force: true)
        }

        guard let episode = episodes.first(where: {
            $0.season_number == seasonNumber && $0.episode_number == episodeNumber
        }) else {
            playbackError = "Elixor couldn't find S\(String(format: "%02d", seasonNumber))E\(String(format: "%02d", episodeNumber)) in the show's episode list. Try opening that season and selecting the episode directly."
            return
        }

        await playEpisode(episode, resumePositionOverride: entry.resumePosition)
    }

    @MainActor
    private func playEpisode(_ episode: TMDBEpisode, resumePositionOverride: Double? = nil) async {
        guard loadingEpisodeID == nil else { return }
        loadingEpisodeID = episode.id
        let playerAlreadyPresented = showPlayer
        if !playerAlreadyPresented {
            playbackStartupDate = Date()
            streamURL = nil
            availableStreams = []
            presentPlayerImmediately()
        }
        let requestID = UUID()
        playbackRequestID = requestID
        ElixorDiagnostics.shared.log("EPISODE_REQUEST title=\(currentTitle.displayTitle) season=\(episode.season_number) episode=\(episode.episode_number) code=\(episode.displayCode)")
        selectedEpisodeResumePosition = resumePositionOverride ?? watchHistory.resumePosition(for: currentTitle, seasonNumber: episode.season_number, episodeNumber: episode.episode_number)
        activeEpisodeSeasonNumber = episode.season_number
        activeEpisodeNumber = episode.episode_number
        activeEpisodeName = episode.name
        nextEpisodeForPlayback = nil
        Task { @MainActor in
            let requestedSeason = episode.season_number
            let requestedEpisode = episode.episode_number
            let foundNextEpisode = await findNextEpisode(after: episode)
            // A slower lookup from the previous episode must never overwrite the
            // next-episode target for the episode that is now playing.
            guard activeEpisodeSeasonNumber == requestedSeason,
                  activeEpisodeNumber == requestedEpisode else { return }
            nextEpisodeForPlayback = foundNextEpisode
            ElixorDiagnostics.shared.log("NEXT_EPISODE_LOOKUP current=S\(requestedSeason)E\(requestedEpisode) next=\(foundNextEpisode?.displayCode ?? "none")")
        }
        playerDisplayTitle = "\(currentTitle.displayTitle) · \(episode.displayCode) · \(episode.name)"
        playbackError = nil
        availableStreams = []
        defer { loadingEpisodeID = nil }

        var didSelectInitialStream = false
        let streams = await ElixorPlaybackService.shared.findStreams(
            for: currentTitle,
            seasonNumber: episode.season_number,
            episodeNumber: episode.episode_number
        ) { stream in
            guard playbackRequestID == requestID else {
                ElixorDiagnostics.shared.log("STALE_STREAM_IGNORED requested=\(episode.displayCode) source=\(stream.streamName)")
                return
            }
            ElixorDiagnostics.shared.log("EPISODE_STREAM_SELECTED requested=\(episode.displayCode) source=\(stream.streamName)")
            if !availableStreams.contains(where: { $0.id == stream.id }) {
                availableStreams.append(stream)
            }
            if !didSelectInitialStream, stream.isPlayableSource {
                didSelectInitialStream = true
                streamURL = stream.url
                showPlayer = true
                ElixorDiagnostics.shared.log("EPISODE_INITIAL_SOURCE_ACCEPTED scheme=\(stream.url.scheme ?? "unknown") provider=\(stream.providerName)")
            } else if !stream.isPlayableSource {
                ElixorDiagnostics.shared.log("EPISODE_INITIAL_SOURCE_DEFERRED reason=unverified-p2p-placeholder hash=\(stream.p2pInfoHash?.prefix(8) ?? "none")")
            }
        }

        guard playbackRequestID == requestID else { return }
        // The callback publishes playable streams as discovery progresses. Once discovery
        // completes, merge in the returned list so unverified P2P choices are visible too.
        // These placeholders are selection tokens only; they do not start torrent sessions.
        var mergedSourceIDs = Set(availableStreams.map(\.id))
        var appendedPlaceholderCount = 0
        for stream in streams where mergedSourceIDs.insert(stream.id).inserted {
            availableStreams.append(stream)
            if !stream.isPlayableSource {
                appendedPlaceholderCount += 1
                ElixorDiagnostics.shared.log("SOURCE_UI_PLACEHOLDER_APPENDED count=\(availableStreams.count) hash=\(stream.p2pInfoHash?.prefix(10) ?? "none") title=\(stream.streamName.prefix(100))")
            }
        }
        ElixorDiagnostics.shared.log("SOURCE_UI_DISCOVERY_MERGED total=\(availableStreams.count) placeholdersAdded=\(appendedPlaceholderCount)")

        if streamURL == nil {
            let hasTorrentCandidates = streams.contains { $0.p2pInfoHash != nil }
            ElixorDiagnostics.shared.log("EPISODE_NO_PLAYABLE_INITIAL_SOURCE requested=\(episode.displayCode) torrentCandidates=\(hasTorrentCandidates ? 1 : 0)")
            ElixorOrientation.set(.portrait)
            showPlayer = false
            playbackStartupDate = nil
            playbackError = hasTorrentCandidates
                ? "Torrent sources were found, but none became playable. Try another release or provider."
                : "No playable sources were found for \(episode.displayCode). Check your enabled providers."
            playerDisplayTitle = nil
        }
    }

    @MainActor
    private func findNextEpisode(after episode: TMDBEpisode) async -> TMDBEpisode? {
        if episode.season_number == selectedSeasonNumber,
           let index = episodes.firstIndex(where: { $0.id == episode.id }),
           episodes.indices.contains(index + 1) {
            return episodes[index + 1]
        }

        let laterSeasons = seasons
            .filter { $0.season_number > episode.season_number }
            .sorted { $0.season_number < $1.season_number }

        for season in laterSeasons {
            do {
                let details = try await TMDBService.shared.fetchTVSeason(
                    showID: currentTitle.id,
                    seasonNumber: season.season_number
                )
                if let firstEpisode = details.episodes
                    .filter({ $0.episode_number > 0 })
                    .sorted(by: { $0.episode_number < $1.episode_number })
                    .first {
                    return firstEpisode
                }
            } catch {
                print("Elixor next episode lookup error: \(error.localizedDescription)")
            }
        }
        return nil
    }

    @MainActor
    private func playCurrentTitle() async {
        guard !isPreparingPlayback else { return }

        isPreparingPlayback = true
        playbackStartupDate = Date()
        playerDisplayTitle = nil
        playbackError = nil
        availableStreams = []
        streamURL = nil

        defer {
            isPreparingPlayback = false
        }

        presentPlayerImmediately()

        let streams = await ElixorPlaybackService.shared.findStreams(
            for: currentTitle
        ) { stream in
            let alreadyPresent = availableStreams.contains(where: { $0.id == stream.id })
            ElixorDiagnostics.shared.log("SOURCE_UI_RECEIVED provider=\(stream.providerName) playable=\(stream.isPlayableSource) duplicate=\(alreadyPresent) hash=\(stream.p2pInfoHash?.prefix(10) ?? "none") title=\(stream.streamName.prefix(100))")
            if !alreadyPresent {
                availableStreams.append(stream)
                ElixorDiagnostics.shared.log("SOURCE_UI_APPENDED count=\(availableStreams.count) provider=\(stream.providerName) hash=\(stream.p2pInfoHash?.prefix(10) ?? "none")")
            }

            if streamURL == nil, stream.isPlayableSource {
                streamURL = stream.url
                showPlayer = true
                ElixorDiagnostics.shared.log("MOVIE_INITIAL_SOURCE_ACCEPTED scheme=\(stream.url.scheme ?? "unknown") provider=\(stream.providerName)")
            } else if !stream.isPlayableSource {
                ElixorDiagnostics.shared.log("MOVIE_INITIAL_SOURCE_DEFERRED reason=unverified-p2p-placeholder hash=\(stream.p2pInfoHash?.prefix(8) ?? "none")")
            }
        }

        // Merge completed discovery results after the progressive callback. This is
        // where movie playback receives the unverified P2P source choices.
        var mergedSourceIDs = Set(availableStreams.map(\.id))
        var appendedPlaceholderCount = 0
        for stream in streams where mergedSourceIDs.insert(stream.id).inserted {
            availableStreams.append(stream)
            if !stream.isPlayableSource {
                appendedPlaceholderCount += 1
                ElixorDiagnostics.shared.log("SOURCE_UI_PLACEHOLDER_APPENDED count=\(availableStreams.count) hash=\(stream.p2pInfoHash?.prefix(10) ?? "none") title=\(stream.streamName.prefix(100))")
            }
        }
        ElixorDiagnostics.shared.log("SOURCE_UI_DISCOVERY_MERGED total=\(availableStreams.count) placeholdersAdded=\(appendedPlaceholderCount)")

        if streamURL == nil {
            let hasTorrentCandidates = streams.contains { $0.p2pInfoHash != nil }
            ElixorOrientation.set(.portrait)
            showPlayer = false
            playbackError = hasTorrentCandidates
                ? "Torrent sources were found, but none became playable. Try another release or provider."
                : ElixorPlaybackError.noPlayableSources.localizedDescription
            playbackStartupDate = nil
        }
    }

    @MainActor
    private func loadTitleInformation() async {
        isLoading = true
        seasons = []
        episodes = []
        selectedSeasonNumber = nil

        do {
            async let detailTask = TMDBService.shared.fetchTitleDetails(
                for: currentTitle
            )

            async let castTask = TMDBService.shared.fetchCast(
                for: currentTitle
            )

            async let recommendationTask = TMDBService.shared.fetchRecommendations(
                for: currentTitle
            )
            async let extrasTask = TMDBService.shared.fetchVideos(for: currentTitle)

            let (newDetails, newCast, newRecommendations, newExtras) = try await (
                detailTask,
                castTask,
                recommendationTask,
                extrasTask
            )

            details = newDetails
            cast = newCast
            recommendations = newRecommendations
            extras = newExtras

            if currentTitle.isTV {
                seasons = (newDetails.seasons ?? []).sorted { $0.season_number < $1.season_number }
                let initialSeason = seasons.first(where: { $0.season_number == 1 }) ?? seasons.first
                if let initialSeason {
                    await loadSeason(initialSeason.season_number)
                }
                if let effectiveResumeEpisode, !didAutoResumeEpisode,
                   let seasonNumber = effectiveResumeEpisode.seasonNumber,
                   let episodeNumber = effectiveResumeEpisode.episodeNumber {
                    didAutoResumeEpisode = true
                    if selectedSeasonNumber != seasonNumber {
                        await loadSeason(seasonNumber)
                    }
                    if let episode = episodes.first(where: {
                        $0.season_number == seasonNumber && $0.episode_number == episodeNumber
                    }) {
                        await playEpisode(episode, resumePositionOverride: effectiveResumeEpisode.resumePosition)
                    }
                }
            }

        } catch {
            print("Elixor title detail error: \(error.localizedDescription)")
        }

        isLoading = false
    }
}


private struct DiscoveryCollection: Identifiable {
    let id = UUID()
    let title: String
    let items: [TMDBTitle]
    let genreID: Int?
    let mediaType: String?
    let totalPages: Int
    let ranked: Bool

    init(title: String, items: [TMDBTitle], genreID: Int? = nil, mediaType: String? = nil, totalPages: Int = 1, ranked: Bool = false) {
        self.title = title
        self.items = items
        self.genreID = genreID
        self.mediaType = mediaType
        self.totalPages = totalPages
        self.ranked = ranked
    }
}

private struct DiscoveryCollectionView: View {
    let title: String
    let items: [TMDBTitle]
    let genreID: Int?
    let mediaType: String?
    let totalPages: Int
    let ranked: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTitle: TMDBTitle?
    @State private var displayedItems: [TMDBTitle]
    @State private var nextPage = 2
    @State private var isLoadingMore = false
    @State private var loadError: String?
    @ObservedObject private var theme = ElixorThemeManager.shared
    private var accent: Color { theme.palette.accent }
    private var palette: ElixorThemePalette { theme.palette }
    private let columns = [GridItem(.flexible(), spacing: 13), GridItem(.flexible(), spacing: 13), GridItem(.flexible(), spacing: 13)]

    init(title: String, items: [TMDBTitle], genreID: Int? = nil, mediaType: String? = nil, totalPages: Int = 1, ranked: Bool = false) {
        self.title = title
        self.items = items
        self.genreID = genreID
        self.mediaType = mediaType
        self.totalPages = totalPages
        self.ranked = ranked
        _displayedItems = State(initialValue: items)
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: columns, alignment: .center, spacing: 19) {
                    ForEach(Array(displayedItems.enumerated()), id: \.element.id) { index, item in
                        Button {
                            selectedTitle = item
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    Group {
                                        if let url = item.posterURL {
                                            AsyncImage(url: url) { phase in
                                                if let image = phase.image { image.resizable().scaledToFill() }
                                                else { placeholder }
                                            }
                                        } else { placeholder }
                                    }
                                    .frame(height: 158)
                                    .frame(maxWidth: .infinity)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    if ranked {
                                        Text("#\(index + 1)")
                                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                                            .foregroundStyle(accent)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 6)
                                            .background(.black.opacity(0.78), in: Capsule())
                                            .overlay(Capsule().strokeBorder(accent.opacity(0.75), lineWidth: 1))
                                            .padding(7)
                                    }
                                }
                                Text(item.displayTitle)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(([item.rating, item.releaseYear].filter { !$0.isEmpty }).joined(separator: "  ·  "))
                                    .font(.system(size: 9))
                                    .foregroundStyle(.gray)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if item.id == displayedItems.last?.id {
                                Task { await loadNextPageIfNeeded() }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 15)
                .padding(.bottom, 12)

                if isLoadingMore {
                    ProgressView()
                        .tint(accent)
                        .padding(.vertical, 22)
                } else if let loadError {
                    VStack(spacing: 8) {
                        Text(loadError)
                            .font(.system(size: 11))
                            .foregroundStyle(.gray)
                            .multilineTextAlignment(.center)
                        Button("Try loading more") {
                            Task { await loadNextPageIfNeeded() }
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                    }
                    .padding(.vertical, 18)
                } else if genreID != nil && nextPage <= totalPages {
                    Button("Load More") {
                        Task { await loadNextPageIfNeeded() }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .padding(.vertical, 18)
                } else if genreID != nil && displayedItems.count > 0 {
                    Text("You're all caught up")
                        .font(.system(size: 10))
                        .foregroundStyle(.gray)
                        .padding(.vertical, 18)
                }
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
            .fullScreenCover(item: $selectedTitle) { item in
                ElixorTitleDetailView(title: item)
            }
        }
        .preferredColorScheme(.dark)
    }

    @MainActor
    private func loadNextPageIfNeeded() async {
        guard let genreID, let mediaType,
              nextPage <= totalPages,
              !isLoadingMore else { return }
        isLoadingMore = true
        loadError = nil
        defer { isLoadingMore = false }

        do {
            let page = try await TMDBService.shared.fetchByGenrePage(
                genreID,
                mediaType: mediaType,
                page: nextPage
            )
            let existingIDs = Set(displayedItems.map(\.id))
            let newItems = page.results.filter { !existingIDs.contains($0.id) }
            displayedItems.append(contentsOf: newItems)
            nextPage += 1
        } catch {
            loadError = "Couldn't load more titles. Check your connection and try again."
            print("Elixor genre pagination error: \(error.localizedDescription)")
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(LinearGradient(colors: [Color.white.opacity(0.1), .black],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Image(systemName: "film").foregroundStyle(.gray))
    }
}