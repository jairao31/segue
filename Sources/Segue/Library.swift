import SwiftUI
import SwiftData
import SegueKit

enum Shelf: String, CaseIterable {
    case all = "All tracks", favourites = "Favourites", recent = "Last 7 days", unplayed = "Unplayed"
    case warm = "Warm up", peak = "Peak time", missing = "Missing files", incomplete = "Check BPM or key"
    case duplicates = "Exact copies", revisit = "Needs practice"

    var symbol: String? {
        switch self {
        case .all: nil
        case .favourites: "heart"
        case .recent: "clock"
        case .unplayed: "circle.dotted"
        case .warm: "sunrise"
        case .peak: "flame"
        case .missing: "questionmark.folder"
        case .incomplete: "ear"
        case .duplicates: "doc.on.doc"
        case .revisit: "repeat"
        }
    }

    func includes(_ t: Track, model: AppModel) -> Bool {
        switch self {
        case .all: true
        case .favourites: t.favourite
        case .recent: t.addedAt.timeIntervalSinceNow >= -604800
        case .unplayed: t.lastPlayed == nil
        case .warm: (1...4).contains(t.energy)
        case .peak: t.energy >= 8
        case .missing: !t.fileExists
        case .incomplete: t.key == nil || t.bpm == 0 || t.keyIsUnsure
        case .duplicates: model.duplicateIDs.contains(t.uuid)
        case .revisit: model.journal.revisit.contains(t.uuid)
        }
    }
}

enum MixMode: String, CaseIterable {
    case easy = "Easy mix", up = "Build energy", down = "Cool down", harmonic = "Key first", challenge = "Challenge"
    func order(_ found: [MixSuggestion], base: Track, tracks: [Track]) -> [MixSuggestion] {
        guard self != .easy else { return found }
        let byID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.uuid.uuidString, $0) })
        func rank(_ item: MixSuggestion) -> Int {
            guard let score = item.score, let t = byID[item.id] else { return -100 }
            switch self {
            case .easy: return score
            case .challenge: return item.tempoIsFar ? -1 : 100 - score
            case .harmonic: return score + (item.move == .sameKey ? 100 : 0)
            case .up, .down:
                let delta = base.energy > 0 && t.energy > 0 ? Double(t.energy - base.energy) : item.bpmDifference ?? 0
                return score + ((self == .up ? delta : -delta) > 0 ? 16 : 0)
            }
        }
        return found.sorted { rank($0) > rank($1) }
    }
}

extension AppModel {
    /// Writes down when tracks were played. The database saves it by itself a little later.
    func notePlayed() {
        let waiting = played
        played = [:]
        for (id, time) in waiting { track(id)?.lastPlayed = time }
    }

    func saveChanges() {
        notePlayed()
        refreshDecks()
        do { try context.save() } catch { problem = "Couldn’t save your changes. \(error.localizedDescription)" }
    }

    func showCrate(_ filter: Shelf = .all) {
        resetCrateFilter()
        shelf = filter
        sidebar = .crate
    }

    func preview(_ t: Track, at seconds: Double = 0) {
        do {
            try player.load(t, at: seconds)
            // A changed track makes the whole Crate load again, which stops the app for half a second.
            // So while the Crate is open, the time waits until its page closes or something else is saved.
            played[t.uuid] = .now
            if sidebar != .crate { notePlayed() }
        } catch { problem = "Can’t play \(t.title). Check its location and audio format. \(error.localizedDescription)" }
    }

    func relink(_ t: Track) {
        let panel = NSOpenPanel()
        panel.message = "Choose the matching audio file for \(t.title). Keeps notes, set positions and locked values."
        guard panel.runModal() == .OK, let file = panel.url else { return }
        let path = file.resolvingSymlinksInPath().path
        guard TrackTags.isAudio(path), !tracks.contains(where: { $0.uuid != t.uuid && $0.fileURL.resolvingSymlinksInPath().path == path })
        else { problem = "Choose an audio file that isn’t already in the Crate."; return }
        let id = t.uuid
        Task {
            guard let info = await readTags(of: [path]).first, info.durationSeconds > 0, let saved = track(id) else {
                problem = "Couldn’t read this track. The existing link is unchanged."
                return
            }
            if player.id == id { player.close() }
            saved.path = path
            saved.durationSeconds = info.durationSeconds
            saved.codec = info.codec
            saved.bitrate = info.bitrate
            saved.markers = saved.markers.filter { $0 < Double(info.durationSeconds) }
            if !saved.locked {
                saved.keyCode = info.key?.code ?? ""
                saved.keyConfidence = nil
                saved.bpm = info.bpm ?? 0
                saved.analysisState = 0
            }
            saveChanges()
            analysePending()
            await findMissing()
        }
    }

    func scanDuplicates() {
        guard !scanning else { return }
        scanning = true
        let files = tracks.map { ($0.uuid, $0.fileURL) }
        Task {
            duplicateIDs = await Task.detached(priority: .utility) {
                var matches = [String: [UUID]]()
                for (id, file) in files {
                    if let hash = try? Checksum.sha256Hex(of: file) { matches[hash, default: []].append(id) }
                }
                return Set(matches.values.filter { $0.count > 1 }.flatMap { $0 })
            }.value
            scanning = false
            showCrate(.duplicates)
            if duplicateIDs.isEmpty { showCrate(); problem = "No byte-for-byte copies found among readable files." }
        }
    }
}

struct TrackEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let track: Track
    @State private var title = ""
    @State private var artist = ""
    @State private var genre = ""
    @State private var collection = ""
    @State private var bpm = ""
    @State private var key = ""
    @State private var tags = ""
    @State private var notes = ""
    @State private var locked = false
    @State private var favourite = false
    @State private var energy = 0
    @State private var stars = 0
    private var tempo: Double? { Double(bpm.replacingOccurrences(of: ",", with: ".")) }
    private var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (bpm.isEmpty || (1...999).contains(tempo ?? 0)) &&
        (key.isEmpty || CamelotKey(key) != nil)
    }
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Track details") {
                    TextField("Title", text: $title)
                    TextField("Artist", text: $artist)
                    TextField("Genre", text: $genre)
                    TextField("Collection", text: $collection)
                    TextField("Tags", text: $tags, prompt: Text("Vocal, opener, sunset"))
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...5)
                    Toggle("Favourite", isOn: $favourite)
                    Steps(title: "Rating", value: $stars, range: 0...5) { $0 == 0 ? "Unrated" : String(repeating: "★", count: $0) }
                    Steps(title: "Energy", value: $energy, range: 0...10) { $0 == 0 ? "Unknown" : "\($0) / 10" }
                }
                Section("Mix information") {
                    TextField("BPM", text: $bpm)
                    TextField("Key", text: $key, prompt: Text("Am or 8A"))
                    Toggle("Protect tempo and key during analysis", isOn: $locked)
                    if let value = track.keyConfidence {
                        Text("Key confidence \(Int(value * 100)) / 100 · Check by ear").foregroundStyle(.secondary)
                    }
                    if !valid { Text("Check the title, tempo (1–999) and musical key.").foregroundStyle(.orange) }
                    Text([track.codec, track.bitrate > 0 ? "\(track.bitrate) kbps" : "", track.path].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).textSelection(.enabled)
                }
            }.formStyle(.grouped)
            HStack {
                Text("Changes stay in Segue.").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.mainAction().keyboardShortcut(.defaultAction).disabled(!valid)
            }.padding(Space.lg)
        }
        .frame(width: 500, height: 592)
        .noInitialFocus()
        .onAppear {
            title = track.title; artist = track.artist; genre = track.genre; tags = track.tags
            notes = track.notes; stars = track.stars; energy = track.energy; favourite = track.favourite
            collection = track.collection; locked = track.locked; key = track.keyCode
            bpm = track.bpmValue.map { String($0) } ?? ""
        }
    }

    private func save() {
        track.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        track.artist = artist; track.genre = genre; track.collection = collection; track.tags = tags
        track.stars = stars; track.energy = energy; track.notes = notes; track.favourite = favourite
        track.locked = locked
        let code = CamelotKey(key)?.code ?? ""
        // Typed values are kept: the next analysis must not undo them.
        if track.keyCode != code || track.bpm != (tempo ?? 0) { track.locked = true }
        if track.keyCode != code { track.keyConfidence = 1 }
        track.keyCode = code; track.bpm = tempo ?? 0
        track.analysisState = 1
        model.saveChanges()
        dismiss()
    }
}
