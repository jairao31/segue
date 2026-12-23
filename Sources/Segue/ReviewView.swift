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
                PageHeader(title: "Review", detail: "Listen back to a mix, mark the moments, and keep notes") {
                    Button("Import Recording", systemImage: "plus") { model.chooseMusicToAdd() }.help("Add a recorded mix (⇧⌘O)")
                }
                if let track = model.player.track { detail(track, player: model.player) }
                TextField("Find a recording or track", text: $query).textFieldStyle(.roundedBorder).controlSize(.large)
                let shown = tracks.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
                    .sorted { $0.durationSeconds > $1.durationSeconds }.prefix(30)
                if shown.isEmpty {
                    ContentUnavailableView(query.isEmpty ? "No Recordings" : "No Matches", systemImage: "waveform",
                                           description: Text(query.isEmpty ? "Import a recorded mix to listen back to it." : "Try another name."))
                } else {
                    VStack(spacing: 0) {
                        ForEach(shown, id: \.uuid) { t in
                            Button { model.openReview(t) } label: {
                                HStack(spacing: Space.md) {
                                    Cover(track: t, size: 36)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(t.title).fontWeight(.medium)
                                        if !t.artist.isEmpty { Text(t.artist).font(.callout).foregroundStyle(.secondary) }
                                    }.lineLimit(1)
                                    Spacer()
                                    if !t.markers.isEmpty { Label("\(t.markers.count)", systemImage: "flag").foregroundStyle(.secondary) }
                                    Text(StatusText.duration(t.durationSeconds)).monospacedDigit().foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }.padding(.horizontal, Space.md).padding(.vertical, Space.sm).hoverRow().contentShape(.rect)
                            }.buttonStyle(.plain)
                        }
                    }.padding(Space.sm).surface()
                }
            }.padding(Space.section).frame(maxWidth: 1080).gridArea("review", inset: 0)
        }.frame(maxWidth: .infinity)
        .toolbar(removing: .title)
        .onChange(of: model.player.id) { note = "" }
    }

    private func detail(_ track: Track, player: Monitor) -> some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack {
                Cover(track: track, size: 56)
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
