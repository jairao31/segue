import SwiftUI
import SegueKit

/// The watched folders beside the Crate's songs, like the folders of a file manager.
struct FolderColumn: View {
    nonisolated static let width: CGFloat = 232
    /// The least room the songs need beside it.
    nonisolated static let listWidth: CGFloat = 480

    @Environment(AppModel.self) private var model
    let tracks: [Track]
    @State private var counts: [String: Int] = [:]
    /// The folder made last. It scrolls into view.
    @State private var newest: String?

    private struct Need: Equatable { let songs: Int, folders: [String], moved: Int, edition: Int }

    var body: some View {
        let song = model.folderSong, songFolder = song.flatMap(model.crateFolder(of:))
        ScrollViewReader { scroll in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                FolderRow(title: "All Songs", symbol: "music.note.list", count: tracks.count, isOn: model.crateFolder == nil) { model.crateFolder = nil }
                HStack(spacing: Space.xs) {
                    Text(mainFolder).font(.callout.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(model.watched?.root ?? "")
                    Spacer(minLength: 0)
                    Button("New Folder", systemImage: "plus") { model.newFolderPlace = .crate }
                        .buttonStyle(QuietButton(isBare: true)).labelStyle(.iconOnly).controlSize(.small)
                        .help("Make a folder in \(mainFolder) (⌥⇧⌘N)")
                    Button("Watched Folders…", systemImage: "folder.badge.gearshape") { model.showsWatchedFolders = true }
                        .buttonStyle(QuietButton(isBare: true)).labelStyle(.iconOnly).controlSize(.small)
                        .help("Choose which folders Segue watches")
                }
                .padding(.leading, Space.md).padding(.top, Space.md).padding(.bottom, Space.xs)
                if model.newFolderPlace == .crate {
                    NewFolderField(folder: model.watched, make: { model.makeWatchedFolder($0) }) { name in
                        model.newFolderPlace = nil
                        guard let name else { return }
                        // One that was there is opened. A new one is empty, so the list stays, ready to drag songs from.
                        if counts[name] != nil { model.crateFolder = name } else { newest = name }
                    }
                    .padding(.horizontal, Space.xs).padding(.bottom, Space.xs)
                }
                ForEach(model.crateFolders, id: \.self) { folder in
                    let isOn = model.crateFolder == folder
                    FolderRow(title: folder.isEmpty ? "Not in a Subfolder" : folder, symbol: folder.isEmpty ? "tray" : isOn ? "folder.fill" : "folder",
                              count: counts[folder] ?? 0, isOn: isOn, song: songFolder == folder ? song?.title : nil) { model.crateFolder = folder }
                        .modifier(TakesSongs(folder: folder))
                        .id(folder)
                        .contextMenu {
                            Button("Show in Finder") { if let url = url(folder) { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                        }
                }
            }
            .padding(Space.sm)
        }
        // With many folders, bring the one of the marked song into view.
        .onChange(of: newest) { if let newest { scroll.scrollTo(newest) } }
        .onChange(of: songFolder) { if let songFolder { scroll.scrollTo(songFolder) } }
        }
        .frame(width: Self.width)
        .overlay(alignment: .trailing) { Light.line.frame(width: 1) }
        .task(id: Need(songs: tracks.count, folders: model.crateFolders, moved: model.ownedEdition, edition: model.crateEdition)) { await count() }
        .accessibilityElement(children: .contain).accessibilityLabel("Folders")
    }

    private var mainFolder: String { model.watched.map { URL(fileURLWithPath: $0.root).lastPathComponent } ?? "" }

    private func url(_ folder: String) -> URL? { model.watched.map { URL(fileURLWithPath: $0.root).appending(path: folder) } }

    private func count() async {
        guard let watched = model.watched else { counts = [:]; return }
        let paths = tracks.map(\.path)
        let found = await Task.detached(priority: .userInitiated) { AppModel.songs(paths, perFolderOf: watched) }.value
        if !Task.isCancelled { counts = found }
    }
}

/// Songs dragged from the list onto a folder move there.
private struct TakesSongs: ViewModifier {
    @Environment(AppModel.self) private var model
    let folder: String
    @State private var isOver = false

    func body(content: Content) -> some View {
        content
            .background(isOver ? Light.raisedHover : .clear, in: .rect(cornerRadius: Space.sm))
            .overlay { if isOver { RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.tint, lineWidth: 2).allowsHitTesting(false) } }
            .dropDestination(for: DraggedSong.self) { songs, _ in
                let ids = model.songs(dragged: songs.map(\.id))
                Task { await model.moveSongs(ids, to: folder) }
                return !ids.isEmpty
            } isTargeted: { isOver = $0 }
    }
}

private struct FolderRow: View {
    let title: String
    let symbol: String
    let count: Int
    let isOn: Bool
    /// The title of the song in use, when it is in this folder.
    var song: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let hasSong = song != nil
        Button(action: action) {
            HStack(spacing: Space.sm) {
                Image(systemName: hasSong && symbol == "folder" ? "folder.fill" : symbol)
                    .foregroundStyle(hasSong ? AnyShapeStyle(.tint) : isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)).frame(width: Space.xl).accessibilityHidden(true)
                Text(title).fontWeight(isOn || hasSong ? .semibold : .regular).lineLimit(1)
                Spacer(minLength: Space.xs)
                Text(count.formatted()).font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            }
            .padding(.horizontal, Space.sm).frame(height: 32)
            .background(isOn ? Light.chosen : hovering ? Light.raised : .clear, in: .rect(cornerRadius: Space.sm))
            .overlay { if hasSong { RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.tint, lineWidth: 1) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .help(song.map { "“\($0)” is in \(title)" } ?? title)
        .accessibilityLabel("\(title), \(count) \(count == 1 ? "song" : "songs")\(song.map { ", has “\($0)”" } ?? "")").accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
