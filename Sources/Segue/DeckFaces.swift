import SwiftUI
import SegueKit

// How each control of the controller guide looks. They draw a value and know nothing of the mouse: that is `ControlView` in DeckGuideView.swift.

/// The colors of the drawing. A deck and its channel have the key color of the song on that deck. What both share is black or white.
enum DeckInk {
    static func key(_ side: Blend.Side) -> CamelotKey? { side == .a ? ThemeStore.shared.deckA : ThemeStore.shared.deckB }
    /// A lit button, a platter.
    static func fill(_ side: Blend.Side?) -> AnyShapeStyle { side.map { AnyShapeStyle(CamelotColor.tint(key($0))) } ?? AnyShapeStyle(.primary) }
    /// Words on that fill.
    static func onFill(_ side: Blend.Side?) -> Color { side == nil ? StudioStyle.panel : StudioStyle.ink }
    /// Thin lines, on light and dark.
    static func line(_ side: Blend.Side?) -> AnyShapeStyle { side.map { AnyShapeStyle(CamelotColor.bar(key($0))) } ?? AnyShapeStyle(.primary) }
}

/// Its scale is a thin line around it, filled from the middle or from the left end.
struct KnobFace: View {
    let value: Double
    let hasCentre: Bool
    let side: Blend.Side?
    /// The scale is open at the bottom.
    private static let sweep = 280.0

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.width, line = max(2, size * 0.07)
            let rest = hasCentre ? 0.5 : 0
            ZStack {
                scale(from: 0, to: 1).stroke(Light.raisedHover, style: StrokeStyle(lineWidth: line, lineCap: .round)).padding(-size * 0.1)
                if value != rest {
                    scale(from: min(value, rest), to: max(value, rest)).stroke(DeckInk.line(side), style: StrokeStyle(lineWidth: line, lineCap: .round)).padding(-size * 0.1)
                }
                Circle().fill(Light.raisedHover)
                    .overlay(alignment: .top) { Capsule().fill(.primary).frame(width: line, height: size * 0.32).padding(.top, size * 0.08) }
                    .rotationEffect(.degrees((value - 0.5) * Self.sweep))
                    .padding(size * 0.03)
            }
        }
    }

    private func scale(from: Double, to: Double) -> some Shape {
        let whole = Self.sweep / 360
        return Circle().trim(from: from * whole, to: to * whole).rotation(.degrees(90 + (360 - Self.sweep) / 2))
    }
}

/// The rotary selector turns without an end, so it has no scale.
struct SelectorFace: View {
    let angle: Double

    var body: some View {
        Circle().fill(Light.raisedHover)
            .overlay { Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 2, dash: [2, 4])).padding(2) }
            .overlay(alignment: .top) { Circle().fill(.primary).frame(width: 4, height: 4).padding(.top, Space.sm) }
            .rotationEffect(.degrees(angle))
    }
}

struct FaderFace: View {
    let value: Double
    let isVertical: Bool
    let side: Blend.Side?

    static func capLength(in size: CGSize, isVertical: Bool) -> CGFloat { isVertical ? size.height * 0.14 + 4 : size.height * 0.5 }
    static func travel(in size: CGSize, isVertical: Bool) -> CGFloat {
        max(1, (isVertical ? size.height : size.width) - capLength(in: size, isVertical: isVertical))
    }
    static func value(at point: CGPoint, in size: CGSize, isVertical: Bool) -> Double {
        let half = capLength(in: size, isVertical: isVertical) / 2, travel = travel(in: size, isVertical: isVertical)
        return min(1, max(0, isVertical ? 1 - (point.y - half) / travel : (point.x - half) / travel))
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size, cap = Self.capLength(in: size, isVertical: isVertical), travel = Self.travel(in: size, isVertical: isVertical)
            ZStack(alignment: .topLeading) {
                Marks(isVertical: isVertical, inset: cap / 2).stroke(Light.raisedHover, lineWidth: 1)
                Capsule().fill(Light.raisedHover)
                    .frame(width: isVertical ? 4 : size.width, height: isVertical ? size.height : 4)
                    .frame(width: size.width, height: size.height)
                Cap(isVertical: isVertical, side: side)
                    .frame(width: isVertical ? size.width : cap, height: isVertical ? cap : size.height)
                    .offset(x: isVertical ? 0 : value * travel, y: isVertical ? (1 - value) * travel : 0) // grid: ok the cap is where the value is
            }
        }
    }

    private struct Cap: View {
        let isVertical: Bool
        let side: Blend.Side?

        var body: some View {
            RoundedRectangle(cornerRadius: 4).fill(StudioStyle.panel)
                .overlay { RoundedRectangle(cornerRadius: 4).fill(Light.raisedHover) }
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Light.line) }
                .overlay { Capsule().fill(DeckInk.line(side)).frame(width: isVertical ? nil : 2, height: isVertical ? 2 : nil).padding(4) }
        }
    }

    private struct Marks: Shape {
        let isVertical: Bool
        let inset: CGFloat

        func path(in rect: CGRect) -> Path {
            Path { path in
                for step in 0...8 {
                    let part = CGFloat(step) / 8, isLong = step % 4 == 0
                    if isVertical {
                        let y = inset + part * (rect.height - inset * 2), side = rect.width * (isLong ? 0.08 : 0.2)
                        path.move(to: CGPoint(x: side, y: y)); path.addLine(to: CGPoint(x: rect.width - side, y: y))
                    } else {
                        let x = inset + part * (rect.width - inset * 2), side = rect.height * (isLong ? 0.08 : 0.24)
                        path.move(to: CGPoint(x: x, y: side)); path.addLine(to: CGPoint(x: x, y: rect.height - side))
                    }
                }
            }
        }
    }
}

/// The platter has the color of the song on its deck. While the deck plays it turns, unless Reduce Motion is on.
struct WheelFace: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.self) private var environment
    let part: DeckPart

    var body: some View {
        ZStack {
            Circle().fill(Light.raised)
            Platter(angle: part.angle, spinsSince: still ? nil : part.spinsSince, grips: color(Light.raisedHover),
                    top: color(CamelotColor.tint(part.control.side.flatMap(DeckInk.key))), ring: color(StudioStyle.ink.opacity(0.3)), mark: color(StudioStyle.ink.opacity(0.75)))
        }
    }

    private func color(_ color: Color) -> CGColor { color.resolve(in: environment).cgColor }
}

/// Core Animation turns the platter. In SwiftUI, two turning wheels took a sixth of a processor core. Measure with `APP_SNAPSHOT_PAGES=deck-cost tools/snap.sh`.
private struct Platter: NSViewRepresentable {
    let angle: Double
    let spinsSince: Date?
    let grips: CGColor, top: CGColor, ring: CGColor, mark: CGColor

    func makeNSView(context: Context) -> PlatterView { PlatterView() }
    func updateNSView(_ view: PlatterView, context: Context) {
        view.paint(grips: grips, top: top, ring: ring, mark: mark)
        view.turn(to: angle, spinsSince: spinsSince)
    }
}

private final class PlatterView: NSView {
    private let disc = CALayer()
    private let grips = CAShapeLayer(), top = CAShapeLayer(), ring = CAShapeLayer(), mark = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for part in [grips, top, ring, mark] { disc.addSublayer(part) }
        ring.fillColor = nil
        layer?.addSublayer(disc)
    }

    required init?(coder: NSCoder) { nil }

    /// Positive degrees turn to the right, as in SwiftUI.
    override var isFlipped: Bool { true }
    /// The mouse belongs to the control around it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let size = min(bounds.width, bounds.height), square = CGRect(x: 0, y: 0, width: size, height: size)
        withoutFading {
            disc.bounds = square
            disc.position = CGPoint(x: bounds.midX, y: bounds.midY)
            for part in [grips, top, ring, mark] { part.frame = square; part.contentsScale = window?.backingScaleFactor ?? 2 }
            let dots = CGMutablePath(), dot = size * 0.045
            for step in 0..<24 {
                let turn = Double(step) / 24 * 2 * .pi
                dots.addEllipse(in: CGRect(x: size / 2 + cos(turn) * size * 0.445 - dot / 2, y: size / 2 + sin(turn) * size * 0.445 - dot / 2, width: dot, height: dot))
            }
            grips.path = dots
            top.path = CGPath(ellipseIn: square.insetBy(dx: size * 0.11, dy: size * 0.11), transform: nil)
            ring.lineWidth = max(2, size * 0.02)
            ring.path = CGPath(ellipseIn: square.insetBy(dx: size * 0.35 + ring.lineWidth / 2, dy: size * 0.35 + ring.lineWidth / 2), transform: nil)
            let width = max(4, size * 0.03)
            mark.path = CGPath(roundedRect: CGRect(x: size / 2 - width / 2, y: size * 0.14, width: width, height: size * 0.12), cornerWidth: width / 2, cornerHeight: width / 2, transform: nil)
        }
    }

    func paint(grips: CGColor, top: CGColor, ring: CGColor, mark: CGColor) {
        withoutFading {
            self.grips.fillColor = grips; self.top.fillColor = top; self.ring.strokeColor = ring; self.mark.fillColor = mark
        }
    }

    func turn(to angle: Double, spinsSince: Date?) {
        let now = angle + (spinsSince.map { Date.now.timeIntervalSince($0) * DeckPart.degreesPerSecond } ?? 0)
        let from = now.truncatingRemainder(dividingBy: 360) * .pi / 180
        withoutFading { disc.transform = CATransform3DMakeRotation(from, 0, 0, 1) }
        disc.removeAnimation(forKey: "spin")
        guard spinsSince != nil else { return }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = from
        spin.toValue = from + 2 * .pi
        spin.duration = 360 / DeckPart.degreesPerSecond
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        disc.add(spin, forKey: "spin")
    }

    private func withoutFading(_ change: () -> Void) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

struct ButtonFace: View {
    let control: DeckControl
    let isLit: Bool
    let size: CGSize

    var body: some View {
        ZStack {
            shape.fill(isLit ? DeckInk.fill(control.side) : AnyShapeStyle(Light.raisedHover))
            if !control.label.isEmpty {
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .fontWidth(size.width < 28 ? .compressed : .condensed)
                    .minimumScaleFactor(0.65).lineLimit(1)
                    .foregroundStyle(isLit ? DeckInk.onFill(control.side) : .primary)
                    .padding(.horizontal, 1)
            }
        }
    }

    private var shape: AnyShape {
        switch control.shape {
        case .wheel, .knob: AnyShape(Circle())
        case .pad, .slider: AnyShape(RoundedRectangle(cornerRadius: 4))
        case .button: AnyShape(RoundedRectangle(cornerRadius: Space.sm))
        }
    }

    /// Words that still fit on a small drawing. The tooltip and VoiceOver have the full name.
    private var label: String {
        switch control.id {
        case "left.shift", "right.shift": size.width < 24 ? "⇧" : control.label
        case "mixer.smartcfx": size.width < 24 ? "FX" : control.label
        case "mixer.smartfader": size.width < 28 ? "SF" : control.label
        default: control.label
        }
    }
}
