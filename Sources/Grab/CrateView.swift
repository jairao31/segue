import SwiftData
import SwiftUI
import GrabKit

/// The Crate: every track with its key and tempo, filters, and the Mix Finder beside it.
struct CrateView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Track.title) private var tracks: [Track]
    @State private var sortOrder = [KeyPathComparator(\Track.title)]

    private var rows: [Track] {
        let ids = Set(model.visibleEntries(tracks).map(\.id))
        return tracks.filter { ids.contains($0.uuid.uuidString) }.sorted(using: sortOrder)
    }

    private var genres: [String] {
        Array(Set(tracks.map(\.shownGenre).filter { !$0.isEmpty })).sorted()
    }

    private var selection: Binding<PersistentIdentifier?> {
        Binding(
            get: { tracks.first { $0.uuid == model.crateSelection }?.persistentModelID },
            set: { id in model.crateSelection = id.flatMap { id in tracks.first { $0.persistentModelID == id }?.uuid } }
        )
    }

    var body: some View {
        @Bindable var model = model
        let shown = rows
        Group {
            if tracks.isEmpty {
                ContentUnavailableView {
                    Label("No Tracks", systemImage: "music.note.list")
                } description: {
                    Text("Add music files or a folder. Grab works out each track's key and BPM.")
                } actions: {
                    Button("Add Music…") { model.chooseMusicToAdd() }
                }
            } else {
                VStack(spacing: 0) {
                    filterBar
                        .padding(.horizontal, Space.margin)
                        .padding(.vertical, Space.md)
                        .gridProbe("filter-bar", area: "crate", edge: nil)
                    Divider()
                    table(shown)
                }
            }
        }
        .searchable(text: $model.crateFilter.search, prompt: "Search title or artist")
        .inspector(isPresented: $model.showsMixFinder) {
            MixFinderPanel()
                .inspectorColumnWidth(min: 260, ideal: 300, max: 360)
        }
        .toolbar {
            ToolbarItem {
                Button("Add Music", systemImage: "plus") { model.chooseMusicToAdd() }
                    .help("Add music files or a folder to the Crate (⇧⌘O)")
            }
            ToolbarItem {
                Button("Clear Crate", systemImage: "trash") { model.asksToClearCrate = true }
                    .help("Remove every track from the Crate (⌥⇧⌘⌫)")
                    .disabled(tracks.isEmpty)
            }
            ToolbarItem {
                Button("Practice Pair", systemImage: "dice") { model.pickPracticePair() }
                    .help("Pick two tracks that are easy to practise on (⇧⌘P)")
            }
            ToolbarItem {
                if let status = model.crateStatus {
                    HStack(spacing: Space.sm) {
                        ProgressView().controlSize(.small)
                        Text(status).foregroundStyle(.secondary)
                    }
                }
            }
            ToolbarSpacer()
            ToolbarItem {
                Button("Mix Finder", systemImage: "sidebar.right") { model.showsMixFinder.toggle() }
                    .help("Show or hide the Mix Finder")
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.addMusic(urls) }
            return !urls.isEmpty
        }
        .alert("Clear the Crate?", isPresented: $model.asksToClearCrate) {
            Button("Clear Crate", role: .destructive) { model.clearCrate() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes all \(tracks.count) tracks from the Crate. Your music files are not touched.")
        }
        .navigationTitle("Crate")
        .navigationSubtitle(tracks.isEmpty ? "" : "\(shown.count) of \(tracks.count) tracks")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gridArea("crate", inset: 0)
    }

    private var filterBar: some View {
        @Bindable var model = model
        return HStack(spacing: Space.md) {
            Text("BPM").foregroundStyle(.secondary)
            TextField("Min", value: $model.crateFilter.minBPM, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 64)
                .accessibilityLabel("Lowest BPM")
            Text("to").foregroundStyle(.secondary)
            TextField("Max", value: $model.crateFilter.maxBPM, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 64)
                .accessibilityLabel("Highest BPM")
            Picker("Genre", selection: $model.crateFilter.genre) {
                Text("All Genres").tag("")
                ForEach(genres, id: \.self) { Text($0).tag($0) }
            }
            .frame(width: 200)
            if let key = model.wheelKey {
                Button {
                    model.wheelKey = nil
                } label: {
                    Label("\(key.code) and neighbours", systemImage: "xmark.circle.fill")
                }
                .help("Stop filtering by this key")
            }
            Spacer()
            Button("Reset Filters") { model.resetCrateFilter() }
                .disabled(!model.crateFilter.isActive && model.wheelKey == nil)
                .help("Clear every filter")
        }
    }

    private func table(_ shown: [Track]) -> some View {
        Table(shown, selection: selection, sortOrder: $sortOrder) {
            TableColumn("Title", value: \.title) { track in
                Text(track.title).lineLimit(1).help(track.title)
            }
            TableColumn("Artist", value: \.artist) { track in
                Text(track.artist).lineLimit(1).foregroundStyle(.secondary)
            }
            TableColumn("Key") { track in
                if model.analysingIDs.contains(track.uuid) && track.key == nil {
                    Text("Analysing…").foregroundStyle(.secondary)
                } else {
                    KeyBadge(key: track.key)
                }
            }
                .width(min: 100, ideal: 116)
            TableColumn("BPM", value: \.bpm) { track in
                Text(track.bpmValue.map { $0.formatted(.number.precision(.fractionLength(0...1))) }
                     ?? (model.analysingIDs.contains(track.uuid) ? "…" : "–"))
                    .monospacedDigit()
            }
            .width(min: 56, ideal: 64)
            TableColumn("Time", value: \.durationSeconds) { track in
                Text(Duration.seconds(track.durationSeconds).formatted(.time(pattern: .minuteSecond)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 56, ideal: 64)
            TableColumn("Genre", value: \.genre) { track in
                Text(track.shownGenre).lineLimit(1).foregroundStyle(.secondary)
            }
        }
        .contextMenu(forSelectionType: PersistentIdentifier.self) { ids in
            if let track = tracks.first(where: { ids.contains($0.persistentModelID) }) {
                Button("Show in Finder") { model.revealTrack(track) }
                    .disabled(!track.fileExists)
                Button("Analyse Again") { model.analyseAgain(track) }
                    .disabled(!track.fileExists)
                Divider()
                Button("Remove from Crate") { model.removeFromCrate(track) }
            }
        }
        .overlay {
            if shown.isEmpty {
                ContentUnavailableView("No Matches", systemImage: "line.3.horizontal.decrease.circle",
                                       description: Text("No track fits these filters. Press Reset Filters to see them all."))
            }
        }
    }
}

/// Beside the Crate: the wheel, and the tracks that mix with the selected one.
struct MixFinderPanel: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Track.title) private var tracks: [Track]
    @AppStorage("mixFinder.advanced") private var showsBoldMoves = true

    var body: some View {
        let selected = tracks.first { $0.uuid == model.crateSelection }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                CamelotWheel(base: model.wheelKey ?? selected?.key, chosen: model.wheelKey) { model.chooseWheelKey($0) }
                    .frame(maxWidth: .infinity)
                    .gridProbe("wheel", area: "crate", edge: nil)
                if let selected {
                    header(selected)
                    suggestionList(for: selected)
                } else {
                    Text("Select a track to see what mixes with it.")
                        .foregroundStyle(.secondary)
                }
                Divider()
                practice
            }
            .padding(Space.lg)
        }
    }

    private func header(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(track.title).font(.title3.bold()).lineLimit(3)
            if !track.artist.isEmpty { Text(track.artist).font(.body).foregroundStyle(.secondary).lineLimit(2) }
            HStack(spacing: Space.md) {
                KeyBadge(key: track.key)
                if let bpm = track.bpmValue { Text("\(bpm.formatted(.number.precision(.fractionLength(0...1)))) BPM").font(.body.weight(.medium)).monospacedDigit() }
            }
            .padding(.top, Space.xs)
        }
    }

    @ViewBuilder
    private func suggestionList(for track: Track) -> some View {
        if track.key == nil {
            Label("This track has no key, so Grab cannot find mixes for it.", systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
        } else {
            let found = model.suggestions(for: track, includeAdvanced: showsBoldMoves)
            let byID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.uuid.uuidString, $0) })
            let safe = found.filter { $0.move.isCompatible }
            let bold = found.filter { !$0.move.isCompatible }
            if found.isEmpty {
                Text("Nothing in the Crate mixes with this track yet.").foregroundStyle(.secondary)
            }
            if !safe.isEmpty { group("Mixes well", safe, byID) }
            Toggle("Show bold moves", isOn: $showsBoldMoves)
                .help("Energy Boost, Jaws Mix and Pay Attention Mix change the mood. Try them by ear")
            if !bold.isEmpty { group("Bold moves", bold, byID) }
        }
    }

    private func group(_ title: String, _ items: [MixSuggestion], _ byID: [String: Track]) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text("\(items.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            Divider()
            ForEach(items.prefix(30), id: \.id) { item in
                if let track = byID[item.id] {
                    SuggestionRow(track: track, suggestion: item)
                    if item.id != items.prefix(30).last?.id { Divider() }
                }
            }
            if items.count > 30 { Text("and \(items.count - 30) more").foregroundStyle(.secondary) }
        }
    }

    private var practice: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Practice").font(.headline)
            Button("Pick a Practice Pair", systemImage: "dice") { model.pickPracticePair() }
                .help("Two tracks with close tempos and a safe key move (⇧⌘P)")
            if let message = model.practiceMessage {
                Text(message).foregroundStyle(.secondary)
            } else if let pair = model.practicePair, let a = model.track(pair.0), let b = model.track(pair.1) {
                PairCard(a: a, b: b)
            }
        }
    }
}

private struct SuggestionRow: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let suggestion: MixSuggestion

    var body: some View {
        Button { model.crateSelection = track.uuid } label: {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(track.title).font(.body.weight(.medium)).lineLimit(2)
                HStack(spacing: Space.sm) {
                    KeyBadge(key: track.key)
                    tempo
                }
                Text(suggestion.move.reason.prefix(1).uppercased() + suggestion.move.reason.dropFirst())
                    .font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Select this track")
    }

    @ViewBuilder
    private var tempo: some View {
        if let difference = suggestion.bpmDifference, let percent = suggestion.tempoPercent {
            let text = "\(difference.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always()))) BPM"
            if suggestion.tempoIsFar {
                Label("\(text) (\(percent.formatted(.number.precision(.fractionLength(0))))%): hard to beatmatch",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text(text).font(.callout.weight(.medium)).monospacedDigit()
            }
        } else {
            Text("Tempo unknown").font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct PairCard: View {
    @Environment(AppModel.self) private var model
    let a: Track
    let b: Track

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            row("A", a)
            row("B", b)
            if let ka = a.key, let kb = b.key, let move = MixMove.between(ka, kb),
               let percent = TempoMatch.percent(from: a.bpmValue, to: b.bpmValue) {
                Text("\(ka.code) to \(kb.code): \(move.reason). Tempo gap \(percent.formatted(.number.precision(.fractionLength(1))))%.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ label: String, _ track: Track) -> some View {
        Button { model.crateSelection = track.uuid } label: {
            HStack(spacing: Space.sm) {
                Text(label).font(.headline).frame(width: Space.xl)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(track.title).lineLimit(1)
                    HStack(spacing: Space.sm) {
                        KeyBadge(key: track.key)
                        if let bpm = track.bpmValue { Text("\(bpm.formatted(.number.precision(.fractionLength(0...1)))) BPM").monospacedDigit() }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Select track \(label)")
    }
}
