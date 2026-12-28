import Foundation

public enum GrabError: Error, Equatable, LocalizedError, Sendable {
    case missingTool(String)
    case outdatedTool
    case signInNeeded(String)
    case rateLimited
    case unavailable(String)
    case live
    case diskFull(needed: Int64, free: Int64)
    case destinationUnavailable(String)
    case lowerQuality(expected: Int, got: Int)
    /// Downloaded, but the user hasn't said which film it is.
    case needsFilm
    case other(String)

    public var errorDescription: String? {
        switch self {
        case .missingTool(let name): "\(name) isn't installed. In Terminal, run: brew install yt-dlp ffmpeg deno"
        case .outdatedTool: "YouTube has changed and yt-dlp can't see every quality. Nothing was saved. Update yt-dlp, then retry."
        case .signInNeeded(let detail): "YouTube wants a signed-in account. Choose your browser in Settings, then retry. (\(detail))"
        case .rateLimited: "YouTube is limiting requests from your connection. Wait a while, then retry."
        case .unavailable(let detail): detail
        case .live: "This is still live or hasn't started. Retry once the stream has ended."
        case .diskFull(let needed, let free):
            "Not enough space on this Mac: about \(needed.formatted(.byteCount(style: .file))) is needed while working, \(free.formatted(.byteCount(style: .file))) is free."
        case .destinationUnavailable(let path): "Can't reach \(path). The video is kept on this Mac and will be moved when the drive is back."
        case .lowerQuality(let expected, let got): "YouTube offered \(expected)p but delivered \(got)p, so it wasn't saved. Retry, or update yt-dlp."
        case .needsFilm: "Downloaded. Identify the film to finish."
        case .other(let detail): detail
        }
    }

    /// The solver failing doesn't stop yt-dlp; it just hides formats.
    static func hidesFormats(_ stderr: String) -> Bool {
        stderr.contains("challenge solving failed") || stderr.contains("Some formats may be missing")
    }

    static func from(stderr: String) -> GrabError {
        let detail = stderr.split(separator: "\n").last { $0.hasPrefix("ERROR:") }
            .map { $0.dropFirst(6).trimmingCharacters(in: .whitespaces) } ?? String(stderr.suffix(300))
        let text = detail.lowercased()
        func has(_ needles: String...) -> Bool { needles.contains { text.contains($0) } }
        // yt-dlp appends long how-to advice after the first sentence.
        let short = detail.components(separatedBy: ". ").first ?? detail

        if hidesFormats(stderr) { return .outdatedTool }
        if has("429", "too many requests") { return .rateLimited }
        if has("sign in", "members-only", "join this channel", "private video", "confirm your age", "not a bot", "playlist does not exist") {
            return .signInNeeded(short)
        }
        if has("premieres in", "live event will begin") { return .live }
        if has("unavailable", "removed", "not available", "terminated") { return .unavailable(short) }
        if has("403", "requested format is not available", "only images are available") { return .outdatedTool }
        return .other(detail.isEmpty ? "yt-dlp stopped without an explanation." : detail)
    }
}
