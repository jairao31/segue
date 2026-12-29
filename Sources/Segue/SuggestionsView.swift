import SwiftUI
import SegueKit

/// Home's songs: a grid of picks and shelves below it, each song with a download mark on its cover.
struct SuggestionsView: View {
    @Environment(AppModel.self) private var model
    let downloads: [Download]
    @State private var width: CGFloat = 0

    var body: some View {
        let suggestions = model.suggestions
        Group {
            if suggestions.isLoading {
                loading
            } else if !suggestions.shelves.isEmpty {
                // Each folder and each Refresh starts at its top.
                ShelfPage(shelves: suggestions.shelves, downloads: downloads.latest(of: suggestions.shelves.flatMap(\.songs), since: suggestions.loadedAt), columns: places.columns, size: places.size)
                    .id(Load(folder: suggestions.folder, time: suggestions.loadedAt))
            } else if !model.hasTracks {
                ContentUnavailableView {
                    Label("No Suggestions Yet", systemImage: "sparkles")
                } description: {
                    Text("Segue suggests songs that go with the ones in your Crate. Search for a song above, or add music you have.")
                } actions: {
                    Button("Add Music to Crate…") { model.chooseMusicToAdd() }
                    Button("How Segue Works") { model.showGuide(Guide.start) }.help("Open the Guide (⌘?)")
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
                loading
            }
        }
        // The least width is 0: else covers made for a wide page keep it wide, and it goes under the sidebar when that comes back.
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Not in .task: another chip would stop it halfway, and the folder would keep an error.
        .onChange(of: [suggestions.folder ?? "", model.hasTracks ? "songs" : ""], initial: true) { Task { await model.loadSuggestionsIfNeeded() } }
    }

    /// The page before its songs are here: the same places, empty and breathing.
    private var loading: some View {
        let (columns, size) = places
        return Color.clear.overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: Space.md) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Finding Songs for You").font(.partTitle).accessibilityAddTraits(.isHeader)
                    Text("Looking on YouTube Music for songs that go with your \(model.suggestions.folder.map { "\($0) folder" } ?? "Crate")…").font(.callout).foregroundStyle(.secondary)
                }
                EmptyCards(columns: columns, size: size)
            }
            .padding(.horizontal, Space.margin).padding(.top, Space.sm)
        }
        .clipped()
        .accessibilityElement(children: .combine)
    }

    /// How many covers fit beside each other, and how large they are.
    private var places: (columns: Int, size: CGFloat) {
        let room = max(0, width - Space.margin * 2), columns = max(3, Int((room + Space.lg) / (SongCard.large + Space.lg)))
        return (columns, max(SongCard.width / 2, ((room - Space.lg * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)))
    }
}

private struct Load: Hashable { let folder: String?, time: Date }

/// The shelves of one load.
private struct ShelfPage: View {
    @Environment(AppModel.self) private var model
    let shelves: [Suggestions.Shelf]
    let downloads: [String: Download]
    let columns: Int
    let size: CGFloat
    @State private var movement = PageMovement()
    /// How many shelves stand on the page. They come one by one, so no frame has to make them all.
    @State private var built = 1
    @State private var isNearEnd = false

    var body: some View {
        ScrollView {
            // Not lazy: a shelf that is made while the page moves stops it for a moment.
            VStack(alignment: .leading, spacing: Space.xxl) {
                if let problem = model.suggestions.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary).padding(.horizontal, Space.margin)
                }
                ForEach(shelves.prefix(built)) { shelf in
                    if shelf.id == shelves.first?.id { ShelfGrid(shelf: shelf, downloads: downloads, columns: columns, size: size) }
                    else { ShelfRow(shelf: shelf, downloads: downloads) }
                }
                if model.suggestions.canAdd || built < shelves.count { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Space.sm).padding(.bottom, Space.margin)
        }
        .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY < $0.containerSize.height } action: { isNearEnd = $1 }
        .onScrollPhaseChange { _, phase in movement.isScrolling = phase.isScrolling }
        .task(id: shelves.count) {
            while built < shelves.count {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled else { return }
                if !movement.isScrolling || isNearEnd { built += 1 }
            }
        }
        // More shelves are ready before the person reaches the end.
        .onChange(of: isNearEnd && built >= shelves.count, initial: true) { _, wants in if wants { Task { await model.addSuggestions() } } }
        .environment(movement)
    }
}

private struct ShelfTitle: View {
    let shelf: Suggestions.Shelf
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(shelf.title).font(.partTitle).lineLimit(1).help(shelf.title).accessibilityAddTraits(.isHeader)
            if !shelf.detail.isEmpty { Text(shelf.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
        }
    }
}

private struct ShelfRow: View {
    @Environment(AppModel.self) private var model
    @Environment(PageMovement.self) private var movement
    let shelf: Suggestions.Shelf
    let downloads: [String: Download]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ShelfTitle(shelf: shelf).padding(.horizontal, Space.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.lg) {
                    ForEach(shelf.songs) { SongCard($0, downloads, model) }
                }
                .padding(.horizontal, Space.margin)
            }
            .scrollIndicators(.never)
            .onScrollPhaseChange { _, phase in movement.isScrolling = phase.isScrolling }
        }
    }
}

/// The first shelf fills the page's width in two rows of large covers, and shows the rest when asked.
private struct ShelfGrid: View {
    @Environment(AppModel.self) private var model
    let shelf: Suggestions.Shelf
    let downloads: [String: Download]
    let columns: Int
    let size: CGFloat
    @State private var isOpen = false

    var body: some View {
        let some = columns * 2, songs = isOpen ? shelf.songs : Array(shelf.songs.prefix(some))
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .bottom) {
                ShelfTitle(shelf: shelf)
                Spacer(minLength: Space.lg)
                if shelf.songs.count > some {
                    Button(isOpen ? "Show Less" : "Show More") { isOpen.toggle() }
                        .controlSize(.small)
                        .help(isOpen ? "Show two rows of these songs" : "Show all \(shelf.songs.count) songs")
                }
            }
            VStack(alignment: .leading, spacing: Space.xl) {
                ForEach(Array(stride(from: 0, to: songs.count, by: columns)), id: \.self) { start in
                    HStack(alignment: .top, spacing: Space.lg) {
                        ForEach(songs[start..<min(start + columns, songs.count)]) { SongCard($0, downloads, model, size: size) }
                    }
                }
            }
        }
        .padding(.horizontal, Space.margin)
    }
}

/// Whether the page or one of its shelves moves. Only the card under the pointer looks at it.
@Observable private final class PageMovement { var isScrolling = false }

/// The places of covers and names while the page loads.
private struct EmptyCards: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let columns: Int
    let size: CGFloat

    var body: some View {
        let grid = VStack(alignment: .leading, spacing: Space.xl) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: Space.lg) {
                    ForEach(0..<columns, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: Space.sm) {
                            RoundedRectangle(cornerRadius: Space.md).frame(width: size, height: size)
                            Capsule().frame(width: size * 0.7, height: Space.md)
                            Capsule().frame(width: size * 0.4, height: Space.md)
                        }
                    }
                }
            }
        }
        .foregroundStyle(Light.raised)
        if still { grid } else {
            grid.phaseAnimator([1, 0.4]) { view, strength in view.opacity(strength) } animation: { _ in Light.breath }
        }
    }
}

/// A song on Home. Its buttons are real only under the pointer: with five in every card, each new shelf stopped the scrolling for a moment.
/// At rest it shows them as a picture, so both must look the same.
private struct SongCard: View {
    @Environment(AppModel.self) private var model
    @Environment(PageMovement.self) private var movement
    static let width: CGFloat = 152
    /// The least width in the grid at the top, when the window has room.
    static let large: CGFloat = 208
    private let song: FoundSong
    private let download: Download?
    private let copy: OwnedSongs.Copy?
    private let size: CGFloat
    /// A song that plays, downloads, or has its card open shows what it does, so its marks are the real ones too.
    private let isBusy: Bool
    @State private var hovering = false

    /// The shelf looks up what changes and hands over the answers. A card that looked itself would be drawn again
    /// with every other card each time a song starts or a download ends.
    init(_ song: FoundSong, _ downloads: [String: Download], _ model: AppModel, size: CGFloat = Self.width) {
        self.song = song
        self.size = size
        download = downloads[song.link.absoluteString]
        copy = download == nil ? model.copy(of: song) : nil
        isBusy = download != nil || model.songPreview.song?.id == song.id || model.ownedCard == song.id
    }

    /// A click on a card at rest, like one while the page still glides, does what the button drawn there does.
    private func click(at place: CGPoint) {
        if place.y > size {
            if place.x > size - 28 { model.moreLike(song) } else if place.x > size - 56 { model.openInYouTubeMusic(song) }
        } else if place.y < 48, place.x > size - 48 {
            model.download(song)
        } else if place.y < 36, place.x < size / 2, copy?.track != nil {
            model.ownedCard = song.id
        } else {
            model.songPreview.toggle(song)
        }
    }

    var body: some View {
        let isLive = isBusy || hovering && !movement.isScrolling
        VStack(alignment: .leading, spacing: Space.sm) {
            SongArt(song: song, size: size)
            .overlay {
                if isLive { PlayLayer(song: song, size: size) }
            }
            .overlay(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 0) {
                    if !isLive { CoverDisc { Image(systemName: "play.fill") } }
                    Spacer(minLength: 0)
                    if let seconds = song.seconds {
                        Text(StatusText.duration(seconds)).font(.caption.monospacedDigit())
                            .padding(.horizontal, Space.sm).padding(.vertical, Space.xs)
                            .foregroundStyle(.white).background(Light.scrim, in: .capsule)
                    }
                }.padding(Space.sm).allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                HStack(spacing: Space.xs) {
                    if let copy { OwnedMark(copy: copy, song: song.id, isOnCover: true, isStill: !isLive) }
                    Spacer(minLength: 0)
                    if isLive { DownloadMark(song: song, download: download, isOnCover: true) }
                    else { CoverDisc { Image(systemName: "arrow.down").fontWeight(.semibold) } }
                }.padding(Space.sm)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(song.title).fontWeight(.medium).lineLimit(1)
                HStack(spacing: 0) {
                    if isLive {
                        SongStatus(download: download, details: song.artist.isEmpty ? " " : song.artist).frame(maxWidth: .infinity, alignment: .leading)
                        MusicPageButton(song: song, look: .bare)
                        LikeButton(title: song.title, look: .bare) { model.moreLike(song) }
                    } else {
                        Text(song.artist.isEmpty ? " " : song.artist).font(.callout).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "arrow.up.right").frame(width: 28, height: 28)
                        LikeMark().frame(width: 20, height: 20).frame(width: 28, height: 28)
                    }
                }
                .foregroundStyle(.secondary)
                .padding(.trailing, -Space.xs)
            }
        }
        .frame(width: size, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture { if !isLive { click(at: $0) } }
        .onHover { hovering = $0 }
        .help([song.title, song.artist, song.album].filter { !$0.isEmpty }.joined(separator: "\n"))
        .contextMenu { SongMenu(song: song, download: download) }
        .accessibilityElement(children: isLive ? .contain : .ignore)
        .accessibilityLabel([song.title, song.artist, copy?.words ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityActions {
            Button("Play") { model.songPreview.toggle(song) }
            Button("Download") { model.download(song) }
            Button("More Like This") { model.moreLike(song) }
            Button("Open in YouTube Music") { model.openInYouTubeMusic(song) }
        }
    }
}
