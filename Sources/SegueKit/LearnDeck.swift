import Foundation

/// One control on the Pioneer DJ DDJ-FLX4, drawn on the Deck guide and explained when chosen.
/// Positions come from Pioneer's product photo, measured as fractions of the controller's top face.
public struct DeckControl: Identifiable, Equatable, Sendable {
    public enum Shape: Sendable { case button, knob, slider, pad, wheel }
    public enum Place: String, Sendable { case left, right, centre }

    public let id: String
    public let name: String
    /// A short label drawn on the control itself. Empty when it is too small for words.
    public let label: String
    public let shape: Shape
    public let place: Place
    /// Position and size as fractions of the whole picture: x, y, width, height.
    public let x: Double, y: Double, width: Double, height: Double
    public let what: String
    public let shift: String?

    /// The top face is this much wider than it is tall.
    public static let aspect = 1799.0 / 997.0
}

public enum DeckLayout {
    // The photo's top face runs from x 108 to 1907 and y 128 to 1125. The right deck is the left deck 1177 pixels along.
    private static let faceX = 108.0, faceY = 128.0, faceW = 1799.0, faceH = 997.0
    private static let rightOffset = 1177.0

    private static func fx(_ px: Double) -> Double { (px - faceX) / faceW }
    private static func fy(_ py: Double) -> Double { (py - faceY) / faceH }

    /// The names of the mixer's rows of knobs. The level meters are between the two columns, so the names are outside them.
    public static let mixerRowLabels: [(text: String, y: Double)] = [
        ("TRIM", fy(270)), ("HI", fy(360)), ("MID", fy(452)), ("LOW", fy(544)), ("CFX", fy(636)),
    ]
    /// The middle of those names, across the picture: left of channel 1 and right of channel 2.
    public static let mixerRowLabelXs = [fx(866), fx(1147)]
    /// The lines between the decks and the mixer.
    public static let seams = [fx(712), fx(1298)]
    /// The level meters, as fractions of the picture: the middle of each across, their top, and their size.
    public static let meterXs = [fx(989), fx(1024)]
    /// The top light is red.
    public static let meterLightCount = 5
    public static let meterY = fy(372), meterWidth = 14 / faceW, meterHeight = 168 / faceH

    /// Control ids that get a small name under them, because the shape alone says nothing.
    public static let captioned: [String: String] = [
        "mixer.browse": "BROWSE", "mixer.miclevel": "MIC LEVEL", "mixer.master": "MASTER",
        "mixer.hpmix": "HP MIX", "mixer.hplevel": "HP LEVEL", "mixer.fxlevel": "DEPTH",
        "mixer.fxchannel": "1 · 2 · 1&2", "mixer.crossfader": "CROSSFADER", "mixer.ch1.hpcue": "1", "mixer.ch2.hpcue": "2",
        "left.tempo": "TEMPO", "right.tempo": "TEMPO",
    ]

    public static let controls: [DeckControl] = deckControls(.left) + deckControls(.right) + mixerControls

    public static func control(_ id: String) -> DeckControl? { controls.first { $0.id == id } }

    private static func make(_ id: String, _ name: String, _ label: String, _ shape: DeckControl.Shape, place: DeckControl.Place,
                             cx: Double, cy: Double, w: Double, h: Double, what: String, shift: String? = nil) -> DeckControl {
        DeckControl(id: id, name: name, label: label, shape: shape, place: place,
                    x: fx(cx - w / 2), y: fy(cy - h / 2), width: w / faceW, height: h / faceH, what: what, shift: shift)
    }

    // MARK: Deck

    private struct Template {
        let base: String, name: String, label: String, shape: DeckControl.Shape
        let cx: Double, cy: Double, w: Double, h: Double
        let what: String, shift: String?
    }

    private static let deck: [Template] = [
        .init(base: "jog", name: "Jog wheel", label: "", shape: .wheel, cx: 419, cy: 545, w: 480, h: 480,
              what: "Touch the top to hold or scratch the track. Turn the outer ring to nudge the tempo up or down for a moment, which is how you line up two beats by hand.",
              shift: "SEARCH: SHIFT with the jog wheel searches quickly through the track."),
        .init(base: "tempo", name: "TEMPO slider", label: "", shape: .slider, cx: 646, cy: 930, w: 56, h: 220,
              what: "Speeds the track up or slows it down. Move it until the BPM matches the other deck. Down (+) is faster, up (−) is slower. This is the main beatmatching control.",
              shift: nil),
        .init(base: "in", name: "IN", label: "IN", shape: .knob, cx: 191, cy: 228, w: 56, h: 56,
              what: "Marks where a loop starts, at the current position.", shift: "IN ADJ: fine-tunes the loop start with the jog wheel."),
        .init(base: "out", name: "OUT", label: "OUT", shape: .knob, cx: 287, cy: 228, w: 56, h: 56,
              what: "Marks where a loop ends and starts the loop.", shift: "OUT ADJ: fine-tunes the loop end with the jog wheel."),
        .init(base: "exit", name: "4 BEAT/EXIT", label: "4B", shape: .knob, cx: 381, cy: 228, w: 44, h: 44,
              what: "Starts a loop of four beats. Press again to leave the loop and carry on.", shift: "ACTIVE: turns the saved loop on or off."),
        .init(base: "callprev", name: "CUE/LOOP CALL ◄", label: "◄", shape: .knob, cx: 477, cy: 228, w: 40, h: 40,
              what: "Without a loop, goes to the previous saved cue point. With a loop on, halves it (1/2X).",
              shift: "DEL: deletes the saved cue point or loop you are on."),
        .init(base: "callnext", name: "CUE/LOOP CALL ►", label: "►", shape: .knob, cx: 556, cy: 228, w: 40, h: 40,
              what: "Without a loop, goes to the next saved cue point. With a loop on, doubles it (2X).",
              shift: "MEMORY: saves the current spot, or the current loop, as a cue point."),
        .init(base: "sync", name: "BEAT SYNC", label: "SYNC", shape: .knob, cx: 646, cy: 228, w: 56, h: 56,
              what: "Matches this deck's tempo to the other deck and lines the beats up. Good for getting started, but learn to beatmatch without it too. Hold it to make this deck the MASTER the other follows.",
              shift: "TEMPO RANGE: SHIFT with SYNC changes how far the tempo slider can move."),
        .init(base: "shift", name: "SHIFT", label: "SHIFT", shape: .button, cx: 191, cy: 805, w: 56, h: 40,
              what: "Hold it while pressing another control to use the second job printed under that control.", shift: nil),
        .init(base: "hotcue", name: "HOT CUE mode", label: "HOT", shape: .button, cx: 294, cy: 863, w: 78, h: 30,
              what: "Makes the eight pads hot cues. An empty pad sets a cue where you are. A lit pad jumps straight to that spot.",
              shift: "KEYBOARD: SHIFT with this button plays the track at different notes, like a keyboard."),
        .init(base: "padfx", name: "PAD FX 1 mode", label: "FX 1", shape: .button, cx: 377, cy: 863, w: 78, h: 30,
              what: "Makes the pads trigger effects while you hold them.", shift: "PAD FX 2: SHIFT with this button switches to the second set of pad effects."),
        .init(base: "beatjump", name: "BEAT JUMP mode", label: "JUMP", shape: .button, cx: 461, cy: 863, w: 78, h: 30,
              what: "Makes the pads jump the track forward or back by a set number of beats, and stay in time.",
              shift: "BEAT LOOP: SHIFT with this button makes each pad start a loop of a different length."),
        .init(base: "sampler", name: "SAMPLER mode", label: "SAMP", shape: .button, cx: 543, cy: 863, w: 78, h: 30,
              what: "Makes the pads play short sounds (samples) over your mix.",
              shift: "KEY SHIFT: SHIFT with this button makes the pads raise or lower the track's key."),
        .init(base: "cue", name: "CUE", label: "CUE", shape: .knob, cx: 191, cy: 907, w: 96, h: 96,
              what: "While playing, jumps back to the cue point and stops. While paused, hold it to listen from the cue point, and let go to return. Press when paused to set the cue point where you are.",
              shift: nil),
        .init(base: "play", name: "PLAY/PAUSE", label: "▶︎ ❚❚", shape: .knob, cx: 191, cy: 1012, w: 96, h: 96,
              what: "Starts and stops the track.", shift: nil),
    ] + (0..<8).map { index in
        let columns = [294.0, 377, 461, 543]
        return Template(base: "pad\(index + 1)", name: "Performance pad \(index + 1)", label: "\(index + 1)", shape: .pad,
                        cx: columns[index % 4], cy: index < 4 ? 947 : 1030, w: 70, h: 70,
                        what: "What this pad does depends on the mode you chose above it: hot cue, effect, beat jump, or sample.",
                        shift: "SHIFT with a lit pad in HOT CUE mode deletes its cue.")
    }

    private static func deckControls(_ side: DeckControl.Place) -> [DeckControl] {
        let offset = side == .left ? 0.0 : rightOffset
        return deck.map { item in
            make("\(side.rawValue).\(item.base)", item.name, item.label, item.shape, place: side,
                 cx: item.cx + offset, cy: item.cy, w: item.w, h: item.h, what: item.what, shift: item.shift)
        }
    }

    // MARK: Mixer

    private static func centre(_ base: String, _ name: String, _ label: String, _ shape: DeckControl.Shape,
                               _ cx: Double, _ cy: Double, _ w: Double, _ h: Double, _ what: String, shift: String? = nil) -> DeckControl {
        make("mixer.\(base)", name, label, shape, place: .centre, cx: cx, cy: cy, w: w, h: h, what: what, shift: shift)
    }

    private static let mixerControls: [DeckControl] = {
        var list: [DeckControl] = [
            centre("loadleft", "LOAD (left deck)", "LOAD", .button, 885, 190, 62, 28, "Puts the track highlighted in the list on the left deck."),
            centre("browse", "Rotary selector", "", .knob, 1008, 178, 60, 60,
                   "Turn it to move through your track list. Press it to open a folder or playlist.", shift: "BACK: SHIFT with the selector goes back up a level."),
            centre("loadright", "LOAD (right deck)", "LOAD", .button, 1128, 190, 62, 28, "Puts the track highlighted in the list on the right deck.", shift: "VIEW: switches the list view."),
            centre("miclevel", "MIC LEVEL", "", .knob, 794, 452, 60, 60, "The volume of a microphone plugged into the controller."),
            centre("smartcfx", "SMART CFX", "S.CFX", .knob, 794, 635, 52, 52,
                   "A beginner helper: one knob applies a ready-made mix of effects to your sound, to add drama to a transition.",
                   shift: "FX SELECT: SHIFT with this button chooses which Smart CFX effect is used."),
            centre("hpmix", "HEADPHONES MIX", "", .knob, 794, 741, 60, 60,
                   "Blends your headphones between the cued channels (CUE) and the main output (MST). Turn it toward CUE to hear only what you are preparing."),
            centre("hplevel", "HEADPHONES LEVEL", "", .knob, 794, 850, 60, 60, "The volume in your headphones."),
            centre("smartfader", "SMART FADER", "S.FADE", .knob, 794, 956, 52, 52,
                   "A beginner helper: when you move a fader, it adjusts tempo, volume and bass so the handover between two tracks sounds smooth."),
            centre("master", "MASTER LEVEL", "", .knob, 1219, 270, 64, 64, "The volume going to the speakers. Keep it fixed and set loudness with the channel faders."),
            centre("mastercue", "MASTER CUE", "CUE", .button, 1219, 360, 58, 26, "Sends the main output to your headphones so you can hear what the room hears."),
            centre("fxchannel", "BEAT FX channel switch", "", .slider, 1219, 543, 80, 30, "Chooses which channel the effect goes on: channel 1, channel 2, or both (1&2)."),
            centre("fxselect", "FX SELECT", "FX ▼", .button, 1219, 635, 62, 28, "Chooses the effect: echo, reverb, and others.", shift: "SHIFT with FX SELECT goes back to the previous effect."),
            centre("beatleft", "BEAT ◄", "◄", .button, 1191, 728, 44, 28, "Makes the effect's length one beat shorter.", shift: "AUTO: SHIFT with this button sets the effect's length automatically."),
            centre("beatright", "BEAT ►", "►", .button, 1247, 728, 44, 28, "Makes the effect's length one beat longer.", shift: "TAP: SHIFT with this button, tapped in time, sets the effect's tempo yourself."),
            centre("fxlevel", "LEVEL/DEPTH", "", .knob, 1219, 845, 64, 64, "How much of the effect you hear. Turn it up slowly."),
            centre("fxonoff", "BEAT FX ON/OFF", "ON", .knob, 1219, 952, 52, 52, "Switches the effect on or off.", shift: "RELEASE FX: SHIFT with ON/OFF lets the effect fade out naturally."),
        ]
        let channels: [(number: Int, x: Double)] = [(1, 932), (2, 1081)]
        for channel in channels {
            let id = "ch\(channel.number)"
            let name = "CH \(channel.number)"
            list += [
                centre("\(id).trim", "\(name) TRIM", "", .knob, channel.x, 270, 54, 54,
                       "Sets how loud the track comes in before the fader. Set each track so its level meter peaks near the top without going red."),
                centre("\(id).hi", "\(name) EQ HI", "", .knob, channel.x, 360, 64, 64,
                       "Turns the treble (hi-hats, cymbals) up or down. Turn it down to clear space for the other track."),
                centre("\(id).mid", "\(name) EQ MID", "", .knob, channel.x, 452, 64, 64, "Turns the middle (vocals, synths) up or down."),
                centre("\(id).low", "\(name) EQ LOW", "", .knob, channel.x, 544, 64, 64,
                       "Turns the bass up or down. Never play two basslines at full bass together: swap them instead."),
                centre("\(id).cfx", "\(name) CFX", "", .knob, channel.x, 636, 64, 64,
                       "The Sound Color FX knob. Centre is off. By default, left muffles the sound and right thins it out, which makes smooth builds and exits."),
                centre("\(id).hpcue", "\(name) headphone CUE", "CUE", .button, channel.x, 728, 58, 26,
                       "Plays this channel in your headphones, so you can line it up before anyone hears it."),
                centre("\(id).fader", "\(name) channel fader", "", .slider, channel.x, 875, 56, 165,
                       "Sets how much of this channel the audience hears. Raise it to bring the track in."),
            ]
        }
        list.append(centre("crossfader", "Crossfader", "", .slider, 1007, 1055, 190, 44,
                           "Blends between the left and right channels. Many DJs leave it in the middle and use the channel faders instead, which is simpler while learning."))
        return list
    }()
}
