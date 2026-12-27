import SwiftUI

/// The jog wheel and "segue". The dot takes the color of the song that plays, like the light on a deck.
/// The app icon (Icon/AppIcon.icon) is the same wheel.
struct Wordmark: View {
    /// The height of the letters without the tail of the g. The wheel is a little taller.
    let letters: CGFloat
    /// Off beside the app icon, which is the wheel already.
    var showsWheel = true
    /// The size of the name beside the wheel. Under 1 there is room around it for the song's bars.
    var nameScale: CGFloat = 1

    var body: some View {
        ZStack {
            if showsWheel {
                WordmarkShape(part: .wheel).fill(.primary)
                WordmarkShape(part: .dot).fill(Palette.accentOnInk)
            }
            WordmarkShape(part: .name, nameScale: nameScale).fill(.primary)
        }
        .frame(width: letters * WordmarkShape.size.width / 100, height: letters * WordmarkShape.size.height / 100)
        .padding(.leading, showsWheel ? 0 : -letters * WordmarkShape.nameStart / 100)
        .accessibilityElement().accessibilityLabel("Segue")
    }
}

/// Drawn on a canvas where the letters are 100 high. The letters are circles and straight lines of one weight.
struct WordmarkShape: Shape {
    enum Part { case wheel, dot, name }
    let part: Part
    var nameScale: CGFloat = 1

    static let size = CGSize(width: 680, height: 160)
    /// Where the name begins, after the wheel.
    static let nameStart: CGFloat = 166
    static let top: CGFloat = 10
    private static let weight: CGFloat = 13.5

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / Self.size.width, rect.height / Self.size.height)
        return shape.applying(CGAffineTransform(translationX: 0, y: Self.top).concatenating(CGAffineTransform(scaleX: scale, y: scale)))
    }

    private var shape: Path {
        switch part {
        case .wheel: Path(ellipseIn: Self.wheel)
        case .dot: Path(ellipseIn: Self.dot)
        // It shrinks toward the wheel, on the wheel's middle line.
        case .name: Self.name.applying(CGAffineTransform(translationX: Self.nameStart, y: Self.wheel.midY).scaledBy(x: nameScale, y: nameScale)
            .translatedBy(x: -Self.nameStart, y: -Self.wheel.midY))
        }
    }

    static let wheel = circle(60, 50, 60)
    static let dot = circle(84, 26, 12)

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGRect {
        CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
    }

    private static let name: Path = {
        let letters: [(CGFloat, Path)] = [(0, s), (72, e), (186, g), (304, u), (407, e)]
        return letters.reduce(into: Path()) { word, letter in
            word.addPath(letter.1.strokedPath(StrokeStyle(lineWidth: weight, miterLimit: 10)),
                         transform: CGAffineTransform(translationX: nameStart + letter.0, y: 0))
        }
    }()

    private static let s = Path { p in
        arc(&p, 35, 28.25, 21.75, -32, -90)
        arc(&p, 28.5, 28.25, 21.75, -90, -270)
        arc(&p, 36, 71.75, 21.75, -90, 90)
        arc(&p, 28, 71.75, 21.75, 90, 148)
    }
    private static let e = Path { p in
        p.move(to: CGPoint(x: 6.5, y: 50))
        p.addLine(to: CGPoint(x: 93.5, y: 50))
        arc(&p, 50, 50, 43.5, 0, -318)
    }
    private static let g = Path { p in
        p.addEllipse(in: circle(50, 50, 43.5))
        p.move(to: CGPoint(x: 93.5, y: 0))
        arc(&p, 50, 99, 43.5, 0, 152)
    }
    private static let u = Path { p in
        p.move(to: CGPoint(x: 6.5, y: 0))
        arc(&p, 44.5, 55.5, 38, 180, 0)
        p.move(to: CGPoint(x: 82.5, y: 0))
        p.addLine(to: CGPoint(x: 82.5, y: 100))
    }

    /// Joins the arc to what is drawn so far with a straight line. Degrees grow clockwise on screen.
    private static func arc(_ p: inout Path, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ from: Double, _ to: Double) {
        p.addArc(center: CGPoint(x: x, y: y), radius: radius, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: to < from)
    }
}
