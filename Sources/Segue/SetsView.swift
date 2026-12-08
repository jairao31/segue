import Charts
import SwiftData
import SwiftUI
import SegueKit

/// Sets: plan a run of tracks, see how each join will sound, and save it as a playlist.
struct SetsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \MixSet.createdAt) private var sets: [MixSet]
    @Query(sort: \Track.title) private var allTracks: [Track]

    private var current: MixSet? { sets.first { $0.uuid == model.currentSetID } ?? sets.first }

    var body: some View {
        @Bindable var model = model
        Group {
            if let set = current {
                SetDetail(set: set, tracks: tracksOf(set))
            } else {
                ContentUnavailableView {
                    Label("No Sets", systemImage: "list.number")
                } description: {
                    Text("A set is an ordered plan of tracks. Segue shows how each join will sound and saves the plan as a playlist.")
                } actions: {
                    Button("New Set…") { model.beginNewSet() }
                }
            }
        }
        .toolbar {
            ToolbarItem {
                Menu {
                    ForEach(sets) { set in
                        Button(set.name) { model.currentSetID = set.uuid }
                    }
                } label: {
                    Label(current?.name ?? "Sets", systemImage: "list.number")
                }
                .disabled(sets.isEmpty)
                .help("Choose a set")
            }
            ToolbarItem {
                Button("New Set", systemImage: "plus") { model.beginNewSet() }
                    .help("Make a new set (⌥⌘N)")
            }
            ToolbarItem {
                Button("Add Tracks", systemImage: "music.note.list") { model.showsAddToSet = true }
                    .disabled(current == nil || allTracks.isEmpty)
                    .help("Add tracks from the Crate to this set")
            }
            ToolbarItem {
                Button("Suggest Order", systemImage: "wand.and.sparkles") { model.suggestOrderForCurrentSet() }
                    .disabled((current?.trackIDs.count ?? 0) < 3)
                    .help("Put the tracks in an order that keeps every join smooth (⌥⌘O)")
            }
            ToolbarSpacer()
            ToolbarItem {
                Menu("Export", systemImage: "square.and.arrow.up") {
                    Button("Playlist File…", systemImage: "music.note.list") { model.exportCurrentSet() }
                    Button("Folder with Music…", systemImage: "folder") { model.exportCurrentSetAsFolder() }
                }
                .disabled((current?.trackIDs.isEmpty ?? true))
                .help("Save this set as a playlist file (⇧⌘E) or as a folder with the music (⌥⇧⌘E)")
            }
            ToolbarItem {
                Button("Delete Set", systemImage: "trash") { model.asksToDeleteSet = true }
                    .disabled(current == nil)
                    .help("Delete this set. The tracks stay in the Crate (⌃⌘⌫)")
            }
        }
        .navigationTitle(current?.name ?? "Sets")
        .navigationSubtitle(model.setStatus ?? "")
        .sheet(isPresented: $model.showsAddToSet) { AddToSetSheet() }
        .alert(model.setNameRenames ? "Rename Set" : "New Set", isPresented: Binding(
            get: { model.setNameDraft != nil }, set: { if !$0 { model.setNameDraft = nil } })) {
            TextField("Name", text: Binding(get: { model.setNameDraft ?? "" }, set: { model.setNameDraft = $0 }))
            Button(model.setNameRenames ? "Rename" : "Create") { model.commitSetName() }
            Button("Cancel", role: .cancel) { model.setNameDraft = nil }
        } message: {
            Text("Give the set a name you will recognise.")
        }
        .alert("Delete \(current?.name ?? "this set")?", isPresented: $model.asksToDeleteSet) {
            Button("Delete Set", role: .destructive) { model.deleteCurrentSet() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The tracks stay in your Crate and your music files are not touched.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gridArea("sets", inset: 0)
    }

    private func tracksOf(_ set: MixSet) -> [Track] {
        let byID = Dictionary(uniqueKeysWithValues: allTracks.map { ($0.uuid.uuidString, $0) })
        return set.trackIDs.compactMap { byID[$0] }
    }
}

private struct SetDetail: View {
    @Environment(AppModel.self) private var model
    let set: MixSet
    let tracks: [Track]
    @State private var selected: UUID?

    private var items: [SetItem] { tracks.map(\.setItem) }

    var body: some View {
        if tracks.isEmpty {
            ContentUnavailableView {
                Label("Empty Set", systemImage: "music.note.list")
            } description: {
                Text("Add tracks from the Crate. Select a track there and press ⌥⌘S, or use Add Tracks here.")
            } actions: {
                Button("Add Tracks…") { model.showsAddToSet = true }
            }
        } else {
            VStack(spacing: 0) {
                summary
                    .padding(.horizontal, Space.margin)
                    .padding(.vertical, Space.md)
                    .gridProbe("set-summary", area: "sets", edge: nil)
                Divider()
                List(selection: $selected) {
                    ForEach(Array(tracks.enumerated()), id: \.element.uuid) { index, track in
                        SetRow(index: index, track: track, previous: index > 0 ? tracks[index - 1] : nil)
                            .tag(track.uuid)
                            .contextMenu {
                                Button("Show in Crate") { model.crateSelection = track.uuid; model.sidebar = .crate }
                                if index > 0 {
                                    Button("Practise This Join") { model.practiseJoin(from: tracks[index - 1], to: track) }
                                }
                                Divider()
                                Button("Remove from Set") { model.remove(track, from: set) }
                            }
                    }
                    .onMove { model.moveTracks(in: set, from: $0, to: $1) }
                }
                .listStyle(.inset)
                .onDeleteCommand {
                    if let track = tracks.first(where: { $0.uuid == selected }) { model.remove(track, from: set) }
                }
            }
        }
    }

    private var summary: some View {
        let joins = SetPlanner.joins(of: items)
        let risky = joins.filter { $0.level == .risky }.count
        let bold = joins.filter { $0.level == .bold }.count
        let seconds = SetPlanner.totalSeconds(items)
        let bpms = items.compactMap(\.bpm)
        return HStack(alignment: .center, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("\(tracks.count) \(tracks.count == 1 ? "track" : "tracks") · \(Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))")
                    .font(.headline)
                if let low = bpms.min(), let high = bpms.max() {
                    Text("\(low.formatted(.number.precision(.fractionLength(0)))) to \(high.formatted(.number.precision(.fractionLength(0)))) BPM")
                        .foregroundStyle(.secondary)
                }
                if risky + bold == 0 {
                    Label("Every join looks smooth", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                } else {
                    Label("\(risky) risky, \(bold) bold \(risky + bold == 1 ? "join" : "joins")", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            EnergyLine(items: items)
                .frame(height: 64)
        }
    }
}

/// The tempo of every track in order: a simple picture of how the set builds.
private struct EnergyLine: View {
    let items: [SetItem]

    var body: some View {
        let points = items.enumerated().compactMap { index, item in item.bpm.map { (index + 1, $0) } }
        if points.count >= 2 {
            Chart(points, id: \.0) { point in
                LineMark(x: .value("Track", point.0), y: .value("BPM", point.1))
                    .foregroundStyle(.tint)
                PointMark(x: .value("Track", point.0), y: .value("BPM", point.1))
                    .foregroundStyle(.tint)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXScale(domain: 1...max(points.count, 2))
            .chartXAxis { AxisMarks(values: .stride(by: points.count > 12 ? 4 : 1)) }
            .accessibilityLabel("Tempo of each track in the set")
        }
    }
}

private struct SetRow: View {
    @Environment(AppModel.self) private var model
    let index: Int
    let track: Track
    let previous: Track?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                Text("\(index + 1)").foregroundStyle(.secondary).monospacedDigit().frame(width: Space.xxl, alignment: .trailing)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(track.title).font(.body.weight(.medium)).lineLimit(1)
                    if !track.artist.isEmpty { Text(track.artist).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                KeyBadge(key: track.key)
                Text(track.bpmValue.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "–")
                    .monospacedDigit().frame(width: 64, alignment: .trailing)
                Text(Duration.seconds(track.durationSeconds).formatted(.time(pattern: .minuteSecond)))
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
            }
            if let previous { joinLine(SetPlanner.join(from: previous.setItem, to: track.setItem), previous: previous) }
        }
        .padding(.vertical, Space.xs)
    }

    private func joinLine(_ join: SetJoin, previous: Track) -> some View {
        HStack(spacing: Space.sm) {
            Image(systemName: symbol(join.level)).foregroundStyle(join.level == .smooth ? Color.secondary : Color.orange)
                .accessibilityHidden(true)
            Text(join.note)
            if let difference = join.bpmDifference {
                Text("\(difference.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always()))) BPM")
                    .monospacedDigit()
            }
            Spacer()
            Button("Practise") { model.practiseJoin(from: previous, to: track) }
                .buttonStyle(.link)
                .foregroundStyle(Palette.accentText)
                .help("Open a drill with these two tracks")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.leading, Space.xxl + Space.md)
    }

    private func symbol(_ level: SetJoin.Level) -> String {
        switch level {
        case .smooth: "checkmark.circle"
        case .bold: "exclamationmark.circle"
        case .risky: "exclamationmark.triangle"
        }
    }
}

/// Choose tracks from the Crate to add to the open set.
struct AddToSetSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Track.title) private var tracks: [Track]
    @State private var chosen: Set<UUID> = []
    @State private var query = ""

    private var shown: [Track] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? tracks : tracks.filter { $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search title or artist", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(Space.lg)
            List(shown, id: \.uuid, selection: $chosen) { track in
                HStack(spacing: Space.md) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(track.title).lineLimit(1)
                        if !track.artist.isEmpty { Text(track.artist).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer()
                    KeyBadge(key: track.key)
                    Text(track.bpmValue.map { $0.formatted(.number.precision(.fractionLength(0...2))) } ?? "–")
                        .monospacedDigit().frame(width: 64, alignment: .trailing)
                }
                .tag(track.uuid)
            }
            Divider()
            HStack {
                Text(chosen.isEmpty ? "Choose tracks" : "\(chosen.count) chosen").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add to Set") {
                    if let set = model.currentSet { model.add(tracks.filter { chosen.contains($0.uuid) }, to: set) }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
            .padding(Space.lg)
        }
        .frame(width: 520, height: 520)
        .noInitialFocus()
    }
}
