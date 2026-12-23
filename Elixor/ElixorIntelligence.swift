import Foundation

/// Shared, model-independent intelligence used by both Original and Violet Cinema.
/// This layer deliberately works without a downloaded language model or network inference.
struct ElixorFranchise: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let summary: String
    let searchAliases: [String]
    let sortOrder: Int
}

/// A verified membership edge supplied by Elixor's curated franchise data or a
/// trusted metadata relationship. Do not infer canon membership from title similarity.
struct ElixorFranchiseMembership: Codable, Hashable {
    let franchiseID: String
    let mediaType: String
    let tmdbID: Int
    let continuity: String?
    let orderIndex: Int?
}

struct ElixorFranchiseCatalog {
    /// Reviewed release sequences only. Unknown universes intentionally have no order.
    private static let releaseOrders: [String: [String]] = [
        "jurassic": ["Jurassic Park", "The Lost World: Jurassic Park", "Jurassic Park III", "Jurassic World", "Jurassic World: Fallen Kingdom", "Jurassic World Dominion", "Jurassic World Rebirth"],
        "marvel": ["Iron Man", "The Incredible Hulk", "Iron Man 2", "Thor", "Captain America: The First Avenger", "The Avengers", "Iron Man 3", "Thor: The Dark World", "Captain America: The Winter Soldier", "Guardians of the Galaxy", "Avengers: Age of Ultron", "Ant-Man", "Captain America: Civil War", "Doctor Strange", "Guardians of the Galaxy Vol. 2", "Spider-Man: Homecoming", "Thor: Ragnarok", "Black Panther", "Avengers: Infinity War", "Ant-Man and the Wasp", "Captain Marvel", "Avengers: Endgame", "Spider-Man: Far From Home", "Black Widow", "Shang-Chi and the Legend of the Ten Rings", "Eternals", "Spider-Man: No Way Home", "Doctor Strange in the Multiverse of Madness", "Thor: Love and Thunder", "Black Panther: Wakanda Forever", "Ant-Man and the Wasp: Quantumania", "Guardians of the Galaxy Vol. 3", "The Marvels", "Deadpool & Wolverine", "Captain America: Brave New World", "Thunderbolts*"]
    ]
    static func verifiedWatchOrder(for franchiseID: String) -> [String] { releaseOrders[franchiseID] ?? [] }

    static let featured: [ElixorFranchise] = [
        .init(id: "marvel", name: "Marvel", summary: "Stories from across Marvel's screen universes.", searchAliases: ["marvel", "mcu", "marvel cinematic universe"], sortOrder: 0),
        .init(id: "dc", name: "DC", summary: "Heroes, villains, and worlds from DC.", searchAliases: ["dc", "dc universe", "dceu"], sortOrder: 1),
        .init(id: "star-wars", name: "Star Wars", summary: "The stories and eras of a galaxy far, far away.", searchAliases: ["star wars", "starwars"], sortOrder: 2),
        .init(id: "wizarding-world", name: "Wizarding World", summary: "The magical world of Harry Potter and beyond.", searchAliases: ["harry potter", "wizarding world", "fantastic beasts"], sortOrder: 3),
        .init(id: "middle-earth", name: "Middle-earth", summary: "The legends and journeys of Middle-earth.", searchAliases: ["middle earth", "middle-earth", "lord of the rings", "the hobbit"], sortOrder: 4),
        .init(id: "jurassic", name: "Jurassic", summary: "A world where prehistoric life returns.", searchAliases: ["jurassic park", "jurassic world"], sortOrder: 5),
        .init(id: "fast-saga", name: "Fast Saga", summary: "High-speed stories about family and loyalty.", searchAliases: ["fast and furious", "fast & furious", "fast saga"], sortOrder: 6),
        .init(id: "transformers", name: "Transformers", summary: "The ongoing battle between Autobots and Decepticons.", searchAliases: ["transformers"], sortOrder: 7),
        .init(id: "mission-impossible", name: "Mission: Impossible", summary: "Impossible missions and high-stakes espionage.", searchAliases: ["mission impossible"], sortOrder: 8),
        .init(id: "planet-of-the-apes", name: "Planet of the Apes", summary: "Humanity and apes across changing eras.", searchAliases: ["planet of the apes"], sortOrder: 9)
    ]
}

/// Deterministic recommendations that remain available when Elixor Guide's
/// optional on-device model has not been downloaded.
enum ElixorIntelligence {
    static func rank(
        candidates: [TMDBTitle],
        history: [ElixorWatchHistoryEntry],
        weight: (TMDBTitle) -> Double,
        limit: Int = 20
    ) -> [TMDBTitle] {
        let watched = Set(history.map { "\($0.title.mediaType):\($0.title.id)" })
        let seeds = history.sorted { $0.lastPlayedAt > $1.lastPlayedAt }.prefix(30).map(\.title)
        guard !seeds.isEmpty else {
            return Array(candidates.filter { !watched.contains("\($0.mediaType):\($0.id)") }
                .sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }.prefix(limit))
        }

        let seedGenres = seeds.reduce(into: [Int: Double]()) { result, title in
            for genre in title.genre_ids ?? [] { result[genre, default: 0] += 1 }
        }
        let seedIDs = Set(seeds.map { "\($0.mediaType):\($0.id)" })
        return candidates
            .filter { !watched.contains("\($0.mediaType):\($0.id)") && !seedIDs.contains("\($0.mediaType):\($0.id)") }
            .map { title -> (TMDBTitle, Double) in
                let genreScore = (title.genre_ids ?? []).reduce(0.0) { $0 + (seedGenres[$1] ?? 0) }
                let popularity = min(1.0, log10(max(1, title.popularity ?? 0) + 1) / 4.0)
                let rating = min(1.0, max(0, (title.vote_average ?? 0) / 10.0))
                let personalization = min(1.0, genreScore / Double(max(1, seeds.count)))
                return (title, (personalization * 0.55 + popularity * 0.20 + rating * 0.25) * weight(title))
            }
            .sorted { $0.1 > $1.1 }
            .prefix(max(0, limit))
            .map(\.0)
    }

    static func matchingFranchises(for query: String) -> [ElixorFranchise] {
        let normalized = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return ElixorFranchiseCatalog.featured.filter { franchise in
            franchise.searchAliases.contains { normalized.contains($0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)) }
        }.sorted { $0.sortOrder < $1.sortOrder }
    }
}
