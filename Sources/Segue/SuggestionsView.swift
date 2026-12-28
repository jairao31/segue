import SwiftUI
import SegueKit

/// Home's songs: a grid of picks and shelves below it, each song with a download mark on its cover.
struct SuggestionsView: View {
    @Environment(AppModel.self) private var model
    let downloads: [Download]
    @State private var width: CGFloat = 0
    /// The folders whose picks are all on screen.
    @State private var open: Set<String> = []

    var body: some View {
        let suggestions = model.suggestions
        Group {
            if !suggestions.shelves.isEmpty {
                shelves(suggestions.shelves)
            } else if !model.hasTracks {
                ContentUnavailableView {
                    Label("No Suggestions Yet", systemImage: "sparkles")
                } description: {
                    Text("Segue suggests songs that go with the ones in your Crate. Search for a song above, or add music you have.")
                } actions: {
                    Button("Add Music to Crate…") { model.chooseMusicToAdd() }
                }
            } else if let problem = suggestions.problem {
                ContentUnavailableView {
                    Label("No Suggestions", systemImage: "sparkles")
                } description: {
                    Text(problem)
                } actions: {
                    Button("Try Again") { model.refreshSuggestions() }
                }
            } else {
                VStack(spacing: Space.md) {
                    ProgressView().controlSize(.small)
                    Text("Finding songs that go with your \(suggestions.folder.map { "\($0) folder" } ?? "Crate")…").foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Not in .task: another chip would stop it halfway, and the folder would keep an error.
        .onChange(of: [suggestions.folder ?? "", model.hasTracks ? "songs" : ""], initial: true) { Task { await model.loadSuggestionsIfNeeded() } }
    }

    private func shelves(_ shelves: [Suggestions.Shelf]) -> some View {
        let latest = downloads.latest(of: shelves.flatMap(\.songs), since: model.suggestions.loadedAt)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.xxl) {
                if let problem = model.suggestions.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary).padding(.horizontal, Space.margin)
                }
                ForEach(shelves) { shelf in
                    VStack(alignment: .leading, spacing: Space.md) {
                        if shelf.id == shelves.first?.id { grid(shelf, latest) } else { row(shelf, latest) }
                    }
                }
                if model.suggestions.canAdd {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                        .id(shelves.count)
                        .onAppear { Task { await model.addSuggestions() } }
                }
            }
            .padding(.top, Space.sm).padding(.bottom, Space.margin)
        }
        // Each folder starts at its top.
        .id(model.suggestions.folder ?? "")
        .opacity(model.suggestions.isLoading ? 0.5 : 1)
    }

    private func title(_ shelf: Suggestions.Shelf) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(shelf.title).font(.partTitle).lineLimit(1).help(shelf.title).accessibilityAddTraits(.isHeader)
            if !shelf.detail.isEmpty { Text(shelf.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
        }
    }

    private func row(_ shelf: Suggestions.Shelf, _ latest: [String: Download]) -> some View {
        Group {
            title(shelf).padding(.horizontal, Space.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.lg) {
                    ForEach(shelf.songs) { SongCard(song: $0, download: latest[$0.link.absoluteString]) }
                }
                .padding(.horizontal, Space.margin)
            }
            .scrollIndicators(.never)
        }
    }

    /// The first shelf fills the page's width in two rows of large covers, and shows the rest when asked.
    private func grid(_ shelf: Suggestions.Shelf, _ latest: [String: Download]) -> some View {
        let room = max(0, width - Space.margin * 2), columns = max(3, Int((room + Space.lg) / (SongCard.large + Space.lg)))
        let size = max(SongCard.width / 2, ((room - Space.lg * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down))
        let isOpen = open.contains(model.suggestions.folder ?? ""), some = columns * 2
        let songs = isOpen ? shelf.songs : Array(shelf.songs.prefix(some))
        return Group {
            HStack(alignment: .bottom) {
                title(shelf)
                Spacer(minLength: Space.lg)
                if shelf.songs.count > some {
                    Button(isOpen ? "Show Less" : "Show More") { open.formSymmetricDifference([model.suggestions.folder ?? ""]) }
                        .controlSize(.small)
                        .help(isOpen ? "Show two rows of these songs" : "Show all \(shelf.songs.count) songs")
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: Space.lg, alignment: .top), count: columns), alignment: .leading, spacing: Space.xl) {
                ForEach(songs) { SongCard(song: $0, download: latest[$0.link.absoluteString], size: size) }
            }
        }
        .padding(.horizontal, Space.margin)
    }
}

private struct SongCard: View {
    @Environment(AppModel.self) private var model
    static let width: CGFloat = 152
    /// The least width in the grid at the top, when the window has room.
    static let large: CGFloat = 208
    let song: FoundSong
    let download: Download?
    var size = Self.width

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            PlayableCover(song: song, size: size)
            .overlay(alignment: .bottomTrailing) {
                if let seconds = song.seconds {
                    Text(StatusText.duration(seconds)).font(.caption.monospacedDigit())
                        .padding(.horizontal, Space.sm).padding(.vertical, Space.xs)
                        .foregroundStyle(.white).background(Light.scrim, in: .capsule).padding(Space.sm)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                HStack(spacing: Space.xs) {
                    if download == nil, let copy = model.copy(of: song) { OwnedMark(copy: copy, song: song.id, isOnCover: true) }
                    Spacer(minLength: 0)
                    DownloadMark(song: song, download: download, isOnCover: true)
                }.padding(Space.sm)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(song.title).fontWeight(.medium).lineLimit(1)
                HStack(spacing: 0) {
                    SongStatus(download: download, details: song.artist.isEmpty ? " " : song.artist).frame(maxWidth: .infinity, alignment: .leading)
                    MusicPageButton(song: song, look: .bare)
                    LikeButton(title: song.title, look: .bare) { model.moreLike(song) }
                }.padding(.trailing, -Space.xs)
            }
        }
        .frame(width: size, alignment: .leading)
        .contentShape(.rect)
        .help([song.title, song.artist, song.album].filter { !$0.isEmpty }.joined(separator: "\n"))
        .contextMenu { SongMenu(song: song, download: download) }
    }
}
