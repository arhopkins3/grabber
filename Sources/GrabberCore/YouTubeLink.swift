import Foundation

/// A YouTube address reduced to its IDs. Tools only ever receive URLs rebuilt from
/// these, so nothing typed by the user can be read as a command-line option.
public enum YouTubeLink: Equatable, Sendable {
    case video(id: String)
    case playlist(id: String)
    case videoInPlaylist(videoID: String, playlistID: String)
    case channel(path: String)

    public var url: String {
        switch self {
        case .video(let id), .videoInPlaylist(let id, _): Self.videoURL(id)
        case .playlist(let id): "https://www.youtube.com/playlist?list=\(id)"
        case .channel(let path): "https://www.youtube.com/\(path)"
        }
    }

    /// The page listing a channel's playlists.
    public var playlistsPage: String? {
        guard case .channel(let path) = self else { return nil }
        let base = path.split(separator: "/").filter { !["videos", "shorts", "streams", "playlists"].contains($0) }.joined(separator: "/")
        return "https://www.youtube.com/\(base)/playlists"
    }

    public static func videoURL(_ id: String) -> String { "https://www.youtube.com/watch?v=\(id)" }

    public static func parse(_ text: String) -> YouTubeLink? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let parts = URLComponents(string: text), ["http", "https"].contains(parts.scheme?.lowercased()),
              let host = parts.host?.lowercased() else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        let query = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        let list = query["list"].flatMap { isToken($0) ? $0 : nil }

        func video(_ id: String?) -> YouTubeLink? {
            guard let id, id.count == 11, isToken(id) else { return nil }
            return list.map { .videoInPlaylist(videoID: id, playlistID: $0) } ?? .video(id: id)
        }

        if host == "youtu.be" || host == "www.youtu.be" { return video(path.first) }
        guard host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "www.youtube-nocookie.com" else { return nil }

        guard let first = path.first else { return nil }
        switch first {
        case "watch": return video(query["v"])
        case "playlist": return list.map { .playlist(id: $0) }
        case "shorts", "live", "embed", "v": return video(path.dropFirst().first)
        case "channel", "c", "user":
            guard path.count >= 2 else { return nil }
            return channel([first, path[1]], tab: path.dropFirst(2).first)
        default:
            return first.hasPrefix("@") && first.count > 1 ? channel([first], tab: path.dropFirst().first) : nil
        }
    }

    private static func channel(_ base: [String], tab: String?) -> YouTubeLink? {
        var pieces = base
        if let tab, ["videos", "shorts", "streams", "playlists"].contains(tab) { pieces.append(tab) }
        let encoded = pieces.compactMap { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) }
        return .channel(path: encoded.joined(separator: "/"))
    }

    static func isToken(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}
