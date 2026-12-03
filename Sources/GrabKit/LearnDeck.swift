import Foundation

/// One control on the Pioneer DJ DDJ-FLX4, drawn on the Deck guide and explained when chosen.
/// The picture is simplified: positions follow Pioneer's layout roughly, not to the millimetre.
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

    /// The picture is wider than it is tall by this much.
    public static let aspect = 1.9
}

public enum DeckLayout {
    /// Where the left deck, the mixer, and the right deck start and how wide they are.
    private static let leftZone = (x: 0.0, w: 0.36), mixerZone = (x: 0.36, w: 0.28), rightZone = (x: 0.64, w: 0.36)

    /// Text printed beside the rows of the mixer, so the knobs need no labels of their own.
    public static let mixerRowLabels: [(text: String, y: Double)] = [
        ("TRIM", 0.395), ("HI", 0.475), ("MID", 0.555), ("LOW", 0.635), ("CFX", 0.715),
    ]

    /// Control ids that get a small name under them, because the shape alone says nothing.
    public static let captioned: [String: String] = [
        "mixer.browse": "BROWSE", "mixer.master": "MASTER", "mixer.hpmix": "HP MIX", "mixer.hplevel": "HP LEVEL",
    ]

    public static let controls: [DeckControl] = deckControls(.left) + deckControls(.right) + mixerControls

    public static func control(_ id: String) -> DeckControl? { controls.first { $0.id == id } }

    // MARK: Deck

    private struct Template {
        let base: String, name: String, label: String, shape: DeckControl.Shape
        let x: Double, y: Double, w: Double, h: Double
        let what: String, shift: String?
    }

    private static let deck: [Template] = [
        .init(base: "jog", name: "Jog wheel", label: "", shape: .wheel, x: 0.18, y: 0.03, w: 0.64, h: 0.43,
              what: "Touch the top to hold or scratch the track. Turn the outer ring to nudge the tempo up or down for a moment, which is how you line up two beats by hand.",
              shift: "SHIFT with the jog wheel searches quickly through the track."),
        .init(base: "tempo", name: "Tempo slider", label: "", shape: .slider, x: 0.02, y: 0.04, w: 0.08, h: 0.42,
              what: "Speeds the track up or slows it down. Move it until the BPM matches the other deck. This is the main beatmatching control.",
              shift: nil),
        .init(base: "in", name: "IN", label: "IN", shape: .button, x: 0.03, y: 0.49, w: 0.17, h: 0.06,
              what: "Marks where a loop starts, at the current position.", shift: nil),
        .init(base: "out", name: "OUT", label: "OUT", shape: .button, x: 0.22, y: 0.49, w: 0.17, h: 0.06,
              what: "Marks where a loop ends and starts the loop.", shift: nil),
        .init(base: "exit", name: "4BEAT/EXIT", label: "4BEAT", shape: .button, x: 0.41, y: 0.49, w: 0.20, h: 0.06,
              what: "Starts a loop of four beats. Press again to leave the loop and carry on.", shift: nil),
        .init(base: "callback", name: "CUE/LOOP CALL ◄", label: "CALL ◄", shape: .button, x: 0.63, y: 0.49, w: 0.17, h: 0.06,
              what: "Without a loop, goes to the previous saved cue point. With a loop on, halves it.", shift: nil),
        .init(base: "callnext", name: "CUE/LOOP CALL ►", label: "CALL ►", shape: .button, x: 0.82, y: 0.49, w: 0.17, h: 0.06,
              what: "Without a loop, goes to the next saved cue point. With a loop on, doubles it.", shift: nil),
        .init(base: "hotcue", name: "HOT CUE mode", label: "HOT CUE", shape: .button, x: 0.03, y: 0.575, w: 0.22, h: 0.06,
              what: "Makes the eight pads hot cues. An empty pad sets a cue where you are. A lit pad jumps straight to that spot.", shift: nil),
        .init(base: "padfx", name: "PAD FX mode", label: "PAD FX", shape: .button, x: 0.27, y: 0.575, w: 0.22, h: 0.06,
              what: "Makes the pads trigger effects while you hold them.", shift: nil),
        .init(base: "beatjump", name: "BEAT JUMP mode", label: "JUMP", shape: .button, x: 0.51, y: 0.575, w: 0.22, h: 0.06,
              what: "Makes the pads jump the track forward or back by a set number of beats, and stay in time.",
              shift: "SHIFT with this button switches the pads to BEAT LOOP: each pad starts a loop of a different length."),
        .init(base: "sampler", name: "SAMPLER mode", label: "SAMPLER", shape: .button, x: 0.75, y: 0.575, w: 0.22, h: 0.06,
              what: "Makes the pads play short sounds (samples) over your mix.", shift: nil),
        .init(base: "sync", name: "BEAT SYNC", label: "SYNC", shape: .button, x: 0.02, y: 0.67, w: 0.23, h: 0.08,
              what: "Matches this deck's tempo to the other deck and lines the beats up. Good for getting started, but learn to beatmatch without it too. Hold it to make this deck the tempo master.",
              shift: "SHIFT with SYNC turns sync off."),
        .init(base: "shift", name: "SHIFT", label: "SHIFT", shape: .button, x: 0.02, y: 0.765, w: 0.23, h: 0.06,
              what: "Hold it while pressing another control to use that control's second job.", shift: nil),
        .init(base: "play", name: "PLAY/PAUSE", label: "▶︎ ❚❚", shape: .button, x: 0.02, y: 0.88, w: 0.23, h: 0.10,
              what: "Starts and stops the track.", shift: "SHIFT with PLAY replays from the cue point."),
        .init(base: "cue", name: "CUE", label: "CUE", shape: .button, x: 0.27, y: 0.88, w: 0.20, h: 0.10,
              what: "While playing, jumps back to the cue point and stops. While paused, hold it to listen from the cue point, and let go to return. Press when paused to set the cue point where you are.",
              shift: "SHIFT with CUE goes to the start of the track."),
    ] + (0..<8).map { index in
        let column = Double(index % 4), row = Double(index / 4)
        return Template(base: "pad\(index + 1)", name: "Performance pad \(index + 1)", label: "\(index + 1)", shape: .pad,
                        x: 0.30 + column * 0.175, y: 0.67 + row * 0.10, w: 0.155, h: 0.085,
                        what: "What this pad does depends on the mode you chose above it: hot cue, effect, beat jump, or sample.", shift: nil)
    }

    private static func deckControls(_ side: DeckControl.Place) -> [DeckControl] {
        let zone = side == .left ? leftZone : rightZone
        return deck.map { item in
            // Both decks share one layout; only the tempo slider sits on the outer edge.
            let localX = (side == .right && item.base == "tempo") ? 1 - item.x - item.w : item.x
            return DeckControl(id: "\(side.rawValue).\(item.base)", name: item.name, label: item.label, shape: item.shape, place: side,
                               x: zone.x + localX * zone.w, y: item.y, width: item.w * zone.w, height: item.h,
                               what: item.what, shift: item.shift)
        }
    }

    // MARK: Mixer

    private static func mixer(_ base: String, _ name: String, _ label: String, _ shape: DeckControl.Shape,
                              _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ what: String, shift: String? = nil,
                              place: DeckControl.Place = .centre) -> DeckControl {
        DeckControl(id: "\(place == .centre ? "mixer" : place.rawValue).\(base)", name: name, label: label, shape: shape, place: place,
                    x: mixerZone.x + x * mixerZone.w, y: y, width: w * mixerZone.w, height: h, what: what, shift: shift)
    }

    private static let mixerControls: [DeckControl] = {
        var list: [DeckControl] = [
            mixer("loadleft", "LOAD ◄", "LOAD", .button, 0.04, 0.02, 0.22, 0.05, "Puts the track highlighted in the list on the left deck."),
            mixer("browse", "Rotary selector", "", .knob, 0.40, 0.01, 0.20, 0.075, "Turn it to move through your track list. Press it to move between the sidebar and the list.",
                  shift: "SHIFT with the selector zooms the waveform."),
            mixer("loadright", "LOAD ►", "LOAD", .button, 0.74, 0.02, 0.22, 0.05, "Puts the track highlighted in the list on the right deck."),
            mixer("master", "MASTER LEVEL", "", .knob, 0.04, 0.115, 0.18, 0.08, "The volume going to the speakers. Keep it fixed and set loudness with the channel faders."),
            mixer("mastercue", "MASTER CUE", "M.CUE", .button, 0.26, 0.125, 0.20, 0.055, "Sends the main output to your headphones so you can hear what the room hears."),
            mixer("hpmix", "HEADPHONES MIXING", "", .knob, 0.52, 0.115, 0.18, 0.08, "Blends your headphones between the cued channel and the main output. Turn it toward CUE to hear only what you are preparing."),
            mixer("hplevel", "HEADPHONES LEVEL", "", .knob, 0.78, 0.115, 0.18, 0.08, "The volume in your headphones."),
            mixer("fxselect", "FX SELECT", "FX", .button, 0.04, 0.225, 0.18, 0.055, "Chooses the effect: echo, reverb, and others. Hold SHIFT to go back one."),
            mixer("beatleft", "BEAT ◄", "◄", .button, 0.25, 0.225, 0.12, 0.055, "Makes the effect's length one beat shorter."),
            mixer("beatright", "BEAT ►", "►", .button, 0.40, 0.225, 0.12, 0.055, "Makes the effect's length one beat longer."),
            mixer("fxlevel", "LEVEL/DEPTH", "", .knob, 0.56, 0.215, 0.17, 0.075, "How much of the effect you hear. Turn it up slowly."),
            mixer("fxonoff", "BEAT FX ON/OFF", "ON", .button, 0.77, 0.225, 0.19, 0.055, "Switches the effect on or off.", shift: "SHIFT with ON/OFF turns every effect off."),
            mixer("fxchannel", "Beat FX channel switch", "CH 1 · CH 2", .slider, 0.04, 0.30, 0.92, 0.045, "Chooses which channel the effect goes on: channel 1, channel 2, or both."),
        ]
        let channels: [(name: String, number: Int, x: Double)] = [("left", 1, 0.12), ("right", 2, 0.58)]
        for channel in channels {
            let id = "ch\(channel.number)"
            let columnX = channel.x
            func knob(_ base: String, _ title: String, _ y: Double, _ what: String) -> DeckControl {
                mixer("\(id).\(base)", "CH \(channel.number) \(title)", "", .knob, columnX + 0.04, y, 0.2, 0.07, what)
            }
            list += [
                knob("trim", "TRIM", 0.36, "Sets how loud the track comes in before the fader. Set each track so its level meter peaks near the top without going red."),
                knob("hi", "EQ HI", 0.44, "Turns the treble (hi-hats, cymbals) up or down. Turn it down to clear space for the other track."),
                knob("mid", "EQ MID", 0.52, "Turns the middle (vocals, synths) up or down."),
                knob("low", "EQ LOW", 0.60, "Turns the bass up or down. Never play two basslines at full bass together: swap them instead."),
                knob("cfx", "CFX", 0.68, "The Sound Color FX knob. Centre is off. By default, left muffles the sound and right thins it out, which makes smooth builds and exits."),
                mixer("\(id).hpcue", "CH \(channel.number) headphone CUE", "CUE", .button, columnX + 0.02, 0.765, 0.24, 0.045,
                      "Plays this channel in your headphones, so you can line it up before anyone hears it."),
                mixer("\(id).fader", "CH \(channel.number) channel fader", "", .slider, columnX + 0.09, 0.82, 0.1, 0.125,
                      "Sets how much of this channel the audience hears. Raise it to bring the track in."),
            ]
        }
        list.append(mixer("crossfader", "Crossfader", "", .slider, 0.14, 0.955, 0.72, 0.04,
                          "Blends between the left and right channels. Many DJs leave it in the middle and use the channel faders instead, which is simpler while learning."))
        return list
    }()
}
