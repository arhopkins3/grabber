import Foundation

/// Guesses a film's name from a YouTube title. Only a starting point: the user confirms it.
public enum FilmName {
    /// Words that describe a video rather than name the film.
    private static let noise: Set<String> = Set("""
        فیلم فیلمهای سینمایی سینمای ایرانی ایران جدید جدیدترین قدیمی کمدی طنز خنده دار خنده‌دار کامل دانلود تماشای کیفیت بالا درام \
        اکشن مهیج عاشقانه موزیکال پلیسی جنایی ترسناک اجتماعی خانوادگی نوستالژی ابزورد کوتاه داستانی دوبله فارسی زیرنویس انگلیسی \
        سریال مینی قسمت فصل همه پخش همزمان جذاب تیزر آنونس و در از با \
        full movie movies film films filme irani iranian persian farsi new comedy drama official hd 4k 1080p with english \
        subtitle subtitles subtitled sub subs en trailer short series serial season live the
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    public static func guess(title: String, tags: [String]) -> String {
        var core = normalise(title)
        for marker in [" با بازی ", " با حضور ", " starring "] {
            if let range = core.range(of: marker, options: .caseInsensitive), range.lowerBound > core.startIndex {
                core = String(core[..<range.lowerBound])
            }
        }
        // Uploaders repeat the name in their tags with different descriptions around it.
        let titleWords = words(core)
        var counts: [[String]: Int] = [:]
        for tag in tags {
            let name = trimNoise(words(normalise(tag)))
            if !name.isEmpty, contains(titleWords, name) { counts[name, default: 0] += 1 }
        }
        if let best = counts.max(by: { ($0.value, $0.key.count, $1.key.joined()) < ($1.value, $1.key.count, $0.key.joined()) }), best.value >= 2 {
            return best.key.joined(separator: " ")
        }
        if let open = core.firstIndex(of: "«"), let close = core[open...].firstIndex(of: "»") {
            let quoted = words(String(core[core.index(after: open)..<close]))
            if !quoted.isEmpty { return quoted.joined(separator: " ") }
        }
        for segment in core.split(whereSeparator: { "|/()[]–—:؛".contains($0) }) {
            let name = trimNoise(words(String(segment)))
            if !name.isEmpty { return name.joined(separator: " ") }
        }
        return title
    }

    /// The film's year if the title or description states one (Iranian years are converted), else the upload year.
    public static func guessYear(_ info: VideoInfo) -> Int {
        func number(after pattern: String, in text: String) -> Int? {
            guard let match = text.range(of: pattern, options: .regularExpression) else { return nil }
            let digits = text[match].compactMap(\.wholeNumberValue).suffix(4)
            return digits.reduce(0) { $0 * 10 + $1 }
        }
        let description = info.description ?? ""
        if let year = number(after: #"سال[^\n\d]{0,20}\d{4}"#, in: description) ?? number(after: #"\((19|20)\d\d\)"#, in: info.title) {
            if (1300...1450).contains(year) { return year + 621 }
            if (1900...2100).contains(year) { return year }
        }
        return info.date.year
    }

    private static func normalise(_ s: String) -> String {
        // Arabic keyboards produce look-alike letters that don't match Persian ones.
        s.replacingOccurrences(of: "ي", with: "ی").replacingOccurrences(of: "ك", with: "ک")
    }

    private static func words(_ s: String) -> [String] {
        s.split { c in
            c != "\u{200C}" && c != "'" && c != "’" && !c.isLetter && !c.isNumber
        }.map(String.init)
    }

    private static func trimNoise(_ words: [String]) -> [String] {
        var slice = words[...]
        while let first = slice.first, noise.contains(first.lowercased()) { slice.removeFirst() }
        while let last = slice.last, noise.contains(last.lowercased()) { slice.removeLast() }
        return Array(slice)
    }

    private static func contains(_ all: [String], _ part: [String]) -> Bool {
        let all = all.map { $0.lowercased() }, part = part.map { $0.lowercased() }
        guard part.count <= all.count else { return false }
        return (0...(all.count - part.count)).contains { Array(all[$0..<($0 + part.count)]) == part }
    }
}
