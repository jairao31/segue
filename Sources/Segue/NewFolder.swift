import SegueKit
import SwiftUI

/// Why a folder could not be made, in words for the person.
struct FolderProblem: Error, Equatable { let message: String }

/// The window that asks for a folder by name, and what happens with it.
struct FolderRequest: Identifiable {
    enum Job {
        /// Only makes it.
        case make
        /// Hands it over. `words` says what it is used for.
        case pick(words: String, run: (URL) -> Void)
        /// Moves these songs there, by `Track.uuid`.
        case move([UUID])
    }
    let id = UUID()
    let job: Job
}

/// The lists with a field for a new folder.
enum NewFolderPlace { case crate, watchedFolders }

/// New folders in the main music folder. They are watched from the start.
extension AppModel {
    /// The New Folder command. Beside the Crate's folders the field opens in their list. On Home the folder is for the next downloads.
    func askForNewFolder() {
        guard watched != nil else { sidebar = .crate; showsWatchedFolders = true; return }
        if sidebar == .crate, hasFolderColumn { newFolderPlace = .crate; return }
        folderRequest = FolderRequest(job: sidebar == .home ? .pick(words: "New downloads go there.") { [weak self] in self?.useFolder($0) } : .make)
    }

    /// Makes a folder on the disk and gives its name. One that is there already is used, not made twice.
    func makeFolder(_ typed: String, in other: String? = nil) -> Result<String, FolderProblem> {
        followFolders()
        guard let root = other ?? watched?.root else { return .failure(FolderProblem(message: "Choose your main music folder first, in Crate > Watched Folders.")) }
        guard FileManager.default.fileExists(atPath: root) else { return .failure(FolderProblem(message: awayMessage)) }
        switch FolderName.check(typed, among: Self.folderNames(in: root)) {
        case .empty: return .failure(FolderProblem(message: "Type a name for the folder."))
        case .refused(let why): return .failure(FolderProblem(message: why))
        case .taken(let name): return .success(name)
        case .new(let name):
            let folder = URL(fileURLWithPath: root, isDirectory: true)
            do { try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: false) } catch {
                return .failure(FolderProblem(message: "Unable to make “\(name)” in “\(folder.lastPathComponent)”. Check that you can write there and that no file has this name."))
            }
            return .success(name)
        }
    }

    /// The same, and Segue watches it: it shows in the Crate, on Home and in Save to at once.
    func makeWatchedFolder(_ typed: String) -> Result<String, FolderProblem> {
        let made = makeFolder(typed)
        guard case .success(let name) = made, var folder = watched else { return made }
        folder.tick(name)
        if folder != watched {
            watched = folder
            Preferences.watchedFolder = folder
            // Songs that are in it already join the Crate.
            checkFolders()
        }
        crateFolders = folder.ticked(of: Self.folderNames(in: folder.root), hasLooseSongs: crateFolders.contains(""))
        Task { await rememberFolders() }
        return made
    }

    func url(ofFolder name: String) -> URL? {
        watched.map { name.isEmpty ? URL(fileURLWithPath: $0.root, isDirectory: true) : URL(fileURLWithPath: $0.root, isDirectory: true).appending(path: name, directoryHint: .isDirectory) }
    }

    /// What to say about a typed name. Nil when it can be used as it is.
    static func hint(for name: FolderName, in folder: WatchedFolder?) -> String? {
        switch name {
        case .empty, .new: nil
        case .refused(let why): why
        case .taken(let name): folder?.isTicked(name) == false ? "“\(name)” is there, but not watched. Press Return to watch it." : "“\(name)” is there already."
        }
    }
}

/// A field for the name of a new folder, right in a list. Return makes it, Escape closes the field.
struct NewFolderField: View {
    @Environment(AppModel.self) private var model
    /// The folders that are there already, and which of them count.
    let folder: WatchedFolder?
    let make: (String) -> Result<String, FolderProblem>
    /// Gets the name of the folder, or nil when nothing was made.
    let done: (String?) -> Void
    @State private var typed = ""
    @State private var names: [String] = []
    @State private var problem: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            TextField("Folder name", text: $typed).wellField().focused($isFocused)
                .onSubmit { submit() }
                .onExitCommand { done(nil) }
                .accessibilityLabel("Name of the new folder")
            if let words = problem ?? AppModel.hint(for: FolderName.check(typed, among: names), in: folder) {
                Text(words).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, Space.xs)
            }
        }
        .onAppear { names = folder.map { AppModel.folderNames(in: $0.root) } ?? []; isFocused = true }
        .onChange(of: typed) { problem = nil }
        // A click somewhere else closes an empty field.
        .onChange(of: isFocused) { if !isFocused, typed.isEmpty { done(nil) } }
    }

    private func submit() {
        if typed.trimmingCharacters(in: .whitespaces).isEmpty { return done(nil) }
        switch make(typed) {
        case .success(let name): done(name)
        case .failure(let why): problem = why.message
        }
    }
}

/// Asks for a folder by name: a new one, or one that is there. For songs that move, the folders are listed too.
struct FolderSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let request: FolderRequest
    @State private var typed = ""
    @State private var picked: String?
    @State private var names: [String] = []
    @State private var problem: String?
    @FocusState private var isFocused: Bool

    private var songs: [UUID]? { if case .move(let ids) = request.job { ids } else { nil } }
    private var name: FolderName { picked.map { .taken($0) } ?? FolderName.check(typed, among: names) }
    private var offered: [String] { FolderName.matching(typed, in: model.crateFolders.filter { !$0.isEmpty }) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(title).font(.partTitle).accessibilityAddTraits(.isHeader)
                Text(words).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false, vertical: true)
            TextField(songs == nil ? "Folder name" : "Find a folder, or name a new one", text: $typed).wellField().focused($isFocused).controlSize(.large)
                .onKeyPress(.downArrow) { step(1) }.onKeyPress(.upArrow) { step(-1) }
                .accessibilityLabel("Folder name")
            if songs != nil { list }
            if let hint = problem ?? (picked == nil ? AppModel.hint(for: name, in: model.watched) : nil) {
                Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.sm) {
                Spacer(minLength: 0)
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(action) { run() }.mainAction().controlSize(.large).keyboardShortcut(.defaultAction).disabled(!canRun)
            }
        }
        .padding(Space.xl).frame(width: 400, alignment: .leading)
        .onAppear { names = model.watched.map { AppModel.folderNames(in: $0.root) } ?? []; isFocused = true }
        .onChange(of: typed) { problem = nil; picked = nil }
    }

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(offered, id: \.self) { folder in
                        Button { picked = folder } label: {
                            Label(folder, systemImage: picked == folder ? "folder.fill" : "folder").lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Space.sm).frame(height: 32)
                                .background(picked == folder ? Light.chosen : .clear, in: .rect(cornerRadius: Space.sm)).contentShape(.rect)
                        }.buttonStyle(.plain).id(folder).accessibilityAddTraits(picked == folder ? .isSelected : [])
                    }
                    if offered.isEmpty { Text("No folder with this name yet").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 32) }
                }.padding(Space.xs)
            }
            .onChange(of: picked) { if let picked { scroll.scrollTo(picked) } }
        }
        .frame(height: 200).background(Light.well, in: .rect(cornerRadius: Space.sm))
    }

    private var title: String {
        guard let songs else { return "New Folder" }
        return songs.count == 1 ? "Move Song" : "Move \(songs.count.formatted()) Songs"
    }

    private var words: String {
        let main = model.watched.map { URL(fileURLWithPath: $0.root).lastPathComponent } ?? ""
        return switch request.job {
        case .make: "Segue makes it in “\(main)” and watches it."
        case .pick(let words, _): "Segue makes it in “\(main)”. \(words)"
        case .move(let ids): ids.count == 1 ? "“\(model.track(ids[0])?.title ?? "")” goes to another folder in “\(main)”." : "The files go to another folder in “\(main)”."
        }
    }

    private var action: String {
        let isNew = if case .taken = name { false } else { true }
        return switch request.job {
        case .make: isNew ? "Create" : "Show Folder"
        case .pick: isNew ? "Create" : "Use Folder"
        case .move: isNew && !typed.isEmpty ? "Create and Move" : "Move"
        }
    }

    private var canRun: Bool { switch name { case .new, .taken: true; case .empty, .refused: false } }

    /// The arrow keys go through the folders while the field keeps the typing.
    private func step(_ by: Int) -> KeyPress.Result {
        guard songs != nil, !offered.isEmpty else { return .ignored }
        let now = picked.flatMap { offered.firstIndex(of: $0) }
        picked = offered[now.map { min(max($0 + by, 0), offered.count - 1) } ?? (by > 0 ? 0 : offered.count - 1)]
        return .handled
    }

    private func run() {
        let wasThere = if case .taken = name { true } else { false }
        switch model.makeWatchedFolder(picked ?? typed) {
        case .failure(let why): problem = why.message
        case .success(let name):
            switch request.job {
            case .make:
                if wasThere { model.showCrate(); model.crateFolder = name } else { model.notice("“\(name)” is ready") }
            case .pick(_, let run): if let url = model.url(ofFolder: name) { run(url) }
            case .move(let ids): Task { await model.moveSongs(ids, to: name) }
            }
            dismiss()
        }
    }
}

/// Opens the window for a folder. A sheet cannot open over another one from below, so the playlist's sheet has a host of its own.
struct FolderSheetHost: ViewModifier {
    @Environment(AppModel.self) private var model
    var isOnPlaylist = false

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { model.composer.showsItems == isOnPlaylist ? model.folderRequest : nil }, set: { if $0 == nil { model.folderRequest = nil } })) {
            FolderSheet(request: $0).sheetLook()
        }
    }
}
