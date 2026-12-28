import Foundation

/// Reads season and episode numbers from YouTube titles in English and Persian.
public enum EpisodeNumbers {
    private static let units = ["یکم", "دوم", "سوم", "چهارم", "پنجم", "ششم", "هفتم", "هشتم", "نهم"]
    private static let teens = ["دهم", "یازدهم", "دوازدهم", "سیزدهم", "چهاردهم", "پانزدهم", "شانزدهم", "هفدهم", "هجدهم", "نوزدهم"]
    private static let tens = [("بیست", 20), ("سی", 30), ("چهل", 40), ("پنجاه", 50), ("شصت", 60), ("هفتاد", 70), ("هشتاد", 80), ("نود", 90)]

    /// "بیست و یکم" → 21, longest spellings first so "بیست" can't win over it.
    private static let ordinals: [(String, Int)] = {
        var all: [(String, Int)] = [("اول", 1), ("هیجدهم", 18), ("صدم", 100)]
        for (i, word) in units.enumerated() { all.append((word, i + 1)) }
        for (i, word) in teens.enumerated() { all.append((word, i + 10)) }
        for (word, value) in tens {
            all += [(word + "م", value), (word + " ام", value), (word + "ام", value)]
            for (i, unit) in units.enumerated() { all.append(("\(word) و \(unit)", value + i + 1)) }
        }
        return all.sorted { $0.0.count > $1.0.count }
    }()

    public static func episode(in title: String) -> Int? {
        let text = tidy(title)
        if let n = number(#"s\d{1,2}\s?e(\d{1,4})\b"#, text) { return n }
        if let n = value(after: "قسمت", text) { return n }
        return number(#"\b(?:episode|ep|part)[\s.#:]*(\d{1,4})\b"#, text) ?? number(#"\be(\d{1,4})\b"#, text)
    }

    public static func season(in title: String) -> Int? {
        let text = tidy(title)
        return number(#"\bs(\d{1,2})\s?e\d"#, text) ?? value(after: "فصل", text) ?? number(#"\bseason[\s.#:]*(\d{1,2})\b"#, text)
    }

    /// Numbers a whole playlist. Titles without a number ("last episode") follow on from the
    /// video before them, or lead up to the one after when the playlist runs backwards.
    public static func number(_ titles: [String]) -> [Int] {
        let found = titles.map(episode)
        let known = found.compactMap { $0 }
        let backwards = known.count > 1 && known.first! > known.last!
        var used = Set(known), result: [Int?] = found
        let order = backwards ? Array(titles.indices.reversed()) : Array(titles.indices)
        var previous = 0
        for i in order {
            if let n = result[i] { previous = n; continue }
            var next = previous + 1
            while used.contains(next) { next += 1 }
            used.insert(next)
            result[i] = next
            previous = next
        }
        return result.map { $0! }
    }

    private static func tidy(_ s: String) -> String {
        var out = ""
        for c in s.lowercased() {
            if let digit = c.wholeNumberValue, c.isNumber, digit < 10 { out += String(digit) }
            else if c == "ي" { out += "ی" } else if c == "ك" { out += "ک" }
            else if c == "\u{200C}" { out += " " } else { out.append(c) }
        }
        return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func number(_ pattern: String, _ text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return Int(text[range])
    }

    private static func value(after word: String, _ text: String) -> Int? {
        var rest = text[...]
        while let found = rest.range(of: word) {
            rest = rest[found.upperBound...]
            let next = rest.drop { !$0.isLetter && !$0.isNumber }
            let digits = next.prefix { $0.isNumber }
            if !digits.isEmpty { return Int(digits) }
            for (name, value) in ordinals where next.hasPrefix(name) {
                if let after = next.dropFirst(name.count).first, after.isLetter { continue }
                return value
            }
        }
        return nil
    }
}
