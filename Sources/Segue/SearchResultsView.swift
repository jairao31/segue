import AppKit
import SwiftUI
import SegueKit

/// What YouTube Music found, by kind, or the album, artist, or playlist that was opened from it.
struct SearchResultsView: View {
    @Environment(AppModel.self) private var model
    let downloads: [Download]

    var body: some View {
        let composer = model.composer
        VStack(spacing: 0) {
            // Songs like one song were not searched for, so there is no other kind to choose.
            if composer.isSearch {
                HStack(spacing: Space.sm) {
                    ForEach(SearchKind.allCases) { kind in
                        Chip(title: kind.title, isOn: composer.searchKind == kind) { composer.show(kind) }
                    }
                    Spacer(minLength: Space.md)
                    done
                }
                .padding(.horizontal, Space.margin).padding(.bottom, Space.md)
            }
            if let page = composer.pages.last {
                OpenPageView(page: page, downloads: downloads).id(page.id)
            } else {
                switch composer.lookup {
                case .songs(let query, let songs):
                    title(query, songs.count)
                    List {
                        SongRows(songs: songs, downloads: downloads)
                        MoreRow(isShown: composer.more != nil, mark: songs.count)
                    }.musicList()
                case .collections(let query, let found):
                    title(query, found.count)
                    List {
                        ForEach(found) { CollectionRow(collection: $0) }
                        MoreRow(isShown: composer.more != nil, mark: found.count)
                    }.musicList()
                default: Spacer()
                }
            }
        }
    }

    private var done: some View {
        Button("Done") { model.composer.clear() }
            .controlSize(.small)
            .help("Close the results and go back to For You and Downloads (⎋)")
    }

    private func title(_ query: String, _ count: Int) -> some View {
        HStack(spacing: Space.md) {
            Text("\(model.composer.searchKind.title) for “\(query)”").font(.headline).lineLimit(1).help(query)
            Text("\(count)\(model.composer.more == nil ? "" : "+")").foregroundStyle(.tertiary).monospacedDigit()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.margin).padding(.bottom, Space.sm)
    }
}

private extension View {
    func musicList() -> some View {
        scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, DownloadRow.minHeight)
    }
}

private struct SongRows: View {
    @Environment(AppModel.self) private var model
    let songs: [FoundSong]
    let downloads: [Download]

    var body: some View {
        let latest = downloads.latest(of: songs, since: model.composer.foundAt)
        ForEach(songs) { SongRow(song: $0, download: latest[$0.link.absoluteString]) }
    }
}

/// The last row. It fetches the next part of the list when it comes into view.
private struct MoreRow: View {
    @Environment(AppModel.self) private var model
    let isShown: Bool
    /// Changes when rows were added, so a row that stays in view asks again.
    let mark: Int

    var body: some View {
        if isShown {
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Loading more…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            .task(id: mark) { await model.composer.loadMore() }
        }
    }
}

private struct CollectionArt: View {
    let collection: FoundCollection
    let size: CGFloat

    var body: some View {
        AsyncImage(url: collection.cover) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            DrawnCover(title: collection.title, size: size)
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: collection.kind == .artist ? size / 2 : size > 64 ? Space.md : Space.sm))
        .accessibilityHidden(true)
    }
}

private struct CollectionMenu: View {
    @Environment(AppModel.self) private var model
    let collection: FoundCollection

    var body: some View {
        Button("Show Songs") { model.composer.open(collection) }
        Divider()
        Button("Open in YouTube Music") { NSWorkspace.shared.open(collection.link) }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(collection.link.absoluteString, forType: .string)
        }
    }
}

private struct CollectionRow: View {
    @Environment(AppModel.self) private var model
    let collection: FoundCollection

    var body: some View {
        Button { model.composer.open(collection) } label: {
            HStack(spacing: Space.md) {
                CollectionArt(collection: collection, size: 48)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(collection.title).fontWeight(.medium).lineLimit(1)
                    if !collection.detail.isEmpty { Text(collection.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: Space.md)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .padding(.vertical, Space.xs).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Show the songs of \(collection.title)")
        .contextMenu { CollectionMenu(collection: collection) }
    }
}

/// The songs of one album, artist, or playlist.
private struct OpenPageView: View {
    @Environment(AppModel.self) private var model
    let page: OpenPage
    let downloads: [Download]
    /// Set while Download All waits for the last part of a long list, and then for a yes.
    @State private var gathering = false
    @State private var everySong: [FoundSong] = []
    @State private var confirms = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.md) {
                Button("Back", systemImage: "chevron.left") { model.closeMusicPage() }.labelStyle(.iconOnly)
                    .help(page.cameFrom == .crate ? "Go back to the Crate (⌘[)" : "Go back (⌘[)")
                if let track = page.track.flatMap(model.track) { Cover(track: track, size: 56) } else { CollectionArt(collection: page.collection, size: 56) }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(page.collection.title).font(.partTitle).lineLimit(1).help(page.collection.title).accessibilityAddTraits(.isHeader)
                    Text(details).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: Space.md)
                if gathering { ProgressView().controlSize(.small) }
                Button("Download All…", systemImage: "arrow.down.circle") { gather() }
                    .disabled(page.songs.isEmpty || gathering)
                    .help("Save every song in this list to “\(model.saveFolder.lastPathComponent)”")
            }
            .padding(.horizontal, Space.margin).padding(.bottom, Space.md)
            if let problem = page.problem {
                ContentUnavailableView {
                    Label("Nothing to Show", systemImage: "music.note.list")
                } description: { Text(problem) } actions: {
                    Button("Try Again") { Task { await model.composer.load(page.id) } }
                }.frame(maxHeight: .infinity)
            } else if page.songs.isEmpty && page.albums.isEmpty {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("Loading songs")
            } else {
                List {
                    if !page.albums.isEmpty { albums.listRowSeparator(.hidden) }
                    SongRows(songs: page.songs, downloads: downloads)
                    MoreRow(isShown: page.more != nil, mark: page.songs.count)
                }.musicList()
            }
        }
        .ask("Download all \(everySong.count) songs?", isPresented: $confirms,
             message: "They are saved \(Preferences.concurrentDownloads) at a time in “\(model.saveFolder.lastPathComponent)”.",
             actions: [AskAction(title: "Download \(everySong.count) \(everySong.count == 1 ? "Song" : "Songs")", kind: .main) { model.downloadFound(everySong, batchTitle: page.collection.title) }, .cancel()])
    }

    private var details: String {
        let count = page.songs.isEmpty ? "" : "\(page.songs.count)\(page.more == nil ? "" : "+") \(page.songs.count == 1 ? "song" : "songs")"
        // A playlist's own line often gives its number of songs. Then that one is enough.
        let own = page.collection.detail.components(separatedBy: " • ").filter { !$0.isEmpty }
        let saysCount = own.contains { $0.first?.isNumber == true && ($0.hasSuffix(" songs") || $0.hasSuffix(" song")) }
        let have = model.ownedCount(page.songs)
        return (own + [saysCount ? "" : count, have > 0 ? "you have \(have)" : ""]).filter { !$0.isEmpty }.joined(separator: " • ")
    }

    private func gather() {
        gathering = true
        Task {
            if let songs = await model.composer.allSongsOfPage() {
                everySong = songs
                // With songs that are here already, the question about those is enough.
                if model.ownedCount(songs) > 0 { model.downloadFound(songs, batchTitle: page.collection.title) } else { confirms = true }
            }
            else if model.composer.pages.last?.id == page.id { model.problem = "Unable to read the whole list. Check your internet connection and try again." }
            gathering = false
        }
    }

    private var albums: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Albums and singles").font(.headline)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.lg) {
                    ForEach(page.albums) { album in
                        Button { model.composer.open(album) } label: {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                CollectionArt(collection: album, size: 112)
                                Text(album.title).fontWeight(.medium).lineLimit(1)
                                Text(album.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(width: 112, alignment: .leading).contentShape(.rect)
                        }
                        .buttonStyle(.plain).help("Show the songs of \(album.title)")
                        .contextMenu { CollectionMenu(collection: album) }
                    }
                }
            }.scrollIndicators(.never)
            Text("Songs").font(.headline).padding(.top, Space.sm)
        }.padding(.vertical, Space.xs)
    }
}
