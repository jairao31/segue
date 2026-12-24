import SwiftData
import SwiftUI
import SegueKit

/// Playlists: the pairs that mix well with a note on each, and the user's own lists of tracks.
struct PlaylistsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Playlist.createdAt) private var playlists: [Playlist]
    @Query(sort: \GoodMix.createdAt, order: .reverse) private var mixes: [GoodMix]
    @State private var deleting: Playlist?
    @State private var addsTracks = false

    private var current: Playlist? { playlists.first { $0.uuid == model.playlistID } }

    var body: some View {
        HStack(spacing: 0) {
            lists.frame(width: 200).overlay(alignment: .trailing) { Divider() }
            VStack(spacing: 0) {
                if let current { playlist(current) } else { goodMixes }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar(removing: .title)
        .navigationTitle(current?.name ?? "Good Mixes")
        .sheet(isPresented: $addsTracks) {
            AddTracksSheet(button: "Add to Playlist") { tracks in if let current { model.add(tracks, to: current) } }
        }
        .alert("Delete \(deleting?.name ?? "this playlist")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete Playlist", role: .destructive) { if let deleting { model.delete(deleting) }; deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("The tracks stay in your Crate and your music files are not touched.")
        }
        .gridArea("playlists", inset: 0)
    }

    // MARK: The lists

    private var lists: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xs) {
                entry("Good Mixes", "hand.thumbsup", count: mixes.count, isOn: current == nil) { model.playlistID = nil }
                Text("Your playlists").eyebrow().foregroundStyle(.secondary)
                    .padding(.horizontal, Space.md).padding(.top, Space.lg).padding(.bottom, Space.xs)
                ForEach(playlists) { list in
                    entry(list.name, "music.note.list", count: list.trackIDs.count, isOn: current?.uuid == list.uuid) { model.playlistID = list.uuid }
                        .contextMenu {
                            Button("Rename…") { model.beginRename(list) }
                            Button("Make a Set") { model.makeSet(from: list) }.disabled(list.trackIDs.isEmpty)
                            Divider()
                            Button("Delete Playlist…") { deleting = list }
                        }
                }
                Button("New Playlist…", systemImage: "plus") { model.beginNewPlaylist() }
                    .buttonStyle(.plain).foregroundStyle(Palette.accentText)
                    .padding(.horizontal, Space.md).frame(height: 36)
                    .help("Make a new playlist (⇧⌘N)")
            }.padding(Space.md)
        }
    }

    private func entry(_ name: String, _ symbol: String, count: Int, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                Image(systemName: symbol).frame(width: 16)
                Text(name).fontWeight(.medium).lineLimit(1).help(name)
                Spacer(minLength: Space.xs)
                Text("\(count)").font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, Space.md).frame(height: 36)
            .foregroundStyle(isOn ? Palette.accentText : Color.primary)
            .background(isOn ? Palette.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: Space.sm))
            .contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Good Mixes

    @ViewBuilder private var goodMixes: some View {
        PageHeader(title: "Good Mixes", detail: "Songs that sound good together") {
            if model.removedMix != nil {
                Button("Undo Remove", systemImage: "arrow.uturn.backward") { model.undoRemoveMix() }
            }
        }.padding(Space.xxl).gridProbe("mixes-header", area: "playlists", edge: nil)
        if mixes.isEmpty {
            ContentUnavailableView {
                Label("No Good Mixes", systemImage: "hand.thumbsup")
            } description: {
                Text("When two songs mix well, pick one in the Crate and press Good With… to choose the other.")
            } actions: {
                Button("Open Crate") { model.showCrate() }
            }
        } else {
            let byID = Dictionary(model.tracks(mixes.flatMap { [$0.a, $0.b] }).map { ($0.uuid, $0) }) { first, _ in first }
            ScrollView {
                LazyVStack(spacing: Space.md) {
                    ForEach(mixes) { mix in
                        if let a = byID[mix.a], let b = byID[mix.b] { MixCard(mix: mix, a: a, b: b) }
                    }
                }.padding(.horizontal, Space.xxl).padding(.bottom, Space.xxl)
            }
        }
    }

    // MARK: One playlist

    @ViewBuilder private func playlist(_ list: Playlist) -> some View {
        let tracks = model.tracks(list.trackIDs)
        PageHeader(title: list.name, detail: "\(tracks.count) \(tracks.count == 1 ? "track" : "tracks")") {
            Button("Add Tracks…", systemImage: "plus") { addsTracks = true }
            Menu("More", systemImage: "ellipsis") {
                Button("Rename…") { model.beginRename(list) }
                Button("Make a Set") { model.makeSet(from: list) }.disabled(tracks.isEmpty)
                Divider()
                Button("Delete Playlist…") { deleting = list }
            }.labelStyle(.iconOnly).fixedSize().help("Rename, make a set, or delete")
        }.padding(Space.xxl).gridProbe("playlist-header", area: "playlists", edge: nil)
        if tracks.isEmpty {
            ContentUnavailableView {
                Label("Empty Playlist", systemImage: "music.note.list")
            } description: {
                Text("Add tracks here, or search the Crate and use Add to Playlist.")
            } actions: {
                Button("Add Tracks…") { addsTracks = true }
            }
        } else {
            PlaylistTracks(list: list, tracks: tracks).id(list.uuid)
        }
    }
}

private struct PlaylistTracks: View {
    @Environment(AppModel.self) private var model
    let list: Playlist
    let tracks: [Track]
    @State private var chosen = Set<UUID>()

    var body: some View {
        List(selection: $chosen) {
            ForEach(tracks, id: \.uuid) { track in
                HStack(spacing: Space.md) {
                    PlayCover(track: track)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title).fontWeight(.medium).help(track.title)
                        if !track.artist.isEmpty { Text(track.artist).font(.callout).foregroundStyle(.secondary) }
                    }.lineLimit(1)
                    Spacer(minLength: Space.sm)
                    KeyBadge(key: track.key, unsure: track.keyIsUnsure)
                    Text(track.bpmValue.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "–")
                        .monospacedDigit().frame(width: 48, alignment: .trailing)
                }.padding(.vertical, Space.xs).tag(track.uuid)
            }
            .onMove { from, to in
                // Move what is on screen, and keep any track that is not in the Crate now.
                var ids = tracks.map(\.uuid)
                ids.move(fromOffsets: from, toOffset: to)
                list.trackIDs = ids + list.trackIDs.filter { !ids.contains($0) }
                model.saveChanges()
            }
        }
        .listStyle(.inset).scrollContentBackground(.hidden)
        .padding(.horizontal, Space.sm)
        .contextMenu(forSelectionType: UUID.self) { ids in
            let picked = tracks.filter { ids.contains($0.uuid) }
            if picked.count == 1, let track = picked.first {
                Button("Play") { model.preview(track) }
                Button("Show in Crate") { model.showInCrate(track) }
                Button("Good With…") { model.beginGoodMix(with: track) }
            }
            if picked.count == 2 {
                Button("Practise Together") { model.coach(picked[0], picked[1]) }
                Button("Save as Good Mix") { model.saveGoodMix(picked[0], picked[1]) }
            }
            if !picked.isEmpty {
                PlaylistMenu(tracks: picked)
                Divider()
                Button("Remove from Playlist") { model.remove(ids, from: list) }
            }
        } primaryAction: { ids in
            if let track = tracks.first(where: { ids.contains($0.uuid) }) { model.preview(track) }
        }
        .onDeleteCommand { model.remove(chosen, from: list); chosen = [] }
    }
}

/// One Good Mix: both tracks, a note to write in place, and a way to play it again.
private struct MixCard: View {
    @Environment(AppModel.self) private var model
    @Bindable var mix: GoodMix
    let a: Track
    let b: Track

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            // Side by side when both fit, else one above the other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.md) {
                    side(a).frame(minWidth: 208)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityLabel("into")
                    side(b).frame(minWidth: 208)
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    side(a)
                    side(b)
                }
            }
            HStack(spacing: Space.sm) {
                TextField("Note", text: $mix.note, prompt: Text("Add a note, like where to start the blend"), axis: .vertical)
                    .textFieldStyle(.roundedBorder).labelsHidden().lineLimit(1...4)
                    .onChange(of: mix.note) { model.saveChanges() }
                Button("Practise") { model.coach(a, b) }.help("Put both tracks on the decks")
                Menu("More", systemImage: "ellipsis") {
                    PlaylistMenu(tracks: [a, b])
                    Button("Swap Order") { (mix.a, mix.b) = (mix.b, mix.a); model.saveChanges() }
                    Divider()
                    Button("Remove from Good Mixes") { model.remove(mix) }
                }.labelStyle(.iconOnly).fixedSize().help("Add both to a playlist, swap, or remove")
            }
        }.padding(Space.lg).surface()
    }

    private func side(_ track: Track) -> some View {
        HStack(spacing: Space.md) {
            PlayCover(track: track)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(track.title).fontWeight(.semibold).lineLimit(1).help(track.title)
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Space.sm) {
                    KeyBadge(key: track.key, unsure: track.keyIsUnsure)
                    if let bpm = track.bpmValue {
                        Text("\(bpm.formatted(.number.precision(.fractionLength(0...1)))) BPM").font(.callout).monospacedDigit().lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu { Button("Show in Crate") { model.showInCrate(track) } }
    }
}

/// A cover that plays its track.
private struct PlayCover: View {
    @Environment(AppModel.self) private var model
    let track: Track

    var body: some View {
        Button { model.preview(track) } label: { Cover(track: track, size: 40).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityLabel("Play \(track.title)").help("Play \(track.title)")
    }
}

/// Add to Playlist: every playlist, with a tick on those that hold the tracks, then New Playlist.
struct PlaylistMenu: View {
    @Environment(AppModel.self) private var environmentModel: AppModel?
    /// Handed in by Table rows, which can draw without an environment.
    var model: AppModel?
    let tracks: [Track]

    var body: some View {
        if let model = model ?? environmentModel {
            Menu("Add to Playlist", systemImage: "text.badge.plus") {
                ForEach(model.playlists) { list in
                    let holdsAll = tracks.allSatisfy { list.trackIDs.contains($0.uuid) }
                    Button { model.add(tracks, to: list) } label: {
                        if holdsAll { Label(list.name, systemImage: "checkmark") } else { Text(list.name) }
                    }.disabled(holdsAll)
                }
                if !model.playlists.isEmpty { Divider() }
                Button("New Playlist…") { model.beginNewPlaylist(with: tracks) }
            }
        }
    }
}

/// Saves two tracks as a Good Mix, or takes a mix without a note out again.
struct GoodMixButton: View {
    @Environment(AppModel.self) private var model
    @Query private var mixes: [GoodMix]
    let a: Track
    let b: Track
    var note = ""

    var body: some View {
        let saved = mixes.first { $0.joins(a.uuid, b.uuid) }
        Button("Good Mix", systemImage: saved == nil ? "hand.thumbsup" : "hand.thumbsup.fill") { model.toggleGoodMix(a, b, note: note) }
            .help(saved == nil ? "Save these two as a Good Mix" : saved!.note.isEmpty ? "Take these two out of Good Mixes" : "Show the note in Good Mixes")
            .accessibilityValue(saved == nil ? "Not saved" : "Saved")
    }
}

/// The window that names a playlist. It sits on the main view, so every page can open it.
struct PlaylistNamePrompt: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let naming = model.playlistNaming
        content.alert(naming?.renames != nil ? "Rename Playlist" : "New Playlist",
                      isPresented: Binding(get: { model.playlistNaming != nil }, set: { if !$0 { model.playlistNaming = nil } })) {
            TextField("Name", text: Binding(get: { model.playlistNaming?.name ?? "" }, set: { model.playlistNaming?.name = $0 }))
            Button(naming?.renames != nil ? "Rename" : "Create") { model.commitPlaylistName() }
            Button("Cancel", role: .cancel) { model.playlistNaming = nil }
        } message: {
            if let count = naming?.tracks.count, count > 0 {
                Text("Segue adds the \(count == 1 ? "track" : "\(count) tracks") to it.")
            }
        }
    }
}
