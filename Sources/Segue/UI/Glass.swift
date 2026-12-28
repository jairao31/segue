import SwiftUI
import SegueKit

/// Flat tones on an evenly lit page. What floats over a page, the player and the notices, is solid: glass there let the covers show through the controls.
/// Everything else is one flat tone with a hairline: no gradients, bright rims, or shadows on small parts.
enum Light {
    /// Cards on a page.
    static let card = Color(lightMode: (1, 0.62), darkMode: (1, 0.05))
    /// The sidebar is a step quieter than the page, so the page comes first.
    static let side = Color(lightMode: (1, 0.36), darkMode: (0, 0.20))
    /// The edge of a card.
    static let line = Color(lightMode: (0, 0.07), darkMode: (1, 0.08))
    /// Buttons and chips.
    static let raised = Color(lightMode: (0, 0.06), darkMode: (1, 0.10))
    static let raisedHover = Color(lightMode: (0, 0.10), darkMode: (1, 0.16))
    /// The chosen row or tab.
    static let chosen = Color(lightMode: (1, 0.95), darkMode: (1, 0.15))
    /// Fields and the empty part of a bar.
    static let well = Color(lightMode: (0, 0.06), darkMode: (0, 0.26))
    /// Where two songs play together.
    static let zone = Color(lightMode: (1, 0.65), darkMode: (1, 0.10))
    /// Behind white marks on a picture, whatever the picture is.
    static let scrim = Color(lightMode: (0, 0.56), darkMode: (0, 0.56))
    static let scrimHover = Color(lightMode: (0, 0.78), darkMode: (0, 0.78))
    /// Under the one large cover of the full player. Nothing else has a shadow.
    static let coverShadow = Color(lightMode: (0, 0.24), darkMode: (0, 0.36))
    /// The time the room takes to change color.
    static let fade = Animation.easeInOut(duration: 0.9)
    static let quick = Animation.easeOut(duration: 0.18)
    /// Empty places while a page loads.
    static let breath = Animation.easeInOut(duration: 0.8)
}

extension EnvironmentValues {
    /// The size of the main window, so the sidebar and the page show parts of one room.
    @Entry var roomSize = CGSize.zero
}

/// The window is a room in the colors of the two songs. The light is even: a wash of both colors from edge to edge,
/// and a little more of each in its own corner, so no side of the window is bright while the other is black.
struct Room: View {
    @Environment(\.roomSize) private var window
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    private var store = ThemeStore.shared

    var body: some View {
        let a = store.deckA.map { CamelotColor.tint($0) } ?? StudioStyle.lilac
        let b = store.deckB.map { CamelotColor.tint($0) } ?? (store.deckA == nil ? StudioStyle.sky : a)
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            light(a, b)
                .frame(width: max(window.width, place.width), height: max(window.height, place.height))
                .offset(x: -max(0, place.minX), y: -max(0, place.minY)) // grid: ok the room starts at the window's corner
        }
        .clipped()
        .animation(still ? nil : Light.fade, value: [store.deckA, store.deckB])
        .accessibilityHidden(true)
    }

    private func light(_ a: Color, _ b: Color) -> some View {
        let wash = scheme == .dark ? 0.09 : 0.16, corner = scheme == .dark ? 0.07 : 0.16
        return ZStack {
            StudioStyle.floor
            LinearGradient(colors: [a.opacity(wash), b.opacity(wash)], startPoint: .topLeading, endPoint: .bottomTrailing)
            lamp(a, corner, at: .topLeading)
            lamp(b, corner, at: .bottomTrailing)
        }
    }

    private func lamp(_ color: Color, _ strength: Double, at center: UnitPoint) -> some View {
        EllipticalGradient(colors: [color.opacity(strength), color.opacity(0)], center: center, startRadiusFraction: 0, endRadiusFraction: 0.9)
    }
}

/// A card on the page.
private struct Surface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .background(opaque ? StudioStyle.panel : Light.card, in: shape)
            .overlay { shape.strokeBorder(Light.line, lineWidth: 1).allowsHitTesting(false) }
    }
}

/// One flat tone: quiet, or a color.
private struct Gel<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color?
    var isShown: Bool

    func body(content: Content) -> some View {
        content.background { if isShown { shape.fill(tint ?? Light.raised) } }
    }
}

extension View {
    func surface(radius: CGFloat = Space.xl) -> some View { modifier(Surface(radius: radius)) }
    func gel(_ shape: some InsettableShape = Capsule(), tint: Color? = nil, isShown: Bool = true) -> some View {
        modifier(Gel(shape: shape, tint: tint, isShown: isShown))
    }
    /// The bars that float over a page. Solid, so nothing of the page shows through the controls.
    func floatingBar() -> some View {
        let shape = RoundedRectangle(cornerRadius: Space.xxl)
        return background(StudioStyle.bar, in: shape).overlay { shape.strokeBorder(Light.line, lineWidth: 1).allowsHitTesting(false) }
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
