import AppKit
import GrabberCore
import Observation

struct QueueItem: Identifiable, Codable {
    enum Status: Codable, Equatable {
        case waiting
        case working
        case done(path: String, detail: String, warning: String?)
        case failed(String, needsUpdate: Bool, waitingForDrive: Bool)
    }
    var id: String
    var title: String
    var quality: String?
    var status: Status = .waiting

    var isDone: Bool { if case .done = status { true } else { false } }
    var isFailed: Bool { if case .failed = status { true } else { false } }
}

/// What the picker shows for a playlist or channel.
struct PendingListing: Identifiable {
    let id = UUID()
    var listing: Listing
    var alreadySaved: Set<String>
}

@MainActor @Observable
final class AppModel {
    private struct Stored: Codable {
        var settings: GrabSettings
        var items: [QueueItem]
        /// Video ID to saved path, so re-adding a channel only fetches what's new.
        var history: [String: String]
    }

    var settings: GrabSettings { didSet { save() } }
    private(set) var items: [QueueItem] = []
    private(set) var stage: Stage?
    private(set) var isListing = false
    private(set) var toolVersion: String?
    private(set) var isUpdatingTool = false
    var pending: PendingListing?
    var ambiguous: YouTubeLink?
    var message: String?

    private var history: [String: String] = [:]
    private var worker: Task<Void, Never>?
    private var workingID: String?
    private let pipeline: Pipeline
    private let storeURL: URL

    init() {
        let fm = FileManager.default
        let support = ProcessInfo.processInfo.environment["GRABBER_HOME"].map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? URL.applicationSupportDirectory.appending(path: "Grabber", directoryHint: .isDirectory)
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        pipeline = Pipeline(workRoot: support.appending(path: "Work", directoryHint: .isDirectory))
        storeURL = support.appending(path: "state.json")

        if let data = try? Data(contentsOf: storeURL), let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            settings = stored.settings
            history = stored.history
            items = stored.items.map { item in
                var item = item
                if item.status == .working { item.status = .waiting }
                return item
            }
        } else {
            let folder = URL.moviesDirectory.appending(path: "Grabber", directoryHint: .isDirectory)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            settings = GrabSettings(destination: Destination(url: folder))
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryWaitingForDrive() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            ProcessRunner.stopAll()
        }
        Task { await refreshToolVersion() }
        startNext()
    }

    var missingTools: [String] { Tools.missing }
    var toolAge: Int? { toolVersion.flatMap { Tools.ageInDays(ofVersion: $0) } }
    var hasFinished: Bool { items.contains(where: \.isDone) }

    // MARK: Adding

    /// Returns true if the text held at least one YouTube link.
    @discardableResult
    func add(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let links = words.compactMap(YouTubeLink.parse)
        guard !links.isEmpty else {
            message = "That doesn't look like a YouTube link. Paste the address of a video, playlist or channel."
            return false
        }
        var openedList = false
        for link in links {
            switch link {
            case .video(let id): enqueue(id: id, title: link.url)
            case .videoInPlaylist(let id, _):
                if links.count == 1 { ambiguous = link } else { enqueue(id: id, title: YouTubeLink.videoURL(id)) }
            case .playlist, .channel:
                if openedList { message = "Playlists and channels are added one at a time. Only the first was opened." } else { openedList = true; list(link) }
            }
        }
        return true
    }

    func addVideoOnly(_ link: YouTubeLink) {
        if case .videoInPlaylist(let id, _) = link { enqueue(id: id, title: YouTubeLink.videoURL(id)) }
    }

    func list(_ link: YouTubeLink) {
        guard !isListing else { message = "Still reading the previous playlist or channel."; return }
        isListing = true
        Task {
            defer { isListing = false }
            do {
                let listing = try await Lister.list(link, browser: settings.browser)
                if listing.entries.isEmpty { message = "No videos found there."; return }
                pending = PendingListing(listing: listing, alreadySaved: Set(listing.entries.map(\.id).filter(isSaved)))
            } catch { message = error.localizedDescription }
        }
    }

    func enqueue(_ entries: [ListingEntry]) {
        for entry in entries { enqueue(id: entry.id, title: entry.title, announce: false) }
    }

    private func enqueue(id: String, title: String, announce: Bool = true) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            if items[index].isFailed { retry(id) }
            else if !items[index].isDone || isSaved(id) {
                if announce { message = "That video is already in the list." }
                return
            } else { items.remove(at: index) }
            if items.contains(where: { $0.id == id }) { return }
        } else if isSaved(id) {
            if announce { message = "You already have that video:\n\(history[id] ?? "")" }
            return
        }
        items.append(.init(id: id, title: title))
        save()
        startNext()
    }

    /// While the library drive is offline, trust the record rather than fetch everything again.
    private func isSaved(_ id: String) -> Bool {
        guard let path = history[id] else { return false }
        return FileManager.default.fileExists(atPath: path) || (try? settings.destination.resolve()) == nil
    }

    // MARK: Queue

    func retry(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].isFailed else { return }
        items[index].status = .waiting
        save()
        startNext()
    }

    func retryAll() { items.filter(\.isFailed).map(\.id).forEach(retry) }

    private func retryWaitingForDrive() {
        for item in items { if case .failed(_, _, waitingForDrive: true) = item.status { retry(item.id) } }
    }

    /// Stops but keeps the partial download, so Retry carries on from there.
    func stop(_ id: String) {
        if workingID == id { worker?.cancel() } else { set(id, .failed("Stopped", needsUpdate: false, waitingForDrive: false)) }
    }

    func remove(_ id: String) {
        guard workingID != id else { return }
        items.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: pipeline.workFolder(id))
        save()
    }

    func clearFinished() {
        items.removeAll(where: \.isDone)
        save()
    }

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
    }

    private func set(_ id: String, _ status: QueueItem.Status) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].status = status
        save()
    }

    private func startNext() {
        guard worker == nil, !isUpdatingTool, let next = items.first(where: { $0.status == .waiting }) else { return }
        let id = next.id
        workingID = id
        stage = .checking
        set(id, .working)
        let settings = settings, pipeline = pipeline
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Downloading a video")
        worker = Task {
            let outcome: Result<GrabResult, any Error>
            do {
                outcome = .success(try await pipeline.grab(id: id, settings: settings) { update in
                    Task { @MainActor in self.apply(update, to: id) }
                })
            } catch { outcome = .failure(error) }
            ProcessInfo.processInfo.endActivity(awake)
            workingID = nil
            stage = nil
            worker = nil
            finish(id, outcome)
            startNext()
        }
    }

    private func apply(_ update: GrabUpdate, to id: String) {
        guard workingID == id, let index = items.firstIndex(where: { $0.id == id }) else { return }
        stage = update.stage
        if let title = update.title, items[index].title != title { items[index].title = title }
        if let quality = update.quality, items[index].quality != quality { items[index].quality = quality }
    }

    private func finish(_ id: String, _ outcome: Result<GrabResult, any Error>) {
        switch outcome {
        case .success(let result):
            history[id] = result.path
            if let index = items.firstIndex(where: { $0.id == id }) {
                items[index].title = result.title
                items[index].quality = result.quality
            }
            let subtitles = result.subtitleCount == 0 ? "No subtitles available"
                : "\(result.subtitleCount) subtitle track\(result.subtitleCount == 1 ? "" : "s")"
            set(id, .done(path: result.path, detail: subtitles, warning: result.warning))
        case .failure(is CancellationError):
            set(id, .failed("Stopped", needsUpdate: false, waitingForDrive: false))
        case .failure(let error):
            let known = error as? GrabError
            var drive = false
            if case .destinationUnavailable = known { drive = true }
            set(id, .failed(error.localizedDescription, needsUpdate: known == .outdatedTool, waitingForDrive: drive))
        }
    }

    // MARK: Tools and storage

    func refreshToolVersion() async { toolVersion = await Tools.ytDlpVersion() }

    func updateTool() {
        guard !isUpdatingTool else { return }
        guard worker == nil else { message = "Wait for the current download to finish, or stop it, before updating."; return }
        isUpdatingTool = true
        Task {
            do {
                try await Tools.updateYtDlp()
                await refreshToolVersion()
                message = "yt-dlp is up to date (\(toolVersion ?? "unknown version"))."
            } catch { message = "The update failed. \(error.localizedDescription)" }
            isUpdatingTool = false
            startNext()
        }
    }

    func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        panel.message = "Choose the folder Kodi reads. It can be on a network drive."
        if panel.runModal() == .OK, let url = panel.url { settings.destination = Destination(url: url) }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Stored(settings: settings, items: items, history: history))
            try data.write(to: storeURL, options: .atomic)
        } catch { message = "Couldn't save the download list: \(error.localizedDescription)" }
    }
}
