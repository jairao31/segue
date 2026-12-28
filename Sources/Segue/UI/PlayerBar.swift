import SwiftUI
import SegueKit

/// How much room the player has. The volume goes first, and in a small window the line of the song goes below.
nonisolated enum PlayerRoom {
    case small, middle, wide
    init(width: CGFloat, isPair: Bool = false) {
        self = width < (isPair ? 632 : 860) ? .small : width < (isPair ? 892 : 1080) ? .middle : .wide
    }
}

/// The player of one song: everything on one center line, over the width of the page.
/// The song at the left, then playing and its line, and all other controls together in the right corner.
struct SongPlayer<Song: View, Main: View, Line: View, Tools: View, Places: View>: View {
    @Binding var room: PlayerRoom
    @ViewBuilder var song: Song
    @ViewBuilder var main: Main
    @ViewBuilder var line: Line
    /// What you do to the song.
    @ViewBuilder var tools: Tools
    /// Where to go from here, the volume, and close.
    @ViewBuilder var places: Places

    var body: some View {
        VStack(spacing: Space.sm) {
            HStack(spacing: room == .small ? Space.md : Space.lg) {
                song
                HStack(spacing: Space.xs) { main }
                if room == .small { Spacer(minLength: 0) } else { line.frame(maxWidth: .infinity) }
                HStack(spacing: room == .small ? 0 : Space.xs) {
                    tools
                    Rectangle().fill(Light.raisedHover).frame(width: 1, height: Space.xl).padding(.horizontal, Space.xs)
                    places
                }
            }
            if room == .small { line }
        }
        .buttonStyle(BarIcon()).labelStyle(.iconOnly).menuIndicator(.hidden)
        .playerBar(room: $room)
        .accessibilityElement(children: .contain).accessibilityLabel("Player")
    }
}

/// The cover and the name in the player.
struct PlayerSong<Art: View, Details: View>: View {
    let title: String
    let artist: String
    let room: PlayerRoom
    /// Without details below, a long title takes their place.
    var titleLines = 1
    @ViewBuilder var art: (CGFloat) -> Art
    @ViewBuilder var details: Details

    var body: some View {
        HStack(spacing: Space.md) {
            art(room == .wide ? 56 : room == .middle ? 48 : 40)
            VStack(alignment: .leading, spacing: Space.xs) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.headline).lineLimit(room == .small ? 1 : titleLines).help(title)
                    Text(artist).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                details
            }.frame(width: room == .wide ? 176 : room == .middle ? 144 : 88, alignment: .leading)
        }
    }
}

/// An icon in the player, with a disc under the pointer.
struct BarIcon: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        @Environment(\.isEnabled) private var isEnabled
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .lineLimit(1).fixedSize()
                .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .padding(.horizontal, Space.xs)
                .frame(minWidth: 28, minHeight: 28)
                .background(hovering && isEnabled ? Light.raisedHover : .clear, in: .capsule)
                .opacity(configuration.isPressed ? 0.6 : 1)
                .contentShape(.capsule).onHover { hovering = $0 }
        }
    }
}

struct VolumeFader: View {
    @Binding var volume: Double

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "speaker.wave.2").foregroundStyle(.secondary).accessibilityHidden(true)
            Fader(title: "Volume", value: $volume).frame(width: 64)
        }.fixedSize().padding(.horizontal, Space.xs)
    }
}

extension View {
    /// The bar itself: where it stands over the page, and how much room it has. Two songs keep to the width of the Practice page.
    func playerBar(room: Binding<PlayerRoom>, isPair: Bool = false) -> some View {
        padding(.horizontal, Space.lg).padding(.vertical, Space.md)
            .floatingBar()
            .padding(.horizontal, isPair ? Space.lg : Space.margin).padding(.bottom, Space.lg).padding(.top, Space.sm)
            // The least width is 0, so the player takes the space there is and never pushes the page wider.
            .frame(minWidth: 0, maxWidth: isPair ? 1040 : .infinity)
            .onGeometryChange(for: PlayerRoom.self) { PlayerRoom(width: $0.size.width, isPair: isPair) } action: { room.wrappedValue = $0 }
    }
}
