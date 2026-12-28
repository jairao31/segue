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
                    Button("Watched Folders…", systemImage: "folder.badge.gearshape") { model.showsWatchedFolders = true }
                        .buttonStyle(QuietButton(isBare: true)).labelStyle(.iconOnly).controlSize(.small)
                        .help("Choose which folders Segue watches")
                }
                .padding(.leading, Space.md).padding(.top, Space.md).padding(.bottom, Space.xs)
                ForEach(model.crateFolders, id: \.self) { folder in
                    let isOn = model.crateFolder == folder
                    FolderRow(title: folder.isEmpty ? "Not in a Subfolder" : folder, symbol: folder.isEmpty ? "tray" : isOn ? "folder.fill" : "folder",
                              count: counts[folder] ?? 0, isOn: isOn, song: songFolder == folder ? song?.title : nil) { model.crateFolder = folder }
                        .id(folder)
                        .contextMenu {
                            Button("Show in Finder") { if let url = url(folder) { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                        }
                }
            }
            .padding(Space.sm)
        }
        // With many folders, bring the one of the marked song into view.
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
