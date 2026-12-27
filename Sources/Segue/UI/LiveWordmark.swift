import QuartzCore
import SwiftUI
import SegueKit

/// The name in the sidebar. While a song plays the wheel turns, the beat rings it, and the next seconds of the song
/// come in behind the letters. It rests when the song does, and stays still with Reduce Motion.
struct LiveWordmark: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let letters: CGFloat
    private static let nameScale: CGFloat = 0.7

    var body: some View {
        if still {
            Wordmark(letters: letters, nameScale: Self.nameScale)
        } else {
            WordmarkShape(part: .name, nameScale: Self.nameScale).fill(.primary)
                .frame(width: letters * WordmarkShape.size.width / 100, height: letters * WordmarkShape.size.height / 100)
                .background {
                    LiveWheel(player: model.player, preview: model.songPreview, unit: letters / 100,
                              // The full screen player covers it.
                              isPlaying: !model.fullPlayer.isOpen && (model.player.playing || model.songPreview.state == .playing),
                              hasSong: model.player.track != nil || model.songPreview.song != nil,
                              bars: NSColor(CamelotColor.bar(model.player.track?.key)), dot: NSColor(Palette.accentOnInk))
                        .padding(-letters * LiveWheelView.reach / 100)
                }
                .accessibilityElement().accessibilityLabel("Segue")
        }
    }
}

/// Core Animation layers, not a Canvas: SwiftUI took ten times the work to draw this 30 times a second.
private struct LiveWheel: NSViewRepresentable {
    let player: Monitor
    let preview: SongPreview
    let unit: CGFloat
    let isPlaying: Bool
    /// Only here so that closing a paused song puts the dot back.
    let hasSong: Bool
    let bars: NSColor
    let dot: NSColor

    func makeNSView(context: Context) -> LiveWheelView { LiveWheelView(player: player, preview: preview, unit: unit) }
    func updateNSView(_ view: LiveWheelView, context: Context) { view.show(isPlaying: isPlaying, bars: bars, dot: dot) }
}

private final class LiveWheelView: NSView {
    /// How far the drawing goes past the name on every side, on the wordmark's canvas.
    static let reach: CGFloat = 40
    private static let hub = CGPoint(x: WordmarkShape.wheel.midX, y: WordmarkShape.wheel.midY)
    /// The bars behind the name: seconds of the song in each, the distance between them, and the space they cross.
    private static let slice = 0.16, step: CGFloat = 17
    private static let from = WordmarkShape.nameStart - 8, to = WordmarkShape.size.width + reach
    private static let faint: Float = 0.5, settle = 0.12
    /// One turn, like a record at 33 turns a minute.
    private static let turn = 1.8

    private let player: Monitor
    private let preview: SongPreview
    private let canvas = CALayer(), strip = CALayer(), bars = CAShapeLayer(), ring = CAShapeLayer(), wheel = CAShapeLayer(), arm = CALayer(), dot = CAShapeLayer()
    private var link: CADisplayLink?
    private var isPlaying = false
    private var barColor = NSColor.labelColor, dotColor = NSColor.labelColor
    /// From 0 at rest to 1 while a song plays.
    private var amount: CGFloat = 0
    private var drawn: (first: Double, amount: CGFloat)?
    /// The song that fades out after it was closed.
    private var wave: Envelope?
    private var length = 0.0
    /// A song from YouTube tells its time only five times a second. The wheel turns on from the last one.
    private var heard = (time: 0.0, at: CACurrentMediaTime())

    init(player: Monitor, preview: SongPreview, unit: CGFloat) {
        self.player = player
        self.preview = preview
        super.init(frame: .zero)
        wantsLayer = true
        canvas.anchorPoint = .zero
        canvas.setAffineTransform(CGAffineTransform(scaleX: unit, y: unit).translatedBy(x: Self.reach, y: Self.reach + WordmarkShape.top))
        strip.frame = CGRect(x: Self.from, y: -Self.reach, width: Self.to - Self.from, height: 100 + Self.reach * 2)
        let edges = CAGradientLayer()
        edges.frame = strip.bounds
        edges.startPoint = CGPoint(x: 0, y: 0.5)
        edges.endPoint = CGPoint(x: 1, y: 0.5)
        edges.colors = [NSColor.clear, .black, .black, .clear].map(\.cgColor)
        edges.locations = [0, 0.15, 0.75, 1]
        strip.mask = edges
        strip.addSublayer(bars)
        ring.fillColor = nil
        ring.lineWidth = 5
        ring.lineCap = .round
        wheel.path = CGPath(ellipseIn: WordmarkShape.wheel, transform: nil)
        arm.position = Self.hub
        dot.path = CGPath(ellipseIn: WordmarkShape.dot.offsetBy(dx: -Self.hub.x, dy: -Self.hub.y), transform: nil)
        arm.addSublayer(dot)
        [strip, ring, wheel, arm].forEach(canvas.addSublayer)
        layer?.addSublayer(canvas)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(isPlaying: Bool, bars: NSColor, dot: NSColor) {
        self.isPlaying = isPlaying
        // A closed song keeps its color while its bars go down.
        if player.track != nil { barColor = bars }
        dotColor = dot
        paint()
        draw()
        link?.isPaused = !isPlaying && amount == 0
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard let window else { return }
        let next = displayLink(target: self, selector: #selector(tick))
        next.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        next.add(to: .main, forMode: .common)
        next.isPaused = !isPlaying
        link = next
        setScale(window.backingScaleFactor)
        paint()
        draw()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let window { setScale(window.backingScaleFactor) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private func setScale(_ scale: CGFloat) {
        [canvas, strip, bars, ring, wheel, arm, dot].forEach { $0.contentsScale = scale }
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            quietly {
                bars.fillColor = barColor.cgColor
                ring.strokeColor = barColor.cgColor
                wheel.fillColor = NSColor.labelColor.cgColor
                dot.fillColor = dotColor.cgColor
            }
        }
    }

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    @objc private func tick(_ link: CADisplayLink) {
        if let now = player.wave { wave = now; length = player.duration }
        let goal: CGFloat = player.playing && player.wave != nil ? 1 : 0
        amount += (goal - amount) * min(1, (link.targetTimestamp - link.timestamp) / Self.settle)
        if abs(goal - amount) < 0.01 { amount = goal }
        draw()
        if !isPlaying, amount == 0 { link.isPaused = true }
    }

    private func draw() {
        let time = place()
        quietly {
            arm.setAffineTransform(CGAffineTransform(rotationAngle: time.truncatingRemainder(dividingBy: Self.turn) / Self.turn * 2 * .pi))
            ring.opacity = Float(amount)
            strip.opacity = Float(amount) * Self.faint
            guard amount > 0, let wave else { return }
            // While a song closes, its bars go down where they are.
            guard player.track != nil else { return }
            ring.path = beat(wave, time)
            let first = (time / Self.slice).rounded(.down)
            bars.position = CGPoint(x: -CGFloat(time / Self.slice - first) * Self.step, y: Self.reach)
            if drawn?.first != first || drawn?.amount != amount {
                bars.path = song(wave, first)
                drawn = (first, amount)
            }
        }
    }

    private func place() -> Double {
        guard preview.song != nil else { return player.now }
        guard preview.state == .playing else { return preview.time }
        let now = CACurrentMediaTime()
        if preview.time != heard.time { heard = (preview.time, now) }
        return heard.time + min(1, now - heard.at)
    }

    private func level(_ wave: Envelope, _ time: Double) -> CGFloat { wave.pulse(at: time, of: length) }

    /// The beat starts at the top of the wheel and runs down both sides.
    private func beat(_ wave: Envelope, _ time: Double) -> CGPath {
        let count = 40, inner: CGFloat = 70, path = CGMutablePath()
        for i in 0..<count {
            let away = Double(min(i, count - i)), angle = CGFloat(i) / CGFloat(count) * 2 * .pi - .pi / 2
            let outer = inner + 1 + 20 * level(wave, time - away * 0.03) * amount
            path.move(to: CGPoint(x: Self.hub.x + inner * cos(angle), y: Self.hub.y + inner * sin(angle)))
            path.addLine(to: CGPoint(x: Self.hub.x + outer * cos(angle), y: Self.hub.y + outer * sin(angle)))
        }
        return path
    }

    /// The song comes in from the right and reaches the wheel as you hear it.
    private func song(_ wave: Envelope, _ first: Double) -> CGPath {
        let path = CGMutablePath()
        for i in 0...Int((Self.to - Self.from) / Self.step) + 1 {
            let height = 8 + 124 * level(wave, (first + Double(i)) * Self.slice) * amount
            path.addRoundedRect(in: CGRect(x: CGFloat(i) * Self.step, y: Self.hub.y - height / 2, width: 8, height: height), cornerWidth: 4, cornerHeight: 4)
        }
        return path
    }
}

extension Envelope {
    /// How hard the song hits at a moment, from 0 to 1.
    /// Against the song's full parts, not its one loudest beat, so most of a song moves well. Steep, so the beat shows at a small size.
    func pulse(at time: Double, of length: Double) -> CGFloat {
        guard time >= 0, time < length, fullest > 0, !loudness.isEmpty else { return 0 }
        let place = time / length * Double(loudness.count - 1), low = Int(place), part = Float(place - Double(low))
        let loud = loudness[low] * (1 - part) + loudness[min(low + 1, loudness.count - 1)] * part
        return min(1, pow(CGFloat(loud / fullest) * 0.8, 1.6))
    }
}
