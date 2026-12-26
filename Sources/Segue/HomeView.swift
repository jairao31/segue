import AppKit
import SwiftData
import SwiftUI
import SegueKit

/// Get Music: search for a song or paste a link, and watch the queue.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Download.createdAt, order: .reverse) private var downloads: [Download]

    /// Running or waiting rows, rows that ended badly, and what finished since launch.
    private var queue: [Download] {
        downloads.filter { $0.state != .done || ($0.finishedAt ?? .distantPast) >= model.launchedAt }
    }

    private var interrupted: Int { downloads.filter { $0.state == .interrupted }.count }

    @State private var dropTargeted = false

    /// A link or text from a drop or paste.
    private static func text(from provider: NSItemProvider) async -> String? {
        if provider.canLoadObject(ofClass: URL.self) {
            let url: URL? = await withCheckedContinuation { c in _ = provider.loadObject(ofClass: URL.self) { u, _ in c.resume(returning: u) } }
            if let url { return url.absoluteString }
        }
        if provider.canLoadObject(ofClass: String.self) {
            return await withCheckedContinuation { c in _ = provider.loadObject(ofClass: String.self) { t, _ in c.resume(returning: t) } }
        }
        return nil
    }

    /// The Pause All button sits on the first section that still has work.
    private func isFirstActive(_ section: QueueSection, _ entries: [QueueEntry]) -> Bool {
        let active = QueueSection.allCases.filter { candidate in candidate != .finished && entries.contains { $0.section == candidate } }
        return active.first == section
    }

    private var skipButton: some View {
        Button("Skip Duplicates", systemImage: "arrow.right.to.line") { model.skipDuplicatesInQueue() }
            .help("Take waiting songs off this list when you already have them, in any folder (⇧⌘K)")
    }

    private func sectionHeader(_ section: QueueSection, count: Int, isFirstActive: Bool) -> some View {
        HStack {
            Text(section.title)
            Text("\(count)").foregroundStyle(.tertiary).monospacedDigit()
            Spacer()
            if section == .finished {
                Button("Clear", systemImage: "xmark.circle") { model.clearFinished() }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Take finished downloads off this list. The files stay in your folder (⌘K)")
            }
            if isFirstActive, interrupted == 0, downloads.contains(where: { $0.state == .queued || $0.state == .paused }) {
                skipButton.buttonStyle(.borderless).controlSize(.small)
            }
            if isFirstActive {
                Button(model.queuePaused ? "Resume All" : "Pause All",
                       systemImage: model.queuePaused ? "play.fill" : "pause.fill") {
                    if model.queuePaused { model.resumeQueue() } else { model.pauseQueue() }
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .help(model.queuePaused ? "Continue every download (⌥⌘P)" : "Hold every download until you resume (⌥⌘P)")
            }
        }
    }

    /// What waits for something: running, queued, or stopped when Segue quit.
    private var unfinished: Int { interrupted + downloads.filter { $0.state.isActive }.count }

    private var tabs: some View {
        @Bindable var model = model
        return HStack(spacing: Space.md) {
            Picker("Show", selection: $model.musicTab) {
                ForEach(MusicTab.allCases) { tab in
                    Text(tab == .downloads && unfinished > 0 ? "\(tab.rawValue) (\(unfinished))" : tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .help("Songs that go with your Crate (⌥⌘Y), or your downloads (⌥⌘L)")
            Spacer()
            if model.musicTab == .forYou, !model.suggestions.shelves.isEmpty {
                Button("Refresh", systemImage: "arrow.clockwise") { model.refreshSuggestions() }
                    .disabled(model.suggestions.isLoading)
                    .help("Suggest songs from other tracks in your Crate (⌃⌘R)")
            }
        }
        .padding(.horizontal, Space.margin).padding(.bottom, Space.md)
    }

    /// What is downloading, waiting, or finished since launch.
    @ViewBuilder private var queueList: some View {
        @Bindable var model = model
        if interrupted > 0 {
            HStack(spacing: Space.md) {
                Label("\(interrupted) \(interrupted == 1 ? "download" : "downloads") stopped when Segue quit", systemImage: "arrow.clockwise.circle")
                Spacer()
                skipButton
                Button("Resume All") { model.resumeInterrupted() }
                    .help("Download everything that did not finish (⌥⌘R)")
            }
            .padding(.horizontal, Space.lg).padding(.vertical, Space.md).surface()
            .padding(.horizontal, Space.margin).padding(.bottom, Space.margin)
        }
        if queue.isEmpty {
            ContentUnavailableView(
                "No Downloads",
                systemImage: "arrow.down.circle",
                description: Text("Search for a song above, choose one in For You, or paste a link. A DJ set that lists its songs can be split into tracks.")
            )
            .frame(maxHeight: .infinity)
        } else {
            List(selection: $model.selection) {
                let entries = QueueEntry.group(queue)
                ForEach(QueueSection.allCases, id: \.self) { section in
                    let items = entries.filter { $0.section == section }
                    if !items.isEmpty {
                        Section {
                            ForEach(items) { entry in
                                switch entry {
                                case .single(let download):
                                    DownloadRow(download: download).tag(download.uuid)
                                case .batch(let id, let batch):
                                    BatchRow(batchID: id, items: batch)
                                }
                            }
                        } header: {
                            sectionHeader(section, count: items.count, isFirstActive: isFirstActive(section, entries))
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            // Without this, a row that moves to Finished in a new list keeps the default 24 points and is cut off.
            // The list can keep this number as it is, so it has to fit the tallest row.
            .environment(\.defaultMinListRowHeight, DownloadRow.minHeight)
            .environment(\.defaultMinListHeaderHeight, Space.xl + Space.sm)
        }
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if StubTools.requested && ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil {
                Label("Review mode uses simulated downloads. No music is fetched.", systemImage: "info.circle")
                    .foregroundStyle(.secondary).padding(.top, Space.md)
            }
            PageHeader(title: "Get Music", detail: "Search YouTube Music, or paste a link to a song, playlist, or DJ set") {
                Button("Multiple Links", systemImage: "square.stack") { model.showsBatch = true }.help("Paste several links at once (⇧⌘B)")
            }.padding(.horizontal, Space.margin).padding(.top, Space.lg)
            ComposerView().padding(Space.margin)
            if case .songs(let query, let songs) = model.composer.lookup {
                SongSearchView(query: query, songs: songs, downloads: downloads)
            } else {
                tabs
                switch model.musicTab {
                case .forYou: SuggestionsView(downloads: downloads)
                case .downloads: queueList
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .toolbar(removing: .title)
        .onPasteCommand(of: [.plainText, .url]) { providers in
            Task { @MainActor in
                for provider in providers {
                    if let text = await Self.text(from: provider) { model.addLink(text); return }
                }
            }
        }
        .onDrop(of: [.url, .plainText], isTargeted: $dropTargeted) { providers in
            Task { @MainActor in
                for provider in providers {
                    if let text = await Self.text(from: provider) { model.addLink(text); return }
                }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: Space.md)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 2, dash: [8]))
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: Space.md))
                    .overlay { Label("Drop link to add", systemImage: "link.badge.plus").font(.title2) }
                    .padding(Space.margin)
                    .allowsHitTesting(false)
            }
        }
        .alert(
            duplicateTitle,
            isPresented: Binding(get: { model.duplicatePrompt != nil }, set: { if !$0 { model.cancelDuplicates() } }),
            presenting: model.duplicatePrompt
        ) { prompt in
            if prompt.place != nil {
                Button("Download Again") { model.resolveDuplicates(.keepBoth) }
                Button("Show in Crate") { model.showDuplicateInCrate() }
            } else {
                Button("Keep Both") { model.resolveDuplicates(.keepBoth) }
                Button("Replace", role: .destructive) { model.resolveDuplicates(.replace) }
            }
            if prompt.isSingle {
                Button("Skip", role: .cancel) { model.resolveDuplicates(.skip) }
            } else {
                Button("Skip Existing") { model.resolveDuplicates(.skip) }.keyboardShortcut(.defaultAction)
                Button("Cancel", role: .cancel) { model.cancelDuplicates() }
            }
        } message: { prompt in
            Text(prompt.place.map { "It is in your “\($0)” folder. Download it again to save another copy in “\(prompt.folder)”." } ?? (prompt.isSingle
                 ? "Keep Both: download it again.\nReplace: a file with the same name in “\(prompt.folder)” goes to the Trash.\nSkip: download nothing."
                 : "Skip Existing: get only the other \(prompt.total - prompt.duplicates).\nKeep Both: download them again.\nReplace: files with the same name in “\(prompt.folder)” go to the Trash."))
        }
        .sheet(isPresented: $model.showsBatch) { BatchImport() }
        .navigationTitle("Get Music")
        .gridArea("home")
    }

    private var duplicateTitle: String {
        guard let prompt = model.duplicatePrompt else { return "Already Downloaded" }
        return prompt.isSingle
            ? "You Already Have “\(prompt.firstTitle)”"
            : "You Already Have \(prompt.duplicates) of These \(prompt.total) Items"
    }
}

/// The paste field, the preview of the link, and the choices before Download.
struct ComposerView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var fieldFocused: Bool

    var body: some View {
        @Bindable var composer = model.composer
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(spacing: Space.md) {
                Image(systemName: "magnifyingglass")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search for a song or paste a link", text: $composer.text)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .accessibilityLabel("Song or link")
                    .focused($fieldFocused)
                    .onSubmit { submit() }
                    .onExitCommand { composer.clear() }
                if !composer.text.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { composer.clear() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Clear the field (⎋)")
                }
                Button("Paste Link", systemImage: "doc.on.clipboard") { model.pasteLink() }
                    .help("Paste the link from the clipboard (⇧⌘V)")
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.md)
            .background(.background, in: .rect(cornerRadius: Space.md))
            .gridProbe("link-field", area: "home", edge: nil)
            lookup
            controls
        }
        .padding(Space.lg)
        .surface()
        .onChange(of: composer.focusRequests, initial: true) { old, new in
            // The page may have opened just for this request, so take it back once it is used.
            if new > 0 { fieldFocused = true; composer.focusRequests = 0 }
        }
    }

    @ViewBuilder
    private var lookup: some View {
        switch model.composer.lookup {
        case .idle, .songs:
            EmptyView()
        case .searching:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Searching YouTube Music…").foregroundStyle(.secondary)
            }
        case .loading:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Looking up link…").foregroundStyle(.secondary)
            }
        case .loadingPlaylist:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Reading playlist…").foregroundStyle(.secondary)
            }
        case .loaded(let link, let preview):
            VStack(alignment: .leading, spacing: Space.sm) {
                PreviewRow(preview: preview)
                if !preview.songs.isEmpty {
                    HStack(spacing: Space.md) {
                        Label("This set lists \(preview.songs.count) songs", systemImage: "list.bullet.rectangle").fontWeight(.medium)
                        Spacer()
                        Button("Find Songs…") { model.findSetSongs() }
                            .help("Look for each song on YouTube and choose which to download (⌥⌘F)")
                    }.padding(Space.md).background(Palette.accent.opacity(0.12), in: .rect(cornerRadius: Space.md))
                } else if (preview.durationSeconds ?? 0) >= 1_800 {
                    Text("If this is a DJ set, its page does not list the songs, so Segue cannot split it.").font(.callout).foregroundStyle(.secondary)
                }
                if link.asPlaylist != nil {
                    HStack(spacing: Space.sm) {
                        Label("This song is part of a playlist.", systemImage: "list.bullet")
                            .foregroundStyle(.secondary)
                        Button("Use Playlist") { model.composer.usePlaylist() }
                            .controlSize(.small)
                            .help("Download the whole playlist instead of this song")
                    }
                }
            }
        case .playlist(_, let info):
            PlaylistRow(info: info)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }

    /// One line when it fits, two in a small window.
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.md) { choices; Spacer(); actions }
            VStack(alignment: .leading, spacing: Space.md) {
                HStack(spacing: Space.md) { choices }
                HStack(spacing: Space.md) { Spacer(); actions }
            }
        }
    }

    @ViewBuilder private var choices: some View {
        @Bindable var composer = model.composer
        Picker("Format", selection: $composer.options.audioFormat) {
            ForEach(AudioFormat.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .fixedSize()
        .help("Choose the kind of file to save")
    }

    @ViewBuilder private var actions: some View {
        Button(model.saveFolder.lastPathComponent, systemImage: "folder") { model.chooseSaveFolder() }
            .help("Saving to \(model.saveFolder.path(percentEncoded: false)). Click to choose another folder")

        if model.composer.needsSearch {
            Button("Search", systemImage: "magnifyingglass") { model.composer.lookUpNow() }
                .buttonStyle(.borderedProminent)
                .help("Find songs on YouTube Music (↩)")
        } else {
            Button(downloadTitle, systemImage: "arrow.down.circle.fill") { model.startFromComposer() }
                .buttonStyle(.borderedProminent)
                .disabled(!model.composer.canDownload)
                .help(downloadHelp)
        }
    }

    private var downloadTitle: String {
        if case .playlist = model.composer.lookup {
            return model.composer.selection.count == 0 ? "Choose Items…" : model.composer.selection.buttonTitle
        }
        let songs = model.composer.chosenSongs.count
        return songs > 0 ? "Download \(songs) \(songs == 1 ? "Song" : "Songs")" : "Download"
    }

    private var downloadHelp: String {
        if case .songs = model.composer.lookup { return "Save the ticked songs to your Save folder (⌘↩)" }
        return "Save this link to your Save folder (↩)"
    }

    /// Return downloads when the link is ready, and looks the link up when it is not.
    private func submit() {
        // With results up, Return searches. Downloading the ticked songs takes the button or Command-Return.
        if case .songs = model.composer.lookup { model.composer.lookUpNow(); return }
        if model.composer.canDownload {
            model.startFromComposer()
        } else {
            model.composer.lookUpNow()
        }
    }
}

/// A playlist found by a link: its title, how many items, and a way to choose them.
struct PlaylistRow: View {
    @Environment(AppModel.self) private var model
    let info: PlaylistInfo

    var body: some View {
        @Bindable var composer = model.composer
        HStack(spacing: Space.md) {
            Thumbnail(url: info.entries.first?.thumbnail, square: model.composer.isMusic)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(info.title).lineLimit(2).help(info.title)
                Text(details).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("View Items") { composer.showsItems = true }
                .help("Choose which items to download")
        }
        .sheet(isPresented: $composer.showsItems) { PlaylistSheet(info: info) }
    }

    private var details: String {
        let count = info.entries.count
        var parts = ["Playlist · \(count) \(count == 1 ? "item" : "items")"]
        let chosen = model.composer.selection.count
        if chosen != model.composer.selection.total { parts.append("\(chosen) selected") }
        if let uploader = info.uploader { parts.append(uploader) }
        return parts.joined(separator: " · ")
    }
}

/// A playlist's songs, 20 to a page. Pick some, or take the whole playlist.
struct PlaylistSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let info: PlaylistInfo
    @State private var page = 1
    @State private var query = ""
    @State private var lastTapped: String?
    @State private var confirmAll = false

    private let pageSize = 20

    /// Search narrows the whole playlist, not just the page.
    private var matches: [PlaylistEntry] {
        info.entries.filter { HistorySearch.matches(title: $0.title + " " + ($0.channel ?? ""), query: query) }
    }
    private var pager: Pager { Pager(total: matches.count, pageSize: pageSize) }
    private var pageEntries: [PlaylistEntry] {
        let range = pager.range(page: page)
        return Array(matches[range])
    }
    private var offset: Int { pager.range(page: page).lowerBound }

    var body: some View {
        let composer = model.composer
        VStack(spacing: 0) {
            header
            Divider()
            columnHeader
            Divider()
            List {
                ForEach(Array(pageEntries.enumerated()), id: \.element.id) { index, entry in
                    row(entry, number: info.entries.firstIndex { $0.id == entry.id }.map { $0 + 1 } ?? offset + index + 1)
                }
            }
            .listStyle(.plain)
            Divider()
            footer(composer)
        }
        .frame(width: 840, height: 620)
        .noInitialFocus()
        .onChange(of: query) { page = 1 }
        .confirmationDialog("Download all \(info.availableEntries.count) \(noun(info.availableEntries.count))?", isPresented: $confirmAll) {
            Button("Download \(info.availableEntries.count) \(noun(info.availableEntries.count, capitalized: true))") { start(all: true) }
        } message: {
            Text("They are queued and saved \(Preferences.concurrentDownloads) at a time. You can pause or cancel from Get Music.")
        }
    }

    private func noun(_ count: Int = 2, capitalized: Bool = false) -> String {
        let word = count == 1 ? "song" : "songs"
        return capitalized ? word.capitalized : word
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: Space.md) {
            Thumbnail(url: info.entries.first?.thumbnail, square: model.composer.isMusic)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(info.title).font(.headline).lineLimit(1)
                if let uploader = info.uploader { Text(uploader).foregroundStyle(.secondary) }
            }
            Spacer()
            Text("\(info.entries.count.formatted()) \(noun(info.entries.count)) in this playlist · \(model.composer.selection.count.formatted()) selected")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                .help("Close the list (⎋)")
        }
        .padding(Space.lg)
    }

    private var columnHeader: some View {
        let ids = pageEntries.map(\.id)
        let all = model.composer.selection.allSelected(in: ids)
        return HStack(spacing: Space.md) {
            Button {
                model.composer.selection.set(ids, on: !all)
            } label: {
                Image(systemName: all ? "checkmark.square.fill" : "square")
                    .foregroundStyle(all ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.plain)
            .help(all ? "Untick the \(noun()) on this page" : "Tick the \(noun()) on this page")
            .accessibilityLabel("Select this page")
            Text("#").frame(width: 40, alignment: .trailing)
            Text("Title")
            Spacer()
            TextField("Search", text: $query, prompt: Text("Search this playlist"))
                .textFieldStyle(.roundedBorder)
                .frame(width: 200)
            Text("Time").frame(width: 56, alignment: .trailing)
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
    }

    /// One click anywhere on the row ticks it. Shift-click ticks everything from the last click.
    private func row(_ entry: PlaylistEntry, number: Int) -> some View {
        let on = model.composer.selection.contains(entry.id)
        return Button {
            tap(entry)
        } label: {
            HStack(spacing: Space.md) {
                Image(systemName: !entry.isAvailable ? "minus.square" : on ? "checkmark.square.fill" : "square")
                    .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                Text("\(number)").foregroundStyle(.secondary).monospacedDigit().frame(width: 40, alignment: .trailing)
                Thumbnail(url: entry.thumbnail, square: model.composer.isMusic)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(entry.title).lineLimit(1)
                    if let channel = entry.channel { Text(channel).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: Space.md)
                Text(entry.isAvailable ? (entry.durationSeconds.map(StatusText.duration) ?? "") : "Unavailable")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: 72, alignment: .trailing)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!entry.isAvailable)
        .opacity(entry.isAvailable ? 1 : 0.5)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tap(_ entry: PlaylistEntry) {
        let shift = NSEvent.modifierFlags.contains(.shift)
        if shift, let last = lastTapped,
           let a = matches.firstIndex(where: { $0.id == last }), let b = matches.firstIndex(where: { $0.id == entry.id }) {
            let ids = matches[min(a, b)...max(a, b)].map(\.id)
            model.composer.selection.set(ids, on: !model.composer.selection.contains(entry.id))
        } else {
            model.composer.selection.toggle(entry.id)
        }
        lastTapped = entry.id
    }

    private func footer(_ composer: Composer) -> some View {
        @Bindable var composer = composer
        return VStack(spacing: Space.md) {
            HStack(spacing: Space.md) {
                Spacer()
                Button(model.saveFolder.lastPathComponent, systemImage: "folder") { model.chooseSaveFolder() }
                    .help("Saving to \(model.saveFolder.path(percentEncoded: false)). Click to choose another folder")
                Picker("Format", selection: $composer.options.audioFormat) {
                    ForEach(AudioFormat.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 160)
            }
            HStack(spacing: Space.md) {
                Button("Previous Page", systemImage: "chevron.left") { page = pager.clamped(page - 1) }
                    .labelStyle(.iconOnly).disabled(page <= 1)
                    .help("Show the previous 20 \(noun())")
                Text("Page \(pager.clamped(page)) of \(pager.pageCount)").monospacedDigit()
                Button("Next Page", systemImage: "chevron.right") { page = pager.clamped(page + 1) }
                    .labelStyle(.iconOnly).disabled(page >= pager.pageCount)
                    .help("Show the next 20 \(noun())")
                Spacer()
                Button("Download Entire Playlist") {
                    if info.availableEntries.count > 50 { confirmAll = true } else { start(all: true) }
                }
                .help("Queue every song in the playlist")
                Button("Download Selected (\(composer.selection.count))") { start(all: false) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(composer.selection.count == 0)
                    .help("Queue only the ticked \(noun()) (↩)")
            }
        }
        .padding(Space.lg)
    }

    private func start(all: Bool) {
        dismiss()
        model.startBatchFromComposer(all: all)
    }
}

struct PreviewRow: View {
    @Environment(AppModel.self) private var model
    let preview: MediaPreview

    var body: some View {
        HStack(spacing: Space.md) {
            Thumbnail(url: preview.thumbnail, square: model.composer.isMusic)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(preview.title)
                    .lineLimit(2)
                    .help(preview.title)
                Text(details)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var details: String {
        [preview.durationSeconds.map(StatusText.duration), preview.uploader]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

/// A small picture of the song. Shows a plain tile while it loads or when there is none.
struct Thumbnail: View {
    let url: URL?
    /// Album art is square. YouTube Music sends it inside a wide picture, so cut out the middle.
    var square = false

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay { Image(systemName: "music.note").foregroundStyle(.secondary) }
        }
        .frame(width: square ? 48 : 80, height: square ? 48 : 45)
        .clipShape(.rect(cornerRadius: Space.xs))
        .accessibilityHidden(true)
    }
}

struct BatchImport: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        @Bindable var model = model
        let links = MusicLinks.batch(model.batchText)
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Import tracks").font(.title.bold())
            Text("Paste individual YouTube or YouTube Music links. For a full playlist, paste its link in Get Music.")
            TextField("Collection name", text: $name).textFieldStyle(.roundedBorder)
            TextEditor(text: $model.batchText).font(.body.monospaced()).padding(Space.sm).surface()
            HStack {
                Text("\(links.count) unique tracks · \(model.composer.options.audioFormat.title)").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Queue audio") {
                    model.batchText = ""
                    dismiss()
                    model.queueLinks(links, name: name)
                }.disabled(links.isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(Space.xxl).frame(width: 560, height: 380)
    }
}
