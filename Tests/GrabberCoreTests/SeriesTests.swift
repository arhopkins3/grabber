import Foundation
import Testing
@testable import GrabberCore

@Suite struct SeriesTests {
    /// Titles as published in the playlists of two real series.
    @Test func numbersRealPlaylists() {
        let lines = delTitles.split(separator: "\n").map(String.init)
        #expect(lines.count == 40)
        #expect(EpisodeNumbers.number(lines) == Array(1...40))
        #expect(EpisodeNumbers.number(lines.reversed()) == Array((1...40).reversed()))
        #expect(EpisodeNumbers.number(mamnooeTitles.split(separator: "\n").map(String.init)) == Array(1...8))
    }
    @Test func readsNumbers() {
        #expect(EpisodeNumbers.episode(in: "Show S02E07 HD") == 7)
        #expect(EpisodeNumbers.episode(in: "Ep. 12 - Title") == 12)
        #expect(EpisodeNumbers.episode(in: "The 100 best films") == nil)
        #expect(EpisodeNumbers.episode(in: "قسمت بیست‌ویکم") == nil || EpisodeNumbers.episode(in: "قسمت بیست‌ویکم") == 21)
        #expect(EpisodeNumbers.season(in: "🎞️سریال ایرانی ممنوعه (فصل دوم) | serial irani Mamnooe (Season 2)") == 2)
        #expect(EpisodeNumbers.season(in: "Del Series With English Subtitles") == nil)
        #expect(FilmName.guess(title: "Del Series With English Subtitles 💖", tags: []) == "Del")
        #expect(FilmName.guess(title: "🎞️🍿سریال ایرانی سرباز | serial irani Sarbaaz", tags: []) == "سرباز")
    }
    private func sample() throws -> Episode {
        let series = try JSONDecoder().decode(TMDB.SeriesDetails.self, from: Data(#"""
        {"id":5,"name":"The Heart","original_name":"دل","original_language":"fa","first_air_date":"2019-12-08","overview":"Plot & more",
         "genres":[{"name":"Drama"}],"networks":[],"poster_path":"/p.jpg","aggregate_credits":{"cast":[{"name":"A","roles":[{"character":"B"}]}]}}
        """#.utf8)).series
        let season = try JSONDecoder().decode(SeasonDetails.self, from: Data(#"""
        {"poster_path":"/s.jpg","episodes":[{"episode_number":2,"name":"Two","overview":"","air_date":"2019-12-15","still_path":null}]}
        """#.utf8))
        #expect(season.episode(9, season: 1, of: series).title == nil)
        return season.episode(2, season: 1, of: series)
    }
    @Test func writesKodiFiles() throws {
        let e = try sample(), info = VideoInfo(id: "abcdefghijk", title: "t")
        let place = KodiPlacement.episode(e)
        #expect(place.folder == ["The Heart", "Season 01"] && place.baseName == "The Heart - S01E02")
        let show = try XMLDocument(xmlString: NFO.series(e.series)), episode = try XMLDocument(xmlString: NFO.episode(e, info: info))
        #expect(try show.nodes(forXPath: "/tvshow/uniqueid[@type='tmdb']").first?.stringValue == "5")
        #expect(try show.nodes(forXPath: "/tvshow/actor/role").first?.stringValue == "B")
        #expect(try episode.nodes(forXPath: "/episodedetails/title").first?.stringValue == "Two")
        #expect(try episode.nodes(forXPath: "/episodedetails/aired").first?.stringValue == "2019-12-15")
    }
    @Test func episodesShareAFolderAndCopiesAreKept() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "grabber-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var two = try sample(), three = two; three.number = 3; two.number = 2
        func name(_ id: String, _ e: Episode) async throws -> String {
            try await Library.shared.reserve(VideoInfo(id: id, title: "t"), layout: .movies, episode: e, root: root).0.baseName
        }
        #expect(try await name("11111111111", two) == "The Heart - S01E02")
        #expect(try await name("22222222222", three) == "The Heart - S01E03")
        #expect(try await name("11111111111", two) == "The Heart - S01E02")
        #expect(try await name("33333333333", two) == "The Heart - S01E02 [33333333333]")
    }
    @Test func seriesFolder() {
        var s = GrabSettings(destination: Destination(url: URL(filePath: "/tmp/Films")))
        #expect(s.seriesPath == "/tmp/Films")
        s.layout = .movies
        #expect(s.seriesPath == "/tmp/Films/TV Shows")
        // Settings saved before series existed must still load.
        let old = #"{"destination":{"path":"/tmp/Films"},"layout":"movies","codec":"vp9","browser":"none","separateSubtitleFiles":false}"#
        #expect((try? JSONDecoder().decode(GrabSettings.self, from: Data(old.utf8)))?.layout == .movies)
    }
    @Test func channelPlaylists() throws {
        #expect(YouTubeLink.parse("https://www.youtube.com/@x/videos")?.playlistsPage == "https://www.youtube.com/@x/playlists")
        let list = try PlaylistLink.decode(Data(#"{"entries":[{"id":"PL1","title":"One"},null,{"id":"--exec x","title":"Bad"}]}"#.utf8))
        #expect(list.map(\.id) == ["PL1"])
    }

    private let delTitles = """
    سعید راد سریال دل با زیرنویس انگلیسی (قسمت اول) - Del Serial farsi With English Sub
    بهرام افشاری، بیژن امکانیان در سریال فارسی دل قسمت دوم - Del Serial Farsi With English Subtitles
    حامد بهداد، یکتا ناصر در سریال جدید دل به کارگردانی منوچهر هادی قسمت سوم - Del Serial
    افسانه بایگان، نسرین مقانلو و مهراوه شریفی‌نیا در سریال جدید ایرانی دل قسمت چهارم
    حامد بهداد، ساره بیات و یکتا ناصر در سریال جدید ایرانی دل قسمت پنجم - Del Serial Irani
    بهرام افشاری، بیژن امکانیان در سریال ایرانی دل قسمت ششم - Del Serial Irani With English Subtitles
    حامد بهداد، یکتا ناصر در سریال جدید ایرانی دل به کارگردانی منوچهر هادی قسمت هفتم - Del Serial Irani
    افسانه بایگان، نسرین مقانلو و مهراوه شریفی‌نیا در سریال جدید ایرانی دل قسمت هشتم
    حامد بهداد، ساره بیات و یکتا ناصر در سریال جدید ایرانی دل قسمت نهم - Del Serial Irani
    حامد بهداد، ساره بیات و یکتا ناصر در سریال جدید ایرانی دل قسمت دهم - Del Serial Irani
    بهرام افشاری، بیژن امکانیان در سریال ایرانی دل قسمت یازدهم - Del Serial Irani With English Subtitles
    حامد بهداد، یکتا ناصر در سریال ایرانی دل به کارگردانی منوچهر هادی قسمت دوازدهم - Del Serial
    افسانه بایگان، نسرین مقانلو و مهراوه شریفی‌نیا در سریال جدید ایرانی دل قسمت سیزدهم
    حامد بهداد، ساره بیات و یکتا ناصر در سریال جدید فارسی دل قسمت چهاردهم - Del Serial
    بهرام افشاری، بیژن امکانیان سریال ایرانی دل قسمت پانزدهم - Del Serial With English Subtitles
    حامد بهداد، ساره بیات در سریال جدید ایرانی دل قسمت ۱۶ - Del Serial With English Sub
    بهرام افشاری، بیژن امکانیان در سریال ایرانی دل قسمت هفدهم - Del Serial Irani With English Subtitles
    حامد بهداد، یکتا ناصر در سریال جدید ایرانی دل به کارگردانی منوچهر هادی قسمت هجدهم - Del Serial Irani
    افسانه بایگان، نسرین مقانلو و مهراوه شریفی‌نیا در سریال جدید ایرانی دل قسمت نوزدهم
    حامد بهداد، ساره بیات در سریال جدید ایرانی دل قسمت بیستم - Del Serial Irani With English Sub
    بهرام افشاری، بیژن امکانیان در سریال ایرانی دل قسمت بیست و یکم - Serial Irani With English Subtitles
    بهرام افشاری، بیژن امکانیان در سریال ایرانی دل قسمت بیست و دوم - Serial Irani With English Subtitles
    حامد بهداد، یکتا ناصر در سریال جدید ایرانی دل به کارگردانی منوچهر هادی قسمت بیست و سوم
    حامد بهداد، یکتا ناصر در سریال جدید ایرانی دل به کارگردانی منوچهر هادی قسمت بیست و چهارم
    حامد بهداد، ساره بیات و یکتا ناصر در سریال جدید ایرانی دل قسمت بیست و پنجم - Del Serial
    حامد بهداد، ساره بیات در سریال جدید ایرانی دل قسمت بیست و ششم - Del Serial With English Sub
    بهرام افشاری، بیژن امکانیان در سریال ایرانی دل قسمت بیست و هفتم - Serial With English Subtitles
    حامد بهداد، یکتا ناصر در سریال جدید ایرانی دل به کارگردانی منوچهر هادی قسمت ۲۸ - Del Serial Irani
    افسانه بایگان، نسرین مقانلو و مهراوه شریفی‌نیا در سریال جدید ایرانی دل قسمت ۲۹ - Serial Del
    سریال عاشقانه دل قسمت سی ام | Serial Irani Del E30
    حامد بهداد، ساره بیات در سریال جدید ایرانی دل قسمت ۳۱ - Del Serial Irani With English Sub
    بهرام افشاری، بیژن امکانیان در سریال ایرانی دل قسمت ۳۲ - Del Serial Irani With English Subtitles
    افسانه بایگان، نسرین مقانلو و مهراوه شریفی‌نیا در سریال جدید ایرانی دل قسمت ۳۳ - Serial Irani
    حامد بهداد، ساره بیات و یکتا ناصر در سریال جدید ایرانی دل قسمت ۳۴ - Del Serial Irani
    بهرام افشاری، بیژن امکانیان در سریال ایرانی دل قسمت ۳۵ - Del Serial Irani With English Subtitles
    حامد بهداد، ساره بیات در سریال جدید ایرانی دل قسمت ۳۶ - Del Serial Irani With English Sub
    بهرام افشاری، بیژن امکانیان در سریال ایرانی دل قسمت ۳۷ - Del Serial Irani With English Subtitles
    حامد بهداد، یکتا ناصر در سریال جدید ایرانی دل به کارگردانی منوچهر هادی قسمت ۳۸ - Del Serial Irani
    حامد بهداد، ساره بیات در سریال جدید ایرانی دل قسمت ۳۹ - Del Serial Irani With English Sub
    قسمت آخر سریال جدید ایرانی دل با بازی حامد بهداد، ساره بیات و یکتا ناصر به کارگردانی منوچهر هادی
    """
    private let mamnooeTitles = #"""
    Episode 1 of the Compelling Series "Forbidden" (Season 2)
    قسمت دوم سریال درام "ممنوعه" با بازی نیکی کریمی، میلاد کی مرام
    (قسمت سوم) نیما شعبان‌نژاد، آتیلا پسیانی و امیر جعفری در سریال درام و دیدنی ممنوعه
    Episode 4 of the gripping drama series Forbidden starring Niki Karimi and Hadi Hejazifar
    "قسمت پنجم" سریال بینظیر و دیدنی ممنوعه با بازی امیر جعفری و بهاره افشاری
    قسمت ششم سریال ممنوعه با بازی به یادماندنی آتیلا پسیانی
    قسمت هفتم سریال بینظیر ممنوعه با بازی بهاره افشاری و امیرحسین آرمان
    قسمت هشتم سریال درام و بینظیر ممنوعه با بازی هادی حجازی فر و نیکی کریمی
    """#
}
