import Foundation

public enum CodecPreference: String, Codable, CaseIterable, Sendable {
    /// VP9 when it matches the top resolution: plays in hardware on nearly every 4K box.
    case vp9
    /// AV1 when it matches the top resolution: smaller files, newer hardware only.
    case av1
}

public enum Browser: String, Codable, CaseIterable, Sendable {
    case none, chrome, safari, firefox, brave, edge
}

struct DownloadProgress: Equatable {
    var format: String
    var speed: Double?
    /// How much of this one stream is done, if yt-dlp knows.
    var fraction: Double?
}

/// Runs yt-dlp. Browser cookies are only used after YouTube has refused an anonymous request.
final class YtDlp: @unchecked Sendable {
    private let browser: Browser
    private let lock = NSLock()
    private var signedIn = false

    init(browser: Browser) { self.browser = browser }

    private static let common = ["--ignore-config", "--no-colors", "--socket-timeout", "30", "--retries", "10", "--fragment-retries", "10"]

    static func formatArguments(_ codec: CodecPreference) -> [String] {
        // Resolution always wins; the codec only breaks ties.
        ["-f", "bv*+ba/b", "-S", "res,fps,hdr:12,vcodec:\(codec == .vp9 ? "vp9.2" : "av01")"]
    }

    private var useCookies: Bool {
        get { lock.withLock { signedIn } }
        set { lock.withLock { signedIn = newValue } }
    }

    @discardableResult
    func run(_ arguments: [String], url: String?, tolerant: Bool = false,
             onLine: (@Sendable (String) -> Void)? = nil) async throws -> ProcessOutput {
        let tool = try Tools.require("yt-dlp")
        func attempt() async throws -> ProcessOutput {
            let cookies = useCookies ? ["--cookies-from-browser", browser.rawValue] : []
            return try await ProcessRunner.run(tool, Self.common + cookies + arguments + (url.map { ["--", $0] } ?? []), onLine: onLine)
        }
        var output = try await attempt()
        if output.status != 0, case .signInNeeded = GrabError.from(stderr: output.stderr), browser != .none, !useCookies {
            useCookies = true
            output = try await attempt()
        }
        if output.status != 0, !tolerant { throw GrabError.from(stderr: output.stderr) }
        return output
    }

    static let progressTemplate = "download:GRAB|%(info.format_id)s|%(progress.speed)s|%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.fragment_index)s|%(progress.fragment_count)s"

    static func parseProgress(_ line: String) -> DownloadProgress? {
        // The line may follow a carriage return.
        guard let start = line.range(of: "GRAB|") else { return nil }
        let parts = line[start.upperBound...].split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 6 else { return nil }
        func ratio(_ done: Substring, _ total: Substring) -> Double? {
            guard let done = Double(done), let total = Double(total), total > 0 else { return nil }
            return min(1, done / total)
        }
        // Segmented streams have no total size, only a segment count.
        return .init(format: String(parts[0]), speed: Double(parts[1]),
                     fraction: ratio(parts[4], parts[5]) ?? ratio(parts[2], parts[3]))
    }
}

public enum Lister {
    /// Title, tags and description of one video, without downloading it.
    public static func details(_ id: String, browser: Browser) async throws -> VideoInfo {
        let output = try await YtDlp(browser: browser).run(["-J", "--no-playlist"], url: YouTubeLink.videoURL(id))
        return try JSONDecoder().decode(VideoInfo.self, from: output.stdout)
    }

    public static func playlists(_ link: YouTubeLink, browser: Browser) async throws -> [PlaylistLink] {
        guard let url = link.playlistsPage else { return [] }
        do {
            return try PlaylistLink.decode(try await YtDlp(browser: browser).run(["-J", "--flat-playlist"], url: url).stdout)
        } catch GrabError.other(let detail) where detail.contains("does not have a playlists tab") { return [] }
    }

    public static func list(_ link: YouTubeLink, browser: Browser) async throws -> Listing {
        let url: String = switch link {
        case .videoInPlaylist(_, let list): YouTubeLink.playlist(id: list).url
        default: link.url
        }
        let output = try await YtDlp(browser: browser).run(["-J", "--flat-playlist"], url: url)
        return try Listing.decode(output.stdout)
    }
}
