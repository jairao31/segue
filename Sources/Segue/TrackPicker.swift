import SwiftData
import SwiftUI
import SegueKit

enum DeckSide: String, Identifiable {
    case a = "Deck A", b = "Deck B"
    var id: String { rawValue }
}

extension AppModel {
    func beginGoodMix(with track: Track) { goodMixFor = track }
}

/// Chooses a track for one deck, or the partner of a Good Mix: what fits the other track comes first, then the rest of the Crate.
struct TrackPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Track.title) private var tracks: [Track]
    enum Job { case deck(DeckSide), goodMix(Track) }
    let job: Job
    @State private var note = ""
    @State private var query = ""
    @State private var chosen: UUID?
    /// Tracks that fit the other deck, best first.
    @State private var fits: [(id: UUID, reason: String)] = []

    private var partner: Track? {
        switch job {
        case .deck(let side): model.practicePair.flatMap { model.track(side == .a ? $0.1 : $0.0) }
        case .goodMix(let track): track
        }
    }
    private var heading: String {
        switch job {
        case .deck(let side): "Change \(side.rawValue)"
        case .goodMix(let track): "What mixes well with \(track.title)?"
        }
    }
    /// Tracks that are no choice: the ones on the decks, or this track and those saved with it already.
    private var taken: Set<UUID> {
        switch job {
        case .deck: Set([model.practicePair?.0, model.practicePair?.1].compactMap { $0 })
        case .goodMix(let track):
            Set(model.goodMixes.filter { $0.a == track.uuid || $0.b == track.uuid }.flatMap { [$0.a, $0.b] } + [track.uuid])
        }
    }

    var body: some View {
        let words = query.split(separator: " ").map(String.init)
        let taken = taken
        let shown = tracks.filter { track in
            !taken.contains(track.uuid) && words.allSatisfy { track.title.localizedStandardContains($0) || track.artist.localizedStandardContains($0) }
        }
        let byID = Dictionary(uniqueKeysWithValues: shown.map { ($0.uuid, $0) })
        let good = fits.compactMap { fit in byID[fit.id].map { ($0, fit.reason) } }.prefix(words.isEmpty ? 30 : 200)
        let goodIDs = Set(good.map(\.0.uuid))
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.md) {
                Text(heading).font(.title2.bold()).lineLimit(2)
                TextField("Search title or artist", text: $query).textFieldStyle(.roundedBorder).controlSize(.large)
            }.padding(Space.xl)
            Divider()
            List(selection: $chosen) {
                if !good.isEmpty {
                    Section("Fits \(partner?.title ?? "the other deck")") {
                        ForEach(good, id: \.0.uuid) { row($0.0, $0.1) }
                    }
                }
                Section(good.isEmpty ? "Your Crate" : "Everything else") {
                    ForEach(shown.filter { !goodIDs.contains($0.uuid) }, id: \.uuid) { row($0, $0.artist) }
                }
            }
            .contextMenu(forSelectionType: UUID.self) { _ in } primaryAction: { ids in use(ids.first) }
            .overlay { if shown.isEmpty { ContentUnavailableView.search(text: query) } }
            Divider()
            HStack(spacing: Space.md) {
                if case .goodMix = job {
                    TextField("Note", text: $note, prompt: Text("Note, like where to start the blend"))
                        .textFieldStyle(.roundedBorder).labelsHidden()
                } else { Spacer() }
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(button) { use(chosen) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(chosen == nil)
            }.padding(Space.lg)
        }
        .frame(width: 560, height: 600)
        .noInitialFocus()
        .onAppear {
            guard let partner else { return }
            fits = model.suggestions(for: partner, includeAdvanced: false).filter { !$0.tempoIsFar }.compactMap { item in
                UUID(uuidString: item.id).map { ($0, item.move.reason.prefix(1).uppercased() + item.move.reason.dropFirst()) }
            }
        }
    }

    private func row(_ track: Track, _ detail: String) -> some View {
        HStack(spacing: Space.md) {
            Cover(track: track, size: 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer()
            KeyBadge(key: track.key, unsure: track.keyIsUnsure)
            Text(track.bpmValue.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "–")
                .monospacedDigit().frame(width: 48, alignment: .trailing)
        }.padding(.vertical, Space.xs).tag(track.uuid)
    }

    private var button: String {
        switch job {
        case .deck(let side): "Use on \(side.rawValue)"
        case .goodMix: "Save Good Mix"
        }
    }

    private func use(_ id: UUID?) {
        guard let id, let track = model.track(id) else { return }
        switch job {
        case .deck(let side): if let partner { side == .a ? model.coach(track, partner) : model.coach(partner, track) }
        case .goodMix(let first): model.saveGoodMix(first, track, note: note)
        }
        dismiss()
    }
}

/// Changes genre, tags, energy, and rating for every selected track at once.
struct BatchEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var genre = ""
    @State private var collection = ""
    @State private var tags = ""
    @State private var energy: Int?
    @State private var stars: Int?
    @State private var favourite: Bool?

    var body: some View {
        let targets = model.tracksToEdit
        let unchanged = genre.isEmpty && collection.isEmpty && tags.isEmpty && energy == nil && stars == nil && favourite == nil
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Genre", text: $genre, prompt: Text("No change"))
                    TextField("Collection", text: $collection, prompt: Text("No change"))
                    TextField("Add tags", text: $tags, prompt: Text("Vocal, opener, sunset"))
                    Picker("Energy", selection: $energy) {
                        Text("No change").tag(Int?.none)
                        ForEach(1...10, id: \.self) { Text("\($0)").tag(Optional($0)) }
                    }
                    Picker("Rating", selection: $stars) {
                        Text("No change").tag(Int?.none)
                        Text("Unrated").tag(Optional(0))
                        ForEach(1...5, id: \.self) { Text(String(repeating: "★", count: $0)).tag(Optional($0)) }
                    }
                    Picker("Favourite", selection: $favourite) {
                        Text("No change").tag(Bool?.none)
                        Text("Yes").tag(Optional(true))
                        Text("No").tag(Optional(false))
                    }
                } header: {
                    Text("Edit \(targets.count) Tracks")
                } footer: {
                    Text("Fields you leave alone stay as they are. Tags are added to the ones each track has.").foregroundStyle(.secondary)
                }
            }.formStyle(.grouped).fitsContent()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Change \(targets.count) Tracks") {
                    func text(_ value: String) -> String? {
                        let value = value.trimmingCharacters(in: .whitespaces)
                        return value.isEmpty ? nil : value
                    }
                    model.apply(TrackChanges(genre: text(genre), collection: text(collection), addTags: tags, energy: energy, stars: stars, favourite: favourite), to: targets)
                    dismiss()
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(unchanged || targets.isEmpty)
            }.padding(Space.lg)
        }
        .frame(width: 460)
        .noInitialFocus()
    }
}

/// The songs of a DJ set, each with the recording Segue found for it.
struct SetFinderSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var finder = model.setFinder
        let count = finder.chosen.count
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Songs in this set").font(.title2.bold())
                Text(finder.title).foregroundStyle(.secondary).lineLimit(1)
                if finder.isSearching {
                    ProgressView(value: Double(finder.searched), total: Double(max(1, finder.rows.count))) {
                        Text("Looking for song \(min(finder.rows.count, finder.searched + 1)) of \(finder.rows.count) on YouTube").font(.callout).monospacedDigit()
                    }.padding(.top, Space.xs)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(Space.xl)
            Divider()
            List($finder.rows) { $row in SetSongRow(row: $row).listRowSeparator(.hidden) }.listStyle(.inset)
            Divider()
            HStack(spacing: Space.md) {
                Button(count == 0 ? "Select All" : "Select None") { finder.setAll(count == 0) }
                    .disabled(!finder.rows.contains { if case .found = $0.match { true } else { false } })
                Text("Check the matches: Segue picks them by name and length.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(count == 1 ? "Download 1 Song" : "Download \(count) Songs") { model.downloadSetSongs() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(count == 0)
            }.padding(Space.lg)
        }
        .frame(width: 720, height: 600)
        .noInitialFocus()
        .onDisappear { finder.stop() }
    }
}

private struct SetSongRow: View {
    @Binding var row: SetFinder.Row

    private var found: PlaylistEntry? { if case .found(let entry) = row.match { entry } else { nil } }

    var body: some View {
        HStack(spacing: Space.md) {
            Toggle("Download \(row.song.title)", isOn: $row.chosen).labelsHidden().toggleStyle(.checkbox).disabled(found == nil)
            Text(row.song.start.map(StatusText.duration) ?? "\(row.song.id + 1)")
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
            Thumbnail(url: found?.thumbnail, square: true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(row.song.isUnknown ? "Unnamed song" : row.song.title).fontWeight(.medium)
                    .foregroundStyle(row.song.isUnknown ? .secondary : .primary)
                if !row.song.isUnknown, !row.song.artist.isEmpty { Text(row.song.artist).font(.callout).foregroundStyle(.secondary) }
            }.lineLimit(1)
            Spacer(minLength: Space.lg)
            status.font(.callout).foregroundStyle(.secondary).frame(maxWidth: 240, alignment: .trailing)
        }
        .padding(.vertical, Space.xs)
        .contentShape(.rect)
        .onTapGesture { if found != nil { row.chosen.toggle() } }
    }

    @ViewBuilder private var status: some View {
        switch row.match {
        case .waiting: Text("Waiting")
        case .searching: ProgressView().controlSize(.small)
        case .owned: Label("In your Crate", systemImage: "checkmark.circle")
        case .missing: Text(row.song.isUnknown ? "The DJ did not name it" : "No match found")
        case .found(let entry):
            VStack(alignment: .trailing, spacing: Space.xs) {
                Text(entry.title).lineLimit(1).truncationMode(.middle).help(entry.title)
                Text([entry.channel, entry.durationSeconds.map(StatusText.duration)].compactMap { $0 }.joined(separator: " · ")).lineLimit(1)
            }
        }
    }
}
