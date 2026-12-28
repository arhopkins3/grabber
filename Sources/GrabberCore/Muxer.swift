import Foundation

enum Muxer {
    /// Copies video and audio untouched into an MKV with named subtitle tracks and chapters.
    static func arguments(video: URL, subtitles: [SubtitleFile], metadata: URL, info: VideoInfo, output: URL) -> [String] {
        var args = ["-y", "-v", "error", "-nostdin", "-i", video.path]
        for sub in subtitles { args += ["-f", "srt", "-i", sub.url.path] }
        args += ["-f", "ffmetadata", "-i", metadata.path]
        args += ["-map", "0:v:0", "-map", "0:a?"]
        for i in subtitles.indices { args += ["-map", "\(i + 1):0"] }
        let metadataInput = "\(subtitles.count + 1)"
        args += ["-map_metadata", metadataInput, "-map_chapters", metadataInput, "-c", "copy"]
        if let language = info.language { args += ["-metadata:s:a", "language=\(SubtitleTrack.iso3(language))"] }
        for (i, sub) in subtitles.enumerated() {
            args += ["-metadata:s:s:\(i)", "language=\(sub.track.language)",
                     "-metadata:s:s:\(i)", "title=\(sub.track.title)",
                     "-disposition:s:\(i)", "0"]
        }
        return args + ["-f", "matroska", output.path]
    }

    static func ffmetadata(_ info: VideoInfo) -> String {
        func escape(_ s: String) -> String {
            s.reduce(into: "") { result, c in
                if "=;#\\\n".contains(c) { result.append("\\") }
                result.append(c)
            }
        }
        var text = ";FFMETADATA1\ntitle=\(escape(info.title))\nartist=\(escape(info.channelName))\n"
        for c in info.chapters ?? [] {
            text += "[CHAPTER]\nTIMEBASE=1/1000\nSTART=\(Int(c.start_time * 1000))\nEND=\(Int(c.end_time * 1000))\ntitle=\(escape(c.title ?? ""))\n"
        }
        return text
    }

    struct Probe: Decodable {
        struct Stream: Decodable {
            var codec_type: String?
            var codec_name: String?
            var height: Int?
            var tags: [String: String]?
        }
        struct Format: Decodable { var duration: String? }
        var streams: [Stream]
        var format: Format?
        var height: Int? { streams.first { $0.codec_type == "video" }?.height }
        var subtitleCount: Int { streams.count { $0.codec_type == "subtitle" } }
        var hasAudio: Bool { streams.contains { $0.codec_type == "audio" } }
        var duration: Double? { format?.duration.flatMap(Double.init) }
    }

    static func probe(_ file: URL) async throws -> Probe {
        let out = try await ProcessRunner.run(Tools.require("ffprobe"), ["-v", "error", "-show_streams", "-show_format", "-of", "json", file.path])
        guard out.status == 0 else { throw GrabError.other("The downloaded file can't be read: \(out.stderr.suffix(200))") }
        return try JSONDecoder().decode(Probe.self, from: out.stdout)
    }
}
