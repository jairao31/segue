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
        .sheet(isPresented: $model.showsGenerator) { Generator() }
        .toolbar {
            ToolbarItem {
                Button("Generate", systemImage: "sparkles") { model.showsGenerator = true }
                    .help("Create a timed set")
            }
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
                    Button("Transition Notes…", systemImage: "doc.text") { model.exportNotes() }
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
        .toolbar(removing: .title)
        .sheet(isPresented: $model.showsAddToSet) {
            AddTracksSheet(button: "Add to Set") { tracks in if let set = model.currentSet { model.add(tracks, to: set) } }
        }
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
                HStack {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(set.name).font(.largeTitle.bold()).lineLimit(1)
                        if let status = model.setStatus { Text(status).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Button("Undo Order", systemImage: "arrow.uturn.backward") {
                        set.trackIDs = set.previousOrder; set.previousOrder = []; model.saveChanges()
                    }.disabled(set.previousOrder.isEmpty)
                    Button("Duplicate") {
                        let copy = model.createSet(named: set.name + " copy")
                        copy.trackIDs = set.trackIDs; copy.bars = set.bars; copy.pins = set.pins
                        model.saveChanges()
                    }
                    Picker("Overlap", selection: Binding(get: { set.bars }, set: { set.bars = $0; model.saveChanges() })) {
                        ForEach([8,16,32], id: \.self) { Text("\($0) bars") }
                    }.fixedSize()
                }.padding(Space.margin)
                summary
                    .padding(.horizontal, Space.margin)
                    .padding(.vertical, Space.md)
                    .surface().padding(.horizontal, Space.margin).padding(.bottom, Space.md)
                    .gridProbe("set-summary", area: "sets", edge: nil)
                Divider()
                List(selection: $selected) {
                    ForEach(Array(tracks.enumerated()), id: \.element.uuid) { index, track in
                        SetRow(pinned: set.pins.contains(track.uuid.uuidString), index: index, track: track, previous: index > 0 ? tracks[index - 1] : nil)
                            .tag(track.uuid)
                            .contextMenu {
                                Button("Preview") { model.preview(track) }
                                Button(set.pins.contains(track.uuid.uuidString) ? "Unpin" : "Pin position") {
                                    let id = track.uuid.uuidString
                                    if set.pins.contains(id) { set.pins.removeAll { $0 == id } } else { set.pins.append(id) }
                                    model.saveChanges()
                                }
                                Button("Show in Crate") { model.showCrate(); model.crateSelection = track.uuid }
                                if index > 0 {
                                    Button("Practise This Join") { model.practiseJoin(from: tracks[index - 1], to: track) }
                                }
                                Divider()
                                Button("Remove from Set") { model.remove(track, from: set) }
                            }
                    }
                    .onMove { model.moveTracks(in: set, from: $0, to: $1) }
                }
                .listStyle(.inset).scrollContentBackground(.hidden)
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
        let unknown = joins.filter { $0.level == .unknown }.count
        let seconds = SetPlanner.playingTime(items, bars: set.bars)
        let bpms = items.compactMap(\.bpm)
        return HStack(alignment: .center, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("\(tracks.count) \(tracks.count == 1 ? "track" : "tracks") · ≈ \(Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))")
                    .font(.headline)
                if let low = bpms.min(), let high = bpms.max() {
                    Text("\(low.formatted(.number.precision(.fractionLength(0)))) to \(high.formatted(.number.precision(.fractionLength(0)))) BPM")
                        .foregroundStyle(.secondary)
                }
                if risky + bold + unknown == 0 {
                    Label("Every join looks smooth", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                } else {
                    Label("\(risky) risky, \(bold) bold, \(unknown) unknown", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            Skyline(tracks: tracks)
                .frame(height: 96)
        }
    }
}

/// The set as a skyline: height is energy, color is key. The tempo stands on top.
private struct Skyline: View {
    let tracks: [Track]

    var body: some View {
        GeometryReader { proxy in
            let step = min(56, proxy.size.width / CGFloat(max(1, tracks.count)))
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(tracks, id: \.uuid) { track in
                    let energy = CGFloat(track.energy > 0 ? min(10, track.energy) : 1)
                    VStack(spacing: Space.xs) {
                        if step >= 32 {
                            Text(track.bpmValue.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "–")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                        }
                        UnevenRoundedRectangle(topLeadingRadius: Space.sm * 0.75, topTrailingRadius: Space.sm * 0.75)
                            .fill(LinearGradient(colors: [CamelotColor.light(track.key), CamelotColor.tint(track.key)], startPoint: .top, endPoint: .bottom))
                            .frame(height: (proxy.size.height - Space.xl) * energy / 10)
                    }
                    .padding(.horizontal, step >= 16 ? 2 : 0)
                    .frame(width: step)
                    .help("\(track.title)\n\(track.energy > 0 ? "Energy \(track.energy) of 10" : "Energy unknown") · \(track.key?.code ?? "No key")")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Energy of each track in the set: " + tracks.map { $0.energy > 0 ? "\($0.energy)" : "unknown" }.joined(separator: ", "))
    }
}

private struct SetRow: View {
    @Environment(AppModel.self) private var model
    let pinned: Bool
    let index: Int
    let track: Track
    let previous: Track?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .center, spacing: Space.md) {
                if pinned { Image(systemName: "pin.fill").foregroundStyle(Palette.accentText) }
                if !track.fileExists { Button("Relink") { model.relink(track) } }
                Text("\(index + 1)").foregroundStyle(.secondary).monospacedDigit().frame(width: Space.xxl, alignment: .trailing)
                Cover(track: track, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).font(.body.weight(.medium)).lineLimit(1)
                    if !track.artist.isEmpty { Text(track.artist).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                EnergyMeter(value: track.energy, key: track.key).frame(width: 72, alignment: .leading)
                KeyBadge(key: track.key, unsure: track.keyIsUnsure).frame(width: 104, alignment: .leading)
                Text(track.bpmValue.map { $0.formatted(.number.precision(.fractionLength(0...2))) } ?? "–")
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
        .padding(.leading, Space.xxl + Space.md + 36 + Space.md)
    }

    private func symbol(_ level: SetJoin.Level) -> String {
        switch level {
        case .smooth: "checkmark.circle"
        case .bold: "exclamationmark.circle"
        case .risky: "exclamationmark.triangle"
        case .unknown: "questionmark.circle"
        }
    }
}

/// Choose tracks from the Crate to add to the open set.
/// Picks tracks from the Crate for a set or a playlist.
struct AddTracksSheet: View {
    let button: String
    let add: ([Track]) -> Void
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
                    Cover(track: track, size: 36)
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
                Button(button) {
                    add(tracks.filter { chosen.contains($0.uuid) })
                    dismiss()
                }
                .mainAction()
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
            .padding(Space.lg)
        }
        .frame(width: 520, height: 520)
        .noInitialFocus()
    }
}

struct Generator: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 30
    @State private var bars = 16
    @State private var flow = SetFlow.rise
    @State private var genre = ""
    @State private var name = ""
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Generate a set").font(.title.bold())
            Text("Use available tracks with tempo, key and duration. Allow for overlapping phrases in 4/4.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.md) {
                GridRow { Text("Name"); TextField("New set", text: $name) }
                GridRow {
                    Text("Length")
                    Picker("Length", selection: $minutes) {
                        ForEach([15,30,45,60], id: \.self) { Text("\($0) min") }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                GridRow {
                    Text("Tempo")
                    Picker("Tempo", selection: $flow) {
                        ForEach(SetFlow.allCases, id: \.self) { Text($0.rawValue) }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                GridRow {
                    Text("Overlap")
                    Picker("Overlap", selection: $bars) {
                        ForEach([8,16,32], id: \.self) { Text("\($0) bars") }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                GridRow {
                    Text("Genre")
                    Picker("Genre", selection: $genre) {
                        Text("Any genre").tag("")
                        ForEach(Set(model.tracks.map(\.shownGenre)).sorted().filter { !$0.isEmpty }, id: \.self) { Text($0) }
                    }.labelsHidden()
                }
            }.disabled(busy)
            if !message.isEmpty { Text(message).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                Button(busy ? "Building…" : "Create Set") { generate() }.mainAction().disabled(busy).keyboardShortcut(.defaultAction)
            }
        }.padding(Space.xxl).frame(width: 464).interactiveDismissDisabled(busy)
    }

    private func generate() {
        let pool = model.tracks.filter { genre.isEmpty || genre == $0.shownGenre }.map(\.setItem)
        busy = true
        Task {
            let plan = await Task.detached(priority: .userInitiated) { [minutes, bars, flow] in
                SetPlanner.generate(pool.filter { FileManager.default.isReadableFile(atPath: $0.path) },
                                    minutes: minutes, bars: bars, flow: flow)
            }.value
            busy = false
            guard plan.count > 1 else { message = "Add at least two playable tracks with key, tempo and duration that fit the session."; return }
            let set = model.createSet(named: name.isEmpty ? "\(minutes) min · \(flow.rawValue)" : name)
            set.bars = bars
            set.trackIDs = plan.map(\.id)
            model.saveChanges()
            model.setStatus = "Approx. \(StatusText.duration(SetPlanner.playingTime(plan, bars: bars))) · target \(minutes) min"
            dismiss()
        }
    }
}
