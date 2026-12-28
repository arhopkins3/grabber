import Foundation

public struct SubtitleTrack: Equatable, Sendable {
    public var key: String
    public var isAutomatic: Bool
    public var title: String
    /// ISO 639-2 code written into the MKV.
    public var language: String

    /// Every uploaded track, plus YouTube's own captions in the spoken language.
    /// Machine translations (the other ~150 "automatic" entries) are left out.
    public static func select(from info: VideoInfo) -> [SubtitleTrack] {
        let uploaded = (info.subtitles ?? [:]).filter { $0.key != "live_chat" && !$0.value.isEmpty }
        let auto = info.automatic_captions ?? [:]

        var tracks = uploaded.map { key, formats in
            SubtitleTrack(key: key, isAutomatic: false,
                          title: formats.compactMap(\.name).first ?? displayName(key), language: iso3(key))
        }.sorted { ($0.title, $0.key) < ($1.title, $1.key) }

        var autoKeys = auto.keys.filter { $0.hasSuffix("-orig") }.sorted()
        if autoKeys.isEmpty, let spoken = info.language, auto[spoken] != nil, uploaded[spoken] == nil {
            autoKeys = [spoken]
        }
        tracks += autoKeys.map { key in
            let code = key.hasSuffix("-orig") ? String(key.dropLast(5)) : key
            return SubtitleTrack(key: key, isAutomatic: true,
                                 title: "\(displayName(code)) (auto-generated)", language: iso3(code))
        }
        return tracks
    }

    static func displayName(_ code: String) -> String {
        Locale(identifier: "en_GB").localizedString(forIdentifier: code) ?? code
    }

    /// YouTube keys look like "en", "pt-BR", "zh-Hans" or "en-eEY6OEpapPo".
    static func iso3(_ code: String) -> String {
        let base = String(code.split(separator: "-").first ?? "")
        return Locale.LanguageCode(base).identifier(.alpha3) ?? "und"
    }

    /// yt-dlp reads --sub-langs as comma-separated regular expressions.
    var pattern: String { NSRegularExpression.escapedPattern(for: key) }
}

public struct SubtitleFile: Sendable {
    public var track: SubtitleTrack
    public var url: URL
}
