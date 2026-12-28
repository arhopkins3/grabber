import GrabberCore
import SwiftUI

/// Which show and season a playlist is. Filled in by SeriesForm, read by ListingPicker.
@MainActor @Observable
final class SeriesSetup {
    var query = ""
    var results: [TMDBResult] = []
    var match: TMDBResult.ID?
    var name = ""
    var season = 1
    var numbers: [String: Int] = [:]
    var status = ""
    var busy = false

    var selected: TMDBResult? { results.first { $0.id == match } }

    func start(_ listing: Listing) {
        guard numbers.isEmpty else { return }
        season = EpisodeNumbers.season(in: listing.title) ?? 1
        query = FilmName.guess(title: listing.title, tags: [])
        name = query
        for (entry, number) in zip(listing.entries, EpisodeNumbers.number(listing.entries.map(\.title))) { numbers[entry.id] = number }
    }

    func search(_ tmdb: TMDB) async {
        guard !busy, !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true
        defer { busy = false }
        status = "Searching TMDB…"
        do {
            results = try await tmdb.searchSeries(query)
            // Not preselected: short names match many unrelated shows.
            match = nil
            status = results.isEmpty ? "TMDB found no show with that name. Try another spelling, or just type the name below."
                : "Found \(results.count). Choose the right one, or leave it as “Not on TMDB”."
        } catch { results = []; match = nil; status = error.localizedDescription }
    }

    /// Episodes for the chosen videos, with TMDB's details where it has them.
    func episodes(for ids: [String], tmdb: TMDB?) async throws -> [String: Episode] {
        busy = true
        defer { busy = false }
        var series = Series(title: name), details = SeasonDetails.none
        if let tmdb, let match {
            status = "Fetching the show's details…"
            series = try await tmdb.series(match)
            details = try await tmdb.season(season, of: match)
        }
        series.title = name.trimmingCharacters(in: .whitespaces)
        status = ""
        return Dictionary(uniqueKeysWithValues: ids.compactMap { id in
            numbers[id].map { (id, details.episode($0, season: season, of: series)) }
        })
    }
}

struct SeriesForm: View {
    @Environment(AppModel.self) private var model
    @Bindable var setup: SeriesSetup

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let tmdb = model.tmdb {
                HStack {
                    TextField("Find show", text: $setup.query, prompt: Text("Show name, or TMDB link"))
                        .labelsHidden().onSubmit { Task { await setup.search(tmdb) } }
                    Button("Search TMDB") { Task { await setup.search(tmdb) } }.disabled(setup.busy)
                }
                if !setup.results.isEmpty {
                    HStack {
                        AsyncImage(url: setup.selected?.poster_path.flatMap { TMDB.imageURL($0, size: "w154") }) { $0.resizable().aspectRatio(contentMode: .fill) }
                            placeholder: { Rectangle().fill(.quaternary) }
                            .frame(width: 32, height: 48).clipShape(.rect(cornerRadius: 3)).accessibilityHidden(true)
                        Picker("Show", selection: $setup.match) {
                            Text("Not on TMDB").tag(TMDBResult.ID?.none)
                            Divider()
                            ForEach(setup.results) { Text(label($0)).tag(TMDBResult.ID?.some($0.id)) }
                        }
                        .onChange(of: setup.match) { if let show = setup.selected { setup.name = show.title } }
                    }
                }
            } else {
                HStack {
                    Text("Add a TMDB key in Settings to look up artwork and episode details.").foregroundStyle(.secondary)
                    Spacer()
                    SettingsLink { Text("Open Settings…") }
                }
            }
            HStack {
                TextField("Save as", text: $setup.name, prompt: Text("Show name"))
                Stepper("Season \(setup.season)", value: $setup.season, in: 0...99).monospacedDigit().fixedSize()
            }
            HStack {
                Text("Into \(model.settings.seriesPath)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Button("Change…") { model.chooseSeriesDestination() }.controlSize(.small)
                Spacer()
                if setup.busy { ProgressView().controlSize(.small) }
            }
            if !setup.status.isEmpty { Text(setup.status).font(.callout).foregroundStyle(.secondary) }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func label(_ show: TMDBResult) -> String {
        var text = show.title + (show.year.map { " (\($0))" } ?? "")
        if let original = show.original_title, original != show.title { text += " · \(original)" }
        return text
    }
}

/// A channel's playlists.
struct PlaylistBrowser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var page: PlaylistPage
    @State private var search = ""
    @State private var selection: PlaylistLink.ID?

    private var visible: [PlaylistLink] { page.playlists.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Playlists").font(.headline)
            TextField("Filter", text: $search, prompt: Text("Filter by title")).textFieldStyle(.roundedBorder).labelsHidden()
            List(visible, selection: $selection) { Text($0.title).lineLimit(1) }
                .border(.separator)
                .contextMenu(forSelectionType: PlaylistLink.ID.self) { _ in } primaryAction: { open($0.first) }
            HStack {
                Text("\(visible.count) of \(page.playlists.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Open") { open(selection) }.keyboardShortcut(.defaultAction)
                    .disabled(!visible.contains { $0.id == selection })
            }
        }
        .padding()
        .frame(width: 600, height: 460)
    }

    private func open(_ id: String?) {
        guard let id else { return }
        dismiss()
        model.list(.playlist(id: id))
    }
}
