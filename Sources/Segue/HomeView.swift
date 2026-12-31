import AppKit
import SwiftData
import SwiftUI
import SegueKit

private struct ResultsNeed: Equatable { let found: Date, page: UUID?, shown: Bool }
private struct OwnedNeed: Equatable { let found: Date, page: UUID?, suggested: Date, done: Int, edition: Int }

/// Home: suggestions, the search for songs and links, and the queue.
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
                    .controlSize(.small)
                    .help("Take finished downloads off this list. The files stay in your folder (⌘K)")
            }
            if isFirstActive, interrupted == 0, downloads.contains(where: { $0.state == .queued || $0.state == .paused }) {
                skipButton.controlSize(.small)
            }
            if isFirstActive {
                Button(model.queuePaused ? "Resume All" : "Pause All",
                       systemImage: model.queuePaused ? "play.fill" : "pause.fill") {
                    if model.queuePaused { model.resumeQueue() } else { model.pauseQueue() }
                }
                .controlSize(.small)
                .help(model.queuePaused ? "Continue every download (⌥⌘P)" : "Hold every download until you resume (⌥⌘P)")
            }
        }
    }

    /// What waits for something: running, queued, or stopped when Segue quit.
    private var unfinished: Int { interrupted + downloads.filter { $0.state.isActive }.count }

    /// Above the queue: the way back to where the person was.
    private var queueHeader: some View {
        HStack(spacing: Space.md) {
            Button(model.composer.showsSearch ? "Results" : "Home", systemImage: "chevron.left") { model.musicTab = .forYou }
                .help(model.composer.showsSearch ? "Back to the search results" : "Back to the suggestions (⌥⌘Y)")
            Text("Downloads").font(.partTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if !model.composer.canDownload { SaveFolderMenu() }
        }
        .padding(.horizontal, Space.margin).padding(.top, Space.sm).padding(.bottom, Space.md)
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
                description: Text("Search for a song above, choose one of the suggestions, or paste a link. A DJ set that lists its songs can be split into tracks.")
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
            LinkCard()
            if model.musicTab == .downloads {
                queueHeader
                queueList
            } else if model.composer.showsSearch {
                SearchResultsView(downloads: downloads)
            } else {
                FolderChips()
                SuggestionsView(downloads: downloads)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
        .ask(duplicateTitle, isPresented: Binding(get: { model.duplicatePrompt != nil }, set: { if !$0 { model.cancelDuplicates() } }),
             message: duplicateMessage, rows: duplicatePlaces, actions: duplicateActions)
        // The marks: read again when the page opens, new songs come up, or a download ends.
        .task(id: OwnedNeed(found: model.composer.foundAt, page: model.composer.pages.last?.id, suggested: model.suggestions.loadedAt, done: downloads.count { $0.state == .done }, edition: model.ownedEdition)) { await model.refreshOwned() }
        .sheet(isPresented: $model.showsBatch) { BatchImport().sheetLook() }
        // New results or songs like one song come over Downloads.
        .onChange(of: ResultsNeed(found: model.composer.foundAt, page: model.composer.pages.last?.id, shown: model.composer.showsSearch)) { _, new in
            if new.shown { model.musicTab = .forYou }
        }
        .topBar { HomeBar(unfinished: unfinished) }
        .navigationTitle("Home")
        .gridArea("home")
    }

    private var duplicateMessage: String {
        guard let prompt = model.duplicatePrompt else { return "" }
        if let place = prompt.place { return "It is in your “\(place)” folder. Download it again to save another copy in “\(prompt.folder)”." }
        if prompt.isSingle { return "Keep Both: download it again.\nReplace: a file with the same name in “\(prompt.folder)” goes to the Trash.\nSkip: download nothing." }
        let new = prompt.total - prompt.duplicates
        return new == 0 ? "There is nothing new to download." : "Segue can download only the \(new) new \(new == 1 ? "one" : "ones") to “\(prompt.folder)”."
    }

    /// The folders of a list's songs. More than six would make the question too tall.
    private var duplicatePlaces: [(name: String, detail: String)] {
        let places = model.duplicatePrompt?.places ?? []
        func songs(_ count: Int) -> String { "\(count) \(count == 1 ? "song" : "songs")" }
        let shown = places.count > 6 ? 5 : places.count
        let rest = places.dropFirst(shown)
        return places.prefix(shown).map { ($0.name, songs($0.count)) }
            + (rest.isEmpty ? [] : [("\(rest.count) other folders", songs(rest.reduce(0) { $0 + $1.count }))])
    }

    private var duplicateActions: [AskAction] {
        guard let prompt = model.duplicatePrompt else { return [] }
        if !prompt.isSingle {
            // Return downloads the songs that are not here.
            let new = prompt.total - prompt.duplicates
            let all = AskAction(title: "Download All \(prompt.total)") { model.resolveDuplicates(.keepBoth) }
            let rest = AskAction(title: "Download \(new) New", kind: .main) { model.resolveDuplicates(.skip) }
            return (new == 0 ? [all] : [all, rest]) + [.cancel { model.cancelDuplicates() }]
        }
        let actions = prompt.place != nil
            ? [AskAction(title: "Download Again", kind: .main) { model.resolveDuplicates(.keepBoth) },
               AskAction(title: "Show in Crate") { model.showDuplicateInCrate() }]
            : [AskAction(title: "Keep Both", kind: .main) { model.resolveDuplicates(.keepBoth) },
               AskAction(title: "Replace", kind: .destructive) { model.resolveDuplicates(.replace) }]
        return actions + [.cancel("Skip") { model.resolveDuplicates(.skip) }]
    }

    private var duplicateTitle: String {
        guard let prompt = model.duplicatePrompt else { return "You already have it" }
        return prompt.isSingle ? "You already have “\(prompt.firstTitle)”"
            : prompt.duplicates == prompt.total ? "You already have all \(prompt.total) songs"
            : "You already have \(prompt.duplicates) of these \(prompt.total) songs"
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
        .sheet(isPresented: $composer.showsItems) { PlaylistSheet(info: info).modifier(FolderSheetHost(isOnPlaylist: true)).sheetLook() }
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
        .ask("Download all \(info.availableEntries.count) \(noun(info.availableEntries.count))?", isPresented: $confirmAll,
             message: "They are queued and saved \(Preferences.concurrentDownloads) at a time. You can pause or cancel from Downloads.",
             actions: [AskAction(title: "Download \(info.availableEntries.count) \(noun(info.availableEntries.count, capitalized: true))", kind: .main) { start(all: true) }, .cancel()])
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
            let have = model.ownedCount(info.entries)
            Text("\(info.entries.count.formatted()) \(noun(info.entries.count)) in this playlist" + (have > 0 ? " · you have \(have.formatted())" : "") + " · \(model.composer.selection.count.formatted()) selected")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain).foregroundStyle(.secondary)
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
                .wellField()
                .frame(width: 200)
            Text("Time").frame(width: 56, alignment: .trailing)
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
    }

    /// A click on the row ticks it, on the cover plays it, on the mark shows the copy that is here.
    /// Shift-click ticks everything from the last click.
    private func row(_ entry: PlaylistEntry, number: Int) -> some View {
        let on = model.composer.selection.contains(entry.id), copy = model.copy(of: entry)
        let song = entry.isAvailable ? MusicSearch.song(link: entry.url, title: entry.title, channel: entry.channel, seconds: entry.durationSeconds, cover: entry.thumbnail) : nil
        let fade = copy?.isSame == true ? OwnedSongs.Copy.dimmed : 1
        return HStack(spacing: Space.md) {
            Button { tap(entry) } label: {
                HStack(spacing: Space.md) {
                    Image(systemName: !entry.isAvailable ? "minus.square" : on ? "checkmark.square.fill" : "square")
                        .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    Text("\(number)").foregroundStyle(.secondary).monospacedDigit().frame(width: 40, alignment: .trailing)
                }.frame(maxHeight: .infinity).contentShape(.rect)
            }.accessibilityLabel("Choose \(entry.title)").accessibilityAddTraits(on ? .isSelected : [])
            Group {
                if let song { PlayableCover(song: song, size: 48) } else { Thumbnail(url: entry.thumbnail, square: true) }
            }.opacity(fade)
            Button { tap(entry) } label: {
                HStack(spacing: Space.md) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(entry.title).lineLimit(1)
                        // The player's bar is under this window, so the reason shows here.
                        if let song, case .failed(let reason) = model.songPreview.state(of: song) {
                            Text(reason).font(.callout).foregroundStyle(.orange).lineLimit(1).help(reason)
                        } else if let channel = entry.channel { Text(MusicSearch.artist(from: channel)).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                    }.opacity(fade)
                    Spacer(minLength: 0)
                }.frame(maxHeight: .infinity).contentShape(.rect)
            }.accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
            if let copy { OwnedMark(copy: copy, song: entry.id).frame(maxWidth: 240, alignment: .trailing) }
            Text(entry.isAvailable ? (entry.durationSeconds.map(StatusText.duration) ?? "") : "Unavailable")
                .foregroundStyle(.secondary).monospacedDigit().frame(width: 72, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .disabled(!entry.isAvailable)
        .opacity(entry.isAvailable ? 1 : 0.5)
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
                SaveFolderMenu()
                PillPicker(title: "Format", selection: $composer.options.audioFormat, options: AudioFormat.allCases.map { ($0, $0.title) }, showsTitle: false)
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
                    // With songs that are here already, the question about those is enough.
                    if info.availableEntries.count > 50, model.ownedCount(info.availableEntries) == 0 { confirmAll = true } else { start(all: true) }
                }
                .help("Queue every song in the playlist")
                Button("Download Selected (\(composer.selection.count))") { start(all: false) }
                    .mainAction()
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

/// The song behind a pasted link. Its cover plays it, and it has a mark when it is here already.
struct PreviewRow: View {
    @Environment(AppModel.self) private var model
    let link: ParsedLink
    let preview: MediaPreview

    var body: some View {
        HStack(spacing: Space.md) {
            let song = MusicSearch.song(link: link.url, title: preview.title, channel: preview.uploader, seconds: preview.durationSeconds, cover: preview.thumbnail)
            if let song { PlayableCover(song: song, size: 48) } else { Thumbnail(url: preview.thumbnail, square: model.composer.isMusic) }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(preview.title)
                    .lineLimit(2)
                    .help(preview.title)
                Text(details)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let song, let copy = model.copy(of: song) { OwnedMark(copy: copy, song: song.id).frame(maxWidth: 240, alignment: .trailing) }
        }
    }

    private var details: String {
        [preview.durationSeconds.map(StatusText.duration), preview.uploader.map(MusicSearch.artist)]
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
            Text("Import tracks").font(.cardTitle)
            Text("Paste individual YouTube or YouTube Music links. For a full playlist, paste its link in the search field.")
            TextField("Collection name", text: $name).wellField()
            TextEditor(text: $model.batchText).font(.body.monospaced()).padding(Space.sm).surface()
            HStack {
                Text("\(links.count) unique tracks · \(model.composer.options.audioFormat.title)").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Queue audio") {
                    model.batchText = ""
                    dismiss()
                    model.queueLinks(links, name: name)
                }.mainAction().disabled(links.isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(Space.xxl).frame(width: 560, height: 380)
    }
}
