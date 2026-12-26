import SwiftUI
import SegueKit

/// Light on glass. Real Liquid Glass (`glassEffect`) is only for what floats: the sidebar, the toolbar and the player.
/// Cards on a page are drawn: a clear fill with a lit rim. That stays smooth with hundreds of rows.
enum Light {
    static let cardTop = Color(lightMode: (1, 0.78), darkMode: (1, 0.095))
    static let cardBottom = Color(lightMode: (1, 0.48), darkMode: (1, 0.045))
    static let rimTop = Color(lightMode: (1, 1), darkMode: (1, 0.26))
    static let rimBottom = Color(lightMode: (0, 0.10), darkMode: (1, 0.05))
    /// Raised parts: buttons, chips and the chosen row.
    static let gelTop = Color(lightMode: (1, 1), darkMode: (1, 0.20))
    static let gelBottom = Color(lightMode: (1, 0.72), darkMode: (1, 0.09))
    /// Sunken parts: fields and the empty part of a bar.
    static let well = Color(lightMode: (0, 0.07), darkMode: (0, 0.30))
    /// Where two songs play together.
    static let zone = Color(lightMode: (1, 0.65), darkMode: (1, 0.10))
    static let shadow = Color(lightMode: (0, 0.14), darkMode: (0, 0.40))
    /// The time the room takes to change color.
    static let fade = Animation.easeInOut(duration: 0.9)
    static let quick = Animation.easeOut(duration: 0.18)
}

extension EnvironmentValues {
    /// The size of the main window, so the sidebar and the page show parts of one room.
    @Entry var roomSize = CGSize.zero
}

/// The window is a room, lit from two sides by the songs on the decks.
struct Room: View {
    @Environment(\.roomSize) private var window
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    private var store = ThemeStore.shared

    var body: some View {
        let a = store.deckA.map { CamelotColor.tint($0) } ?? StudioStyle.lilac
        let b = store.deckB.map { CamelotColor.tint($0) } ?? (store.deckA == nil ? StudioStyle.sky : a)
        let strength = scheme == .dark ? 0.42 : 0.50
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            light(a, b, strength)
                .frame(width: max(window.width, place.width), height: max(window.height, place.height))
                .offset(x: -max(0, place.minX), y: -max(0, place.minY)) // grid: ok the room starts at the window's corner
        }
        .clipped()
        .animation(still ? nil : Light.fade, value: [store.deckA, store.deckB])
        .accessibilityHidden(true)
    }

    private func light(_ a: Color, _ b: Color, _ strength: Double) -> some View {
        ZStack {
            StudioStyle.floor
            lamp(a, strength, at: UnitPoint(x: 0.06, y: 0.02))
            lamp(b, strength * 0.9, at: UnitPoint(x: 0.96, y: 0.96))
        }
    }

    private func lamp(_ color: Color, _ strength: Double, at center: UnitPoint) -> some View {
        EllipticalGradient(stops: [.init(color: color.opacity(strength), location: 0),
                                   .init(color: color.opacity(strength * 0.45), location: 0.45),
                                   .init(color: color.opacity(0), location: 1)],
                           center: center, startRadiusFraction: 0, endRadiusFraction: 0.72)
    }
}

/// A sheet of glass that lies on the page.
private struct Surface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .background {
                if opaque { shape.fill(StudioStyle.panel) }
                else { shape.fill(LinearGradient(colors: [Light.cardTop, Light.cardBottom], startPoint: .top, endPoint: .bottom)) }
            }
            .overlay { shape.strokeBorder(Rim.style, lineWidth: 1).allowsHitTesting(false) }
    }
}

enum Rim {
    /// Light from above catches the top edge.
    static var style: LinearGradient { LinearGradient(colors: [Light.rimTop, Light.rimBottom], startPoint: .top, endPoint: .bottom) }
}

/// A raised, slightly glossy shape. `tint` fills it with a color.
private struct Gel<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color?
    var isShown: Bool

    func body(content: Content) -> some View {
        content.background {
            if isShown {
                ZStack {
                    if let tint {
                        shape.fill(tint)
                        shape.fill(LinearGradient(colors: [.white.opacity(0.34), .clear, .black.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                    } else {
                        shape.fill(LinearGradient(colors: [Light.gelTop, Light.gelBottom], startPoint: .top, endPoint: .bottom))
                    }
                    shape.strokeBorder(tint == nil ? Rim.style : LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
                .compositingGroup()
                .shadow(color: Light.shadow, radius: 3, y: 1)
            }
        }
    }
}

extension View {
    func surface(radius: CGFloat = Space.xl) -> some View { modifier(Surface(radius: radius)) }
    func gel(_ shape: some InsettableShape = Capsule(), tint: Color? = nil, isShown: Bool = true) -> some View {
        modifier(Gel(shape: shape, tint: tint, isShown: isShown))
    }
    /// The glass of the bars that float over a page.
    func floatingGlass() -> some View {
        glassEffect(.regular, in: .rect(cornerRadius: Space.xxl))
    }
    /// The one main action of a page.
    func mainAction() -> some View { buttonStyle(MainAction()) }
}

/// The system's prominent button turns gray in a window behind others, and then dark text on it cannot be read.
private struct MainAction: ButtonStyle {
    @Environment(\.controlSize) private var size
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let height: CGFloat = size == .large || size == .extraLarge ? 28 : size == .small || size == .mini ? 20 : 24
        configuration.label
            .fontWeight(.semibold).lineLimit(1).fixedSize()
            .foregroundStyle(isEnabled ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.tertiary))
            .padding(.horizontal, Space.md).frame(height: height)
            .gel(tint: isEnabled ? Palette.accent : nil)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(.capsule)
    }
}

/// The round play button.
struct PlayDisc<Mark: View>: View {
    var size: CGFloat = 36
    @ViewBuilder var mark: Mark

    var body: some View {
        mark
            .font(size > 40 ? .title2 : .title3).foregroundStyle(Palette.onAccent)
            .frame(width: size, height: size)
            .gel(Circle(), tint: Palette.accent)
            .contentShape(.circle)
    }
}

/// A large cover leans toward the pointer and catches the light.
private struct Tilt: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var point: CGPoint?
    let size: CGFloat

    func body(content: Content) -> some View {
        let x = point.map { $0.x / size - 0.5 } ?? 0, y = point.map { $0.y / size - 0.5 } ?? 0
        content
            .overlay {
                RoundedRectangle(cornerRadius: Space.md)
                    .fill(RadialGradient(colors: [.white.opacity(0.28), .clear], center: UnitPoint(x: x + 0.5, y: y + 0.5), startRadius: 0, endRadius: size * 0.7))
                    .opacity(point == nil ? 0 : 1).allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(still ? 0 : 9 * x), axis: (0, 1, 0), perspective: 0.6)
            .rotation3DEffect(.degrees(still ? 0 : -9 * y), axis: (1, 0, 0), perspective: 0.6)
            .shadow(color: Light.shadow, radius: point == nil ? 6 : 12, y: point == nil ? 3 : 8)
            .onContinuousHover { phase in
                withAnimation(still ? nil : Light.quick) {
                    if case .active(let place) = phase { point = place } else { point = nil }
                }
            }
    }
}

extension View {
    func tilts(size: CGFloat) -> some View { modifier(Tilt(size: size)) }
}

/// Small covers in a list stay still.
struct TiltIfLarge: ViewModifier {
    let size: CGFloat
    func body(content: Content) -> some View {
        if size > 64 { content.tilts(size: size) } else { content }
    }
}
