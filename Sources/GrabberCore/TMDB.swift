import Foundation

/// A film as Kodi should show it. Entered by hand, or filled in from TMDB.
public struct Film: Codable, Equatable, Sendable {
    public struct Actor: Codable, Equatable, Sendable {
        public var name: String
        public var role: String?
        public var photo: String?
    }
    public var title: String
    public var year: Int?
    public var originalTitle: String?
    public var tmdbID: Int?
    public var imdbID: String?
    public var released: String?
    public var plot: String?
    public var tagline: String?
    public var genres: [String] = []
    public var countries: [String] = []
    public var studios: [String] = []
    public var directors: [String] = []
    public var writers: [String] = []
    public var cast: [Actor] = []
    public var rating: Double?
    public var votes: Int?
    public var poster: String?
    public var backdrop: String?

    public init(title: String, year: Int?) { self.title = title; self.year = year }
}

public enum FilmDecision: Sendable {
    /// Use YouTube's own details.
    case automatic
    case film(Film)
    case episode(Episode)
    /// The user still has to say which film this is.
    case undecided
}

public struct TMDBResult: Decodable, Identifiable, Hashable, Sendable {
    public var id: Int
    public var title: String
    public var original_title: String?
    public var release_date: String?
    public var overview: String?
    public var poster_path: String?

    private enum Key: String, CodingKey { case id, title, name, original_title, original_name, release_date, first_air_date, overview, poster_path }

    /// TMDB names the same things differently for films and series.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func text(_ a: Key, _ b: Key) throws -> String? { try c.decodeIfPresent(String.self, forKey: a) ?? c.decodeIfPresent(String.self, forKey: b) }
        id = try c.decode(Int.self, forKey: .id)
        title = try text(.title, .name) ?? "Untitled"
        original_title = try text(.original_title, .original_name)
        release_date = try text(.release_date, .first_air_date)
        overview = try c.decodeIfPresent(String.self, forKey: .overview)
        poster_path = try c.decodeIfPresent(String.self, forKey: .poster_path)
    }

    public var year: Int? { release_date.flatMap { Int($0.prefix(4)) } }
}

public enum TMDBError: Error, Equatable, LocalizedError {
    case badKey, busy, notFound, failed(Int)
    public var errorDescription: String? {
        switch self {
        case .badKey: "TMDB didn't accept the key. Check it in Settings."
        case .busy: "TMDB is busy. Wait a moment, then try again."
        case .notFound: "TMDB has nothing with that number."
        case .failed(let code): "TMDB couldn't answer (error \(code)). Try again."
        }
    }
}

public struct TMDB: Sendable {
    private let key: String
    private let base: URL

    public init(key: String, base: URL = URL(string: "https://api.themoviedb.org")!) {
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.base = base
    }

    /// TMDB issues a long "Read Access Token", sent as a header, and a short "API key" that only works in the address.
    func request(_ path: String, _ query: [String: String] = [:]) -> URLRequest {
        var items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        let isToken = key.contains(".")
        if !isToken { items.append(.init(name: "api_key", value: key)) }
        var request = URLRequest(url: base.appending(path: "3/" + path).appending(queryItems: items), timeoutInterval: 20)
        if isToken { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return request
    }

    func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        let (data, response) = try await URLSession.shared.data(for: request(path, query))
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 401: throw TMDBError.badKey
        case 404: throw TMDBError.notFound
        case 429: throw TMDBError.busy
        case let code: throw TMDBError.failed(code)
        }
    }

    public func checkKey() async throws {
        struct Reply: Decodable { var success: Bool }
        let _: Reply = try await get("authentication")
    }

    /// Accepts a name, a TMDB number or a TMDB film address.
    public func search(_ text: String) async throws -> [TMDBResult] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = Self.idInAddress(text, kind: "movie") { return [try await get("movie/\(id)")] }
        struct Page: Decodable { var results: [TMDBResult] }
        let page: Page = try await get("search/movie", ["query": text, "include_adult": "false"])
        // "300" is a film as well as a number, so offer both readings.
        if let id = Int(text), id > 0, !page.results.contains(where: { $0.id == id }) {
            do { return page.results + [try await get("movie/\(id)")] } catch TMDBError.notFound { return page.results }
        }
        return page.results
    }

    static func idInAddress(_ text: String, kind: String) -> Int? {
        guard let match = text.range(of: "themoviedb\\.org/\(kind)/\\d+", options: .regularExpression) else { return nil }
        return Int(text[match].split(separator: "/").last ?? "")
    }

    public func film(_ id: Int, useOriginalTitle: Bool) async throws -> Film {
        let details: Details = try await get("movie/\(id)", ["append_to_response": "credits,translations"])
        return details.film(useOriginalTitle: useOriginalTitle)
    }

    public static func imageURL(_ path: String, size: String) -> URL? {
        guard path.range(of: #"^/[A-Za-z0-9_-]+\.(jpg|png)$"#, options: .regularExpression) != nil else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(path)")
    }

    struct Details: Decodable {
        struct Named: Decodable { var name: String }
        struct Credits: Decodable {
            struct Cast: Decodable { var name: String; var character: String?; var profile_path: String? }
            struct Crew: Decodable { var name: String; var job: String? }
            var cast: [Cast]?
            var crew: [Crew]?
        }
        struct Translations: Decodable {
            struct Entry: Decodable {
                struct Text: Decodable { var overview: String? }
                var iso_639_1: String
                var data: Text
            }
            var translations: [Entry]
        }
        var id: Int
        var title: String
        var original_title: String?
        var original_language: String?
        var overview: String?
        var tagline: String?
        var release_date: String?
        var imdb_id: String?
        var genres: [Named]?
        var production_countries: [Named]?
        var production_companies: [Named]?
        var vote_average: Double?
        var vote_count: Int?
        var poster_path: String?
        var backdrop_path: String?
        var credits: Credits?
        var translations: Translations?

        func film(useOriginalTitle: Bool) -> Film {
            func filled(_ s: String?) -> String? { s?.isEmpty == false ? s : nil }
            var film = Film(title: useOriginalTitle ? filled(original_title) ?? title : title,
                            year: release_date.flatMap { Int($0.prefix(4)) })
            film.originalTitle = filled(original_title)
            film.tmdbID = id
            film.imdbID = filled(imdb_id)
            film.released = filled(release_date)
            let translated = translations?.translations.first { $0.iso_639_1 == original_language }?.data.overview
            film.plot = filled(overview) ?? filled(translated)
            film.tagline = filled(tagline)
            film.genres = (genres ?? []).map(\.name)
            film.countries = (production_countries ?? []).map(\.name)
            film.studios = (production_companies ?? []).map(\.name)
            func crew(_ jobs: Set<String>) -> [String] {
                var seen = Set<String>()
                return (credits?.crew ?? []).filter { jobs.contains($0.job ?? "") }.map(\.name).filter { seen.insert($0).inserted }
            }
            film.directors = crew(["Director"])
            film.writers = crew(["Writer", "Screenplay", "Story"])
            film.cast = (credits?.cast ?? []).prefix(40).map { .init(name: $0.name, role: filled($0.character), photo: $0.profile_path) }
            if let vote_count, vote_count > 0 { film.rating = vote_average; film.votes = vote_count }
            film.poster = poster_path
            film.backdrop = backdrop_path
            return film
        }
    }
}
