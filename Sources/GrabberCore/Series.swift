import Foundation

/// A TV series as Kodi should show it.
public struct Series: Codable, Equatable, Sendable {
    public var title: String
    public var originalTitle: String?
    public var year: Int?
    public var started: String?
    public var tmdbID: Int?
    public var plot: String?
    public var genres: [String] = []
    public var studios: [String] = []
    public var cast: [Film.Actor] = []
    public var poster: String?
    public var backdrop: String?
    public init(title: String) { self.title = title }
}

public struct Episode: Codable, Equatable, Sendable {
    public var series: Series
    public var season: Int
    public var number: Int
    public var title: String?
    public var plot: String?
    public var aired: String?
    public var still: String?
    public var seasonPoster: String?

    public init(series: Series, season: Int, number: Int) {
        self.series = series; self.season = season; self.number = number
    }
    public var code: String { String(format: "S%02dE%02d", season, number) }
}

public struct SeasonDetails: Decodable, Sendable {
    struct Entry: Decodable {
        var episode_number: Int
        var name: String?
        var overview: String?
        var air_date: String?
        var still_path: String?
    }
    var poster_path: String?
    var episodes: [Entry]?
    public static let none = SeasonDetails()

    public func episode(_ number: Int, season: Int, of series: Series) -> Episode {
        var episode = Episode(series: series, season: season, number: number)
        episode.seasonPoster = poster_path
        if let entry = episodes?.first(where: { $0.episode_number == number }) {
            episode.title = entry.name?.nilIfEmpty
            episode.plot = entry.overview?.nilIfEmpty
            episode.aired = entry.air_date?.nilIfEmpty
            episode.still = entry.still_path
        }
        return episode
    }
}

extension TMDB {
    public func searchSeries(_ text: String) async throws -> [TMDBResult] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = Self.idInAddress(text, kind: "tv") { return [try await get("tv/\(id)")] }
        struct Page: Decodable { var results: [TMDBResult] }
        let page: Page = try await get("search/tv", ["query": text, "include_adult": "false"])
        return page.results
    }

    public func series(_ id: Int) async throws -> Series {
        let details: SeriesDetails = try await get("tv/\(id)", ["append_to_response": "aggregate_credits,translations"])
        return details.series
    }

    /// Smaller shows often have no season entered; the episodes then keep plain numbers.
    public func season(_ number: Int, of id: Int) async throws -> SeasonDetails {
        do { return try await get("tv/\(id)/season/\(number)") } catch TMDBError.notFound { return .none }
    }

    struct SeriesDetails: Decodable {
        struct Credits: Decodable {
            struct Person: Decodable {
                struct Role: Decodable { var character: String? }
                var name: String
                var roles: [Role]?
                var profile_path: String?
            }
            var cast: [Person]?
        }
        var id: Int
        var name: String
        var original_name: String?
        var original_language: String?
        var first_air_date: String?
        var overview: String?
        var genres: [Details.Named]?
        var networks: [Details.Named]?
        var poster_path: String?
        var backdrop_path: String?
        var aggregate_credits: Credits?
        var translations: Details.Translations?

        var series: Series {
            var s = Series(title: name)
            s.originalTitle = original_name?.nilIfEmpty
            s.started = first_air_date?.nilIfEmpty
            s.year = s.started.flatMap { Int($0.prefix(4)) }
            s.tmdbID = id
            s.plot = overview?.nilIfEmpty ?? translations?.translations.first { $0.iso_639_1 == original_language }?.data.overview?.nilIfEmpty
            s.genres = (genres ?? []).map(\.name)
            s.studios = (networks ?? []).map(\.name)
            s.cast = (aggregate_credits?.cast ?? []).prefix(20).map {
                .init(name: $0.name, role: $0.roles?.first?.character?.nilIfEmpty, photo: $0.profile_path)
            }
            s.poster = poster_path
            s.backdrop = backdrop_path
            return s
        }
    }
}

extension NFO {
    public static func series(_ s: Series) -> String {
        var lines = tag("title", s.title) + tag("originaltitle", s.originalTitle) + tag("year", s.year.map(String.init))
            + tag("premiered", s.started) + tag("plot", s.plot) + s.genres.flatMap { tag("genre", $0) } + s.studios.flatMap { tag("studio", $0) }
        if let id = s.tmdbID { lines.append("<uniqueid type=\"tmdb\" default=\"true\">\(id)</uniqueid>") }
        return document("tvshow", lines + actors(s.cast))
    }

    public static func episode(_ e: Episode, info: VideoInfo) -> String {
        var lines = tag("title", e.title ?? "Episode \(e.number)") + tag("showtitle", e.series.title)
            + tag("season", String(e.season)) + tag("episode", String(e.number))
            + tag("aired", e.aired) + tag("plot", e.plot ?? info.description)
        if let seconds = info.duration { lines += tag("runtime", String(max(1, Int((seconds / 60).rounded())))) }
        lines.append("<uniqueid type=\"youtube\" default=\"true\">\(escape(info.id))</uniqueid>")
        return document("episodedetails", lines)
    }
}
