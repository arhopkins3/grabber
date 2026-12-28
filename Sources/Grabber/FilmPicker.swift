import GrabberCore
import SwiftUI

/// Says which film a download is, from TMDB or by hand.
struct FilmPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var request: FilmRequest

    @State private var info: VideoInfo?
    @State private var query = ""
    @State private var results: [TMDBResult] = []
    @State private var selection: TMDBResult.ID?
    @State private var useOriginalTitle = true
    @State private var status = ""
    @State private var busy = true
    @State private var manualName = ""
    @State private var manualYear = ""

    private var selected: TMDBResult? { results.first { $0.id == selection } }
    private var year: Int? { Int(manualYear).flatMap { (1880...2100).contains($0) ? $0 : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Which film is this?").font(.headline)
            Text(info?.title ?? request.title).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
            if model.tmdb != nil { search } else {
                HStack {
                    Text("Add a free TMDB key in Settings to look up posters, cast and descriptions.").foregroundStyle(.secondary)
                    Spacer()
                    SettingsLink { Text("Open Settings…") }
                }
            }
            Divider()
            HStack {
                Text(model.tmdb == nil ? "Name it yourself:" : "Not listed?")
                TextField("Film name", text: $manualName, prompt: Text("Film name")).labelsHidden()
                TextField("Year", text: $manualYear, prompt: Text("Year")).labelsHidden().frame(width: 60)
                Button("Use This Name") {
                    model.setFilm(Film(title: manualName.trimmingCharacters(in: .whitespaces), year: year), for: request.id)
                    dismiss()
                }
                .disabled(manualName.trimmingCharacters(in: .whitespaces).isEmpty || (!manualYear.isEmpty && year == nil))
            }
            .textFieldStyle(.roundedBorder)
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Text(status).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button("Decide Later", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                if model.tmdb != nil {
                    Button("Use This Film") { Task { await choose() } }
                        .buttonStyle(.borderedProminent).disabled(selected == nil || busy)
                }
            }
        }
        .padding()
        .frame(width: 620, height: model.tmdb == nil ? 230 : 460)
        .task { await start() }
    }

    @ViewBuilder private var search: some View {
        HStack {
            TextField("Search", text: $query, prompt: Text("Film name, or TMDB link or number"))
                .textFieldStyle(.roundedBorder).labelsHidden()
                .onSubmit { Task { await runSearch() } }
            Button("Search") { Task { await runSearch() } }.disabled(busy || query.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        List(results, selection: $selection) { row($0) }
            .border(.separator)
            .overlay { if results.isEmpty && !busy { Text("No matching films").foregroundStyle(.secondary) } }
        if let selected, let original = selected.original_title, original != selected.title {
            Picker("Save as", selection: $useOriginalTitle) {
                Text(original).tag(true)
                Text(selected.title).tag(false)
            }
            .pickerStyle(.segmented)
        }
    }

    private func row(_ film: TMDBResult) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AsyncImage(url: film.poster_path.flatMap { TMDB.imageURL($0, size: "w154") }) { $0.resizable().aspectRatio(contentMode: .fill) }
                placeholder: { Rectangle().fill(.quaternary) }
                .frame(width: 54, height: 81).clipShape(.rect(cornerRadius: 4)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(film.title + (film.year.map { " (\($0))" } ?? "")).fontWeight(.medium)
                if let original = film.original_title, original != film.title { Text(original) }
                Text(film.overview ?? "").font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }

    private func start() async {
        status = "Reading YouTube's details…"
        do {
            let info = try await model.details(for: request.id)
            self.info = info
            query = FilmName.guess(title: info.title, tags: info.tags ?? [])
            manualName = query
            manualYear = String(FilmName.guessYear(info))
            status = ""
        } catch {
            guard !(error is CancellationError) else { return }
            query = FilmName.guess(title: request.title, tags: [])
            manualName = query
            status = error.localizedDescription
        }
        busy = false
        if model.tmdb != nil { await runSearch() }
    }

    private func runSearch() async {
        guard let tmdb = model.tmdb, !busy else { return }
        busy = true
        defer { busy = false }
        status = "Searching TMDB…"
        do {
            results = try await tmdb.search(query)
            selection = results.first?.id
            status = results.isEmpty ? "Try a shorter name or another spelling." : ""
        } catch { results = []; status = error.localizedDescription }
    }

    private func choose() async {
        guard let tmdb = model.tmdb, let selected else { return }
        busy = true
        defer { busy = false }
        status = "Fetching the film's details…"
        do {
            model.setFilm(try await tmdb.film(selected.id, useOriginalTitle: useOriginalTitle), for: request.id)
            dismiss()
        } catch { status = error.localizedDescription }
    }
}
