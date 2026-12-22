import SwiftData
import SwiftUI
import SegueKit

extension AppModel {
    func openReview(_ track: Track) {
        do {
            try player.load(track, at: 0, autoPlay: false)
            sidebar = .review
        } catch { problem = "Couldn’t open this audio. \(error.localizedDescription)" }
    }
}

struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Track.title) private var tracks: [Track]
    @State private var note = ""
    @State private var query = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                HStack {
                    Text("Review audio").font(.largeTitle.bold())
                    Spacer()
                    Button("Import recording", systemImage: "plus") { model.chooseMusicToAdd() }
                }
                if let track = model.player.track { detail(track, player: model.player) }
                else {
                    Text("Import a recorded mix or choose a track below. Mark transitions and save listening notes in your Crate.")
                        .foregroundStyle(.secondary)
                }
                TextField("Find a recording or track", text: $query).textFieldStyle(.roundedBorder)
                ForEach(tracks.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
                    .sorted { $0.durationSeconds > $1.durationSeconds }.prefix(30), id: \.uuid) { t in
                    Button { model.openReview(t) } label: {
                        HStack {
                            Cover(title: t.title, size: 32)
                            Text(t.title).font(.headline)
                            Spacer()
                            Text(StatusText.duration(t.durationSeconds)).monospacedDigit().foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                        }.contentShape(.rect)
                    }.buttonStyle(.plain)
                }
            }.padding(Space.xxl).frame(maxWidth: 1040)
        }.frame(maxWidth: .infinity)
        .onChange(of: model.player.id) { note = "" }
        .gridArea("review", inset: 0)
    }

    private func detail(_ track: Track, player: Monitor) -> some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack {
                Cover(title: track.title, size: 48)
                Text(track.title).font(.title2.bold())
                Spacer()
                Button("Edit notes") { model.editingTrack = track }
                Button(player.playing ? "Pause" : "Listen", systemImage: player.playing ? "pause" : "play.fill") {
                    player.toggle()
                }.buttonStyle(.borderedProminent)
            }
            WaveStrip(player: player, height: 104)
            if let w = player.wave {
                HStack {
                    Text(String(format: "Peak %.1f dBFS     RMS %.1f dBFS", 20 * log10(max(0.00001, Double(w.peak))), 20 * log10(max(0.00001, w.rms))))
                    Spacer()
                    if !w.hotSpots.isEmpty {
                        Menu("Check full-scale peaks") {
                            ForEach(w.hotSpots, id: \.self) { t in
                                Button(StatusText.duration(Int(t))) { player.seek(max(0,t - 2)) }
                            }
                        }.fixedSize()
                    }
                }.font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack {
                Text(StatusText.duration(Int(player.time))).font(.body.monospacedDigit())
                TextField("Note at this point", text: $note).textFieldStyle(.roundedBorder)
                Button("Save mark", systemImage: "flag") {
                    let stamp = player.time
                    if !track.markers.contains(stamp) { track.markers.append(stamp); track.markers.sort() }
                    if !note.isEmpty {
                        track.notes += (track.notes.isEmpty ? "" : "\n") + "[\(StatusText.duration(Int(stamp)))] \(note)"
                    }
                    note = ""
                    model.saveChanges()
                }
            }
            if !track.markers.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(Array(track.markers.enumerated()), id: \.offset) { i, cue in
                            Button("Cue \(i + 1) · \(StatusText.duration(Int(cue)))") { player.seek(cue) }
                        }
                    }
                }
            }
            if !track.notes.isEmpty { Text(track.notes).textSelection(.enabled) }
        }.padding(Space.xl).surface().gridProbe("review-waveform", area: "review", edge: nil)
    }
}
