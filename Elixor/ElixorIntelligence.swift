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
    private static let releaseOrders: [String: [String]] = [
        "jurassic": ["Jurassic Park", "The Lost World: Jurassic Park", "Jurassic Park III", "Jurassic World", "Jurassic World: Fallen Kingdom", "Jurassic World Dominion", "Jurassic World Rebirth"],
        "marvel": ["Iron Man", "The Incredible Hulk", "Iron Man 2", "Thor", "Captain America: The First Avenger", "The Avengers", "Iron Man 3", "Thor: The Dark World", "Captain America: The Winter Soldier", "Guardians of the Galaxy", "Avengers: Age of Ultron", "Ant-Man", "Captain America: Civil War", "Doctor Strange", "Guardians of the Galaxy Vol. 2", "Spider-Man: Homecoming", "Thor: Ragnarok", "Black Panther", "Avengers: Infinity War", "Ant-Man and the Wasp", "Captain Marvel", "Avengers: Endgame", "Spider-Man: Far From Home", "Black Widow", "Shang-Chi and the Legend of the Ten Rings", "Eternals", "Spider-Man: No Way Home", "Doctor Strange in the Multiverse of Madness", "Thor: Love and Thunder", "Black Panther: Wakanda Forever", "Ant-Man and the Wasp: Quantumania", "Guardians of the Galaxy Vol. 3", "The Marvels", "Deadpool & Wolverine", "Captain America: Brave New World", "Thunderbolts*"],
        // Theatrical release order for the nine-film Skywalker saga. Spin-offs
        // and television series remain in the catalog, not mixed into this order.
        "star-wars": ["Star Wars: A New Hope", "The Empire Strikes Back", "Return of the Jedi", "The Phantom Menace", "Attack of the Clones", "Revenge of the Sith", "The Force Awakens", "The Last Jedi", "The Rise of Skywalker"],
        // Middle-earth theatrical films, grouped by release order.
        "middle-earth": ["The Lord of the Rings: The Fellowship of the Ring", "The Lord of the Rings: The Two Towers", "The Lord of the Rings: The Return of the King", "The Hobbit: An Unexpected Journey", "The Hobbit: The Desolation of Smaug", "The Hobbit: The Battle of the Five Armies"],
        // The connected DC Extended Universe theatrical continuity only; this
        // does not claim to include the separate Batman/Superman continuities.
        "dc": ["Man of Steel", "Batman v Superman: Dawn of Justice", "Suicide Squad", "Wonder Woman", "Justice League", "Aquaman", "Shazam!", "Birds of Prey", "Wonder Woman 1984", "The Suicide Squad", "Black Adam", "Shazam! Fury of the Gods", "The Flash", "Blue Beetle", "Aquaman and the Lost Kingdom"]
    ]

    static func verifiedWatchOrder(for franchiseID: String) -> [String] {
        releaseOrders[franchiseID] ?? []
    }

    /// Search terms for TMDB's official collection records. These results
    /// are treated as verified movie membership; free-text search remains only
    /// a candidate source for TV adaptations and titles without a collection.
    static func collectionSearchTerms(for franchiseID: String) -> [String] {
        let terms: [String: [String]] = [
            "dc": ["Batman", "Superman", "Wonder Woman", "Justice League", "Suicide Squad", "Aquaman", "Shazam"],
            "star-wars": ["Star Wars"],
            "wizarding-world": ["Harry Potter", "Fantastic Beasts"],
            "middle-earth": ["The Lord of the Rings", "The Hobbit"],
            "jurassic": ["Jurassic Park", "Jurassic World"],
            "fast-saga": ["Fast and Furious", "Hobbs and Shaw"],
            "transformers": ["Transformers"],
            "mission-impossible": ["Mission Impossible"],
            "planet-of-the-apes": ["Planet of the Apes"],
            "avatar": ["Avatar"],
            "sonic": ["Sonic the Hedgehog"],
            "super-mario": ["Super Mario"],
            "monsterverse": ["MonsterVerse"],
            "toy-story": ["Toy Story", "Lightyear"],
            "shrek": ["Shrek", "Puss in Boots"],
            "despicable-me": ["Despicable Me", "Minions"],
            "ice-age": ["Ice Age"],
            "kung-fu-panda": ["Kung Fu Panda"],
            "how-to-train-your-dragon": ["How to Train Your Dragon"],
            "hunger-games": ["The Hunger Games"],
            "john-wick": ["John Wick"],
            "rocky-creed": ["Rocky", "Creed"],
            "james-bond": ["James Bond"],
            "bourne": ["Bourne"],
            "twilight": ["Twilight"],
            "dune": ["Dune"],
            "scream": ["Scream"],
            "final-destination": ["Final Destination"],
            "alien": ["Alien"],
            "predator": ["Predator"],
            "matrix": ["The Matrix"],
            "terminator": ["Terminator"]
        ]
        return terms[franchiseID] ?? []
    }



    /// A title-name hit is only a candidate, never proof of franchise
    /// membership. Require a full franchise title or a recognizable sequel
    /// continuation, and reject records older than the universe itself.
    static func matches(_ title: TMDBTitle, franchise: ElixorFranchise) -> Bool {
        guard let year = Int(title.releaseYear),
              year >= minimumReleaseYear[franchise.id, default: 1900] else { return false }

        let candidateNames = [title.displayTitle, title.original_title, title.original_name]
            .compactMap { $0 }
            .map(normalize)
        // Be deliberately conservative across every collection. Generic
        // words such as "returns", "rises", "begins", and "forever" caused
        // unrelated titles to pass a franchise-prefix search. Only accept
        // exact franchise names or recognizable sequel/subtitle continuations.
        let sequelContinuations = [
            "2", "3", "4", "5", "6", "7", "8", "9",
            "ii", "iii", "iv", "v", "vi", "vii", "viii",
            "the second", "the third", "the fourth", "the fifth",
            "the last wish", "forever after", "fallen kingdom", "dominion", "rebirth",
            "far from home", "no way home", "homecoming",
            "v superman", "vs superman", "and the lost kingdom"
        ]

        return candidateNames.contains { candidate in
            franchise.searchAliases.contains { alias in
                let term = normalize(alias)
                guard !term.isEmpty else { return false }
                if franchise.id == "dc" && (term == "titans" || term == "peacemaker") {
                    // These generic names collide with unrelated films, series,
                    // documentaries, and anime. Retain only the two reviewed DC
                    // television records from the franchise audit.
                    let verifiedDCSeries: Set<String> = ["tv:75450", "tv:110492"]
                    return candidate == term && verifiedDCSeries.contains("\(title.mediaType):\(title.id)")
                }
                if candidate == term { return true }
                guard candidate.hasPrefix(term + " ") else { return false }
                let continuation = String(candidate.dropFirst(term.count + 1))
                // These are exact franchise title prefixes (e.g. "The Hobbit:"
                // and "Star Wars:"). Their subtitles are expected to vary and
                // should not be rejected by a generic sequel-word allowlist.
                if ["middle-earth", "star-wars", "dc"].contains(franchise.id) { return true }
                return sequelContinuations.contains { continuation == $0 || continuation.hasPrefix($0 + " ") }
            }
        }
    }

    private static let minimumReleaseYear: [String: Int] = [
        "marvel": 1939, "dc": 1940, "star-wars": 1977,
        "wizarding-world": 2001, "middle-earth": 2001, "jurassic": 1993,
        "fast-saga": 2001, "transformers": 1984, "mission-impossible": 1996,
        "planet-of-the-apes": 1968, "avatar": 2009, "sonic": 1993,
        "super-mario": 1986, "monsterverse": 2014, "toy-story": 1995,
        "shrek": 2001, "despicable-me": 2010, "ice-age": 2002,
        "kung-fu-panda": 2008, "how-to-train-your-dragon": 2010,
        "hunger-games": 2012, "john-wick": 2014, "rocky-creed": 1976,
        "james-bond": 1962, "bourne": 2002, "twilight": 2008,
        "dune": 1984, "scream": 1996, "final-destination": 2000,
        "alien": 1979, "predator": 1987, "matrix": 1999,
        "terminator": 1984, "avatar-last-airbender": 2005
    ]

    private static func normalize(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let featured: [ElixorFranchise] = [
        .init(id: "marvel", name: "Marvel", summary: "The Marvel screen universe, from the Avengers to street-level heroes.", searchAliases: ["marvel"], sortOrder: 0),
        .init(id: "dc", name: "DC", summary: "Gotham, Metropolis, the Justice League, and the wider DC worlds.", searchAliases: ["batman", "superman", "wonder woman", "justice league", "aquaman", "the flash", "suicide squad", "shazam", "peacemaker", "titans", "doom patrol", "blue beetle"], sortOrder: 1),
        .init(id: "star-wars", name: "Star Wars", summary: "The Skywalker saga, animated stories, and the eras of the galaxy.", searchAliases: ["star wars", "the mandalorian", "ahsoka", "andor", "the bad batch", "obi wan kenobi", "the book of boba fett"], sortOrder: 2),
        .init(id: "wizarding-world", name: "Wizarding World", summary: "Harry Potter, Fantastic Beasts, and the wider wizarding world.", searchAliases: ["harry potter", "fantastic beasts"], sortOrder: 3),
        .init(id: "middle-earth", name: "Middle-earth", summary: "The Lord of the Rings, The Hobbit, and the legends of Middle-earth.", searchAliases: ["the lord of the rings", "lord of the rings", "the hobbit"], sortOrder: 4),
        .init(id: "jurassic", name: "Jurassic", summary: "Jurassic Park and Jurassic World across generations.", searchAliases: ["jurassic park", "jurassic world"], sortOrder: 5),
        .init(id: "fast-saga", name: "Fast Saga", summary: "Fast cars, impossible jobs, and a family that never quits.", searchAliases: ["fast and furious", "fast furious", "hobbs and shaw"], sortOrder: 6),
        .init(id: "transformers", name: "Transformers", summary: "Autobots, Decepticons, and the battle for Cybertron and Earth.", searchAliases: ["transformers", "beast wars"], sortOrder: 7),
        .init(id: "mission-impossible", name: "Mission: Impossible", summary: "Ethan Hunt and the Impossible Missions Force.", searchAliases: ["mission impossible"], sortOrder: 8),
        .init(id: "planet-of-the-apes", name: "Planet of the Apes", summary: "A changing world shaped by the rise of the apes.", searchAliases: ["planet of the apes"], sortOrder: 9),
        .init(id: "avatar", name: "Avatar", summary: "The worlds, people, and ecology of Pandora.", searchAliases: ["avatar"], sortOrder: 10),
        .init(id: "sonic", name: "Sonic the Hedgehog", summary: "The Blue Blur and his friends across film and television.", searchAliases: ["sonic the hedgehog", "sonic prime"], sortOrder: 11),
        .init(id: "super-mario", name: "Super Mario", summary: "The Mushroom Kingdom and its familiar heroes.", searchAliases: ["super mario", "the super mario bros"], sortOrder: 12),
        .init(id: "monsterverse", name: "MonsterVerse", summary: "Godzilla, Kong, and the Titans of Legendary's MonsterVerse.", searchAliases: ["godzilla", "kong skull island", "monarch legacy of monsters"], sortOrder: 13),
        .init(id: "toy-story", name: "Toy Story", summary: "Woody, Buzz, and the toys who come to life.", searchAliases: ["toy story", "lightyear"], sortOrder: 14),
        .init(id: "shrek", name: "Shrek", summary: "Far Far Away, the ogre crew, and their fairy-tale neighbors.", searchAliases: ["shrek", "shrek the third", "shrek forever after", "puss in boots", "puss in boots the last wish"], sortOrder: 15),
        .init(id: "despicable-me", name: "Despicable Me", summary: "Gru, the Minions, and the larger animated universe.", searchAliases: ["despicable me", "minions"], sortOrder: 16),
        .init(id: "ice-age", name: "Ice Age", summary: "Manny, Sid, Diego, and their prehistoric adventures.", searchAliases: ["ice age"], sortOrder: 17),
        .init(id: "kung-fu-panda", name: "Kung Fu Panda", summary: "Po and the Furious Five across the Valley of Peace.", searchAliases: ["kung fu panda"], sortOrder: 18),
        .init(id: "how-to-train-your-dragon", name: "How to Train Your Dragon", summary: "Hiccup, Toothless, and the riders of Berk.", searchAliases: ["how to train your dragon", "dragons race to the edge"], sortOrder: 19),
        .init(id: "hunger-games", name: "The Hunger Games", summary: "Panem, the districts, and the stories behind the rebellion.", searchAliases: ["hunger games"], sortOrder: 20),
        .init(id: "john-wick", name: "John Wick", summary: "The Continental, the High Table, and the world of assassins.", searchAliases: ["john wick", "the continental"], sortOrder: 21),
        .init(id: "rocky-creed", name: "Rocky & Creed", summary: "The boxing legacy of Rocky Balboa and Adonis Creed.", searchAliases: ["rocky", "creed"], sortOrder: 22),
        .init(id: "james-bond", name: "James Bond", summary: "The missions and eras of 007.", searchAliases: ["james bond", "007"], sortOrder: 23),
        .init(id: "bourne", name: "Bourne", summary: "Jason Bourne and the covert operations that shaped him.", searchAliases: ["bourne"], sortOrder: 24),
        .init(id: "twilight", name: "The Twilight Saga", summary: "Forks, the Cullens, and the world of vampires and werewolves.", searchAliases: ["twilight"], sortOrder: 25),
        .init(id: "dune", name: "Dune", summary: "The houses, prophecy, and political struggle of Arrakis.", searchAliases: ["dune"], sortOrder: 26),
        .init(id: "scream", name: "Scream", summary: "Ghostface and the ever-changing rules of survival.", searchAliases: ["scream"], sortOrder: 27),
        .init(id: "final-destination", name: "Final Destination", summary: "The survivors who try to outsmart the design of fate.", searchAliases: ["final destination"], sortOrder: 28),
        .init(id: "alien", name: "Alien", summary: "The Xenomorph, Weyland-Yutani, and deep-space horror.", searchAliases: ["alien", "aliens", "prometheus"], sortOrder: 29),
        .init(id: "predator", name: "Predator", summary: "The Yautja hunters and the humans who face them.", searchAliases: ["predator", "prey"], sortOrder: 30),
        .init(id: "matrix", name: "The Matrix", summary: "The simulated world, the resistance, and the machines.", searchAliases: ["the matrix"], sortOrder: 31),
        .init(id: "terminator", name: "Terminator", summary: "The war between humanity and Skynet.", searchAliases: ["terminator"], sortOrder: 32),
        .init(id: "avatar-last-airbender", name: "Avatar: The Last Airbender", summary: "The Four Nations and the stories of the Avatar cycle.", searchAliases: ["avatar the last airbender", "the legend of korra"], sortOrder: 33)
    ]
}
/// Structured, model-extracted intent for a recommendation request.
/// The model interprets language; this value is only accepted after strict validation.
struct ElixorRecommendationIntent: Decodable {
    let mediaType: String?
    let franchise: String?
    let subject: String?
    let genres: [String]
    let year: Int?
    let count: Int
    let unsupportedConstraints: [String]

    private enum CodingKeys: String, CodingKey {
        case mediaType, franchise, subject, genres, year, count, unsupportedConstraints
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        mediaType = try values.decodeIfPresent(String.self, forKey: .mediaType)
        franchise = try values.decodeIfPresent(String.self, forKey: .franchise)
        subject = try values.decodeIfPresent(String.self, forKey: .subject)
        genres = try values.decodeIfPresent([String].self, forKey: .genres) ?? []
        year = try values.decodeIfPresent(Int.self, forKey: .year)
        count = try values.decodeIfPresent(Int.self, forKey: .count) ?? 1
        unsupportedConstraints = try values.decodeIfPresent([String].self, forKey: .unsupportedConstraints) ?? []
    }

    private init(mediaType: String?, franchise: String?, subject: String?, genres: [String],
                 year: Int?, count: Int, unsupportedConstraints: [String]) {
        self.mediaType = mediaType
        self.franchise = franchise
        self.subject = subject
        self.genres = genres
        self.year = year
        self.count = count
        self.unsupportedConstraints = unsupportedConstraints
    }

    static func decode(from response: String) -> ElixorRecommendationIntent? {
        let candidates = [response]
        for candidate in candidates {
            guard let first = candidate.firstIndex(of: "{"),
                  let last = candidate.lastIndex(of: "}"),
                  first <= last else { continue }
            let json = String(candidate[first...last])
            guard let data = json.data(using: .utf8),
                  let value = try? JSONDecoder().decode(Self.self, from: data) else { continue }
            let media = value.mediaType?.lowercased()
            guard media == nil || media == "movie" || media == "tv" else { continue }
            return Self(
                mediaType: media,
                franchise: value.franchise?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                subject: value.subject?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                genres: Array(value.genres.prefix(5)),
                year: value.year,
                count: min(5, max(1, value.count)),
                unsupportedConstraints: Array(value.unsupportedConstraints.prefix(5))
            )
        }
        return nil
    }

    /// Merge deterministic signals from the user's wording with Gemma's
    /// extraction. Gemma can omit an obvious category or mislabel it as a
    /// title-search subject (e.g. "romance movie" -> subject "romance").
    func incorporatingRequestSignals(_ request: String) -> ElixorRecommendationIntent {
        let lexicalIDs = ElixorIntelligence.recommendationGenreIDs(in: request, mediaType: mediaType ?? "movie")
        let mergedIDs = Array(Set(genreIDs + lexicalIDs)).sorted()
        let genreTerms = ["action", "adventure", "animation", "animated", "anime", "comedy", "funny",
            "crime", "documentary", "drama", "family", "kids", "fantasy", "history", "historical",
            "horror", "scary", "music", "musical", "mystery", "romance", "romantic", "thriller",
            "suspense", "war", "western", "science fiction", "sci-fi", "reality", "news", "talk",
            "soap", "action & adventure", "sci-fi & fantasy", "war & politics"]
        let subjectIsGenreOnly = subject.map { candidate in
            let normalized = candidate.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .replacingOccurrences(of: #"\\b(movie|movies|film|films|show|shows|series|tv|something|anything|good|great|a|an|the)\\b"#,
                                      with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"[^a-z0-9&+ -]+"#, with: " ", options: .regularExpression)
                .split(whereSeparator: \\.isWhitespace).joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return genreTerms.contains { normalized.compare($0, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        } ?? false
        let resolvedSubject = subjectIsGenreOnly && !mergedIDs.isEmpty ? nil : subject
        let fallbackMedia = request.localizedCaseInsensitiveContains("show") ||
            request.localizedCaseInsensitiveContains("series") ||
            request.localizedCaseInsensitiveContains(" tv") ? "tv" : "movie"
        let names: [Int: String] = [28:"Action",12:"Adventure",16:"Animation",35:"Comedy",80:"Crime",
            99:"Documentary",18:"Drama",10751:"Family",14:"Fantasy",36:"History",27:"Horror",
            10402:"Music",9648:"Mystery",10749:"Romance",878:"Science Fiction",53:"Thriller",
            10752:"War",37:"Western",10759:"Action & Adventure",10762:"Kids",10763:"News",
            10764:"Reality",10765:"Sci-Fi & Fantasy",10766:"Soap",10767:"Talk",10768:"War & Politics"]
        let mergedGenres = Array(Set(genres + mergedIDs.compactMap { names[$0] })).sorted()
        return Self(mediaType: mediaType ?? fallbackMedia, franchise: franchise, subject: resolvedSubject,
            genres: mergedGenres, year: year, count: count, unsupportedConstraints: unsupportedConstraints)
    }

    static func fallback(for request: String) -> ElixorRecommendationIntent {
        let genreIDs = ElixorIntelligence.recommendationGenreIDs(in: request, mediaType: "movie")
        let names: [Int: String] = [
            28:"action",12:"adventure",16:"animation",35:"comedy",80:"crime",
            99:"documentary",18:"drama",10751:"family",14:"fantasy",36:"history",
            27:"horror",10402:"music",9648:"mystery",10749:"romance",878:"science fiction",
            53:"thriller",10752:"war",37:"western"
        ]
        let lower = request.lowercased()
        let awardTerms = ["oscar", "academy award", "award-winning", "award winning", "nominated", "nominee"]
        let unsupported = awardTerms.contains(where: { lower.contains($0) }) ? ["award nominations or wins"] : []
        var subject = request
        let removals = ["recommend me", "recommend", "suggest me", "suggest", "find me", "show me",
                        "a movie", "a film", "a show", "a tv show", "movies", "films", "shows",
                        "movie", "film", "tv", "series", "something", "that is", "that's", "with"]
        for phrase in removals {
            subject = subject.replacingOccurrences(of: phrase, with: "", options: [.caseInsensitive, .diacriticInsensitive])
        }
        subject = subject.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        // Genre-only requests must not turn the genre adjective into a
        // title-search constraint ("romantic movie" -> search for a title named
        // "romantic"). Genre metadata is the source of truth for these requests.
        let resolvedSubject = genreIDs.isEmpty && !subject.isEmpty ? subject : nil
        return Self(mediaType: lower.contains("show") || lower.contains("series") ? "tv" : "movie",
                    franchise: nil, subject: resolvedSubject, genres: genreIDs.compactMap { names[$0] },
                    year: nil, count: 1, unsupportedConstraints: unsupported)
    }

    var genreIDs: [Int] {
        let aliases: [(Int, [String])] = [
            (28,["action","action-packed"]),(12,["adventure"]),(16,["animation","animated","anime"]),
            (35,["comedy","funny","humor"]),(80,["crime"]),(99,["documentary"]),
            (18,["drama"]),(10751,["family","kids"]),(14,["fantasy"]),(36,["history","historical"]),
            (27,["horror","scary","slasher"]),(10402,["music","musical"]),(9648,["mystery"]),
            (10749,["romance","romantic"]),(878,["science fiction","sci-fi"]),(53,["thriller","suspense"]),
            (10752,["war"]),(37,["western"])
        ]
        return Array(Set(genres.compactMap { requested in
            aliases.first { _, terms in terms.contains(where: { requested.localizedCaseInsensitiveContains($0) }) }?.0
        })).sorted()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Deterministic recommendations that remain available when Elixor Guide's
/// optional on-device model has not been downloaded.
enum ElixorIntelligence {
    static func recommendationGenreIDs(in request: String, mediaType: String) -> [Int] {
        let text = request.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let aliases: [(Int, [String])] = [
            (28, ["action", "action-packed", "adrenaline"]),
            (12, ["adventure", "adventurous", "quest"]),
            (16, ["animation", "animated", "cartoon", "anime"]),
            (35, ["comedy", "funny", "hilarious", "laugh", "feel good", "feel-good"]),
            (80, ["crime", "gangster", "heist"]), (99, ["documentary", "true story", "real life", "nonfiction"]),
            (18, ["drama", "emotional", "heartbreaking"]), (10751, ["family", "family-friendly", "for kids", "kids movie"]),
            (14, ["fantasy", "magical", "mythical"]), (36, ["history", "historical"]),
            (27, ["horror", "scary", "frightening", "terrifying", "creepy", "slasher", "haunted"]),
            (10402, ["music", "musical", "concert"]), (9648, ["mystery", "whodunit", "detective"]),
            (10749, ["romance", "romantic", "love story"]), (878, ["sci-fi", "science fiction", "space", "futuristic"]),
            (53, ["thriller", "suspense", "edge of your seat"]), (10752, ["war", "military"]), (37, ["western", "cowboy"]),
            (10759, ["action & adventure", "action adventure"]),
            (10762, ["kids", "children's", "children"]),
            (10763, ["news", "current affairs"]),
            (10764, ["reality", "reality tv", "unscripted"]),
            (10765, ["sci-fi & fantasy", "science fiction and fantasy"]),
            (10766, ["soap", "soap opera"]), (10767, ["talk", "talk show", "talk shows"]),
            (10768, ["war & politics", "war and politics", "political drama"])
        ]
        return aliases.compactMap { id, words in words.contains(where: { text.contains($0) }) ? id : nil }
    }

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
            .sorted { $0.1 > $1.1 }.prefix(max(0, limit)).map(\.0)
    }

    static func matchingFranchises(for query: String) -> [ElixorFranchise] {
        let normalized = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return ElixorFranchiseCatalog.featured.filter { franchise in
            franchise.searchAliases.contains { normalized.contains($0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)) }
        }.sorted { $0.sortOrder < $1.sortOrder }
    }
}
