import Foundation

/// The folder Kodi reads. A bookmark lets macOS reconnect a network share, or find it
/// again when it is mounted under a slightly different name ("Films-1").
public struct Destination: Codable, Equatable, Sendable {
    public var path: String
    public var bookmark: Data?

    public init(url: URL) {
        path = url.path
        bookmark = try? url.bookmarkData()
    }

    public func resolve() throws -> URL {
        func usable(_ url: URL) -> Bool {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
        let direct = URL(filePath: path, directoryHint: .isDirectory)
        if usable(direct) { return direct }
        var stale = false
        if let bookmark, let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], bookmarkDataIsStale: &stale), usable(url) {
            return url
        }
        // Never create the folder: with the share offline that would fill the Mac's own disk.
        throw GrabError.destinationUnavailable(path)
    }
}

/// Names and moves finished videos. An actor, so two videos can't claim one episode number.
actor Library {
    static let shared = Library()

    func reserve(_ info: VideoInfo, layout: LibraryLayout, film: Film? = nil, episode: Episode? = nil, root: URL) throws -> (KodiPlacement, URL) {
        let fm = FileManager.default
        func folderURL(_ parts: [String]) -> URL { parts.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) } }
        var placement = episode.map(KodiPlacement.episode) ?? KodiPlacement.plan(info, layout: layout, film: film) {
            (try? FileManager.default.contentsOfDirectory(atPath: $0.reduce(root) { $0.appending(path: $1) }.path)) ?? []
        }
        if film != nil || episode != nil, let existing = try? fm.contentsOfDirectory(atPath: folderURL(placement.folder).path),
           existing.contains(where: { episode == nil || $0.hasPrefix(placement.baseName + ".") }) {
            // Another copy of the same film or episode: keep both unless this video put it there.
            let nfo = try? String(contentsOf: folderURL(placement.folder).appending(path: placement.baseName + ".nfo"), encoding: .utf8)
            if nfo?.contains(">\(info.id)</uniqueid>") != true {
                let name = placement.baseName + " [\(info.id)]"
                placement.baseName = name
                if film != nil { placement.folder = [name] }
            }
        }
        let folder = folderURL(placement.folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        // Writing the .nfo straight away is what reserves the episode number.
        try Data((film.map { NFO.film($0, info: info) } ?? episode.map { NFO.episode($0, info: info) } ?? NFO.video(info, placement: placement)).utf8).write(to: folder.appending(path: placement.baseName + ".nfo"))
        return (placement, folder)
    }

    /// Copies under a temporary name, so Kodi never scans a half-written video.
    nonisolated static func deliver(_ source: URL, to target: URL, onProgress: (Double) -> Void) throws {
        let fm = FileManager.default
        let partial = target.appendingPathExtension("partial")
        try? fm.removeItem(at: partial)
        do {
            let size = try (fm.attributesOfItem(atPath: source.path)[.size] as? NSNumber)?.int64Value ?? 0
            fm.createFile(atPath: partial.path, contents: nil)
            let input = try FileHandle(forReadingFrom: source), output = try FileHandle(forWritingTo: partial)
            defer { try? input.close(); try? output.close() }
            var copied: Int64 = 0
            while true {
                try Task.checkCancellation()
                let count = try autoreleasepool { () -> Int in
                    guard let chunk = try input.read(upToCount: 8 << 20), !chunk.isEmpty else { return 0 }
                    try output.write(contentsOf: chunk)
                    return chunk.count
                }
                if count == 0 { break }
                copied += Int64(count)
                onProgress(size > 0 ? Double(copied) / Double(size) : 1)
            }
            try output.synchronize()
            try output.close()
            let written = try (fm.attributesOfItem(atPath: partial.path)[.size] as? NSNumber)?.int64Value
            guard written == size else { throw GrabError.other("The copy to the library is incomplete. Retry to send it again.") }
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.moveItem(at: partial, to: target)
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }
    }
}
