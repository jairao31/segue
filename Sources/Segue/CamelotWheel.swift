import SwiftUI
import SegueKit

/// Wheel colours come from the key's place on the wheel, not from the theme: the colour is the data.
enum CamelotColor {
    static func tint(_ key: CamelotKey) -> Color {
        Color(hue: Double(key.number % 12) / 12, saturation: key.isMinor ? 0.55 : 0.45, brightness: 0.95)
    }
}

/// The key as "Em · 9A" on a tint, or "No key".
struct KeyBadge: View {
    let key: CamelotKey?
    /// Segue is not sure of this key.
    var unsure = false

    var body: some View {
        if let key {
            Text(unsure ? key.display + " ?" : key.display)
                .font(.callout.monospacedDigit())
                .padding(.horizontal, Space.sm)
                .padding(.vertical, Space.xs)
                .background(CamelotColor.tint(key).opacity(0.35), in: .capsule)
                .accessibilityLabel("Key \(key.name), \(key.code)\(unsure ? ", check by ear" : "")")
                .help(unsure ? "Segue is not sure of this key. Check it by ear" : key.name)
        } else {
            Text("No key").foregroundStyle(.secondary)
        }
    }
}

/// One of the 24 pieces of the wheel: a ring (minor inside, major outside) and a slot from 1 to 12.
nonisolated private struct Wedge: Shape {
    let key: CamelotKey
    let inner: CGFloat
    let outer: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let middle = Double(key.number % 12) * 30
        let gap = 1.0
        let start = middle - 15 + gap, end = middle + 15 - gap
        func point(_ degrees: Double, _ radius: CGFloat) -> CGPoint {
            let radians = degrees * .pi / 180
            return CGPoint(x: center.x + radius * CGFloat(sin(radians)), y: center.y - radius * CGFloat(cos(radians)))
        }
        var path = Path()
        let steps = 8
        path.move(to: point(start, outer))
        for step in 1...steps { path.addLine(to: point(start + (end - start) * Double(step) / Double(steps), outer)) }
        path.addLine(to: point(end, inner))
        for step in 1...steps { path.addLine(to: point(end - (end - start) * Double(step) / Double(steps), inner)) }
        path.closeSubpath()
        return path
    }
}

/// The Camelot wheel. `base` shows its safe neighbours in full colour; `chosen` is the key the list is filtered by.
struct CamelotWheel: View {
    let base: CamelotKey?
    let chosen: CamelotKey?
    let action: (CamelotKey) -> Void

    private static let size: CGFloat = 208
    private static let keys: [CamelotKey] = (1...12).flatMap { n in [CamelotKey(number: n, isMinor: false)!, CamelotKey(number: n, isMinor: true)!] }

    var body: some View {
        let lit = base.map { MixFinder.compatibleKeys(of: $0) } ?? []
        ZStack {
            ForEach(Self.keys, id: \.code) { key in
                let radii: (CGFloat, CGFloat) = key.isMinor ? (36, 68) : (70, 102)
                let wedge = Wedge(key: key, inner: radii.0, outer: radii.1)
                let isLit = base == nil || lit.contains(key)
                Button { action(key) } label: {
                    ZStack {
                        wedge.fill(CamelotColor.tint(key).opacity(isLit ? 0.85 : 0.25))
                        if key == chosen || key == base {
                            wedge.stroke(.primary, lineWidth: key == chosen ? 3 : 2)
                        }
                        Text(key.code)
                            .font(.caption.weight(isLit ? .semibold : .regular))
                            .foregroundStyle(isLit ? .primary : .secondary)
                            .offset(labelOffset(for: key, radii: radii)) // grid: ok labels sit on a circle, so they are placed by angle
                    }
                    .contentShape(wedge)
                }
                .buttonStyle(.plain)
                .help("Show \(key.display) and the keys that mix with it")
                .accessibilityLabel("\(key.code), \(key.name)")
                .accessibilityAddTraits(key == chosen ? .isSelected : [])
            }
        }
        .frame(width: Self.size, height: Self.size)
    }

    /// Where a label sits, measured from the centre of the wheel.
    private func labelOffset(for key: CamelotKey, radii: (CGFloat, CGFloat)) -> CGSize {
        let radius = (radii.0 + radii.1) / 2
        let radians = Double(key.number % 12) * 30 * .pi / 180
        return CGSize(width: radius * CGFloat(sin(radians)), height: -radius * CGFloat(cos(radians)))
    }
}
