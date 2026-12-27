import Foundation
import Observation

/// How a control moves under the hand.
public enum DeckMove: Equatable, Sendable {
    /// A knob with an end on both sides.
    case turn
    /// A fader. The value is 1 at the top or at the right.
    case slide(isVertical: Bool)
    /// It turns without an end: the jog wheels and the rotary selector.
    case spin
    /// A button with a light that stays on.
    case toggle
    /// One of the four buttons that say what the pads do.
    case mode
    /// It is on only while it is held.
    case hold
}

extension DeckControl {
    /// The part of the id that both decks and both channels share.
    public var base: String { id.split(separator: ".").last.map(String.init) ?? id }

    /// The deck this control belongs to. The parts both decks share have none.
    public var side: Blend.Side? {
        if place == .left || id.hasPrefix("mixer.ch1.") { return .a }
        if place == .right || id.hasPrefix("mixer.ch2.") { return .b }
        return nil
    }

    public var isPad: Bool { shape == .pad }

    public var move: DeckMove {
        switch base {
        case "jog", "browse": .spin
        case "tempo", "fader": .slide(isVertical: true)
        case "crossfader", "fxchannel": .slide(isVertical: false)
        case "trim", "hi", "mid", "low", "cfx", "miclevel", "hpmix", "hplevel", "master", "fxlevel": .turn
        case "hotcue", "padfx", "beatjump", "sampler": .mode
        case "in", "out", "exit", "sync", "play", "shift", "smartcfx", "smartfader", "mastercue", "hpcue", "fxonoff": .toggle
        default: .hold
        }
    }

    /// The middle means "no change", and the control rests there.
    public var hasCentre: Bool { ["trim", "hi", "mid", "low", "cfx", "tempo", "crossfader"].contains(base) }

    public var startValue: Double {
        if hasCentre { return 0.5 }
        return switch base {
        case "fader", "fxchannel": 1
        case "master": 0.7
        case "hplevel", "fxlevel": 0.5
        default: 0
        }
    }

    /// Keeps a value inside the ends, and lets it click into place.
    public func settled(_ value: Double) -> Double {
        let value = min(1, max(0, value))
        if base == "fxchannel" { return (value * 2).rounded() / 2 }
        return hasCentre && abs(value - 0.5) < 0.02 ? 0.5 : value
    }

    /// The short name of the second job, as printed on the controller.
    public var shiftName: String? {
        guard let shift else { return nil }
        guard !shift.hasPrefix("SHIFT"), let colon = shift.firstIndex(of: ":") else { return "With SHIFT" }
        return String(shift[..<colon])
    }
}

/// One control with its position and its light. Each is observed alone, so a drag draws one control again and not all of them.
@MainActor @Observable public final class DeckPart: Identifiable {
    public let control: DeckControl
    public nonisolated var id: String { control.id }
    /// From 0 to 1, for knobs and faders.
    public fileprivate(set) var value: Double
    /// The light of a button that stays on.
    public fileprivate(set) var isOn: Bool
    public fileprivate(set) var isHeld = false
    /// A pad that keeps a hot cue.
    public fileprivate(set) var hasCue = false
    /// Degrees, for the parts that turn without an end.
    public fileprivate(set) var angle = 0.0
    /// Since when a wheel turns by itself.
    public fileprivate(set) var spinsSince: Date?
    /// 1 for forward, -1 for backward.
    fileprivate var direction = 0

    init(_ control: DeckControl) {
        self.control = control
        value = control.startValue
        isOn = control.base == "hotcue"
    }

    var isAtStart: Bool {
        value == control.startValue && isOn == (control.base == "hotcue") && !hasCue && angle == 0 && spinsSince == nil
    }

    /// 33⅓ turns a minute, like a record.
    public static let degreesPerSecond = 200.0

    public func angle(at date: Date) -> Double {
        angle + (spinsSince.map { max(0, date.timeIntervalSince($0)) * Self.degreesPerSecond } ?? 0)
    }
}

/// The controller on the Learn page. Everything moves and lights up as on a DDJ-FLX4. It makes no sound.
@MainActor @Observable public final class DeckPanel {
    public let parts: [DeckPart]
    @ObservationIgnored private let byID: [String: DeckPart]
    /// The control that the text under the drawing explains.
    public private(set) var chosen = first
    /// The Shift key of the keyboard is down.
    public var isShiftKeyDown = false
    /// Nothing was moved since the last reset. It is kept, not worked out in views: the menu bar reads it, and would be made again during a drag.
    public private(set) var isAtStart = true
    /// What the last press did.
    private var note: String?
    private var tempoRange: [DeckControl.Place: Int] = [:]

    private static let first = "left.jog"
    static let tempoRanges = [6, 10, 16, 100]

    public init() {
        parts = DeckLayout.controls.map(DeckPart.init)
        byID = Dictionary(uniqueKeysWithValues: parts.map { ($0.id, $0) })
    }

    public func part(_ id: String) -> DeckPart? { byID[id] }
    public var chosenPart: DeckPart? { part(chosen) }

    /// SHIFT is held, or its button was clicked and is still lit.
    public var isShifted: Bool { isShiftKeyDown || part("left.shift")?.isOn == true || part("right.shift")?.isOn == true }

    public func isLit(_ part: DeckPart) -> Bool {
        if part.isHeld || part.isOn { return true }
        if part.control.base == "shift" { return isShiftKeyDown }
        return part.hasCue && isOn("hotcue", part.control.place)
    }

    private func isOn(_ base: String, _ place: DeckControl.Place) -> Bool { part("\(place.rawValue).\(base)")?.isOn == true }

    public func choose(_ id: String) {
        guard byID[id] != nil else { return }
        if chosen != id { chosen = id }
        note = nil
    }

    /// The control before or after the chosen one.
    public func chooseNext(_ step: Int) {
        guard let index = parts.firstIndex(where: { $0.id == chosen }) else { return }
        choose(parts[(index + step + parts.count) % parts.count].id)
    }

    // MARK: Knobs, faders, and wheels

    public func set(_ id: String, to value: Double) {
        guard let part = part(id) else { return }
        choose(id)
        let settled = part.control.settled(value)
        if part.value != settled { part.value = settled }
        checkStart()
    }

    /// The hand is on a wheel: it stops turning by itself.
    public func grab(_ id: String, at date: Date = .now) {
        guard let part = part(id) else { return }
        choose(id)
        part.angle = part.angle(at: date)
        part.spinsSince = nil
        part.direction = 0
        part.isHeld = true
    }

    public func turn(_ id: String, by degrees: Double) {
        guard let part = part(id), degrees != 0 else { return }
        choose(id)
        part.angle += degrees
        part.direction = degrees > 0 ? 1 : -1
        checkStart()
    }

    public func letGo(_ id: String, at date: Date = .now) {
        guard let part = part(id) else { return }
        part.isHeld = false
        part.direction = 0
        if part.control.base == "jog", isOn("play", part.control.place) { part.spinsSince = date }
    }

    // MARK: Buttons and pads

    public func press(_ id: String, at date: Date = .now) {
        guard let part = part(id) else { return }
        let control = part.control, place = control.place
        choose(id)
        defer { checkStart() }
        if isShifted, control.base != "shift", control.shift != nil {
            part.isHeld = true
            pressShifted(part)
            return
        }
        switch control.base {
        case "in":
            if isOn("out", place) { note = "Loop on"; return }
            part.isOn = true; note = "Loop start set"
        case "out":
            guard isOn("in", place) else { note = "Press IN first"; return }
            part.isOn = true; note = "Loop on"
        case "exit":
            let starts = !isOn("out", place)
            for base in ["in", "out"] { self.part("\(place.rawValue).\(base)")?.isOn = starts }
            part.isHeld = true
            note = starts ? "Loop of 4 beats" : "Loop off"
        case "play": setPlaying(place, !part.isOn, at: date)
        case "cue":
            part.isHeld = true
            if isOn("play", place) { setPlaying(place, false, at: date); note = "Stopped at the cue point" }
            else { note = "Plays while you hold it" }
        default:
            switch control.move {
            case .toggle: part.isOn.toggle()
            case .mode: for other in parts where other.control.move == .mode && other.control.place == place { other.isOn = other.id == id }
            default:
                part.isHeld = true
                if control.isPad { pressPad(part) }
            }
        }
    }

    public func release(_ id: String) {
        guard let part = part(id), part.isHeld else { return }
        part.isHeld = false
    }

    private func pressPad(_ pad: DeckPart) {
        let place = pad.control.place
        if isOn("hotcue", place) { note = pad.hasCue ? "Jumps to its cue" : "Cue set"; pad.hasCue = true }
        else if isOn("padfx", place) { note = "Effect while you hold it" }
        else if isOn("beatjump", place) { note = "Jumps by beats" }
        else { note = "Plays a sample" }
    }

    private func pressShifted(_ part: DeckPart) {
        let place = part.control.place
        note = part.control.shiftName
        if part.control.base == "sync" {
            let all = Self.tempoRanges, now = tempoRange[place] ?? all[0]
            let next = all[((all.firstIndex(of: now) ?? 0) + 1) % all.count]
            tempoRange[place] = next
            note = "Tempo range \(Self.name(ofRange: next))"
        } else if part.control.isPad {
            if isOn("hotcue", place) { note = part.hasCue ? "Cue deleted" : "No cue here"; part.hasCue = false }
        }
    }

    private func setPlaying(_ place: DeckControl.Place, _ plays: Bool, at date: Date) {
        part("\(place.rawValue).play")?.isOn = plays
        guard let wheel = part("\(place.rawValue).jog") else { return }
        wheel.angle = wheel.angle(at: date).truncatingRemainder(dividingBy: 360)
        wheel.spinsSince = plays ? date : nil
    }

    // MARK: Keyboard and VoiceOver

    /// One step up or down, for the arrow keys and VoiceOver.
    public func nudge(_ id: String, _ step: Int) {
        guard let part = part(id) else { return }
        switch part.control.move {
        case .turn, .slide: set(id, to: part.value + Double(step) * (part.control.base == "fxchannel" ? 0.5 : 0.05))
        case .spin: turn(id, by: Double(step) * 15)
        default: break
        }
    }

    // MARK: Reset

    public func reset(_ id: String) {
        guard let part = part(id) else { return }
        choose(id)
        if part.value != part.control.startValue { part.value = part.control.startValue }
        if part.control.move == .spin, part.spinsSince == nil { part.angle = 0 }
        part.direction = 0
        checkStart()
    }

    public func resetAll() {
        for part in parts {
            part.value = part.control.startValue
            part.isOn = part.control.base == "hotcue"
            part.isHeld = false; part.hasCue = false
            part.spinsSince = nil; part.angle = 0; part.direction = 0
        }
        tempoRange = [:]
        note = nil
        isAtStart = true
    }

    /// Call it after every change.
    private func checkStart() {
        let now = tempoRange.isEmpty && parts.allSatisfy(\.isAtStart)
        if isAtStart != now { isAtStart = now }
    }

    // MARK: What it says

    /// How many lights of a channel's level meter are on. It shows the sound before the fader, so TRIM moves it and the fader does not.
    public func meter(_ side: Blend.Side) -> Int {
        guard isOn("play", side == .a ? .left : .right), let trim = part(side == .a ? "mixer.ch1.trim" : "mixer.ch2.trim") else { return 0 }
        return min(DeckLayout.meterLightCount, Int((trim.value * 6).rounded()))
    }

    /// The position of the chosen control, or what its last press did.
    public var reading: String { note ?? chosenPart.map(reading(of:)) ?? "" }

    public func reading(of part: DeckPart) -> String {
        let control = part.control, v = part.value
        switch control.base {
        case "hi", "mid", "low": return Self.signed(v < 0.5 ? -26 * (1 - 2 * v) : 6 * (2 * v - 1), digits: 0) + " dB"
        case "trim": return v == 0.5 ? "Middle" : v == 0 ? "Silent" : v < 0.5 ? "Quieter" : "Louder"
        case "cfx": return v == 0.5 ? "Off" : v < 0.5 ? "Muffled \(Self.percent(1 - 2 * v))" : "Thin \(Self.percent(2 * v - 1))"
        case "tempo":
            let range = tempoRange[control.place] ?? Self.tempoRanges[0]
            // As on the controller: down is plus, and plus is faster.
            return "\(Self.signed((0.5 - v) * 2 * Double(range), digits: 1))% · range \(Self.name(ofRange: range))"
        case "crossfader": return v == 0.5 ? "Middle" : v < 0.5 ? "Channel 1, \(Self.percent(1 - 2 * v))" : "Channel 2, \(Self.percent(2 * v - 1))"
        case "fxchannel": return v == 0 ? "Channel 1" : v == 0.5 ? "Channel 2" : "Both channels"
        case "hpmix": return v == 0 ? "Cued channels only" : v == 1 ? "Main output only" : "Both, \(Self.percent(v)) main output"
        case "jog": return part.direction != 0 ? (part.direction > 0 ? "Forward" : "Backward") : part.isHeld ? "Holds the track" : part.spinsSince != nil ? "Turns" : "Still"
        case "browse": return part.direction == 0 ? "" : part.direction > 0 ? "Next track" : "Previous track"
        case "play": return part.isOn ? "Plays" : "Stopped"
        default: break
        }
        return switch control.move {
        case .turn, .slide: Self.percent(v)
        case .toggle: isLit(part) ? "On" : "Off"
        case .mode: part.isOn ? "Chosen" : ""
        case .spin, .hold: ""
        }
    }

    private static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    private static func name(ofRange range: Int) -> String { range == 100 ? "WIDE" : "±\(range)" }

    private static func signed(_ value: Double, digits: Int) -> String {
        let text = String(format: "%.\(digits)f", abs(value))
        return Double(text) == 0 ? text : (value < 0 ? "−" : "+") + text
    }
}
