import SwiftData
import SwiftUI
import SegueKit

/// The Crate: every track with its key and tempo, filters, and the Mix Finder beside it.
struct CrateView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Track.title) private var tracks: [Track]
    @State private var sortOrder = [KeyPathComparator(\Track.title)]

    private var rows: [Track] {
        var found = tracks
        // Reading every track takes time in a large Crate, so each step runs only when it has something to do.
        if model.crateFilter.isActive || model.wheelKey != nil {
            let ids = Set(model.visibleEntries(tracks).map(\.id))
            found = found.filter { ids.contains($0.uuid.uuidString) }
        }
        if model.shelf != .all { found = found.filter { model.shelf.includes($0, model: model) } }
        if !model.collection.isEmpty { found = found.filter { $0.collection == model.collection } }
        if model.crateFolder != nil { found = found.filter(model.isInCrateFolder) }
        // The query already sorts by title.
        return sortOrder == [KeyPathComparator(\Track.title)] ? found : found.sorted(using: sortOrder)
    }

    private var filterID: [AnyHashable] {
        let filter = model.crateFilter
        return [filter.search, filter.minBPM, filter.maxBPM, model.wheelKey, model.shelf, model.collection, model.crateFolder, model.crateEdition, sortOrder]
    }

    @State private var searchText = ""
    /// The field shows the search that was set. Until then its empty text must not clear it.
    @State private var hasSearchText = false
    @State private var multi = Set<PersistentIdentifier>()
    @SceneStorage("crate.columns") private var columns = TableColumnCustomization<Track>()
    /// The preview column needs a wide list. Without it, a flag beside the title says that a song has cues.
    @State private var hasPreviewRoom = true
    /// With the preview in a list that is only just wide enough, the names need the room of the Time column.
    @State private var hasTimeRoom = true
    private static let previewRoom: CGFloat = 640, everyColumn: CGFloat = 780
    private var selection: Binding<Set<PersistentIdentifier>> {
        Binding(get: {
            if let id = model.selectedTrack?.persistentModelID { return [id] }
            return multi
        }, set: { ids in
            multi = ids.count > 1 ? ids : []
            model.crateMulti = ids.count > 1 ? Set(tracks.filter { ids.contains($0.persistentModelID) }.map(\.uuid)) : []
            model.crateSelection = ids.count == 1 ? tracks.first { $0.persistentModelID == ids.first }?.uuid : nil
        })
    }

    static let mixFinderWidth = Space.margin * 20

    var body: some View {
        @Bindable var model = model
        let shown = rows
        // What plays after a song follows the list on screen.
        let _ = model.crateList.tracks = shown
        let hasMixFinder = model.showsMixFinder && !model.lacksMixFinderRoom
        HStack(spacing: 0) {
            VStack(spacing: 0) {
            MissingBar()
            MovedBar()
            if tracks.isEmpty {
                ContentUnavailableView {
                    Label("No Tracks", systemImage: "music.note.list")
                } description: {
                    Text("Add music files or a folder. Segue works out each track's key and BPM.")
                } actions: {
                    Button("Add Music…") { model.chooseMusicToAdd() }
                    Button("Watch a Folder…") { model.showsWatchedFolders = true }
                }
            } else {
                VStack(spacing: 0) {
                    ScrollView(.horizontal) {
                        HStack(spacing: Space.sm) {
                            ForEach(Shelf.allCases, id: \.self) { shelf in
                                Chip(title: shelf.rawValue, symbol: shelf.symbol, isOn: model.shelf == shelf) { model.shelf = shelf }
                            }
                        }.padding(.horizontal, Space.margin)
                    }.scrollIndicators(.never).padding(.top, Space.md)
                    filterBar
                        .padding(.horizontal, Space.margin)
                        .padding(.vertical, Space.md)
                        .gridProbe("filter-bar", area: "crate", edge: nil)
                    Divider()
                    HStack(spacing: 0) {
                        if model.hasFolderColumn { FolderColumn(tracks: tracks) }
                        table(shown)
                            .task(id: model.crateReveal) {
                                guard let id = model.crateReveal, let row = shown.firstIndex(where: { $0.uuid == id }) else { return }
                                // The table can still be building its rows, so look at the result and try again.
                                for _ in 0..<20 {
                                    try? await Task.sleep(for: .milliseconds(50))
                                    guard !Task.isCancelled else { return }
                                    if NSApp.pageTable?.center(row: row) == true { break }
                                }
                                model.crateReveal = nil
                            }
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                                hasPreviewRoom = width >= Self.previewRoom
                                hasTimeRoom = width < Self.previewRoom || width >= Self.everyColumn
                                Task {
                                    // The table gets its new size a moment later.
                                    for _ in 0..<4 {
                                        NSApp.pageTable?.fitFirstColumn()
                                        try? await Task.sleep(for: .milliseconds(50))
                                    }
                                }
                            }
                            // A new filter or sort order makes a new table. Without this the old one slides every row in or out
                            // around the selected track, and with a thousand songs that never ends.
                            .id(filterID)
                    }
                }
            }
        }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: Bool.self) { $0.size.width < FolderColumn.width + FolderColumn.listWidth } action: { model.lacksFolderRoom = $0 }
            if hasMixFinder {
                MixFinderPanel()
                    .frame(width: Self.mixFinderWidth)
                    .background { Light.side.overlay(alignment: .leading) { Light.line.frame(width: 1) }.ignoresSafeArea() }
            }
        }
        // Search after a short pause in the typing, not on every letter. Clearing the field works at once.
        .task(id: searchText) {
            guard hasSearchText, searchText != model.crateFilter.search else { return }
            if !searchText.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            model.crateFilter.search = searchText
        }
        .onChange(of: model.crateFilter.search, initial: true) { old, new in
            searchText = new
            hasSearchText = true
            // Back in the full list, show where the selected track is.
            if new.isEmpty, !old.isEmpty { model.crateReveal = model.crateSelection }
        }
        .topBar {
            BarTitle(title: "Crate", detail: subtitle(shown: shown.count)).frame(minWidth: 56, alignment: .leading)
            Spacer(minLength: Space.sm)
            buttons
            // Over the Mix Finder, the field lines up with the panel's edges.
            SearchField(prompt: "Title, artist, genre or tag", text: $searchText, focusRequest: model.crateSearchRequest)
                .frame(minWidth: 120, idealWidth: hasMixFinder ? Self.mixFinderWidth - Space.xxl : 240, maxWidth: hasMixFinder ? Self.mixFinderWidth - Space.xxl : 240)
                .padding(.leading, hasMixFinder ? Space.lg : 0).padding(.trailing, Space.lg - Space.margin)
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.addMusic(urls) }
            return !urls.isEmpty
        }
        .sheet(isPresented: $model.showsTidy) { TidySheet().sheetLook() }
        .ask("Clear the Crate?", isPresented: $model.asksToClearCrate,
             message: "This removes tracks outside saved sets, including their notes and cues. Tracks in sets, playlists and Good Mixes stay, and so do all music files.\(model.watched == nil ? "" : " Segue stops watching your folders.")",
             actions: [AskAction(title: "Clear Crate", kind: .destructive) { model.clearCrate() }, .cancel()])
        .ask("Remove \(model.missing.removable.count.formatted()) Missing \(model.missing.removable.count == 1 ? "Song" : "Songs")?", isPresented: $model.asksToRemoveMissing,
             message: "Their files are gone from your Mac. This takes them out of the Crate with their notes and cues. You can undo it.\(model.missing.kept == 0 ? "" : " \(model.missing.kept) more in playlists, sets or Good Mixes stay.")",
             actions: [AskAction(title: "Remove", kind: .destructive) { Task { await model.removeMissing() } }, .cancel()])
        // Files can go away outside the watched folders too. Test data has no files to look for.
        .task { if !Store.isOverridden { await model.folderCheck?.value; await model.findMissing() } }
        .navigationTitle("Crate")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gridArea("crate", inset: 0)
    }

    private var buttons: some View {
        HStack(spacing: Space.sm) {
            Button("Export", systemImage: "square.and.arrow.up") { model.beginRekordboxExport(fromList: true) }
                .labelStyle(WordsWithRoom(hasRoom: !model.isNarrow)).disabled(tracks.isEmpty)
                .help("Export songs with their hot cues to rekordbox: a folder, a playlist or the whole Crate (⌥⌘X)")
            Button("Add Music", systemImage: "plus") { model.chooseMusicToAdd() }
                .help("Add music files or a folder to the Crate (⇧⌘O)")
            Menu {
                Toggle("Play Next Song", systemImage: "text.line.first.and.arrowtriangle.forward", isOn: Bindable(model).playsNext)
                Button(model.showsCrateFolders ? "Hide Folders" : "Show Folders", systemImage: "sidebar.squares.left") { model.showsCrateFolders.toggle() }
                    .disabled(model.lacksFolderRoom || model.crateFolders.isEmpty)
                Divider()
                Button("New Folder…", systemImage: "folder.badge.plus") { model.askForNewFolder() }
                Button("Watched Folders…", systemImage: "folder.badge.gearshape") { model.showsWatchedFolders = true }
                Button("Check for New Songs", systemImage: "arrow.clockwise") { Task { await model.checkFoldersNow() } }
                Divider()
                Button("Tidy Crate…", systemImage: "wand.and.stars") { model.showsTidy = true }.disabled(tracks.isEmpty)
                Button(model.scanning ? "Looking for Copies…" : "Find Exact Copies", systemImage: "doc.on.doc") { model.scanDuplicates() }.disabled(model.scanning || tracks.isEmpty)
                Button("Remove Missing Songs…", systemImage: "questionmark.folder") { Task { await model.askToRemoveMissing() } }.disabled(tracks.isEmpty)
                Button("Analyse All Tracks Again", systemImage: "waveform.badge.magnifyingglass") { model.analyseAllAgain() }.disabled(tracks.isEmpty)
                Divider()
                Button("Clear Crate…", systemImage: "trash") { model.asksToClearCrate = true }.disabled(tracks.isEmpty)
            } label: { Image(systemName: "ellipsis") }
                .menuIndicator(.hidden).accessibilityLabel("More")
                .help("Watch folders, tidy, find copies or missing songs, analyse again, or clear the Crate")
            Button("Practice Pair", systemImage: "dice") { model.pickPracticePair() }
                .help("Pick two tracks that are easy to practise on (⇧⌘P)")
            Button("Mix Finder", systemImage: "sidebar.right") { model.showsMixFinder.toggle() }
                .disabled(model.lacksMixFinderRoom)
                .help(model.lacksMixFinderRoom ? "Make the window wider to see the Mix Finder" : "Show or hide the Mix Finder (⌃⌘I)")
        }.labelStyle(.iconOnly).controlSize(.large).fixedSize()
    }

    /// The track count, then what Segue is doing. Here it never pushes the buttons around.
    private func subtitle(shown: Int) -> String {
        let count = tracks.isEmpty ? nil : model.crateMulti.count > 1 ? "\(model.crateMulti.count) selected"
            : shown == tracks.count ? "\(tracks.count.formatted()) tracks" : "\(shown.formatted()) of \(tracks.count.formatted()) tracks"
        return [count, model.crateStatus ?? model.crateNotice].compactMap { $0 }.joined(separator: " · ")
    }

    private var filterBar: some View {
        // In a small window, Reset Filters is only its icon, and filters set somewhere else get a row of their own.
        ViewThatFits(in: .horizontal) {
            filters(hasActive: true).labelStyle(.titleOnly)
            filters(hasActive: true).labelStyle(.iconOnly)
            VStack(alignment: .leading, spacing: Space.sm) {
                filters(hasActive: false).labelStyle(.iconOnly)
                activeFilters
            }
        }
    }

    @ViewBuilder private var activeFilters: some View {
        if model.wheelKey != nil || !model.collection.isEmpty {
            HStack(spacing: Space.md) {
                if let key = model.wheelKey {
                    activeFilter("\(key.code) and neighbours", help: "Stop filtering by this key") { model.wheelKey = nil }
                }
                if !model.collection.isEmpty {
                    activeFilter(model.collection, help: "Showing only “\(model.collection)”. Click to show every track.") { model.collection = "" }
                }
            }.fixedSize()
        }
    }

    private func filters(hasActive: Bool) -> some View {
        @Bindable var model = model
        return HStack(spacing: Space.md) {
            if !model.hasFolderColumn {
                PillPicker(title: "Folder", selection: $model.crateFolder,
                           options: [(nil, "All folders")] + model.crateFolders.map { ($0, $0.isEmpty ? "Songs not in a subfolder" : $0) },
                           showsTitle: false, maxNameWidth: 180,
                           more: (model.watched == nil ? [] : [("New Folder…", { model.askForNewFolder() })]) + [("Watched Folders…", { model.showsWatchedFolders = true })])
                    .help(model.crateFolder ?? "Show one of your watched folders")
            }
            Text("BPM").foregroundStyle(.secondary).fixedSize()
            TextField("Min", value: $model.crateFilter.minBPM, format: .number)
                .wellField()
                .frame(width: 64)
                .accessibilityLabel("Lowest BPM")
            Text("to").foregroundStyle(.secondary).fixedSize()
            TextField("Max", value: $model.crateFilter.maxBPM, format: .number)
                .wellField()
                .frame(width: 64)
                .accessibilityLabel("Highest BPM")
            if hasActive { activeFilters }
            Spacer(minLength: 0)
            Button("Reset Filters", systemImage: "arrow.counterclockwise") { model.resetCrateFilter() }.fixedSize()
                .disabled(!model.crateFilter.isActive && model.wheelKey == nil && model.shelf == .all && model.collection.isEmpty && model.crateFolder == nil)
                .help("Clear every filter")
        }
    }

    /// A filter that was set somewhere else. Clicking it takes it away.
    private func activeFilter(_ name: String, help: String, clear: @escaping () -> Void) -> some View {
        Button(action: clear) {
            HStack(spacing: Space.sm) {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                Text(name).lineLimit(1).frame(maxWidth: 180, alignment: .leading)
            }
        }.help(help)
    }

    private func table(_ shown: [Track]) -> some View {
        Table(of: Track.self, selection: selection, sortOrder: $sortOrder, columnCustomization: $columns) {
            TableColumn("Title", value: \.title) { track in
                TitleCell(model: model, track: track, showsFlag: !hasPreviewRoom, isTight: !hasTimeRoom)
            }
            .width(min: 160, ideal: 360).customizationID("title").disabledCustomizationBehavior(.visibility)
            if hasPreviewRoom {
                TableColumn("Hot Cues") { track in
                    CuePreview(wave: track.smallWave, cues: track.cues.cues, seconds: track.durationSeconds, key: track.key).equatable()
                }
                .width(hasTimeRoom ? 196 : 140).customizationID("cues") // One width, so that all other room goes to the names.
            }
            // The artist is under the title. This column is for sorting: right-click the header to show it.
            TableColumn("Artist", value: \.artist) { track in
                Text(track.artist).lineLimit(1).foregroundStyle(.secondary)
            }
            .customizationID("artist").defaultVisibility(.hidden)
            TableColumn("Key") { track in
                if model.analysingIDs.contains(track.uuid) && track.key == nil {
                    Text("Analysing…").foregroundStyle(.secondary)
                } else {
                    KeyBadge(key: track.key, unsure: track.keyIsUnsure)
                }
            }
            .width(min: 100, ideal: 104, max: 108).customizationID("key")
            TableColumn("BPM", value: \.bpm) { track in
                Text(track.bpmValue.map { $0.formatted(.number.precision(.fractionLength(0...2))) }
                     ?? (model.analysingIDs.contains(track.uuid) ? "…" : "–"))
                    .monospacedDigit()
            }
            .width(min: 52, ideal: 52, max: 56).customizationID("bpm")
            TableColumn("Energy", value: \.energy) { EnergyMeter(value: $0.energy, key: $0.key) }
                .width(min: 48, ideal: 48, max: 52).customizationID("energy")
            if hasTimeRoom {
                TableColumn("Time", value: \.durationSeconds) { track in
                    Text(Duration.seconds(track.durationSeconds).formatted(.time(pattern: .minuteSecond)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 44, ideal: 44, max: 48).customizationID("time")
            }
        } rows: {
            // Onto a folder beside the list, to move the file there.
            ForEach(shown) { TableRow($0).draggable(DraggedSong(id: $0.uuid)) }
        }
        .contextMenu(forSelectionType: PersistentIdentifier.self) { ids in
            let chosen = shown.filter { ids.contains($0.persistentModelID) }
            if chosen.count > 1 {
                Button("Edit \(chosen.count) Tracks…") { model.crateMulti = Set(chosen.map(\.uuid)); model.showsBatchEditor = true }
                Button("Export to rekordbox…") { model.crateMulti = Set(chosen.map(\.uuid)); model.beginRekordboxExport() }
                Button("Favourite \(chosen.count) tracks") {
                    for track in chosen { track.favourite = true }
                    model.saveChanges()
                }
                if chosen.count == 2 {
                    Button("Practise together") { model.coach(chosen[0], chosen[1]) }
                    Button("Save as Good Mix") { model.saveGoodMix(chosen[0], chosen[1]) }
                }
                MoveToFolderMenu(model: model, tracks: chosen)
                PlaylistMenu(model: model, tracks: chosen)
                Menu("Add \(chosen.count) tracks to set") {
                    ForEach(model.sets) { set in
                        Button(set.name) { model.currentSetID = set.uuid; model.addToCurrentSet(chosen) }
                    }
                    Button("New set") {
                        model.createSet(named: "Set \(model.sets.count + 1)")
                        model.addToCurrentSet(chosen)
                    }
                }
            } else if let track = chosen.first {
                Button("Play") { model.preview(track) }
                Button("Put on Deck A") { model.load(track, on: .a) }
                Button("Put on Deck B") { model.load(track, on: .b) }
                Button("Edit Track…") { model.editingTrack = track }
                Button(track.favourite ? "Unfavourite" : "Favourite") { track.favourite.toggle(); model.saveChanges() }
                Button("Relink or Replace File…") { model.relink(track) }
                Button("Show Folder of Song") { model.openFolder(of: track) }.disabled(model.crateFolder(of: track) == nil)
                Button("Show in Finder") { model.revealTrack(track) }
                    .disabled(!track.fileExists)
                Button("Good With…") { model.beginGoodMix(with: track) }
                Button("More Like This") { model.moreLike(track) }
                MoveToFolderMenu(model: model, tracks: [track])
                PlaylistMenu(model: model, tracks: [track])
                Menu("Add to Set") {
                    ForEach(model.sets) { set in
                        Button(set.name) { model.currentSetID = set.uuid; model.addToCurrentSet([track]) }
                    }
                    if !model.sets.isEmpty { Divider() }
                    Button("New Set with This Track") {
                        model.createSet(named: "Set \(model.sets.count + 1)")
                        model.addToCurrentSet([track])
                    }
                }
                Button("Export to rekordbox…") { model.crateMulti = []; model.crateSelection = track.uuid; model.beginRekordboxExport() }
                Button("Analyse Again") { model.analyseAgain(track) }
                    .disabled(!track.fileExists || track.locked)
                Divider()
                Button("Remove from Crate") { model.removeFromCrate(track) }
            }
        }
        .onChange(of: model.crateSelection) { if model.crateSelection != nil { multi = []; model.crateMulti = [] } }
        .onDisappear { multi = []; model.crateMulti = [] }
        .scrollContentBackground(.hidden)
        .alternatingRowBackgrounds(.disabled)
        .overlay {
            if shown.isEmpty {
                if model.shelf == .ownCues, !tracks.contains(where: \.hasOwnCues) {
                    ContentUnavailableView("No Cues of Yours Yet", systemImage: "flag", description: Text("Select a song, open Hot Cues beside the list, and press a pad. Songs with a cue you set, moved or named show here."))
                } else if model.shelf == .today, !tracks.contains(where: { Shelf.today.includes($0, model: model) }) {
                    ContentUnavailableView("Nothing Added Today", systemImage: "calendar", description: Text("Songs you download or add today show here."))
                } else {
                    ContentUnavailableView("No Matches", systemImage: "line.3.horizontal.decrease.circle",
                                           description: Text("No track fits these filters. Press Reset Filters to see them all."))
                }
            }
        }
    }
}

/// The word beside the icon while the bar has room for it.
private struct WordsWithRoom: LabelStyle {
    let hasRoom: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.sm) { configuration.icon; if hasRoom { configuration.title } }
    }
}

/// The whole song in one row of the list, with the letters of its cues. Outlined ones are Segue's, filled ones the person's own.
struct CuePreview: View, Equatable {
    let wave: Data?
    let cues: [HotCue]
    let seconds: Int
    let key: CamelotKey?

    var body: some View {
        Canvas { ctx, size in
            let top: CGFloat = 14, middle = top + (size.height - top) / 2
            WaveDrawing.bands(ctx, from: 0, to: size.width, middle: middle, reach: (size.height - top) / 2, key: key) { x in
                wave.map { SmallWave.bands($0, from: x / size.width, to: (x + 3) / size.width) } ?? .zero
            }
            for cue in cues { WaveDrawing.flag(ctx, cue, at: cue.time / Double(max(1, seconds)) * size.width, height: size.height, key: key, side: 14) }
        }
        .frame(height: 36)
        .help(cues.isEmpty ? "No hot cues yet" : cues.map { "\($0.letter) \($0.name) \(StatusText.duration(Int($0.time)))" }.joined(separator: "\n"))
        .accessibilityElement().accessibilityLabel("Hot cues")
        .accessibilityValue(cues.isEmpty ? "None" : "\(cues.count), \(cues.count(where: \.isMine)) set by you")
    }
}

/// Cover, title, and artist. The cover turns into a play button under the pointer.
private struct TitleCell: View {
    // Handed in, not read from the environment: a recycled Table row can draw without one, and that crashes.
    let model: AppModel
    let track: Track
    /// The list is too narrow for the preview column, so a flag says that the song has cues of the person.
    let showsFlag: Bool
    let isTight: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Space.md) {
            Button { model.preview(track) } label: {
                Cover(track: track, size: 36).overlay {
                    if hovering || isPlaying {
                        Image(systemName: hovering ? "play.fill" : "waveform").foregroundStyle(.white).frame(width: 36, height: 36)
                            .background(.black.opacity(0.5), in: .rect(cornerRadius: Space.sm))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let deck {
                        Text(deck == .a ? "A" : "B").font(.caption2.bold()).foregroundStyle(StudioStyle.ink)
                            .frame(width: 16, height: 16).gel(Circle(), tint: CamelotColor.tint(track.key)).offset(x: Space.xs, y: Space.xs) // grid: ok a badge on the cover's corner
                            .accessibilityLabel("On Deck \(deck == .a ? "A" : "B")")
                    }
                }
                .contentShape(.rect)
            }.buttonStyle(.plain).accessibilityLabel("Play \(track.title)")
            HStack(spacing: Space.md) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).fontWeight(isPlaying ? .bold : .medium).foregroundStyle(isPlaying ? Palette.accentText : .primary).help(track.title)
                        .accessibilityValue(isPlaying ? "In the player" : "")
                    HStack(spacing: Space.sm) {
                        if !track.artist.isEmpty { Text(track.artist) }
                        if track.stars > 0 { Text(String(repeating: "★", count: track.stars)).accessibilityLabel("\(track.stars) stars") }
                    }.font(.callout).foregroundStyle(.secondary)
                }.lineLimit(1)
                Spacer(minLength: 0)
                if showsFlag, track.hasOwnCues { Image(systemName: "flag.fill").foregroundStyle(CamelotColor.bar(track.key)).help("Has hot cues you set").accessibilityLabel("Your cues") }
                if track.favourite { Image(systemName: "heart.fill").foregroundStyle(Palette.accentText).accessibilityLabel("Favourite") }
            }
            .overlay(alignment: .trailing) { if hovering { deckButtons } }
            // In a small window the name needs the space, so the icon waits for the pointer.
            if !(model.isNarrow || isTight) || hovering {
                LikeButton(title: track.title, look: .bare) { model.moreLike(track) }
            }
        }
        .padding(.vertical, Space.xs)
        .onHover { hovering = $0 }
    }

    private var isPlaying: Bool { model.player.id == track.uuid }

    private var deck: DeckSide? {
        guard let pair = model.practicePair else { return nil }
        return pair.0 == track.uuid ? .a : pair.1 == track.uuid ? .b : nil
    }

    /// Over the end of the title while the pointer is on it, so the title keeps its space.
    private var deckButtons: some View {
        HStack(spacing: Space.xs) {
            ForEach([DeckSide.a, .b], id: \.self) { side in
                let isOn = deck == side, name = side == .a ? "A" : "B"
                Button { model.load(track, on: side) } label: {
                    Text(name).font(.callout.bold()).foregroundStyle(isOn ? StudioStyle.ink : .primary)
                        .frame(width: Space.xxl, height: Space.xxl)
                        .gel(Circle(), tint: isOn ? CamelotColor.tint(track.key) : nil)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help(isOn ? "On Deck \(name)" : "Put on Deck \(name) (\(side == .a ? "⌃⌘A" : "⌃⌘B"))")
                .accessibilityLabel(isOn ? "On Deck \(name)" : "Put on Deck \(name)")
            }
        }
        .padding(Space.xs).background(.regularMaterial, in: .capsule)
    }
}

/// Beside the Crate: what mixes with the selected track, the key wheel, and the practice pair.
struct MixFinderPanel: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Track.title) private var tracks: [Track]
    @Query(sort: \GoodMix.createdAt, order: .reverse) private var mixes: [GoodMix]
    @AppStorage("mixFinder.wheelOpen") private var wheelOpen = true

    var body: some View {
        let selected = model.selectedTrack, tab = model.finderTab
        let found = selected.map { $0.key == nil ? [] : model.suggestions(for: $0, in: tracks, includeAdvanced: true) } ?? []
        let safe = found.filter { $0.move.isCompatible }
        let bold = found.filter { !$0.move.isCompatible }
        VStack(spacing: 0) {
            // The selected track and the list's controls stay put. Only what is below them scrolls.
            if let selected {
                VStack(alignment: .leading, spacing: Space.lg) {
                    header(selected)
                    headerActions(selected)
                    tabs(safe: safe.count, bold: bold.count, cues: selected.cues.cues.count)
                }
                .padding(Space.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                Divider()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    if let selected, tab == .cues {
                        if !selected.fileExists { Button("File missing · Relink…") { model.relink(selected) } }
                        HotCuesView(track: selected)
                    } else if let selected {
                        notices(selected)
                        saved(selected)
                        suggestions(for: selected, shown: tab == .safe ? safe : bold)
                    } else if model.crateMulti.count > 1 {
                        ContentUnavailableView {
                            Label("\(model.crateMulti.count.formatted()) Tracks Selected", systemImage: "square.stack")
                        } description: { Text("Select one track to see what mixes with it.") } actions: {
                            Button("Edit \(model.crateMulti.count.formatted()) Tracks…", systemImage: "slider.horizontal.3") { model.showsBatchEditor = true }
                                .help("Edit the selected tracks together (⌘I)")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        ContentUnavailableView("Pick a Track", systemImage: "arrow.left.arrow.right",
                                               description: Text("Select a track to see what mixes with it."))
                            .frame(maxWidth: .infinity)
                    }
                    if selected == nil || tab != .cues {
                    Divider()
                    DisclosureGroup("Key Wheel", isExpanded: $wheelOpen) {
                        CamelotWheel(base: model.wheelKey ?? selected?.key, chosen: model.wheelKey) { model.chooseWheelKey($0) }
                            .frame(maxWidth: .infinity)
                            .padding(.top, Space.sm)
                            // Measured only while the panel shows: in a small window it is hidden but still laid out.
                            .background { if !model.lacksMixFinderRoom { Color.clear.gridProbe("wheel", area: "crate", edge: nil) } }
                    }
                    .font(.headline)
                    Divider()
                    PracticeCorner()
                    }
                }
                .padding(Space.lg)
            }
            // A new track, tab or ranking starts at the best match again.
            .id("\(selected?.uuid.uuidString ?? "")-\(tab.rawValue)-\(model.mixMode.rawValue)")
        }
    }

    private func header(_ track: Track) -> some View {
        HStack(spacing: Space.lg) {
            Cover(track: track, size: 80)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(track.title).font(.title3.bold()).lineLimit(2).fixedSize(horizontal: false, vertical: true).help(track.title)
                    .accessibilityAddTraits(.isHeader)
                if !track.artist.isEmpty { Text(track.artist).foregroundStyle(.secondary).lineLimit(1) }
                HStack(spacing: Space.sm) {
                    KeyBadge(key: track.key, unsure: track.keyIsUnsure)
                    if let bpm = track.bpmValue { Text("\(bpm.formatted(.number.precision(.fractionLength(0...2)))) BPM").foregroundStyle(.secondary).monospacedDigit() }
                }.padding(.top, Space.xs)
                folder(track)
            }
        }
    }

    /// Where the song's file is. A click shows the other songs there.
    private func folder(_ track: Track) -> some View {
        let watched = model.crateFolder(of: track)
        let name = watched.flatMap { $0.isEmpty ? nil : $0 } ?? track.fileURL.deletingLastPathComponent().lastPathComponent
        return Button { model.openFolder(of: track) } label: {
            Label(name, systemImage: "folder").lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("\(watched == nil ? "Show in Finder" : "Show the songs in this folder"): \(track.path)")
        .accessibilityLabel("Folder: \(name)")
    }

    /// One row: the main action in words, the others as icons with a tooltip.
    private func headerActions(_ track: Track) -> some View {
        HStack(spacing: Space.xs) {
            Button("Listen", systemImage: "play.fill") { model.preview(track) }.mainAction().controlSize(.large).help("Play this track")
            Spacer(minLength: Space.sm)
            Group {
                Button("Favourite", systemImage: track.favourite ? "heart.fill" : "heart") {
                    track.favourite.toggle(); model.saveChanges()
                }
                .help(track.favourite ? "Remove from Favourites" : "Add to Favourites")
                PlaylistMenu(tracks: [track]).menuIndicator(.hidden).fixedSize().help("Add this track to a playlist, or make a new one (⇧⌘L)")
                Button("Good With…", systemImage: "hand.thumbsup") { model.beginGoodMix(with: track) }
                    .help("Note a track that mixes well with this one (⇧⌘G)")
                LikeButton(title: track.title, look: .icon) { model.moreLike(track) }
                Button("Edit Track", systemImage: "slider.horizontal.3") { model.editingTrack = track }
                    .help("Edit the track's details (⌘I)")
            }.buttonStyle(QuietButton(isBare: true)).labelStyle(.iconOnly).controlSize(.large)
        }
        // The last icon, not the empty space around it, lines up with the panel's edge.
        .padding(.trailing, -Space.md)
    }

    /// What the user noted for this track, before what the keys suggest.
    @ViewBuilder
    private func saved(_ track: Track) -> some View {
        let mine = mixes.filter { $0.a == track.uuid || $0.b == track.uuid }
        if !mine.isEmpty {
            VStack(alignment: .leading, spacing: Space.md) {
                Text("Your Good Mixes").font(.headline)
                ForEach(mine) { mix in
                    if let other = model.track(mix.a == track.uuid ? mix.b : mix.a) {
                        HStack(spacing: Space.md) {
                            Button { model.crateSelection = other.uuid } label: {
                                HStack(spacing: Space.md) {
                                    Cover(track: other, size: 36)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(other.title).fontWeight(.medium).lineLimit(1)
                                        Text(mix.note.isEmpty ? other.artist : mix.note).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                }.contentShape(.rect)
                            }.buttonStyle(.plain).help("Select this track")
                            Button("Practise") {
                                if mix.a == track.uuid { model.coach(track, other) } else { model.coach(other, track) }
                            }.controlSize(.small)
                        }
                    }
                }
            }
            Divider()
        }
    }

    private func tabs(safe: Int, bold: Int, cues: Int) -> some View {
        Segments(title: "Show", selection: Bindable(model).finderTab, options: [(.safe, "Mixes Well (\(safe))"), (.bold, "Bold Moves (\(bold))"), (.cues, "Hot Cues (\(cues))")], fills: true)
    }

    @ViewBuilder
    private func notices(_ track: Track) -> some View {
        if !track.fileExists { Button("File missing · Relink…") { model.relink(track) } }
        if track.keyIsUnsure {
            Label("Segue is not sure of this key. Check it by ear.", systemImage: "ear").font(.callout).foregroundStyle(.secondary)
        }
        if !track.notes.isEmpty { Text(track.notes).font(.callout).lineLimit(3) }
    }

    @ViewBuilder
    private func suggestions(for track: Track, shown: [MixSuggestion]) -> some View {
        @Bindable var model = model
        if track.key == nil, model.analysingIDs.contains(track.uuid) {
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Finding the key and BPM. Matches show here in a moment.").foregroundStyle(.secondary)
            }
        } else if track.key == nil {
            Label("This track has no key, so Segue cannot find mixes for it.", systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
        } else {
            let matches = shown.prefix(40)
            HStack(spacing: Space.md) {
                Text(model.finderTab == .safe ? "Same key, or one step on the wheel. Easy to blend."
                                  : "Changes the mood. Try these by ear.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                PillPicker(title: "Rank by", selection: $model.mixMode, options: MixMode.allCases.map { ($0, $0.rawValue) }).controlSize(.small)
            }.font(.callout)
            if shown.isEmpty {
                Text("Nothing in the Crate fits yet.").foregroundStyle(.secondary)
            }
            LazyVStack(spacing: 0) {
                ForEach(matches, id: \.id) { item in
                    if let match = UUID(uuidString: item.id).flatMap(model.track) {
                        SuggestionRow(track: match, suggestion: item)
                        HStack {
                            if let score = item.score { Text("\(score)/100").font(.caption.monospacedDigit().bold()).help("Practice fit from key and tempo") }
                            Spacer()
                            GoodMixButton(a: track, b: match).labelStyle(.iconOnly)
                            Button("Listen") { model.preview(match) }
                            Button("Practise") { model.coach(track, match) }
                        }.controlSize(.small).padding(.bottom, Space.sm)
                        Divider()
                    }
                }
            }
            if shown.count > 40 { Text("and \(shown.count - 40) more").foregroundStyle(.secondary) }
        }
    }
}

/// On its own, so another pair does not search the whole Crate again.
private struct PracticeCorner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Practice").font(.headline)
            Button("Pick a Practice Pair", systemImage: "dice") { model.pickPracticePair() }
                .help("Two tracks with close tempos and a safe key move (⇧⌘P)")
            if let message = model.practiceMessage {
                Text(message).foregroundStyle(.secondary)
            } else if let pair = model.practicePair, let a = model.track(pair.0), let b = model.track(pair.1) {
                PairCard(a: a, b: b)
                Button("Practise this pair") { model.coach(a,b) }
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
            HStack(alignment: .top, spacing: Space.md) {
                Cover(track: track, size: 36)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(track.title).font(.body.weight(.medium)).lineLimit(2)
                    if !track.artist.isEmpty { Text(track.artist).foregroundStyle(.secondary).lineLimit(1) }
                    Text(suggestion.move.reason.prefix(1).uppercased() + suggestion.move.reason.dropFirst())
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: Space.sm)
                VStack(alignment: .trailing, spacing: Space.xs) {
                    KeyBadge(key: track.key)
                    tempo
                }
            }
            .padding(.vertical, Space.md)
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
                Label(text, systemImage: "exclamationmark.triangle")
                    .font(.callout).monospacedDigit()
                    .help("\(percent.formatted(.number.precision(.fractionLength(0))))% apart: hard to beatmatch")
            } else {
                Text(text).font(.callout.weight(.medium)).monospacedDigit()
            }
        } else {
            Text("No tempo").font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct PairCard: View {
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
                Cover(track: track, size: 36)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(track.title).lineLimit(1)
                    HStack(spacing: Space.sm) {
                        KeyBadge(key: track.key, unsure: track.keyIsUnsure)
                        if let bpm = track.bpmValue { Text("\(bpm.formatted(.number.precision(.fractionLength(0...2)))) BPM").monospacedDigit() }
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
