import SegueKit
import SwiftUI

/// The time under the pointer on a waveform: a thin line, and the time beside it.
struct PointerTime: View {
    let text: String
    let place: CGPoint
    let size: CGSize
    @State private var tag = CGSize.zero

    var body: some View {
        // To the right of the pointer, and to the left where the wave ends.
        let gap = Space.sm, fits = place.x + gap + tag.width <= size.width
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.primary.opacity(0.6)).frame(width: 1, height: size.height).offset(x: place.x) // grid: ok the line follows the pointer
            Text(text).font(.caption.weight(.semibold)).monospacedDigit().fixedSize()
                .padding(.horizontal, Space.sm).frame(height: 20)
                .background(StudioStyle.bar, in: .capsule)
                .overlay { Capsule().strokeBorder(Light.line, lineWidth: 1) }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { tag = $0 }
                .offset(x: fits ? place.x + gap : place.x - gap - tag.width, y: min(max(0, place.y - tag.height / 2), max(0, size.height - tag.height))) // grid: ok the time follows the pointer
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension View {
    /// Keeps the place of the pointer over this view, and nil when it leaves.
    func pointerPlace(_ place: Binding<CGPoint?>) -> some View {
        onContinuousHover { phase in
            if case .active(let point) = phase { place.wrappedValue = point } else { place.wrappedValue = nil }
        }
    }
}
