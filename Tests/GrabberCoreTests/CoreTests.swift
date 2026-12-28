import Foundation
import Testing
@testable import GrabberCore

private func info(_ json: String) throws -> VideoInfo { try JSONDecoder().decode(VideoInfo.self, from: Data(json.utf8)) }
private func video(_ id: String = "abcdefghijk", title: String = "A title", date: String = "20240601") -> VideoInfo {
    var v = VideoInfo(id: id, title: title)
    v.channel = "Some Channel"; v.upload_date = date
    return v
}
private func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "grabber-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite struct LinkTests {
    @Test(arguments: [
        ("https://www.youtube.com/watch?v=aqz-KE-bpKQ", YouTubeLink.video(id: "aqz-KE-bpKQ")),
        ("youtu.be/aqz-KE-bpKQ?si=xyz", .video(id: "aqz-KE-bpKQ")),
        ("https://m.youtube.com/shorts/aqz-KE-bpKQ", .video(id: "aqz-KE-bpKQ")),
        ("https://www.youtube.com/watch?v=aqz-KE-bpKQ&list=PL123", .videoInPlaylist(videoID: "aqz-KE-bpKQ", playlistID: "PL123")),
        ("https://www.youtube.com/playlist?list=PL123", .playlist(id: "PL123")),
        ("https://www.youtube.com/@BlenderStudio/videos", .channel(path: "@BlenderStudio/videos")),
        ("https://www.youtube.com/@BlenderStudio/about", .channel(path: "@BlenderStudio")),
        ("https://www.youtube.com/channel/UC123", .channel(path: "channel/UC123")),
    ]) func parses(text: String, expected: YouTubeLink) { #expect(YouTubeLink.parse(text) == expected) }

    @Test(arguments: ["", "hello", "--exec=rm", "https://evil.com/watch?v=aqz-KE-bpKQ", "https://youtube.com.evil.com/watch?v=aqz-KE-bpKQ",
                      "file:///etc/passwd", "https://www.youtube.com/watch?v=short", "https://www.youtube.com/"])
    func rejects(text: String) { #expect(YouTubeLink.parse(text) == nil) }
}

@Suite struct SubtitleTests {
    @Test func keepsUploadedAndOriginalOnly() throws {
        let v = try info(#"""
        {"id":"x","title":"t","language":"en","subtitles":{"de":[{"name":"German"}],"pt-BR":[{"name":"Portuguese (Brazil)"}],"live_chat":[{}]},
         "automatic_captions":{"en-orig":[{"name":"English (Original)"}],"en":[{"name":"English"}],"fr":[{"name":"French"}]}}
        """#)
        let tracks = SubtitleTrack.select(from: v)
        #expect(tracks.map(\.key) == ["de", "pt-BR", "en-orig"])
        #expect(tracks.map(\.language) == ["deu", "por", "eng"])
        #expect(tracks.last?.title == "English (auto-generated)")
    }
    @Test func fallsBackToSpokenLanguage() throws {
        let v = try info(#"{"id":"x","title":"t","language":"en","automatic_captions":{"en":[{}],"fr":[{}]}}"#)
        #expect(SubtitleTrack.select(from: v).map(\.key) == ["en"])
    }
}

@Suite struct KodiTests {
    @Test func episodeNaming() {
        let p = KodiPlacement.plan(video(title: "What? 1/2: \"Go\""), layout: .tvShows) { _ in [] }
        #expect(p.folder == ["Some Channel", "Season 2024"])
        #expect(p.baseName == "Some Channel - S2024E060101 - What 1-2 - 'Go' [abcdefghijk]")
        #expect(p.season == 2024 && p.episode == 60101)
    }
    @Test func sameDayGetsNextNumberAndRepeatKeepsIts() {
        let names = ["Some Channel - S2024E060101 - Other [00000000000].nfo", "Some Channel - S2024E060102 - A title [abcdefghijk].nfo"]
        #expect(KodiPlacement.plan(video("zzzzzzzzzzz"), layout: .tvShows) { _ in names }.episode == 60103)
        #expect(KodiPlacement.plan(video(), layout: .tvShows) { _ in names }.episode == 60102)
    }
    @Test func longAndOddNamesFit() {
        let p = KodiPlacement.plan(video(title: String(repeating: "日本🎬", count: 100)), layout: .tvShows) { _ in [] }
        #expect((p.baseName + "-fanart.jpg.partial").utf8.count <= 255)
        #expect(KodiPlacement.safeName("...", maxBytes: 50) == "Untitled")
        #expect(KodiPlacement.safeName("Family 👨‍👩‍👧 trip.", maxBytes: 80) == "Family 👨‍👩‍👧 trip")
    }
    @Test func nfoIsValidXML() throws {
        var v = video(title: "A & B <c>")
        v.description = "bad \u{0B} char & \"quotes\"\nnext"
        for layout in LibraryLayout.allCases {
            let text = NFO.video(v, placement: KodiPlacement.plan(v, layout: layout) { _ in [] })
            let doc = try XMLDocument(xmlString: text)
            #expect(doc.rootElement()?.name == (layout == .movies ? "movie" : "episodedetails"))
            #expect(try doc.nodes(forXPath: "//title").first?.stringValue == "A & B <c>")
        }
    }
}

@Suite struct ErrorTests {
    @Test func classifies() {
        #expect(GrabError.from(stderr: "WARNING: n challenge solving failed: Some formats may be missing\nERROR: x") == .outdatedTool)
        #expect(GrabError.from(stderr: "ERROR: HTTP Error 429: Too Many Requests") == .rateLimited)
        #expect(GrabError.from(stderr: "ERROR: [youtube] a: Sign in to confirm your age. Use --cookies") == .signInNeeded("[youtube] a: Sign in to confirm your age"))
        #expect(GrabError.from(stderr: "ERROR: [youtube] 0: This video is unavailable") == .unavailable("[youtube] 0: This video is unavailable"))
    }
    @Test func versionAge() {
        let now = Calendar(identifier: .gregorian).date(from: .init(year: 2026, month: 12, day: 28))!
        #expect(Tools.ageInDays(ofVersion: "2026.12.12", now: now) == 16)
        #expect(Tools.ageInDays(ofVersion: "junk", now: now) == nil)
    }
}

@Suite struct ProgressTests {
    @Test func sumsStreams() {
        let meter = Meter(streamBytes: ["315": 150, "251": 50])
        #expect(meter.update(YtDlp.parseProgress("\rGRAB|315|5.5|75|150|NA|NA")!) == 0.375)
        #expect(meter.update(YtDlp.parseProgress("GRAB|251|NA|25|50|NA|NA")!) == 0.875)
        #expect(YtDlp.parseProgress("[download] hello") == nil)
    }
    /// Sizes and progress lines recorded from iQGAM_jKHJk, whose video stream has no stated size.
    @Test func segmentedVideoWithoutSize() throws {
        let v = try info(#"""
        {"id":"iQGAM_jKHJk","title":"t","duration":5675,"filesize_approx":73516377,"requested_formats":[
         {"format_id":"616","height":800,"filesize":null,"filesize_approx":null,"tbr":4312.421},
         {"format_id":"251","filesize":73516377,"tbr":103.641}]}
        """#)
        #expect(try #require(v.expectedBytes) > 2_058_358_605)
        let meter = Meter(streamBytes: v.streamBytes)
        func at(_ line: String) throws -> Double { 
            let progress = try #require(YtDlp.parseProgress(line))
            return try #require(meter.update(progress))
        }
        #expect(try at("GRAB|616|35587366|101629605|NA|64|1064") < 0.07)
        let middle = try at("GRAB|616|48095226|990132258|NA|547|1064")
        #expect(middle > 0.48 && middle < 0.54)
        #expect(try at("GRAB|616|48095226|990132258|NA|540|1064") == middle)
        let audio = try at("GRAB|251|52818259|18438440|73516377|NA|NA")
        #expect(audio > 0.96 && audio < 1)
        #expect(try at("GRAB|251|52818259|73516377|73516377|NA|NA") == 1)
    }
    @Test func unknownSizeIsNotAPartialSum() throws {
        let v = try info(#"{"id":"x","title":"t","requested_formats":[{"format_id":"1"},{"format_id":"2","filesize":10}]}"#)
        #expect(v.expectedBytes == nil && v.streamBytes.isEmpty)
        #expect(Meter(streamBytes: [:]).update(YtDlp.parseProgress("GRAB|1|5|1|10|NA|NA")!) == nil)
    }
    @Test func listingFlattensTabs() throws {
        let json = #"{"title":"Chan","entries":[{"title":"Chan - Videos","entries":[{"id":"aaaaaaaaaaa","title":"A"},{"id":"bbbbbbbbbbb","live_status":"is_upcoming"}]},{"title":"Chan - Shorts","entries":[{"id":"aaaaaaaaaaa"},{"id":"ccccccccccc","title":"C"},null]}]}"#
        let list = try Listing.decode(Data(json.utf8))
        #expect(list.entries.map(\.id) == ["aaaaaaaaaaa", "ccccccccccc"])
        #expect(list.entries.last?.group == "Chan - Shorts")
    }
}

@Suite struct ProcessTests {
    @Test func largeOutputOnBothPipes() async throws {
        let out = try await ProcessRunner.run(URL(filePath: "/bin/sh"), ["-c", "head -c 400000 /dev/zero | tr '\\0' a; head -c 400000 /dev/zero | tr '\\0' b >&2; exit 3"])
        #expect(out.stdout.count == 400_000 && out.stderr.count == 400_000 && out.status == 3)
    }
    @Test func cancellingStopsChildren() async throws {
        let marker = "31\(Int.random(in: 100000...999999))"
        let task = Task { try await ProcessRunner.run(URL(filePath: "/bin/sh"), ["-c", "sleep \(marker) & wait"]) }
        try await Task.sleep(for: .milliseconds(400))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        let found = try await ProcessRunner.run(URL(filePath: "/usr/bin/pgrep"), ["-f", "sleep \(marker)"])
        #expect(found.stdout.isEmpty)
    }
}

@Suite struct FileTests {
    @Test func missingShareIsNeverCreated() throws {
        let root = try tempFolder(); defer { try? FileManager.default.removeItem(at: root) }
        let share = root.appending(path: "Share", directoryHint: .isDirectory)
        #expect(throws: GrabError.self) { try Destination(url: share).resolve() }
        #expect(!FileManager.default.fileExists(atPath: share.path))
    }
    @Test func deliverReplacesAndLeavesNoPartial() throws {
        let root = try tempFolder(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "a"), target = root.appending(path: "b.mkv")
        try Data(repeating: 7, count: 20_000_000).write(to: source)
        try Data("old".utf8).write(to: target)
        try Library.deliver(source, to: target) { _ in }
        #expect(try Data(contentsOf: target) == Data(contentsOf: source))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() == ["a", "b.mkv"])
    }
    @Test func muxKeepsNamedTracksAndChapters() async throws {
        let root = try tempFolder(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "v.mkv"), output = root.appending(path: "o.mkv"), meta = root.appending(path: "m.txt")
        _ = try await ProcessRunner.run(Tools.require("ffmpeg"), ["-v", "error", "-f", "lavfi", "-i", "testsrc=d=2:s=320x240", "-f", "lavfi", "-i", "sine=d=2", source.path])
        var v = try info(#"{"id":"x","title":"T = 1; #2","language":"en","subtitles":{"de":[{"name":"German"}],"en":[{"name":"English"}]}}"#)
        v.chapters = [.init(title: "One", start_time: 0, end_time: 1), .init(title: "Two", start_time: 1, end_time: 2)]
        for key in ["de", "en"] {
            try Data("1\n00:00:00,000 --> 00:00:01,000\nHello\n".utf8).write(to: root.appending(path: "extras.\(key).srt"))
        }
        let subs = Pipeline.subtitleFiles(v, in: root)
        try Data(Muxer.ffmetadata(v).utf8).write(to: meta)
        let mux = try await ProcessRunner.run(Tools.require("ffmpeg"), Muxer.arguments(video: source, subtitles: subs, metadata: meta, info: v, output: output))
        #expect(mux.status == 0, "\(mux.stderr)")
        let streams = try await Muxer.probe(output).streams.filter { $0.codec_type == "subtitle" }
        #expect(streams.map { $0.tags?["title"] } == ["English", "German"])
        #expect(streams.map(\.codec_name) == ["subrip", "subrip"])
        let shown = try await ProcessRunner.run(Tools.require("ffprobe"), ["-v", "error", "-show_chapters", "-show_format", "-of", "json", output.path])
        let text = String(decoding: shown.stdout, as: UTF8.self)
        #expect(text.contains("\"Two\"") && text.contains("T = 1; #2"))
    }
}

/// Real downloads: GRABBER_LIVE=<video id> GRABBER_OUT=<folder> swift test --filter Live
@Suite struct LiveTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GRABBER_LIVE"] != nil))
    func downloads() async throws {
        let env = ProcessInfo.processInfo.environment
        let out = URL(filePath: try #require(env["GRABBER_OUT"]), directoryHint: .isDirectory)
        let library = out.appending(path: "library", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        var settings = GrabSettings(destination: Destination(url: library))
        settings.separateSubtitleFiles = true
        let pipeline = Pipeline(workRoot: out.appending(path: "work", directoryHint: .isDirectory))
        let result = try await pipeline.grab(id: env["GRABBER_LIVE"]!, settings: settings) { _ in }
        print("RESULT", result)
        #expect(FileManager.default.fileExists(atPath: result.path))
        #expect(!FileManager.default.fileExists(atPath: pipeline.workFolder(env["GRABBER_LIVE"]!).path))
    }
}
