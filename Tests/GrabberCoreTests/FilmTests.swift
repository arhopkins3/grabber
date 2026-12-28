import Foundation
import Testing
@testable import GrabberCore

private struct Sample: Decodable { var expected: String; var title: String; var tags: [String] }

@Suite struct FilmNameTests {
    /// Titles and tags as published by a Persian film channel.
    @Test func realTitles() throws {
        let samples = try JSONDecoder().decode([Sample].self, from: Data(json.utf8))
        for s in samples { #expect(FilmName.guess(title: s.title, tags: s.tags) == s.expected) }
    }
    @Test func withoutTags() {
        #expect(FilmName.guess(title: "Taste of Cherry | Full Movie", tags: []) == "Taste of Cherry")
        #expect(FilmName.guess(title: "فیلم سینمایی «جدایی نادر از سیمین» کامل", tags: []) == "جدایی نادر از سیمین")
        #expect(FilmName.guess(title: "Film", tags: []) == "Film")
    }
    @Test func years() {
        var v = VideoInfo(id: "x", title: "t"); v.upload_date = "20250803"
        #expect(FilmName.guessYear(v) == 2025)
        v.description = "سال انتشار: ۱۳۹۰\n"
        #expect(FilmName.guessYear(v) == 2011)
        v.description = nil; v.title = "Close-Up (1990) full"
        #expect(FilmName.guessYear(v) == 1990)
    }
    private let json = #"""
    [
     {"expected": "التهاب", "title": "فیلم کوتاه التهاب | داستان پر تنش نجات مادر", "tags": ["التهاب", "فیلم التهاب", "فیلم کوتاه التهاب", "مجید حقیقی", "فیلم کوتاه ایرانی", "فیلم کوتاه داستانی", "فیلم اجتماعی", "فیلم پرتعلیق", "فیلم ایرانی", "Inflammation", "Iranian Short Film", "فیلم کوتاه جنجالی", "فیلم جنجالی", "فیلم کوتاه التهاب ایرانی", "فیلم ایرانی التهاب", "فیلم کوتاه ایرانی التهاب"]},
     {"expected": "شبانه روز", "title": "مهناز افشار، حامد بهداد، نیکی کریمی، محمدرضا فروتن و آزاده صمدی در فیلم شبانه روز", "tags": ["شبانه روز فیلم ایرانی", "film irani", "شبانه روز فیلم", "شبانه روز فیلم سینمایی", "شبانه روز فیلم ایرانی قدیمی", "شبانه روز فیلم جدید ایرانی", "شبانه روز فیلم سینمایی جدید ایرانی", "شبانه روز فیلم سینمایی جدید", "شبانه روز فیلم سینمایی ایرانی جدید", "filme irani", "شبانه روز فيلم سينمايي ايراني", "آزاده صمدی در فیلم ایرانی شبانه روز", "نوستالژی", "Top persian movies", "TPM", "filmirani"]},
     {"expected": "امیدوارها", "title": "کمدی جدید امیدوارها | قسمت پانزدهم", "tags": ["سریال امیدوارها", "امیدوارها", "سریال ایرانی", "سریال جدید ایرانی", "قسمت پانزدهم امیدوارها", "سریال امیدوارها قسمت پانزدهم", "دانلود سریال امیدوارها", "تماشای سریال امیدوارها", "سریال خانوادگی", "سریال طنز ایرانی", "فیلم و سریال ایرانی", "داریوش یاری", "علیرضا خمسه", "فرخ نعمتی", "سیما تیرانداز", "پیام احمدی نیا"]},
     {"expected": "همیشه با تو", "title": "فیلم عاشقانه و موزیکال همیشه با تو | مهدی مدرس و مژگان اخلاقی", "tags": ["همیشه با تو", "فیلم همیشه با تو", "مهدی مدرس", "مژگان اخلاقی", "محمدحسین شکرگزار", "مجید حاجی زاده", "گیتی معینی", "کریم قربانی", "مجید شهریاری", "شهرزاد عبدالمجید", "سامان خلیلیان", "علی مهربان", "فیلم عاشقانه", "فیلم اجتماعی", "فیلم ایرانی", "فیلم جدید ایرانی"]},
     {"expected": "گرمخونه", "title": "فیلم کوتاه گرمخونه | داستانی از کفِ سرد شهر", "tags": ["گرمخونه", "فیلم گرمخونه", "فیلم کوتاه گرمخونه", "فیلم کوتاه ایرانی", "فیلم ایرانی", "سینمای ایران", "فیلم درام", "فیلم اجتماعی", "فیلم کوتاه اجتماعی", "امیرحسین صادقی", "خسروپرویز ابراهیمی", "نادر داهیم", "سارا جارچی", "حمزه اسدی", "بهزاد ترخانی", "Iranian Short Film"]},
     {"expected": "قطع فوری", "title": "آخرین نقش آفرینی زنده یاد علی انصاریان | فیلم سینمایی قطع فوری", "tags": ["قطع فوری", "فیلم قطع فوری", "فیلم سینمایی قطع فوری", "علی انصاریان", "فیلم علی انصاریان", "آخرین فیلم علی انصاریان", "آخرین نقش آفرینی علی انصاریان", "شقایق فراهانی", "سامان صفاری", "افسانه کمالی", "مریم بحرالعلومی", "فیلم ایرانی", "فیلم کامل ایرانی", "فیلم درام ایرانی", "فیلم عاشقانه ایرانی", "فیلم سینمایی"]},
     {"expected": "ترموستات", "title": "ترموستات | فیلم کمدی ابزورد ایرانی", "tags": ["ترموستات", "فیلم ترموستات", "فیلم کوتاه ترموستات", "روزبه اخوان", "معین قانع", "رضا اخوان", "فریبرز زیده سرایی", "شیرین محسنی", "سعید حسینی", "سبحان فرزانه", "فیلم کوتاه ایرانی", "فیلم اجتماعی", "فیلم کوتاه اجتماعی", "فقر", "جشنواره فیلم کوتاه تهران", "فیلم کوتاه ترموستات ایرانی"]},
     {"expected": "دل", "title": "فیلم سینمایی دل، عشقی که به انتقام تبدیل شد!", "tags": ["فیلم دل", "فیلم سینمایی دل", "سریال دل", "فیلم کامل ایرانی", "فیلم ایرانی", "فیلم عاشقانه ایرانی", "فیلم درام ایرانی", "فیلم سینمایی ایرانی", "حامد بهداد", "ساره بیات", "یکتا ناصر", "کوروش تهامی", "مهدی کوشکی", "سعید راد", "منوچهر هادی", "آرش و رستا"]},
     {"expected": "دایره زنگی", "title": "امین حیایی و مهران مدیری در فیلم کمدی نوستالژی دایره زنگی😁", "tags": ["TPM", "dayere zangi", "dayere zangi film", "امین حیایی", "باران کوثری", "حامد بهداد", "دا", "دایره زنگی فيلم سينمايي ايراني", "دایره زنگی فیلم", "دایره زنگی فیلم ایرانی", "دایره زنگی فیلم سینمایی", "دایره زنگی فیلم طنز", "دایره زنگی فیلم کامل", "دایره زنگی فیلم کمدی", "دایره زنگی فیلم کمدی ایرانی"]},
     {"expected": "عینک قرمز", "title": "فیلم جدید کمدی و خنده دار عینک قرمز/ با بازی حامد بهداد، سروش صحت - EN Sub", "tags": ["فیلم ایرانی عینک قرمز", "فیلم عینک قرمز", "فیلم ایرانی جدید عینک قرمز", "فیلم سینمایی جدید ایرانی عینک قرمز", "فیلم سینمایی ایرانی جدید عینک قرمز", "عینک قرمز فیلم سینمایی", "عینک قرمز", "فیلم کمدی عینک قرمز", "حامد بهداد در فیلم عینک قرمز", "فیلم کمدی جدید عینک قرمز", "فیلم کمدی ایرانی عینک قرمز", "عینک قرمز فیلم کمدی", "عینک قرمز فیلم کمدی جدید", "عینک قرمز حامد بهداد", "عینک قرمز کامل", "عینک قرمز کیفیت بالا"]},
     {"expected": "پیشمرگ", "title": "قسمت اول سریال اکشن و مهیج پیشمرگ | بر اساس داستانی واقعی", "tags": ["سریال پیشمرگ", "پیشمرگ", "مینی سریال پیشمرگ", "سریال ایرانی", "سریال جدید ایرانی", "مهدی نصرتی", "الناز ملک", "حسام منظور", "ساناز سعیدی", "آرش آصفی", "علی غفاری", "شهید سعید قهاری", "سریال نظامی", "سریال تاریخی ایرانی", "Pishmarg", "Pishmarg Series"]},
     {"expected": "چهارشنبه خون به پا میشود", "title": "فیلم جنایی و درام چهارشنبه خون به پا میشود با بازی حامد بهداد، همایون ارشادی و فرامرز قریبیان", "tags": ["TPM", "Top persian movies", "film irani", "filmirani", "iranian movies", "persian movies", "حامد بهداد", "حامد بهداد در فیلم ایرانی چهارشنبه خون به پا میشود", "حامد بهداد فیلم", "فیلم از حامد بهداد", "فیلم جنایی", "فیلم پلیسی", "فیلم پلیسی حامد بهداد", "فیلمهای حامد بهداد", "چهارشنبه خون به پا می"]}
    ]
    """#
}

@Suite struct TMDBTests {
    private func film(original: Bool) throws -> Film {
        try JSONDecoder().decode(TMDB.Details.self, from: Data(#"""
        {"id":1439745,"title":"Red Shades","original_title":"عینک قرمز","original_language":"fa","overview":"","tagline":"","imdb_id":null,
         "release_date":"2025-02-26","genres":[{"id":35,"name":"Comedy"}],"production_countries":[{"iso_3166_1":"IR","name":"Iran"}],
         "vote_average":1.0,"vote_count":1,"poster_path":"/abc123.jpg","backdrop_path":null,
         "credits":{"cast":[{"name":"Hamed Behdad","character":"Mahmoud & co","profile_path":"/p1.jpg"}],"crew":[{"name":"Hossein Mahkam","job":"Director"}]},
         "translations":{"translations":[{"iso_639_1":"fa","data":{"overview":"خلاصه"}}]}}
        """#.utf8)).film(useOriginalTitle: original)
    }
    @Test func detailsBecomeKodiFile() throws {
        let film = try film(original: true)
        #expect(film.title == "عینک قرمز" && film.year == 2025 && film.plot == "خلاصه")
        let info = VideoInfo(id: "iQGAM_jKHJk", title: "t")
        let doc = try XMLDocument(xmlString: NFO.film(film, info: info))
        func value(_ path: String) throws -> String? { try doc.nodes(forXPath: path).first?.stringValue }
        #expect(try value("/movie/uniqueid[@type='tmdb'][@default='true']") == "1439745")
        #expect(try value("/movie/uniqueid[@type='youtube']") == "iQGAM_jKHJk")
        #expect(try value("/movie/director") == "Hossein Mahkam")
        #expect(try value("/movie/actor/role") == "Mahmoud & co")
        #expect(try value("/movie/actor/thumb") == "https://image.tmdb.org/t/p/h632/p1.jpg")
        #expect(KodiPlacement.plan(info, layout: .movies, film: film) { _ in [] }.baseName == "عینک قرمز (2025)")
        #expect(try self.film(original: false).title == "Red Shades")
    }
    @Test func keyKinds() {
        let token = TMDB(key: " aa.bb.cc\n").request("search/movie", ["query": "عینک قرمز"])
        #expect(token.value(forHTTPHeaderField: "Authorization") == "Bearer aa.bb.cc" && token.url?.query()?.contains("api_key") == false)
        #expect(TMDB(key: "abc").request("authentication").url?.absoluteString == "https://api.themoviedb.org/3/authentication?api_key=abc")
    }
    @Test func addressesAndImages() {
        #expect(TMDB.idInAddress("https://www.themoviedb.org/movie/1439745-red-shades", kind: "movie") == 1439745)
        #expect(TMDB.idInAddress("300", kind: "movie") == nil)
        #expect(TMDB.imageURL("/a.jpg", size: "w92")?.absoluteString == "https://image.tmdb.org/t/p/w92/a.jpg")
        #expect(TMDB.imageURL("@evil.com/a.jpg", size: "w92") == nil)
    }
    @Test func secondCopyDoesNotReplaceFirst() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "grabber-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let film = Film(title: "F", year: 2020), one = VideoInfo(id: "11111111111", title: "a"), two = VideoInfo(id: "22222222222", title: "b")
        func name(_ v: VideoInfo) async throws -> String { try await Library.shared.reserve(v, layout: .movies, film: film, root: root).0.baseName }
        #expect(try await name(one) == "F (2020)")
        #expect(try await name(two) == "F (2020) [22222222222]")
        #expect(try await name(one) == "F (2020)")
    }
}
