import Foundation

public enum LibraryLayout: String, Codable, CaseIterable, Sendable {
    case tvShows, movies
}

/// Where a video goes below the library folder, and what Kodi will call it.
public struct KodiPlacement: Equatable, Sendable {
    public var folder: [String]
    public var baseName: String
    public var showFolder: String?
    public var season = 0
    public var episode = 0

    /// `namesInFolder` lists what is already in a folder, so two uploads on one day
    /// get different episode numbers and a repeat download keeps its number.
    public static func plan(_ info: VideoInfo, layout: LibraryLayout, film: Film? = nil, namesInFolder: ([String]) -> [String]) -> KodiPlacement {
        let title = safeName(info.title, maxBytes: 120)
        switch layout {
        case .movies:
            if let film {
                // The plain "Name (Year)" that Kodi and other tools expect.
                let name = safeName(film.title, maxBytes: 150) + (film.year.map { " (\($0))" } ?? "")
                return .init(folder: [name], baseName: name)
            }
            let name = "\(title) (\(info.date.year)) [\(info.id)]"
            return .init(folder: [name], baseName: name)
        case .tvShows:
            let show = safeName(info.channelName, maxBytes: 80)
            let date = info.date
            let folder = [show, "Season \(date.year)"]
            let existing = namesInFolder(folder)
            var index = 1
            while index < 99 {
                let code = episodeCode(date.year, date.month, date.day, index)
                let taken = existing.contains { $0.contains(" - \(code) - ") && !$0.contains("[\(info.id)]") }
                if !taken { break }
                index += 1
            }
            // Reuse the number this video already has, if any.
            for i in 1...99 where existing.contains(where: {
                $0.contains(" - \(episodeCode(date.year, date.month, date.day, i)) - ") && $0.contains("[\(info.id)]")
            }) { index = i; break }
            let code = episodeCode(date.year, date.month, date.day, index)
            return .init(folder: folder, baseName: "\(show) - \(code) - \(title) [\(info.id)]", showFolder: show,
                         season: date.year, episode: (date.month * 100 + date.day) * 100 + index)
        }
    }

    static func episode(_ e: Episode) -> KodiPlacement {
        let show = safeName(e.series.title, maxBytes: 150)
        return .init(folder: [show, String(format: "Season %02d", e.season)], baseName: "\(show) - \(e.code)", showFolder: show,
                     season: e.season, episode: e.number)
    }

    private static func episodeCode(_ y: Int, _ m: Int, _ d: Int, _ i: Int) -> String {
        String(format: "S%04dE%02d%02d%02d", y, m, d, i)
    }

    /// Names that are legal on SMB shares as well as on the Mac.
    static func safeName(_ raw: String, maxBytes: Int) -> String {
        let swaps: [Character: String] = [":": " -", "/": "-", "\\": "-", "|": "-", "\"": "'", "?": "", "*": "", "<": "", ">": ""]
        var name = raw.precomposedStringWithCanonicalMapping.map { c in
            if let swap = swaps[c] { return swap }
            return c.unicodeScalars.allSatisfy { CharacterSet.controlCharacters.contains($0) && $0.value != 0x200D } ? " " : String(c)
        }.joined()
        name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while name.utf8.count > maxBytes { name.removeLast() }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return name.isEmpty ? "Untitled" : name
    }
}

public enum NFO {
    static func tag(_ name: String, _ value: String?) -> [String] { value.map { ["<\(name)>\(escape($0))</\(name)>"] } ?? [] }

    static func actors(_ cast: [Film.Actor]) -> [String] {
        cast.enumerated().map { order, actor in
            let photo = actor.photo.flatMap { TMDB.imageURL($0, size: "h632")?.absoluteString }
            return "<actor>" + (tag("name", actor.name) + tag("role", actor.role) + tag("order", String(order)) + tag("thumb", photo)).joined() + "</actor>"
        }
    }

    public static func film(_ film: Film, info: VideoInfo) -> String {
        var lines = tag("title", film.title) + tag("originaltitle", film.originalTitle) + tag("year", film.year.map(String.init))
            + tag("premiered", film.released) + tag("plot", film.plot ?? info.description) + tag("tagline", film.tagline)
        if let seconds = info.duration { lines += tag("runtime", String(max(1, Int((seconds / 60).rounded())))) }
        if let rating = film.rating {
            lines.append("<ratings><rating name=\"themoviedb\" max=\"10\" default=\"true\"><value>\(rating)</value><votes>\(film.votes ?? 0)</votes></rating></ratings>")
        }
        if let id = film.tmdbID { lines.append("<uniqueid type=\"tmdb\" default=\"true\">\(id)</uniqueid>") }
        if let id = film.imdbID { lines.append("<uniqueid type=\"imdb\">\(escape(id))</uniqueid>") }
        lines.append("<uniqueid type=\"youtube\"\(film.tmdbID == nil ? " default=\"true\"" : "")>\(escape(info.id))</uniqueid>")
        lines += film.genres.flatMap { tag("genre", $0) } + film.countries.flatMap { tag("country", $0) }
            + film.studios.flatMap { tag("studio", $0) } + film.directors.flatMap { tag("director", $0) }
            + film.writers.flatMap { tag("credits", $0) }
        return document("movie", lines + actors(film.cast))
    }

    public static func video(_ info: VideoInfo, placement: KodiPlacement) -> String {
        let isEpisode = placement.showFolder != nil
        var lines = ["<title>\(escape(info.title))</title>"]
        if isEpisode {
            lines += ["<showtitle>\(escape(info.channelName))</showtitle>",
                      "<season>\(placement.season)</season>",
                      "<episode>\(placement.episode)</episode>",
                      "<aired>\(info.isoDate)</aired>"]
        } else {
            lines += ["<year>\(info.date.year)</year>"]
        }
        lines += ["<premiered>\(info.isoDate)</premiered>",
                  "<plot>\(escape(info.description ?? ""))</plot>",
                  "<studio>\(escape(info.channelName))</studio>",
                  "<uniqueid type=\"youtube\" default=\"true\">\(escape(info.id))</uniqueid>"]
        if let seconds = info.duration { lines.append("<runtime>\(max(1, Int((seconds / 60).rounded())))</runtime>") }
        lines += (info.tags ?? []).prefix(20).map { "<tag>\(escape($0))</tag>" }
        return document(isEpisode ? "episodedetails" : "movie", lines)
    }

    public static func show(name: String, description: String, channelID: String?) -> String {
        var lines = ["<title>\(escape(name))</title>", "<plot>\(escape(description))</plot>",
                     "<genre>YouTube</genre>", "<studio>YouTube</studio>"]
        if let channelID { lines.append("<uniqueid type=\"youtube\" default=\"true\">\(escape(channelID))</uniqueid>") }
        return document("tvshow", lines)
    }

    static func document(_ root: String, _ lines: [String]) -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<\(root)>\n"
            + lines.map { "  \($0)\n" }.joined() + "</\(root)>\n"
    }

    static func escape(_ s: String) -> String {
        // XML 1.0 forbids most control characters even when escaped.
        let legal = String(String.UnicodeScalarView(s.unicodeScalars.filter {
            $0.value >= 0x20 && $0.value != 0xFFFE && $0.value != 0xFFFF || $0 == "\n" || $0 == "\t"
        }))
        return legal.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
