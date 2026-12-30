
import Foundation
import Security

// MARK: - TMDB Models

struct TMDBResponse: Decodable {
    let results: [TMDBTitle]
}

struct TMDBCollectionSearchResponse: Decodable {
    let results: [TMDBCollectionSummary]
}

struct TMDBCollectionSummary: Decodable {
    let id: Int
    let name: String
}

struct TMDBCollectionDetails: Decodable {
    let id: Int
    let name: String
    let parts: [TMDBTitle]
}



struct TMDBPagedResponse: Decodable {
    let page: Int
    let results: [TMDBTitle]
    let total_pages: Int
    let total_results: Int

    var totalPages: Int { total_pages }
}

struct TMDBTitle: Codable, Identifiable {
    let id: Int
    let title: String?
    let name: String?
    let original_title: String?
    let original_name: String?
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let release_date: String?
    let first_air_date: String?
    let vote_average: Double?
    let popularity: Double?
    let media_type: String?
    let genre_ids: [Int]?

    var displayTitle: String {
        title ?? name ?? "Untitled"
    }

    var releaseYear: String {
        let date = release_date ?? first_air_date ?? ""
        return String(date.prefix(4))
    }

    var releaseDateValue: Date? {
        guard let rawDate = release_date ?? first_air_date, !rawDate.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: rawDate)
    }

    var posterURL: URL? {
        guard let path = poster_path else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w500\(path)")
    }

    var backdropURL: URL? {
        guard let path = backdrop_path else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w1280\(path)")
    }

    var rating: String {
        guard let vote_average, vote_average > 0 else { return "" }
        return String(format: "%.1f", vote_average)
    }

    var isTV: Bool {
        media_type == "tv" || (title == nil && name != nil)
    }

    var mediaType: String {
        isTV ? "tv" : "movie"
    }
}

// MARK: - External IDs

struct TMDBExternalIDs: Decodable {
    let imdb_id: String?
}

struct IntroDBTimeSegment: Decodable {
    let start_sec: Double?
    let end_sec: Double?
    let start_ms: Int?
    let end_ms: Int?

    var startSeconds: Double? {
        start_sec ?? start_ms.map { Double($0) / 1000 }
    }

    var endSeconds: Double? {
        end_sec ?? end_ms.map { Double($0) / 1000 }
    }
}

struct IntroDBSegmentsResponse: Decodable {
    let intro: IntroDBTimeSegment?
    let recap: IntroDBTimeSegment?
    let outro: IntroDBTimeSegment?
    let post_credits: IntroDBTimeSegment?
}

struct TMDBVideosResponse: Decodable {
    let results: [TMDBVideo]
}

struct TMDBVideo: Decodable, Identifiable {
    let id: String
    let key: String
    let name: String
    let site: String
    let type: String
    let official: Bool?

    var youtubeURL: URL? {
        guard site.caseInsensitiveCompare("YouTube") == .orderedSame else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(key)")
    }

    var thumbnailURL: URL? {
        URL(string: "https://img.youtube.com/vi/\(key)/hqdefault.jpg")
    }
}

// MARK: - Full Title Details

struct TMDBTitleDetails: Decodable {
    let overview: String?
    let runtime: Int?
    let episode_run_time: [Int]?
    let genres: [TMDBGenre]?
    let seasons: [TMDBSeasonSummary]?

    var displayRuntime: String {
        if let runtime, runtime > 0 {
            return "\(runtime / 60)h \(runtime % 60)m"
        }

        if let episodeLength = episode_run_time?.first,
           episodeLength > 0 {
            return "\(episodeLength) min per episode"
        }

        return ""
    }

    var genreNames: [String] {
        genres?.map { $0.name } ?? []
    }
}

struct TMDBGenre: Decodable, Identifiable {
    let id: Int
    let name: String
}

struct TMDBSeasonSummary: Decodable, Identifiable {
    let id: Int
    let name: String
    let overview: String?
    let poster_path: String?
    let season_number: Int
    let episode_count: Int?
    let air_date: String?

    var posterURL: URL? {
        guard let poster_path else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w342\(poster_path)")
    }
}

struct TMDBSeasonDetails: Decodable {
    let id: Int
    let name: String
    let overview: String?
    let season_number: Int
    let episodes: [TMDBEpisode]
}

struct TMDBEpisode: Decodable, Identifiable {
    let id: Int
    let name: String
    let overview: String?
    let still_path: String?
    let air_date: String?
    let episode_number: Int
    let season_number: Int
    let vote_average: Double?
    let runtime: Int?

    var stillURL: URL? {
        guard let still_path else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w500\(still_path)")
    }

    var displayCode: String {
        String(format: "S%02d:E%02d", season_number, episode_number)
    }

    var displayRuntime: String {
        guard let runtime, runtime > 0 else { return "" }
        return "\(runtime) min"
    }

    var rating: String {
        guard let vote_average, vote_average > 0 else { return "" }
        return String(format: "%.1f", vote_average)
    }
}

struct TMDBCreditsResponse: Decodable {
    let cast: [TMDBCastMember]
    let crew: [TMDBCrewMember]?
}

struct TMDBCrewMember: Decodable {
    let name: String
    let job: String
    let department: String?
}

struct TMDBCastMember: Decodable, Identifiable {
    let id: Int
    let name: String
    let character: String?
    let profile_path: String?

    var profileURL: URL? {
        guard let profile_path else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w185\(profile_path)")
    }
}

// MARK: - TMDB Service

final class TMDBService {
    static let shared = TMDBService()

    private let keychainService = "com.elixor.tmdb"
    private let baseURL = "https://api.themoviedb.org/3"

    private init() {}

    // MARK: Secure Token Storage

    func saveAccessToken(_ token: String) -> Bool {
        let cleanedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedToken.isEmpty else { return false }

        let data = Data(cleanedToken.utf8)
        let identity: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: "read-access-token"
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(identity as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return true }
        guard updateStatus == errSecItemNotFound else { return false }

        var insert = identity
        attributes.forEach { insert[$0.key] = $0.value }
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }

    var hasSavedAccessToken: Bool {
        getAccessToken() != nil
    }

    func getAccessToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: "read-access-token",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?

        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data {
            return String(data: data, encoding: .utf8)
        }

        // Clean-install fallback: use the app-level token injected by the
        // GitHub Actions build. A user-saved Keychain token always takes priority.
        if let bundledToken = Bundle.main.object(forInfoDictionaryKey: "TMDBReadAccessToken") as? String {
            let cleanedToken = bundledToken.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanedToken.isEmpty {
                _ = saveAccessToken(cleanedToken)
                return cleanedToken
            }
        }

        // Backward compatibility: earlier Elixor builds stored this item
        // without an account attribute. Read it and write the new schema.
        let legacyQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var legacyResult: AnyObject?
        guard SecItemCopyMatching(legacyQuery as CFDictionary, &legacyResult) == errSecSuccess,
              let legacyData = legacyResult as? Data,
              let legacyToken = String(data: legacyData, encoding: .utf8),
              !legacyToken.isEmpty else {
            return nil
        }

        // Keep the legacy item intact; saveAccessToken creates/updates the
        // account-scoped item without risking deletion of the migrated token.
        _ = saveAccessToken(legacyToken)
        return legacyToken
    }

    func deleteAccessToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService
        ]

        SecItemDelete(query as CFDictionary)
    }

    // MARK: Connection Test

    func testConnection() async throws -> Bool {
        let _: TMDBConfiguration = try await request(
            path: "/configuration"
        )
        return true
    }

    // MARK: Discovery

    /// Discover titles with US ratings no higher than PG / TV-PG.
    /// TMDB's certification filters exclude unrated titles from this feed.
    func fetchKidsDiscover(mediaType: String, page: Int = 1, query: String? = nil) async throws -> [TMDBTitle] {
        let rating = mediaType == "tv" ? "TV-PG" : "PG"
        var items = [
            URLQueryItem(name: "certification_country", value: "US"),
            URLQueryItem(name: "certification.lte", value: rating),
            URLQueryItem(name: "sort_by", value: "popularity.desc"),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "page", value: String(page))
        ]
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append(URLQueryItem(name: "with_text_query", value: query))
        }
        let response: TMDBResponse = try await request(path: "/discover/\(mediaType)", queryItems: items)
        return response.results
    }

    func fetchTrending() async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/trending/all/week"
        )
        return response.results
    }

    func fetchTrendingMovies(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/trending/movie/week",
            queryItems: [URLQueryItem(name: "page", value: String(page))]
        )
        return response.results
    }

    func fetchTrendingTV(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/trending/tv/week",
            queryItems: [URLQueryItem(name: "page", value: String(page))]
        )
        return response.results
    }

    func fetchPopularMovies(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/movie/popular",
            queryItems: [URLQueryItem(name: "page", value: String(page))]
        )
        return response.results
    }

    func fetchPopularTV(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/tv/popular",
            queryItems: [URLQueryItem(name: "page", value: String(page))]
        )
        return response.results
    }

    func fetchTopMovies() async throws -> [TMDBTitle] {
        let first: TMDBResponse = try await request(
            path: "/discover/movie",
            queryItems: [
                URLQueryItem(name: "sort_by", value: "popularity.desc"),
                URLQueryItem(name: "include_adult", value: "false"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        var results = first.results
        var seen = Set(results.map(\.id))
        if results.count < 10 {
            let second: TMDBResponse = try await request(
                path: "/discover/movie",
                queryItems: [
                    URLQueryItem(name: "sort_by", value: "popularity.desc"),
                    URLQueryItem(name: "include_adult", value: "false"),
                    URLQueryItem(name: "page", value: "2")
                ]
            )
            results.append(contentsOf: second.results.filter { seen.insert($0.id).inserted })
        }
        return results.sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }.prefix(10).map { $0 }
    }

    func fetchTopTV() async throws -> [TMDBTitle] {
        let first: TMDBResponse = try await request(
            path: "/discover/tv",
            queryItems: [
                URLQueryItem(name: "sort_by", value: "popularity.desc"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        var results = first.results
        var seen = Set(results.map(\.id))
        if results.count < 10 {
            let second: TMDBResponse = try await request(
                path: "/discover/tv",
                queryItems: [
                    URLQueryItem(name: "sort_by", value: "popularity.desc"),
                    URLQueryItem(name: "page", value: "2")
                ]
            )
            results.append(contentsOf: second.results.filter { seen.insert($0.id).inserted })
        }
        return results.sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }.prefix(10).map { $0 }
    }

    func fetchNowPlayingMovies(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/movie/now_playing",
            queryItems: [
                URLQueryItem(name: "region", value: "US"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
        return response.results
    }

    func fetchUpcomingMovies(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/movie/upcoming",
            queryItems: [
                URLQueryItem(name: "region", value: "US"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
        return response.results
    }

    func fetchTopRatedMovies(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/movie/top_rated",
            queryItems: [URLQueryItem(name: "page", value: String(page))]
        )
        return response.results
    }

    func fetchAiringTodayTV(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/tv/airing_today",
            queryItems: [URLQueryItem(name: "page", value: String(page))]
        )
        return response.results
    }

    func fetchOnTheAirTV(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/tv/on_the_air",
            queryItems: [URLQueryItem(name: "page", value: String(page))]
        )
        return response.results
    }

    func fetchTopRatedTV(page: Int = 1) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/tv/top_rated",
            queryItems: [URLQueryItem(name: "page", value: String(page))]
        )
        return response.results
    }

    func fetchHolidayTitles() async throws -> [TMDBTitle] {
        let searches = ["Christmas", "holiday", "Santa Claus", "winter holiday"]
        var collected: [TMDBTitle] = []
        for query in searches {
            let response: TMDBResponse = try await request(
                path: "/search/multi",
                queryItems: [
                    URLQueryItem(name: "query", value: query),
                    URLQueryItem(name: "include_adult", value: "false")
                ]
            )
            collected.append(contentsOf: response.results.filter {
                $0.media_type == "movie" || $0.media_type == "tv"
            })
        }

        var seen = Set<String>()
        return collected
            .filter { seen.insert("\($0.mediaType)-\($0.id)").inserted }
            .sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }
    }

    func fetchAnimeDiscover(
        mediaType: String,
        sortBy: String = "popularity.desc",
        page: Int = 1,
        minimumVoteCount: Int? = nil
    ) async throws -> [TMDBTitle] {
        var queryItems = [
            URLQueryItem(name: "with_genres", value: "16"),
            URLQueryItem(name: "with_original_language", value: "ja"),
            URLQueryItem(name: "sort_by", value: sortBy),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "page", value: String(page))
        ]
        if let minimumVoteCount {
            queryItems.append(URLQueryItem(name: "vote_count.gte", value: String(minimumVoteCount)))
        }
        let response: TMDBResponse = try await request(
            path: "/discover/\(mediaType)",
            queryItems: queryItems
        )
        return response.results
    }

    func fetchByGenre(_ genreID: Int, mediaType: String) async throws -> [TMDBTitle] {
        let page = try await fetchByGenrePage(genreID, mediaType: mediaType, page: 1)
        return page.results
    }

    func fetchByGenrePage(
        _ genreID: Int,
        mediaType: String,
        page: Int,
        originCountry: String? = nil,
        originalLanguage: String? = nil
    ) async throws -> TMDBPagedResponse {
        var queryItems = [
            URLQueryItem(name: "with_genres", value: String(genreID)),
            URLQueryItem(name: "sort_by", value: "popularity.desc"),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "page", value: String(page))
        ]
        if let originCountry, !originCountry.isEmpty {
            queryItems.append(URLQueryItem(name: "with_origin_country", value: originCountry))
        }
        if let originalLanguage, !originalLanguage.isEmpty {
            queryItems.append(URLQueryItem(name: "with_original_language", value: originalLanguage))
        }
        return try await request(
            path: "/discover/\(mediaType)",
            queryItems: queryItems
        )
    }

    /// Fetch every page of a TMDB company discovery feed. The previous
    /// implementation only requested page one, silently dropping MCU titles.
    private func fetchAllDiscoverResults(
        path: String,
        queryItems: [URLQueryItem]
    ) async throws -> [TMDBTitle] {
        var firstPageItems = queryItems
        firstPageItems.append(URLQueryItem(name: "page", value: "1"))
        let firstPage: TMDBPagedResponse = try await request(
            path: path,
            queryItems: firstPageItems
        )
        var results = firstPage.results
        let lastPage = min(firstPage.total_pages, 500)
        guard lastPage > 1 else { return results }
        for pageNumber in 2...lastPage {
            var pageItems = queryItems
            pageItems.append(URLQueryItem(name: "page", value: String(pageNumber)))
            let page: TMDBPagedResponse = try await request(
                path: path,
                queryItems: pageItems
            )
            results.append(contentsOf: page.results)
        }
        return results
    }

    /// Search TMDB's curated movie collections and return their verified parts.
    /// Collection membership is a stronger source than title-name similarity.
    func fetchCollectionParts(matching query: String) async throws -> [TMDBTitle] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }
        let response: TMDBCollectionSearchResponse = try await request(
            path: "/search/collection",
            queryItems: [
                URLQueryItem(name: "query", value: cleaned),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        let normalizedQuery = normalizeCollectionName(cleaned)
        let matchingCollections = response.results.filter {
            let name = normalizeCollectionName($0.name)
            // Accept the exact searched collection name, or TMDB's common
            // "<franchise> Collection" suffix. Do not accept arbitrary
            // similarly-prefixed collections (e.g. an unrelated spin-off
            // universe that happens to share the first word).
            return name == normalizedQuery ||
                name == normalizedQuery + " collection"
        }
        var parts: [TMDBTitle] = []
        for collection in matchingCollections.prefix(4) {
            let details: TMDBCollectionDetails = try await request(path: "/collection/\(collection.id)")
            parts.append(contentsOf: details.parts)
        }
        return parts
    }

    /// Search several pages of TMDB multi-search so later sequels and TV
    /// adaptations are not silently omitted by the default first-page limit.
    func searchFranchiseCandidates(_ query: String, maximumPages: Int = 3) async throws -> [TMDBTitle] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }
        let first: TMDBPagedResponse = try await request(
            path: "/search/multi",
            queryItems: [
                URLQueryItem(name: "query", value: cleaned),
                URLQueryItem(name: "include_adult", value: "false"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        var results = first.results.filter { $0.media_type == "movie" || $0.media_type == "tv" }
        let lastPage = min(max(1, first.total_pages), max(1, maximumPages))
        if lastPage > 1 {
            for page in 2...lastPage {
                let next: TMDBPagedResponse = try await request(
                    path: "/search/multi",
                    queryItems: [
                        URLQueryItem(name: "query", value: cleaned),
                        URLQueryItem(name: "include_adult", value: "false"),
                        URLQueryItem(name: "page", value: String(page))
                    ]
                )
                results.append(contentsOf: next.results.filter { $0.media_type == "movie" || $0.media_type == "tv" })
            }
        }
        var seen = Set<String>()
        return results.filter { seen.insert("\($0.mediaType):\($0.id)").inserted }
    }

    private func normalizeCollectionName(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .replacingOccurrences(of: "&", with: "and")
            .replacingOccurrences(of: "\\bthe\\b", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// MCU membership is based on the Marvel Studios company relationship
    /// across every discover page. The three Sony-produced Spider-Man films
    /// that are canonically part of the MCU are added explicitly because
    /// company metadata can vary between TMDB records.
    func fetchMarvelFranchiseTitles() async throws -> [TMDBTitle] {
        let companyQuery = [
            URLQueryItem(name: "with_companies", value: "420"),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "sort_by", value: "popularity.desc")
        ]
        async let movies = fetchAllDiscoverResults(
            path: "/discover/movie",
            queryItems: companyQuery
        )
        async let shows = fetchAllDiscoverResults(
            path: "/discover/tv",
            queryItems: [
                URLQueryItem(name: "with_companies", value: "420"),
                URLQueryItem(name: "sort_by", value: "popularity.desc")
            ]
        )
        async let homecoming: TMDBTitle = request(path: "/movie/315635")
        async let farFromHome: TMDBTitle = request(path: "/movie/429617")
        async let noWayHome: TMDBTitle = request(path: "/movie/634649")
        let (movieResults, showResults, homecomingTitle, farFromHomeTitle, noWayHomeTitle) =
            try await (movies, shows, homecoming, farFromHome, noWayHome)

        // Fox-era Marvel theatrical franchises are not Marvel Studios company
        // productions, so include their known film records explicitly.
        // This deliberately avoids a broad "Marvel" keyword search.
        let foxMarvelMovieIDs = [
            // X-Men and Wolverine theatrical films.
            36657, 36658, 36668, 2080, 49538, 76170, 127585, 246655, 320288, 263115, 340102,
            // Fox Fantastic Four and Deadpool theatrical films.
            9738, 1979, 166424, 293660, 383498, 533535
        ]
        var foxMarvelTitles: [TMDBTitle] = []
        for id in foxMarvelMovieIDs {
            if let title: TMDBTitle = try? await request(path: "/movie/\(id)") {
                foxMarvelTitles.append(title)
            }
        }

        let today = Calendar(identifier: .gregorian).startOfDay(for: Date())
        var seen = Set<String>()
        return (movieResults + showResults + [homecomingTitle, farFromHomeTitle, noWayHomeTitle] + foxMarvelTitles)
            .filter { title in
                // Keep the library focused on released, live-action screen
                // adaptations. This removes animated legacy entries such as
                // Silver Surfer and Ultimate Avengers 2, plus future projects.
                guard title.poster_path != nil,
                      let releaseDate = title.releaseDateValue,
                      releaseDate <= today,
                      !(title.genre_ids ?? []).contains(16),
                      seen.insert("\(title.mediaType):\(title.id)").inserted else {
                    return false
                }
                return true
            }
            .sorted {
                let left = $0.releaseDateValue ?? .distantPast
                let right = $1.releaseDateValue ?? .distantPast
                return left == right
                    ? ($0.popularity ?? 0) > ($1.popularity ?? 0)
                    : left < right
            }
    }

    func searchMovies(_ query: String) async throws -> [TMDBTitle] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }
        let response: TMDBResponse = try await request(
            path: "/search/movie",
            queryItems: [
                URLQueryItem(name: "query", value: cleaned),
                URLQueryItem(name: "include_adult", value: "false")
            ]
        )
        return response.results
    }

    func searchTitles(_ query: String) async throws -> [TMDBTitle] {
        let cleaned = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !cleaned.isEmpty else { return [] }

        let response: TMDBResponse = try await request(
            path: "/search/multi",
            queryItems: [
                URLQueryItem(name: "query", value: cleaned),
                URLQueryItem(name: "include_adult", value: "false")
            ]
        )

        return response.results.filter {
            $0.media_type == "movie" || $0.media_type == "tv"
        }
    }

    // MARK: Title Details

    func fetchTitleDetails(
        for title: TMDBTitle
    ) async throws -> TMDBTitleDetails {
        return try await request(
            path: "/\(title.mediaType)/\(title.id)"
        )
    }

    func fetchTVSeason(showID: Int, seasonNumber: Int) async throws -> TMDBSeasonDetails {
        try await request(path: "/tv/\(showID)/season/\(seasonNumber)")
    }

    // MARK: IMDb ID Lookup

    func fetchIMDbID(
        for title: TMDBTitle
    ) async throws -> String? {
        // IMDb IDs are stable identifiers. Cache them per TMDB media item so
        // starting each episode of the same series doesn't pay another
        // external_ids request before provider discovery can even begin.
        let cacheKey = "com.elixor.tmdb.imdb-id.v1.\(title.mediaType).\(title.id)"
        if let cachedID = UserDefaults.standard.string(forKey: cacheKey),
           !cachedID.isEmpty {
            return cachedID
        }

        let externalIDs: TMDBExternalIDs = try await request(
            path: "/\(title.mediaType)/\(title.id)/external_ids"
        )
        if let imdbID = externalIDs.imdb_id, !imdbID.isEmpty {
            UserDefaults.standard.set(imdbID, forKey: cacheKey)
        }
        return externalIDs.imdb_id
    }

    // MARK: Community Intro / Credits Timestamps

    func fetchIntroDBSegments(
        imdbID: String,
        season: Int,
        episode: Int
    ) async throws -> IntroDBSegmentsResponse {
        var components = URLComponents(string: "https://api.introdb.app/segments")
        components?.queryItems = [
            URLQueryItem(name: "imdb_id", value: imdbID),
            URLQueryItem(name: "season", value: String(season)),
            URLQueryItem(name: "episode", value: String(episode))
        ]
        guard let url = components?.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(IntroDBSegmentsResponse.self, from: data)
    }

    // MARK: Cast

    func fetchCast(
        for title: TMDBTitle
    ) async throws -> [TMDBCastMember] {
        let response: TMDBCreditsResponse = try await request(
            path: "/\(title.mediaType)/\(title.id)/credits"
        )
        return response.cast
    }

    func fetchDirectors(for title: TMDBTitle) async throws -> [String] {
        let response: TMDBCreditsResponse = try await request(
            path: "/\(title.mediaType)/\(title.id)/credits"
        )
        let directors = (response.crew ?? []).filter {
            $0.job.localizedCaseInsensitiveCompare("Director") == .orderedSame
        }.map(\.name)
        return Array(NSOrderedSet(array: directors).array as? [String] ?? directors)
    }

    func fetchVideos(for title: TMDBTitle) async throws -> [TMDBVideo] {
        let response: TMDBVideosResponse = try await request(
            path: "/\(title.mediaType)/\(title.id)/videos"
        )
        // Keep Extras focused: only verified official YouTube trailers belong here.
        return response.results
            .filter {
                $0.youtubeURL != nil &&
                $0.type.caseInsensitiveCompare("Trailer") == .orderedSame &&
                $0.official == true
            }
            .sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
    }

    // MARK: Recommendations

    func fetchRecommendations(
        for title: TMDBTitle
    ) async throws -> [TMDBTitle] {
        let response: TMDBResponse = try await request(
            path: "/\(title.mediaType)/\(title.id)/recommendations"
        )

        return response.results
    }

    // MARK: Request Handler

    private func request<T: Decodable>(
        path: String,
        queryItems: [URLQueryItem] = []
    ) async throws -> T {
        guard let token = getAccessToken() else {
            throw TMDBError.missingToken
        }

        var components = URLComponents(
            string: baseURL + path
        )!

        components.queryItems = queryItems.isEmpty
            ? nil
            : queryItems

        guard let url = components.url else {
            throw TMDBError.invalidResponse
        }

        var request = URLRequest(url: url)

        request.setValue(
            "Bearer \(token)",
            forHTTPHeaderField: "Authorization"
        )

        request.setValue(
            "application/json",
            forHTTPHeaderField: "Accept"
        )

        let (data, response) = try await URLSession.shared.data(
            for: request
        )

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TMDBError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw TMDBError.requestFailed(
                "TMDB returned HTTP \(httpResponse.statusCode)"
            )
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw TMDBError.decodingFailed(
                error.localizedDescription
            )
        }
    }
}

// MARK: - Supporting Models

private struct TMDBConfiguration: Decodable {
    let images: TMDBImageConfiguration?
}

private struct TMDBImageConfiguration: Decodable {
    let secure_base_url: String?
}

// MARK: - Errors

enum TMDBError: LocalizedError {
    case missingToken
    case invalidResponse
    case requestFailed(String)
    case decodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingToken:
            return "Please enter your TMDB Read Access Token."

        case .invalidResponse:
            return "TMDB returned an invalid response."

        case .requestFailed(let message):
            return message

        case .decodingFailed(let message):
            return "Could not read TMDB data: \(message)"
        }
    }
}
