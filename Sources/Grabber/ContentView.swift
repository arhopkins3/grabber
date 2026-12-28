import GrabberCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            addBar
            notices
            Divider()
            if model.items.isEmpty { empty } else { list }
            Divider()
            footer
        }
        .onAppear { fieldFocused = true }
        .dropDestination(for: URL.self) { urls, _ in model.add(urls.map(\.absoluteString).joined(separator: "\n")) }
        .sheet(item: $model.pending) { ListingPicker(pending: $0) }
        .sheet(item: $model.playlistPage) { PlaylistBrowser(page: $0) }
        .sheet(item: $model.filmRequest) { FilmPicker(request: $0) }
        .alert("Grabber", isPresented: .init(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
        .confirmationDialog(isChannel ? "What do you want from this channel?" : "This video is part of a playlist", isPresented: .init(get: { model.ambiguous != nil }, set: { if !$0 { model.ambiguous = nil } }),
                            presenting: model.ambiguous) { link in
            if case .channel = link {
                Button("Browse Videos…") { model.list(link) }
                Button("Browse Playlists…") { model.browsePlaylists(link) }
            } else {
                Button("Just This Video") { model.addVideoOnly(link) }
                Button("Choose from Playlist…") { model.list(link) }
            }
        }
    }

    private var isChannel: Bool { if case .channel = model.ambiguous { true } else { false } }

    private var addBar: some View {
        HStack {
            TextField("YouTube link", text: $text, prompt: Text("Paste a YouTube video, playlist or channel link"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .labelsHidden()
                .focused($fieldFocused)
                .onSubmit(submit)
            if model.isListing { ProgressView().controlSize(.small).help("Reading the list of videos") }
            Button("Download", action: submit)
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding()
    }

    private func submit() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if model.add(text) { text = "" }
    }

    @ViewBuilder private var notices: some View {
        if !model.missingTools.isEmpty {
            Notice(text: "Missing: \(model.missingTools.joined(separator: ", ")). In Terminal, run: brew install yt-dlp ffmpeg deno")
        } else if model.isUpdatingTool {
            Notice(text: "Updating yt-dlp…", busy: true)
        } else if let age = model.toolAge, age > 30 {
            Notice(text: "yt-dlp is \(age) days old. YouTube changes often, so downloads may fail.") {
                Button("Update") { model.updateTool() }
            }
        }
    }

    private var empty: some View {
        ContentUnavailableView("No downloads yet", systemImage: "arrow.down.circle",
                               description: Text("Videos are saved at the highest resolution, with their subtitles, ready for Kodi."))
            .frame(maxHeight: .infinity)
    }

    private var list: some View {
        List(model.items) { item in
            ItemRow(item: item, stage: item.status == .working ? model.stage : nil)
        }
        .listStyle(.inset)
    }

    private var footer: some View {
        HStack {
            Button { model.chooseDestination() } label: {
                Label(model.settings.destination.path, systemImage: "folder").lineLimit(1).truncationMode(.middle)
            }
            .buttonStyle(.borderless)
            .help("Choose where finished videos are saved")
            Spacer()
            if model.items.contains(where: \.isFailed) { Button("Retry Failed") { model.retryAll() } }
            if model.hasFinished { Button("Clear Finished") { model.clearFinished() } }
            SettingsLink { Image(systemName: "gearshape") }.help("Settings").accessibilityLabel("Settings")
        }
        .padding(.horizontal).padding(.vertical, 10)
    }
}

struct Notice<Action: View>: View {
    var text: String
    var busy = false
    @ViewBuilder var action: Action

    var body: some View {
        HStack {
            if busy { ProgressView().controlSize(.small) } else { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            Text(text).textSelection(.enabled)
            Spacer()
            action
        }
        .font(.callout)
        .padding(.horizontal).padding(.bottom, 12)
    }
}

extension Notice where Action == EmptyView {
    init(text: String, busy: Bool = false) { self.init(text: text, busy: busy) { EmptyView() } }
}

struct ItemRow: View {
    @Environment(AppModel.self) private var model
    var item: QueueItem
    var stage: Stage?

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: "https://i.ytimg.com/vi/\(item.id)/mqdefault.jpg")) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: { Rectangle().fill(.quaternary) }
                .frame(width: 96, height: 54)
                .clipShape(.rect(cornerRadius: 6))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title).fontWeight(.medium).lineLimit(1)
                    Spacer()
                    if let quality = item.quality { Text(quality).font(.caption).foregroundStyle(.secondary).fixedSize() }
                }
                detail
                if let episode = item.episode {
                    Text("\(episode.series.title) · \(episode.code)").secondaryDetail().lineLimit(1)
                } else if let film = item.film, !item.isDone {
                    Text("Film: \(film.title)\(film.year.map { " (\($0))" } ?? "")").secondaryDetail().lineLimit(1)
                }
            }
            if model.canIdentify(item) {
                Button(item.film == nil ? "Identify Film…" : "Change Film…") { model.identify(item) }
            }
            actions
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var detail: some View {
        switch item.status {
        case .waiting: Text("Waiting").secondaryDetail()
        case .working: working
        case .needsFilm:
            Label("Downloaded. Identify the film to finish.", systemImage: "film").foregroundStyle(.orange).font(.callout)
        case .done(_, let detail, let warning):
            Label("Saved · \(detail)", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
            if let warning { Text(warning).secondaryDetail() }
        case .failed(let reason, _, let waitingForDrive):
            Label(reason, systemImage: waitingForDrive ? "externaldrive.badge.exclamationmark" : "exclamationmark.circle")
                .foregroundStyle(reason == "Stopped" || waitingForDrive ? Color.secondary : .red)
                .font(.callout).textSelection(.enabled)
        }
    }

    @ViewBuilder private var working: some View {
        switch stage {
        case .downloading(let fraction, let speed):
            ProgressView(value: fraction)
            Text(["Downloading", fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) },
                  speed.map { "\(Int64($0).formatted(.byteCount(style: .file)))/s" }].compactMap { $0 }.joined(separator: " · "))
                .secondaryDetail().monospacedDigit()
        case .moving(let fraction):
            ProgressView(value: fraction)
            Text("Copying to library · \(fraction.formatted(.percent.precision(.fractionLength(0))))").secondaryDetail().monospacedDigit()
        case .subtitles: busy("Fetching subtitles")
        case .packaging: busy("Adding subtitles and chapters")
        case .checking, nil: busy("Finding the best quality")
        }
    }

    private func busy(_ text: String) -> some View {
        HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(text).secondaryDetail() }
    }

    @ViewBuilder private var actions: some View {
        switch item.status {
        case .working:
            icon("stop.circle", "Stop") { model.stop(item.id) }
        case .waiting:
            icon("xmark.circle", "Remove") { model.remove(item.id) }
        case .needsFilm:
            icon("xmark.circle", "Remove and discard download") { model.remove(item.id) }
        case .done(let path, _, _):
            icon("magnifyingglass.circle", "Show in Finder") { model.reveal(path) }
        case .failed(_, let needsUpdate, _):
            if needsUpdate { Button("Update yt-dlp") { model.updateTool() } }
            icon("arrow.clockwise.circle", "Retry") { model.retry(item.id) }
            icon("xmark.circle", "Remove and discard partial download") { model.remove(item.id) }
        }
    }

    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.title2) }
            .buttonStyle(.borderless).help(label).accessibilityLabel(label)
    }
}

private extension Text {
    func secondaryDetail() -> Text { font(.callout).foregroundStyle(.secondary) }
}

/// Choose which videos of a playlist or channel to download.
struct ListingPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var pending: PendingListing
    @State private var chosen: Set<String> = []
    @State private var asSeries = false
    @State private var setup = SeriesSetup()
    @State private var search = ""

    private var visible: [ListingEntry] {
        pending.listing.entries.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
    }
    private var available: [String] { visible.map(\.id).filter { !pending.alreadySaved.contains($0) } }
    private var groups: [String] {
        var seen = Set<String>()
        return visible.map(\.group).filter { seen.insert($0).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(pending.listing.title).font(.headline).lineLimit(1)
                Spacer()
                Picker("Save as", selection: $asSeries) {
                    Text("Separate Videos").tag(false)
                    Text("TV Series").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if asSeries { SeriesForm(setup: setup) }
            HStack {
                TextField("Filter", text: $search, prompt: Text("Filter by title")).textFieldStyle(.roundedBorder).labelsHidden()
                Button("Select All") { chosen.formUnion(available) }
                Button("Select None") { chosen.subtract(visible.map(\.id)) }
            }
            List {
                ForEach(groups, id: \.self) { group in
                    Section(group) {
                        ForEach(visible.filter { $0.group == group }) { entry in row(entry) }
                    }
                }
            }
            .border(.separator)
            HStack {
                Text("\(chosen.count) of \(pending.listing.entries.count) selected").foregroundStyle(.secondary).monospacedDigit()
                if asSeries, unnumbered {
                    Text("Give every chosen video a number").foregroundStyle(.red)
                } else if asSeries, !clashes.isEmpty {
                    Text("Two videos share episode \(clashes.map(String.init).joined(separator: ", "))").foregroundStyle(.red).lineLimit(1)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Download") { Task { await download() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(chosen.isEmpty || (asSeries && (setup.busy || unnumbered || !clashes.isEmpty || setup.name.trimmingCharacters(in: .whitespaces).isEmpty)))
            }
        }
        .padding()
        .frame(width: 640, height: 520)
        .onChange(of: asSeries) {
            guard asSeries else { return }
            setup.start(pending.listing)
            if chosen.isEmpty { chosen.formUnion(available) }
            if let tmdb = model.tmdb, setup.results.isEmpty { Task { await setup.search(tmdb) } }
        }
    }

    private var unnumbered: Bool { chosen.contains { setup.numbers[$0] == nil } }

    /// Episode numbers given to more than one chosen video.
    private var clashes: [Int] {
        let numbers = chosen.compactMap { setup.numbers[$0] }
        return Dictionary(grouping: numbers) { $0 }.filter { $0.value.count > 1 }.keys.sorted()
    }

    private func download() async {
        var entries = pending.listing.entries.filter { chosen.contains($0.id) }
        guard asSeries else { model.enqueue(entries); dismiss(); return }
        do {
            let episodes = try await setup.episodes(for: entries.map(\.id), tmdb: model.tmdb)
            entries.sort { (setup.numbers[$0.id] ?? 0) < (setup.numbers[$1.id] ?? 0) }
            model.enqueue(entries, episodes: episodes)
            dismiss()
        } catch { setup.status = error.localizedDescription }
    }

    private func row(_ entry: ListingEntry) -> some View {
        let saved = pending.alreadySaved.contains(entry.id)
        return HStack {
            if asSeries {
                // Bound as text so an edit counts at once, not only after Return.
                TextField("Episode", text: .init(get: { setup.numbers[entry.id].map(String.init) ?? "" },
                                                 set: { setup.numbers[entry.id] = Int($0.filter(\.isNumber).prefix(4)) }))
                    .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).monospacedDigit().frame(width: 48)
                    .accessibilityLabel("Episode number for \(entry.title)").disabled(saved)
            }
            Toggle(isOn: .init(get: { chosen.contains(entry.id) }, set: { if $0 { chosen.insert(entry.id) } else { chosen.remove(entry.id) } })) {
            HStack {
                Text(entry.title).lineLimit(1)
                Spacer()
                Text(saved ? "Already saved" : entry.duration.map { Duration.seconds($0).formatted(.time(pattern: $0 >= 3600 ? .hourMinuteSecond : .minuteSecond)) } ?? "")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            }
            .disabled(saved)
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var keyStatus = ""
    @State private var checkingKey = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Library") {
                LabeledContent("Save to") {
                    HStack {
                        Text(model.settings.destination.path).lineLimit(1).truncationMode(.middle)
                        Button("Choose…") { model.chooseDestination() }
                    }
                }
                Picker("Organise as", selection: $model.settings.layout) {
                    Text("TV shows, one per channel").tag(LibraryLayout.tvShows)
                    Text("Movies, one folder per video").tag(LibraryLayout.movies)
                }
                LabeledContent("TV series") {
                    HStack {
                        Text(model.settings.seriesPath).lineLimit(1).truncationMode(.middle)
                        Button("Choose…") { model.chooseSeriesDestination() }
                    }
                }
                Text("In Kodi, set this folder's content to match, with “Local information only” as the information provider.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Video") {
                Picker("Preferred format", selection: $model.settings.codec) {
                    Text("VP9 (plays on most 4K devices)").tag(CodecPreference.vp9)
                    Text("AV1 (smaller, newer devices only)").tag(CodecPreference.av1)
                }
                Text("The highest resolution always wins. This only decides between equals. 8K usually comes only as AV1.")
                    .font(.callout).foregroundStyle(.secondary)
                Toggle("Also save subtitles as separate .srt files", isOn: $model.settings.separateSubtitleFiles)
            }
            Section("Film details") {
                if model.tmdbKey != nil {
                    LabeledContent("TMDB key") {
                        HStack { Text("Saved in Keychain"); Button("Remove") { model.removeTMDBKey(); keyStatus = "" } }
                    }
                } else {
                    SecureField("TMDB key", text: $key, prompt: Text("Paste your API Read Access Token"))
                    HStack {
                        Link("Get a free key", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                        Spacer()
                        if checkingKey { ProgressView().controlSize(.small) }
                        Button("Check and Save") {
                            checkingKey = true
                            Task { keyStatus = await model.saveTMDBKey(key); checkingKey = false; if model.tmdbKey != nil { key = "" } }
                        }
                        .disabled(checkingKey || key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if !keyStatus.isEmpty { Text(keyStatus).font(.callout) }
                Text("With “Movies” chosen above, Grabber asks which film each video is, then saves its real name, cast, description and posters. This product uses the TMDB API but is not endorsed or certified by TMDB.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("YouTube account") {
                Picker("Use sign-in from", selection: $model.settings.browser) {
                    Text("Don't sign in").tag(Browser.none)
                    Divider()
                    ForEach(Browser.allCases.filter { $0 != .none }, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                Text("Only used when YouTube refuses a video without it, such as members-only or age-restricted videos. macOS may ask for your password to unlock the browser's cookies. Safari also needs Full Disk Access for Grabber. YouTube can restrict accounts that download heavily.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Downloader") {
                LabeledContent("yt-dlp") {
                    HStack {
                        Text(model.toolVersion ?? "Not found")
                        Button(model.isUpdatingTool ? "Updating…" : "Update") { model.updateTool() }.disabled(model.isUpdatingTool)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 600)
    }
}
