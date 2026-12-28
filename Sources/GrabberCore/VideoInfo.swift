import Foundation

/// The parts of yt-dlp's JSON that Grabber uses.
public struct VideoInfo: Codable, Sendable {
    public struct SubtitleFormat: Codable, Sendable {
        public var name: String?
    }
    public struct Format: Codable, Sendable {
        public var format_id: String?
        public var height: Int?
        public var fps: Double?
        public var vcodec: String?
        public var acodec: String?
        public var dynamic_range: String?
        public var filesize: Double?
        public var filesize_approx: Double?
        /// Total bitrate in kbit/s.
        public var tbr: Double?
    }
    public struct Chapter: Codable, Sendable {
        public var title: String?
        public var start_time: Double
        public var end_time: Double
        public init(title: String?, start_time: Double, end_time: Double) {
            self.title = title; self.start_time = start_time; self.end_time = end_time
        }
    }

    public var id: String
    public var title: String
    public var description: String?
    public var channel: String?
    public var uploader: String?
    public var channel_id: String?
    public var upload_date: String?
    public var duration: Double?
    public var language: String?
    public var live_status: String?
    public var tags: [String]?
    public var chapters: [Chapter]?
    public var subtitles: [String: [SubtitleFormat]]?
    public var automatic_captions: [String: [SubtitleFormat]]?
    public var requested_formats: [Format]?
    public var height: Int?
    public var filesize_approx: Double?

    public init(id: String, title: String) { self.id = id; self.title = title }

    public var channelName: String { channel ?? uploader ?? "Unknown channel" }

    /// (year, month, day); videos without a date sort into 1970.
    public var date: (year: Int, month: Int, day: Int) {
        guard let d = upload_date, d.count == 8, let n = Int(d) else { return (1970, 1, 1) }
        return (n / 10000, n / 100 % 100, n % 100)
    }

    public var isoDate: String {
        let d = date
        return String(format: "%04d-%02d-%02d", d.year, d.month, d.day)
    }

    public var expectedBytes: Double? {
        let sizes = streamBytes
        return sizes.isEmpty ? filesize_approx : sizes.values.reduce(0, +)
    }

    /// Size of each stream by format ID. Empty unless every size is known: a partial sum
    /// looks like a tiny download. YouTube gives no size for its segmented streams (often
    /// the best video), so those are estimated from bitrate, which tends to run high.
    public var streamBytes: [String: Double] {
        var sizes: [String: Double] = [:]
        for format in requested_formats ?? [] {
            let estimate = format.tbr.flatMap { rate in duration.map { rate * 1000 / 8 * $0 } }
            guard let id = format.format_id, let size = format.filesize ?? format.filesize_approx ?? estimate, size > 0 else { return [:] }
            sizes[id] = size
        }
        return sizes
    }

    public var expectedHeight: Int? {
        requested_formats?.compactMap(\.height).max() ?? height
    }

    /// "2160p60 VP9 HDR10"
    public var qualityLabel: String? {
        guard let height = expectedHeight else { return nil }
        let video = requested_formats?.first { $0.height != nil }
        var label = "\(height)p"
        if let fps = video?.fps, fps > 30 { label += "\(Int(fps.rounded()))" }
        if let codec = video?.vcodec {
            if codec.hasPrefix("av01") { label += " AV1" }
            else if codec.hasPrefix("vp9") || codec.hasPrefix("vp09") { label += " VP9" }
            else if codec.hasPrefix("avc1") { label += " H.264" }
        }
        if let range = video?.dynamic_range, range != "SDR" { label += " \(range)" }
        return label
    }
}

/// One video in a playlist or channel.
public struct ListingEntry: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var duration: Double?
    public var group: String
}

public struct PlaylistLink: Decodable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String

    public static func decode(_ data: Data) throws -> [PlaylistLink] {
        struct Page: Decodable { struct Entry: Decodable { var id: String?; var title: String? }; var entries: [Entry?]? }
        return try JSONDecoder().decode(Page.self, from: data).entries?.compactMap { entry in
            guard let id = entry?.id, YouTubeLink.isToken(id) else { return nil }
            return .init(id: id, title: entry?.title ?? id)
        } ?? []
    }
}

public struct Listing: Sendable {
    public var title: String
    public var entries: [ListingEntry]

    private struct Node: Decodable {
        var _type: String?
        var id: String?
        var title: String?
        var duration: Double?
        var live_status: String?
        var entries: [Node?]?
    }

    /// Flattens playlists and channels (whose Videos/Shorts/Live tabs are nested lists).
    public static func decode(_ data: Data) throws -> Listing {
        let root = try JSONDecoder().decode(Node.self, from: data)
        var seen = Set<String>()
        var result: [ListingEntry] = []
        func walk(_ node: Node, group: String) {
            for case let child? in node.entries ?? [] {
                if child.entries != nil {
                    walk(child, group: child.title ?? group)
                } else if let id = child.id, id.count == 11, child.live_status != "is_upcoming", seen.insert(id).inserted {
                    result.append(.init(id: id, title: child.title ?? id, duration: child.duration, group: group))
                }
            }
        }
        walk(root, group: root.title ?? "Videos")
        return Listing(title: root.title ?? "Playlist", entries: result)
    }
}
