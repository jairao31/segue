import QuartzCore
import SwiftUI
import SegueKit

/// The song behind the full screen player. It comes in from the right and is faint once you have heard it.
/// It keeps clear of the column in the middle, where the cover and the words are.
struct FullWave: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let player: Monitor
    let column: CGFloat

    var body: some View {
        Wave(player: player, column: column, isPlaying: player.playing, hasWave: player.wave != nil, still: still,
             // While it plays, the drawing has its own clock.
             place: player.playing ? 0 : player.time, color: NSColor(CamelotColor.bar(player.track?.key)))
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Core Animation layers, like `LiveWordmark`: a few large shapes that move, and are made again five times a second.
private struct Wave: NSViewRepresentable {
    let player: Monitor
    let column: CGFloat
    let isPlaying: Bool
    /// Only here so that a wave that was read later starts the drawing.
    let hasWave: Bool
    let still: Bool
    let place: Double
    let color: NSColor

    func makeNSView(context: Context) -> FullWaveView { FullWaveView(player: player) }
    func updateNSView(_ view: FullWaveView, context: Context) { view.show(column: column, isPlaying: isPlaying, still: still, color: color) }
}

private final class FullWaveView: NSView {
    /// Seconds of the song in each bar, and the distance between two bars.
    private static let slice = 0.2, step: CGFloat = 20, thickness: CGFloat = 10
    /// How strong the bars are before and after you hear them.
    private static let ahead: CGFloat = 0.32, heard: CGFloat = 0.15
    /// The loudest bar, as a part of the height. It ends just under the top of the window.
    private static let tallest: CGFloat = 0.6
    /// How much of the wave is left when the song rests, and how fast it goes there.
    private static let rest: CGFloat = 0.1, settle = 0.35

    private let player: Monitor
    private let bars = CAShapeLayer(), fade = CAGradientLayer()
    private var link: CADisplayLink?
    private var column: CGFloat = 0
    private var isPlaying = false, still = false
    private var color = NSColor.labelColor
    private var amount: CGFloat = 0
    private var drawn: (first: Double, amount: CGFloat, size: CGSize)?

    init(player: Monitor) {
        self.player = player
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(bars)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.mask = fade
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(column: CGFloat, isPlaying: Bool, still: Bool, color: NSColor) {
        if self.column != column { self.column = column; needsLayout = true }
        self.isPlaying = isPlaying
        self.still = still
        self.color = color
        paint()
        if still { amount = goal }
        draw()
        link?.isPaused = still || (!isPlaying && amount == goal)
    }

    override func layout() {
        super.layout()
        quietly {
            fade.frame = bounds
            let width = max(1, bounds.width), middle = width / 2, clear = column / 2 + 8
            // The bars fade at the edges of the screen and beside the column.
            let soft = max(1, min(72, (middle - clear) / 3)), edge = max(1, min(320, (middle - clear) / 2))
            let stops: [(CGFloat, CGFloat)] = [(0, 0), (edge, Self.heard), (middle - clear - soft, Self.heard), (middle - clear, 0),
                                               (middle + clear, 0), (middle + clear + soft, Self.ahead), (width - edge, Self.ahead), (width, 0)]
            fade.locations = stops.map { NSNumber(value: Double($0.0 / width)) }
            fade.colors = stops.map { NSColor.black.withAlphaComponent($0.1).cgColor }
        }
        draw()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard let window else { return }
        let next = displayLink(target: self, selector: #selector(tick))
        next.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        next.add(to: .main, forMode: .common)
        next.isPaused = still || (!isPlaying && amount == goal)
        link = next
        bars.contentsScale = window.backingScaleFactor
        paint()
        draw()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private var goal: CGFloat { player.wave == nil ? 0 : isPlaying ? 1 : Self.rest }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance { quietly { bars.fillColor = color.cgColor } }
    }

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    @objc private func tick(_ link: CADisplayLink) {
        amount += (goal - amount) * min(1, (link.targetTimestamp - link.timestamp) / Self.settle)
        if abs(goal - amount) < 0.005 { amount = goal }
        draw()
        if !isPlaying, amount == goal { link.isPaused = true }
    }

    private func draw() {
        guard let wave = player.wave, bounds.width > 0 else { quietly { bars.path = nil }; drawn = nil; return }
        let time = player.now, first = (time / Self.slice).rounded(.down)
        quietly {
            bars.position = CGPoint(x: bounds.midX - CGFloat(time / Self.slice - first) * Self.step, y: bounds.midY)
            guard drawn?.first != first || drawn?.amount != amount || drawn?.size != bounds.size else { return }
            let path = CGMutablePath(), count = Int(bounds.width / 2 / Self.step) + 2, length = player.duration
            @MainActor func level(_ time: Double) -> CGFloat { wave.pulse(at: time, of: length) }
            for i in -count...count {
                let moment = (first + Double(i)) * Self.slice
                guard moment >= 0, moment <= length else { continue }
                // Calm: each bar takes a little of its neighbours.
                let near = level(moment - Self.slice / 2) + level(moment + Self.slice / 2)
                let loud = (level(moment - Self.slice) + 2 * near + 2 * level(moment) + level(moment + Self.slice)) / 8
                let height = 12 + bounds.height * Self.tallest * loud * amount
                path.addRoundedRect(in: CGRect(x: CGFloat(i) * Self.step - Self.thickness / 2, y: -height / 2, width: Self.thickness, height: height),
                                    cornerWidth: Self.thickness / 2, cornerHeight: Self.thickness / 2)
            }
            bars.path = path
            drawn = (first, amount, bounds.size)
        }
    }
}
