import SwiftUI
import SegueKit

/// How much room the player has. A small window leaves out the volume and the speed.
nonisolated enum PlayerRoom {
    case small, middle, wide
    init(width: CGFloat) { self = width < 632 ? .small : width < 892 ? .middle : .wide }

    var cover: CGFloat { self == .wide ? 64 : 48 }
    var name: CGFloat { self == .wide ? 168 : 96 }
}

/// The row above the line of the song, in the same order in every player:
/// what you do to the song at the left, playing in the middle, where to go from here at the right.
struct PlayerControls<Tools: View, Main: View, Places: View>: View {
    let room: PlayerRoom
    @ViewBuilder var tools: Tools
    @ViewBuilder var main: Main
    @ViewBuilder var places: Places

    var body: some View {
        // In a small window the icons stand side by side, so all of them fit.
        let gap = room == .small ? 0 : Space.xs
        HStack(spacing: gap + Space.xs) {
            HStack(spacing: gap) { tools }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: gap + Space.xs) { main }
            HStack(spacing: gap) { places }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .buttonStyle(BarIcon()).labelStyle(.iconOnly).menuIndicator(.hidden)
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
    /// The bar itself: where it stands over the page, and how much room it has.
    func playerBar(room: Binding<PlayerRoom>) -> some View {
        padding(.horizontal, Space.lg).padding(.vertical, Space.md)
            .floatingBar()
            .padding(.horizontal, Space.lg).padding(.bottom, Space.lg).padding(.top, Space.sm)
            // The least width is 0, so the player takes the space there is and never pushes the page wider.
            .frame(minWidth: 0, maxWidth: 1040)
            .onGeometryChange(for: PlayerRoom.self) { PlayerRoom(width: $0.size.width) } action: { room.wrappedValue = $0 }
    }
}
