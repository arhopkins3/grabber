import Foundation

public struct GrabSettings: Codable, Equatable, Sendable {
    public var destination: Destination
    public var layout: LibraryLayout = .tvShows
    public var codec: CodecPreference = .vp9
    public var browser: Browser = .none
    public var separateSubtitleFiles = false

    public init(destination: Destination) { self.destination = destination }
}

public enum Stage: Equatable, Sendable {
    case checking, subtitles
    case downloading(fraction: Double?, bytesPerSecond: Double?)
    case packaging
    case moving(fraction: Double)
}

public struct GrabUpdate: Sendable {
    public var stage: Stage
    public var title: String?
    public var quality: String?
}

public struct GrabResult: Sendable {
    public var title: String
    public var path: String
    public var quality: String?
    public var subtitleCount: Int
    /// Something worth knowing that didn't stop the download.
    public var warning: String?
}

public struct Pipeline: Sendable {
    public var workRoot: URL
    public init(workRoot: URL) { self.workRoot = workRoot }

    public func workFolder(_ id: String) -> URL { workRoot.appending(path: id, directoryHint: .isDirectory) }

    private struct Saved: Codable { var info: VideoInfo; var warning: String? }

    /// Finished work stays in the work folder until it is in the library, so a retry
    /// resumes a partial download, or only repeats the move when the drive was offline.
    public func grab(id: String, settings: GrabSettings, onUpdate: @escaping @Sendable (GrabUpdate) -> Void) async throws -> GrabResult {
        let fm = FileManager.default
        let work = workFolder(id)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        let finished = work.appending(path: "finished.mkv"), savedFile = work.appending(path: "saved.json")
        let ytDlp = YtDlp(browser: settings.browser)

        let saved: Saved
        if fm.fileExists(atPath: finished.path), let data = try? Data(contentsOf: savedFile),
           let earlier = try? JSONDecoder().decode(Saved.self, from: data) {
            saved = earlier
        } else {
            saved = try await fetch(id: id, work: work, finished: finished, settings: settings, ytDlp: ytDlp, onUpdate: onUpdate) {
                try JSONEncoder().encode($0).write(to: savedFile)
            }
        }
        let info = saved.info
        onUpdate(.init(stage: .moving(fraction: 0), title: info.title, quality: info.qualityLabel))
        let subtitles = Self.subtitleFiles(info, in: work)
        let path = try await deliver(info, finished: finished, subtitles: subtitles, work: work, settings: settings, ytDlp: ytDlp, onUpdate: onUpdate)
        try? fm.removeItem(at: work)
        return .init(title: info.title, path: path, quality: info.qualityLabel, subtitleCount: subtitles.count, warning: saved.warning)
    }

    private func fetch(id: String, work: URL, finished: URL, settings: GrabSettings, ytDlp: YtDlp,
                       onUpdate: @escaping @Sendable (GrabUpdate) -> Void, save: (Saved) throws -> Void) async throws -> Saved {
        let fm = FileManager.default
        let url = YouTubeLink.videoURL(id)
        let format = YtDlp.formatArguments(settings.codec)

        onUpdate(.init(stage: .checking))
        let probe = try await ytDlp.run(["-J", "--no-playlist"] + format, url: url)
        let info = try JSONDecoder().decode(VideoInfo.self, from: probe.stdout)
        if ["is_live", "is_upcoming", "post_live"].contains(info.live_status) { throw GrabError.live }
        if GrabError.hidesFormats(probe.stderr) { throw GrabError.outdatedTool }
        let quality = info.qualityLabel
        try checkSpace(info, work: work)
        let infoFile = work.appending(path: "info.json")
        try probe.stdout.write(to: infoFile)

        onUpdate(.init(stage: .subtitles, title: info.title, quality: quality))
        let warning = try await fetchSubtitlesAndArtwork(info, infoFile: infoFile, work: work, ytDlp: ytDlp)

        onUpdate(.init(stage: .downloading(fraction: nil, bytesPerSecond: nil), title: info.title, quality: quality))
        let meter = Meter(streamBytes: info.streamBytes)
        let download = try await ytDlp.run(
            ["--no-playlist", "--newline", "--progress-delta", "0.5", "--progress-template", YtDlp.progressTemplate,
             "--concurrent-fragments", "4", "--merge-output-format", "mkv", "--remux-video", "mkv",
             "-o", work.appending(path: "video.%(ext)s").path] + format, url: url) { line in
            guard let progress = YtDlp.parseProgress(line) else { return }
            onUpdate(.init(stage: .downloading(fraction: meter.update(progress), bytesPerSecond: progress.speed), title: info.title, quality: quality))
        }
        if GrabError.hidesFormats(download.stderr) { throw GrabError.outdatedTool }

        onUpdate(.init(stage: .packaging, title: info.title, quality: quality))
        let video = work.appending(path: "video.mkv")
        try await check(video, info: info, subtitles: nil)
        let subtitles = Self.subtitleFiles(info, in: work)
        let metadata = work.appending(path: "metadata.txt"), draft = work.appending(path: "draft.mkv")
        try Data(Muxer.ffmetadata(info).utf8).write(to: metadata)
        let mux = try await ProcessRunner.run(Tools.require("ffmpeg"), Muxer.arguments(
            video: video, subtitles: subtitles, metadata: metadata, info: info, output: draft))
        guard mux.status == 0 else { throw GrabError.other("Couldn't add the subtitles: \(mux.stderr.suffix(300))") }
        try await check(draft, info: info, subtitles: subtitles.count)
        let saved = Saved(info: info, warning: warning)
        try save(saved)
        try fm.moveItem(at: draft, to: finished)
        try fm.removeItem(at: video)
        return saved
    }

    private func check(_ file: URL, info: VideoInfo, subtitles: Int?) async throws {
        let probe = try await Muxer.probe(file)
        if let expected = info.expectedHeight, let got = probe.height, got < expected {
            // Remove it, or a retry would accept the same file.
            try? FileManager.default.removeItem(at: file)
            throw GrabError.lowerQuality(expected: expected, got: got)
        }
        if let expected = info.duration, let got = probe.duration, got < expected * 0.98 - 2 {
            try? FileManager.default.removeItem(at: file)
            throw GrabError.other("The download stopped short (\(Int(got)) of \(Int(expected)) seconds). Retry to fetch it again.")
        }
        if let subtitles, probe.subtitleCount != subtitles {
            throw GrabError.other("Only \(probe.subtitleCount) of \(subtitles) subtitle tracks were added.")
        }
    }

    private func checkSpace(_ info: VideoInfo, work: URL) throws {
        guard let bytes = info.expectedBytes,
              let free = try work.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage else { return }
        // Separate streams and the merged file exist side by side for a moment.
        let needed = Int64(bytes * 2.1) + 200_000_000
        if free < needed { throw GrabError.diskFull(needed: needed, free: free) }
    }

    /// Returns a warning if some subtitle tracks couldn't be fetched.
    private func fetchSubtitlesAndArtwork(_ info: VideoInfo, infoFile: URL, work: URL, ytDlp: YtDlp) async throws -> String? {
        let tracks = SubtitleTrack.select(from: info)
        for attempt in 1...3 {
            let have = Set(Self.subtitleFiles(info, in: work).map(\.track.key))
            let missing = tracks.filter { !have.contains($0.key) }
            let needArtwork = !FileManager.default.fileExists(atPath: work.appending(path: "extras.jpg").path)
            if missing.isEmpty && (!needArtwork || attempt > 1) { return nil }
            if attempt > 1 { try await Task.sleep(for: .seconds(attempt * 5)) }

            var args = ["--load-info-json", infoFile.path, "--skip-download", "--ignore-errors", "-o", work.appending(path: "extras.%(ext)s").path]
            if needArtwork { args += ["--write-thumbnail", "--convert-thumbnails", "jpg"] }
            if !missing.isEmpty {
                args += ["--write-subs", "--write-auto-subs", "--sub-langs", missing.map(\.pattern).joined(separator: ","),
                         "--sub-format", "srt/vtt/best", "--convert-subs", "srt", "--sleep-subtitles", "1"]
            }
            try await ytDlp.run(args, url: nil, tolerant: true)
        }
        let have = Set(Self.subtitleFiles(info, in: work).map(\.track.key))
        let missing = tracks.filter { !have.contains($0.key) }
        return missing.isEmpty ? nil : "YouTube didn't deliver these subtitles: \(missing.map(\.title).joined(separator: ", "))"
    }

    static func subtitleFiles(_ info: VideoInfo, in work: URL) -> [SubtitleFile] {
        SubtitleTrack.select(from: info).compactMap { track in
            let url = work.appending(path: "extras.\(track.key).srt")
            // An empty track would make ffmpeg reject the whole file.
            guard let text = try? String(contentsOf: url, encoding: .utf8), text.contains("-->") else { return nil }
            return SubtitleFile(track: track, url: url)
        }
    }

    private func deliver(_ info: VideoInfo, finished: URL, subtitles: [SubtitleFile], work: URL, settings: GrabSettings,
                         ytDlp: YtDlp, onUpdate: @escaping @Sendable (GrabUpdate) -> Void) async throws -> String {
        let fm = FileManager.default
        let root = try settings.destination.resolve()
        do {
            let (placement, folder) = try await Library.shared.reserve(info, layout: settings.layout, root: root)
            func put(_ source: URL, _ suffix: String) throws {
                try Library.deliver(source, to: folder.appending(path: placement.baseName + suffix)) { _ in }
            }
            let artwork = work.appending(path: "extras.jpg")
            if fm.fileExists(atPath: artwork.path) {
                try put(artwork, "-thumb.jpg")
                if settings.layout == .movies { try put(artwork, "-fanart.jpg") }
            }
            if settings.separateSubtitleFiles {
                for sub in subtitles { try put(sub.url, ".\(sub.track.key).srt") }
            }
            if let show = placement.showFolder {
                await addShowDetails(info, folder: root.appending(path: show, directoryHint: .isDirectory), ytDlp: ytDlp)
            }
            let target = folder.appending(path: placement.baseName + ".mkv")
            var lastPercent = -1
            try Library.deliver(finished, to: target) { fraction in
                let percent = Int(fraction * 100)
                guard percent != lastPercent else { return }
                lastPercent = percent
                onUpdate(.init(stage: .moving(fraction: fraction), title: info.title, quality: info.qualityLabel))
            }
            return target.path
        } catch where !(error is CancellationError) && !fm.fileExists(atPath: root.path) {
            throw GrabError.destinationUnavailable(settings.destination.path)
        }
    }

    /// Channel description and artwork, so Kodi can show the channel as a series. Best effort.
    private func addShowDetails(_ info: VideoInfo, folder: URL, ytDlp: YtDlp) async {
        struct Channel: Decodable {
            struct Image: Decodable { var id: String?; var url: String? }
            var description: String?
            var thumbnails: [Image]?
        }
        let fm = FileManager.default
        let nfo = folder.appending(path: "tvshow.nfo"), poster = folder.appending(path: "poster.jpg"), fanart = folder.appending(path: "fanart.jpg")
        guard !fm.fileExists(atPath: nfo.path) || !fm.fileExists(atPath: poster.path) else { return }

        var channel: Channel?
        if let id = info.channel_id, case .channel(let path)? = YouTubeLink.parse("https://www.youtube.com/channel/\(id)"),
           let out = try? await ytDlp.run(["-J", "--flat-playlist", "--playlist-items", "0"], url: "https://www.youtube.com/\(path)") {
            channel = try? JSONDecoder().decode(Channel.self, from: out.stdout)
        }
        try? Data(NFO.show(name: info.channelName, description: channel?.description ?? "", channelID: info.channel_id).utf8).write(to: nfo)
        for (id, target) in [("avatar_uncropped", poster), ("banner_uncropped", fanart)] {
            guard let text = channel?.thumbnails?.first(where: { $0.id == id })?.url, let url = URL(string: text), url.scheme == "https",
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            try? data.write(to: target)
        }
    }
}

/// Combines the separate video and audio downloads into one figure, weighted by size.
final class Meter: @unchecked Sendable {
    private let sizes: [String: Double]
    private let lock = NSLock()
    private var done: [String: Double] = [:]
    private var current: String?
    private var highest = 0.0

    init(streamBytes: [String: Double]) { sizes = streamBytes }

    /// Nil when the overall progress can't be known; the bar then shows activity only.
    func update(_ progress: DownloadProgress) -> Double? {
        lock.withLock {
            if let current, current != progress.format { done[current] = 1 }
            current = progress.format
            guard let fraction = progress.fraction else { return nil }
            done[progress.format] = fraction
            let total = sizes.values.reduce(0, +)
            guard sizes[progress.format] != nil, total > 0 else { return nil }
            highest = max(highest, sizes.reduce(0) { $0 + $1.value * (done[$1.key] ?? 0) } / total)
            return min(1, highest)
        }
    }
}
