import SwiftUI
import SegueKit

/// The controller on the Learn page. Every knob, fader, wheel, button and pad moves, and the text under it says what it does.
/// The rules are in `DeckPanel`. It makes no sound.
struct DeckGuideView: View {
    let panel: DeckPanel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Controller guide").font(.pageTitle)
                        Text("Move any control to see what it does").foregroundStyle(.secondary)
                    }
                    Spacer()
                    ResetButton(panel: panel)
                }
                DeckDrawing(panel: panel)
                DeckExplanation(panel: panel).padding(Space.xl).surface()
            }.padding(Space.xxl).frame(maxWidth: 1040)
        }
        .frame(maxWidth: .infinity)
        .gridProbe("deck-guide", area: "learn", edge: nil)
        .onModifierKeysChanged(mask: .shift, initial: false) { _, keys in panel.isShiftKeyDown = keys.contains(.shift) }
        .onDisappear { panel.isShiftKeyDown = false }
    }
}

private struct ResetButton: View {
    let panel: DeckPanel
    var body: some View {
        Button("Reset Controls", systemImage: "arrow.counterclockwise") { panel.resetAll() }
            .disabled(panel.isAtStart)
            .help("Put every control back where it started (⌃⌘0)")
    }
}

/// The name, the position, and the job of the chosen control.
private struct DeckExplanation: View {
    let panel: DeckPanel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            if let control = panel.chosenPart?.control {
                Text(section(of: control)).font(.callout).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline) {
                    Text(control.name).font(.partTitle)
                    Spacer()
                    Text(panel.reading).font(.headline).monospacedDigit().accessibilityLabel("Position: \(panel.reading)")
                }
                Text(control.what)
                // The line stays when there is no second job, so the page does not jump from control to control.
                Label(control.shift ?? "No second job with SHIFT.", systemImage: "arrow.up.square")
                    .foregroundStyle(control.shift != nil && panel.isShifted ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Drag, or use ↑ and ↓. Double-click puts a control back. ← and → go to the next one, Return presses it. Hold Shift for the second jobs.")
                Text("It makes no sound and changes nothing in rekordbox. The manual that came with your unit has the last word.")
            }.font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section(of control: DeckControl) -> String {
        switch control.place {
        case .left: "Left deck"
        case .right: "Right deck"
        case .centre: "Mixer"
        }
    }
}

// MARK: Drawing

struct DeckDrawing: View {
    /// Where the drawing is in the window, for the self-test's mouse.
    static private(set) var frame = CGRect.zero
    let panel: DeckPanel
    @FocusState private var isFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width, height: proxy.size.width / DeckControl.aspect)
            ZStack(alignment: .topLeading) {
                DeckFace(size: size)
                ForEach([Blend.Side.a, .b], id: \.self) { side in LevelMeter(panel: panel, side: side, size: size) }
                ForEach(panel.parts) { part in
                    ControlView(panel: panel, part: part, size: CGSize(width: part.control.width * size.width, height: part.control.height * size.height)) { isFocused = true }
                        .offset(x: part.control.x * size.width, y: part.control.y * size.height) // grid: ok drawing positions come from fractions of the picture
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .aspectRatio(DeckControl.aspect, contentMode: .fit)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Self.frame = $0 }
        .focusable().focused($isFocused).focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return], phases: [.down, .repeat]) { press in
            switch press.key {
            case .upArrow: panel.nudge(panel.chosen, 1)
            case .downArrow: panel.nudge(panel.chosen, -1)
            case .leftArrow: panel.chooseNext(-1)
            case .rightArrow: panel.chooseNext(1)
            default:
                guard press.phase == .down else { return .handled }
                panel.press(panel.chosen); panel.release(panel.chosen)
            }
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pioneer DJ DDJ-FLX4 controller")
    }
}

/// What never moves: the body and the printed names.
private struct DeckFace: View {
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Space.xxl).fill(Light.card)
            RoundedRectangle(cornerRadius: Space.xxl).strokeBorder(Light.line)
            let left = DeckLayout.seams[0] * size.width, right = DeckLayout.seams[1] * size.width
            Rectangle().fill(Light.well).frame(width: right - left)
                .overlay(alignment: .leading) { Light.line.frame(width: 1) }
                .overlay(alignment: .trailing) { Light.line.frame(width: 1) }
                .padding(.vertical, 1)
                .offset(x: left) // grid: ok drawing positions come from fractions of the picture
            ForEach(DeckLayout.mixerRowLabels, id: \.text) { row in
                ForEach(DeckLayout.mixerRowLabelXs, id: \.self) { x in
                    name(row.text, width: size.width * 0.04, middle: x, y: row.y - 0.015)
                }
            }
            ForEach(DeckLayout.controls.filter { DeckLayout.captioned[$0.id] != nil }) { control in
                name(DeckLayout.captioned[control.id] ?? "", width: control.width * size.width + Space.lg, middle: control.x + control.width / 2, y: control.y + control.height + 0.004)
            }
        }
        .accessibilityHidden(true)
    }

    private func name(_ text: String, width: CGFloat, middle: Double, y: Double) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium)).fontWidth(.condensed)
            .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
            .frame(width: width, height: size.height * 0.03)
            .offset(x: middle * size.width - width / 2, y: y * size.height) // grid: ok drawing positions come from fractions of the picture
    }
}

/// How loud a channel is before its fader. It lights up while its deck plays.
private struct LevelMeter: View {
    let panel: DeckPanel
    let side: Blend.Side
    let size: CGSize

    var body: some View {
        let lit = panel.meter(side), width = DeckLayout.meterWidth * size.width
        VStack(spacing: 2) {
            ForEach((0..<DeckLayout.meterLightCount).reversed(), id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(index >= lit ? AnyShapeStyle(Light.raised) : index == DeckLayout.meterLightCount - 1 ? AnyShapeStyle(.red) : DeckInk.fill(side))
            }
        }
        .frame(width: width, height: DeckLayout.meterHeight * size.height)
        .offset(x: DeckLayout.meterXs[side == .a ? 0 : 1] * size.width - width / 2, y: DeckLayout.meterY * size.height) // grid: ok drawing positions come from fractions of the picture
        .accessibilityElement().accessibilityLabel("Channel \(side == .a ? 1 : 2) level").accessibilityValue("\(lit) of \(DeckLayout.meterLightCount)")
    }
}

// MARK: One control

/// A control under the hand. It reads only its own part, so moving one does not draw the others again.
private struct ControlView: View {
    let panel: DeckPanel
    let part: DeckPart
    let size: CGSize
    /// Gives the drawing the arrow keys.
    let focus: () -> Void
    @State private var hovering = false
    /// Where the control or the hand was at the start of a drag.
    @State private var start: Double?

    private var control: DeckControl { part.control }

    var body: some View {
        let isChosen = panel.chosen == part.id
        drawing
            .frame(width: size.width, height: size.height)
            .overlay {
                if isChosen || hovering {
                    ring.stroke(isChosen ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary), lineWidth: isChosen ? 2 : 1).padding(-ringGap).allowsHitTesting(false)
                }
            }
            // With SHIFT down, only what has a second job stays bright.
            .opacity(panel.isShifted && control.shift == nil && control.base != "shift" ? 0.35 : 1)
            .contentShape(.rect)
            .onHover { hovering = $0 }
            .gesture(drag)
            .simultaneousGesture(TapGesture(count: 2).onEnded { if isSlider || control.move == .spin { panel.reset(part.id) } })
            .help(control.name)
            .modifier(SpokenControl(panel: panel, part: part, isSlider: isSlider, isChosen: isChosen))
    }

    private var isSlider: Bool {
        switch control.move { case .turn, .slide: true; default: false }
    }

    private var ring: AnyShape {
        switch control.shape {
        case .wheel, .knob: AnyShape(Circle())
        case .slider, .button, .pad: AnyShape(RoundedRectangle(cornerRadius: Space.sm))
        }
    }

    /// Room for the scale around a knob.
    private var ringGap: CGFloat { control.move == .turn ? size.width * 0.18 : 2 }

    @ViewBuilder private var drawing: some View {
        switch control.move {
        case .turn: KnobFace(value: part.value, hasCentre: control.hasCentre, side: control.side)
        case .slide(let isVertical): FaderFace(value: part.value, isVertical: isVertical, side: control.side)
        case .spin:
            if control.shape == .wheel { WheelFace(part: part) } else { SelectorFace(angle: part.angle) }
        case .toggle, .mode, .hold: ButtonFace(control: control, isLit: panel.isLit(part), size: size)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { hand in
                if start == nil { begin(hand) }
                move(hand)
            }
            .onEnded { _ in
                start = nil
                if control.move == .spin { panel.letGo(part.id) } else { panel.release(part.id) }
            }
    }

    private func begin(_ hand: DragGesture.Value) {
        focus()
        switch control.move {
        case .turn: start = part.value; panel.choose(part.id)
        case .slide(let isVertical):
            // Beside the cap, the cap comes to the hand. On the cap, it stays where it is held.
            let at = FaderFace.value(at: hand.startLocation, in: size, isVertical: isVertical)
            let cap = FaderFace.capLength(in: size, isVertical: isVertical) / FaderFace.travel(in: size, isVertical: isVertical)
            start = abs(at - part.value) > cap / 2 ? at : part.value
            panel.set(part.id, to: start ?? at)
        case .spin: start = degrees(hand.startLocation); panel.grab(part.id)
        case .toggle, .mode, .hold: start = 0; panel.press(part.id)
        }
    }

    private func move(_ hand: DragGesture.Value) {
        guard let start, hand.translation != .zero else { return }
        switch control.move {
        case .turn: panel.set(part.id, to: start - hand.translation.height / Self.fullTurn)
        case .slide(let isVertical):
            let part = (isVertical ? -hand.translation.height : hand.translation.width) / FaderFace.travel(in: size, isVertical: isVertical)
            panel.set(self.part.id, to: start + part)
        case .spin:
            let now = degrees(hand.location)
            panel.turn(part.id, by: (now - start).remainder(dividingBy: 360))
            self.start = now
        case .toggle, .mode, .hold: break
        }
    }

    /// Points to drag for a knob's whole way.
    private static let fullTurn: CGFloat = 160

    private func degrees(_ point: CGPoint) -> Double {
        atan2(point.y - size.height / 2, point.x - size.width / 2) * 180 / .pi
    }
}

/// The control in words, for VoiceOver.
private struct SpokenControl: ViewModifier {
    let panel: DeckPanel
    let part: DeckPart
    let isSlider: Bool
    let isChosen: Bool

    func body(content: Content) -> some View {
        let spoken = content
            .accessibilityElement()
            .accessibilityLabel(part.control.name)
            .accessibilityValue(isChosen ? panel.reading : panel.reading(of: part))
            .accessibilityHint(part.control.what)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        if isSlider || part.control.move == .spin {
            spoken.accessibilityAdjustableAction { panel.nudge(part.id, $0 == .increment ? 1 : -1) }
        } else {
            spoken.accessibilityAddTraits(.isButton).accessibilityAction { panel.press(part.id); panel.release(part.id) }
        }
    }
}
