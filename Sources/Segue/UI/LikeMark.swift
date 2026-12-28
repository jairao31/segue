import SegueKit
import SwiftUI

/// The icon of More Like This: a record, and the edges of two more behind it.
struct LikeMark: Shape {
    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 4.75, step: CGFloat = 3.1, gap: CGFloat = 1, middle: CGFloat = 8
        func circle(_ x: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: middle - r, width: r * 2, height: r * 2)) }
        var mark = circle(5, radius).subtracting(circle(5, 1.5))
        for x in [5 + step, 5 + step * 2] { mark.addPath(circle(x, radius).subtracting(circle(x - step, radius + gap))) }
        let scale = min(rect.width, rect.height) / 16
        return mark.applying(CGAffineTransform(translationX: rect.midX - 8 * scale, y: rect.midY - 8 * scale).scaledBy(x: scale, y: scale))
    }
}

/// A round icon that does something with one song: More Like This, Open in YouTube Music.
struct SongIcon<Mark: View>: View {
    /// In a row with a disc behind it, quiet beside a name, or among other plain icons.
    enum Look { case row, bare, icon }

    let help: String
    let name: String
    var look = Look.row
    let action: () -> Void
    @ViewBuilder let mark: Mark
    @State private var hovering = false

    var body: some View {
        let size: CGFloat = look == .row ? 32 : 28
        Button(action: action) {
            mark.foregroundStyle(look == .bare && !hovering ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .frame(width: 20, height: 20)
                .frame(width: size, height: size)
                .background(hovering ? Light.raisedHover : look == .row ? Light.raised : .clear, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .help(help).accessibilityLabel(name)
    }
}

/// Opens songs like one song. The same button on every song of Get Music and the Crate.
struct LikeButton: View {
    let title: String
    var look = SongIcon<LikeMark>.Look.row
    let action: () -> Void

    var body: some View {
        SongIcon(help: "More like this: find songs that go with it (⌃⌘Y)", name: "More Like \(title)", look: look, action: action) { LikeMark() }
    }
}

/// Opens a song's own page, where it can go into a playlist. On every song of Get Music and in the player.
struct MusicPageButton: View {
    typealias Look = SongIcon<Image>.Look
    @Environment(AppModel.self) private var model
    private let title: String
    private let look: Look
    private let open: (AppModel) -> Void

    init(song: FoundSong, look: Look = .row) { title = song.title; self.look = look; open = { $0.openInYouTubeMusic(song) } }
    init(track: Track, look: Look) { title = track.title; self.look = look; open = { $0.openInYouTubeMusic(track) } }

    var body: some View {
        SongIcon(help: "Open in YouTube Music, to save it to a playlist\(look == .icon ? " (⌃⌘U)" : "")", name: "Open \(title) in YouTube Music", look: look) { open(model) } mark: {
            Image(systemName: "arrow.up.right")
        }
    }
}
