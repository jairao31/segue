import SwiftUI
import SegueKit

/// For You: shelves of songs that go with the Crate, each with a download mark on its cover.
struct SuggestionsView: View {
    @Environment(AppModel.self) private var model
    let downloads: [Download]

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
                    Text("Finding songs that go with your Crate…").foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: model.hasTracks) { await model.loadSuggestionsIfNeeded() }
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
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(shelf.title).font(.partTitle).lineLimit(1).help(shelf.title).accessibilityAddTraits(.isHeader)
                            if !shelf.detail.isEmpty { Text(shelf.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        .padding(.horizontal, Space.margin)
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: Space.lg) {
                                ForEach(shelf.songs) { SongCard(song: $0, download: latest[$0.link.absoluteString]) }
                            }
                            .padding(.horizontal, Space.margin)
                        }
                        .scrollIndicators(.never)
                    }
                }
            }
            .padding(.top, Space.sm).padding(.bottom, Space.margin)
        }
        .opacity(model.suggestions.isLoading ? 0.5 : 1)
    }
}

private struct SongCard: View {
    @Environment(AppModel.self) private var model
    static let width: CGFloat = 152
    let song: FoundSong
    let download: Download?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            PlayableCover(song: song, size: Self.width)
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
        .frame(width: Self.width, alignment: .leading)
        .contentShape(.rect)
        .help([song.title, song.artist, song.album].filter { !$0.isEmpty }.joined(separator: "\n"))
        .contextMenu { SongMenu(song: song, download: download) }
    }
}
