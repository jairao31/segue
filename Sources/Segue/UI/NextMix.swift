import SwiftUI
import SegueKit

/// The mix to practise next: the moment one song turns into the other, and the numbers to play it.
struct NextMix: View {
    @Environment(AppModel.self) private var model
    let a: Track
    let b: Track
    @State private var waves: (a: Envelope, b: Envelope)?

    var body: some View {
        let blend = waves.map { Decks.blend(a.setItem, b.setItem, $0.a, $0.b, bars: 16) }
        VStack(spacing: Space.lg) {
            ZStack {
                if let waves, let blend {
                    MixDrawing(blend: blend, a: waves.a, b: waves.b, keyA: a.key, keyB: b.key).transition(.opacity)
                } else {
                    Capsule().fill(Light.line).frame(height: 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.lg) {
                    deck(a, isA: true)
                    Spacer(minLength: 0)
                    numbers(blend)
                    Spacer(minLength: 0)
                    deck(b, isA: false)
                }
                HStack(spacing: Space.lg) {
                    deck(a, isA: true)
                    Spacer(minLength: 0)
                    deck(b, isA: false)
                }
            }
        }
        .task(id: [a.uuid, b.uuid]) {
            waves = nil
            // The page comes first. This also makes Practice open with its waveforms ready.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let first = await model.waves.envelope(for: a), !Task.isCancelled,
                  let second = await model.waves.envelope(for: b), !Task.isCancelled else { return }
            withAnimation(Light.fade) { waves = (first, second) }
        }
    }

    private func numbers(_ blend: Blend?) -> some View {
        HStack(spacing: Space.xxl) {
            number(blend?.start, "start the mix").help("The time in the first song where the next one comes in")
            number(blend?.into, "next song from").help("Where to start the next song")
            number(blend?.length, "both play").help("How long the two songs play together: 16 bars")
        }.fixedSize()
    }

    private func number(_ seconds: Double?, _ name: String) -> some View {
        VStack(spacing: 0) {
            Text(seconds.map { StatusText.duration(Int($0.rounded())) } ?? "–").font(.title2.bold()).monospacedDigit()
            Text(name).font(.callout).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }

    /// Deck A on the left, Deck B on the right, as in the player.
    private func deck(_ track: Track, isA: Bool) -> some View {
        HStack(spacing: Space.md) {
            if isA { Cover(track: track, size: 56) }
            VStack(alignment: isA ? .leading : .trailing, spacing: Space.xs) {
                Text(track.title).font(.headline).help(track.title)
                HStack(spacing: Space.sm) {
                    KeyBadge(key: track.key, unsure: track.keyIsUnsure)
                    if let bpm = track.bpmValue { Text("\(bpm.formatted(.number.precision(.fractionLength(0...1)))) BPM").font(.callout).foregroundStyle(.secondary).monospacedDigit() }
                }.fixedSize()
            }.lineLimit(1)
            if !isA { Cover(track: track, size: 56) }
        }
        // A set width to ask for, so a long title does not push the numbers out.
        .frame(minWidth: 200, idealWidth: 200, maxWidth: 320, alignment: isA ? .leading : .trailing)
    }
}

/// The last minute and a half of the first song, the mix, and what comes after it. In the mix the bars of both songs take turns:
/// one song's get shorter as the other's grow.
private struct MixDrawing: View {
    let blend: Blend
    let a: Envelope
    let b: Envelope
    let keyA: CamelotKey?
    let keyB: CamelotKey?
    private static let around = 90.0

    var body: some View {
        Canvas { ctx, size in
            let first = max(0, blend.start - Self.around), end = blend.start + blend.length
            let last = end + min(Self.around, max(0, blend.bLength - blend.into - blend.length))
            let scale = (last - first) / Double(size.width), middle = size.height / 2
            let zone = CGRect(x: (blend.start - first) / scale, y: 0, width: blend.length / scale, height: size.height) // grid: ok places come from the time
            ctx.fill(Path(roundedRect: zone, cornerRadius: Space.sm), with: .color(.primary.opacity(0.08)))
            var barsA = Path(), barsB = Path()
            for (index, x) in stride(from: CGFloat(0), to: size.width - 2, by: 4).enumerated() {
                let time = first + Double(x) * scale, mixed = min(1, max(0, (time - blend.start) / blend.length))
                let isA = mixed == 0 || (mixed < 1 && index.isMultiple(of: 2))
                let level = isA ? WaveDrawing.sample(a, at: time, over: scale * 4, of: blend.aLength) * cos(mixed * .pi / 2)
                                : WaveDrawing.sample(b, at: time - blend.offset, over: scale * 4, of: blend.bLength) * sin(mixed * .pi / 2)
                let reach = max(1, level * (middle - Space.sm))
                let bar = CGRect(x: x, y: middle - reach, width: 3, height: reach * 2) // grid: ok bars of a waveform
                if isA { barsA.addRoundedRect(in: bar, cornerSize: CGSize(width: 1, height: 1)) }
                else { barsB.addRoundedRect(in: bar, cornerSize: CGSize(width: 1, height: 1)) }
            }
            ctx.fill(barsA, with: .color(CamelotColor.bar(keyA)))
            ctx.fill(barsB, with: .color(CamelotColor.bar(keyB)))
        }.accessibilityHidden(true)
    }
}
