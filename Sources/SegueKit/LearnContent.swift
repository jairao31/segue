import Foundation

/// A short guided exercise on the controller. Drills that need two tracks use the Practice Pair.
public struct Drill: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let summary: String
    public let needsPair: Bool
    public let steps: [String]
    public let goal: String
    public let tip: String?
}

public enum Drills {
    public static let all: [Drill] = [
        Drill(id: "layout", title: "Meet the Controller",
              summary: "Find every control you need for the other drills.", needsPair: false,
              steps: ["Open the Deck guide and click through the left deck, then the mixer.",
                      "Load one track on each deck with LOAD, and press PLAY on the left deck.",
                      "Set TRIM so the channel meter peaks near the top, never red.",
                      "Move the channel fader up and down. Then press the headphone CUE button and listen on your headphones."],
              goal: "You can name what PLAY, CUE, SYNC, TRIM, the EQ, the channel fader and the crossfader do without looking.",
              tip: "Check the main output and your headphones are both working before you start."),
        Drill(id: "beat", title: "Find the Beat",
              summary: "Hear the beat, the bar and the phrase.", needsPair: false,
              steps: ["Play any track from your Crate and count 1 2 3 4 with the kick drum.",
                      "Keep counting: every fourth beat is a bar. Say \"1\" louder on each bar.",
                      "Count eight bars in a row. That group of eight bars is a phrase, where most dance tracks change.",
                      "Note where the first phrase starts and where something new comes in."],
              goal: "You can say \"now\" on the first beat of a new phrase before it happens, three times in a row.",
              tip: "House and techno nearly always use 4 beats to a bar and change every 8 or 16 bars."),
        Drill(id: "match-sync", title: "Blend with SYNC",
              summary: "Hear two tracks lock together, with the machine's help.", needsPair: true,
              steps: ["Pick two tracks and load one on each deck. Play the left deck.",
                      "Press the headphone CUE button on the right channel. Press SYNC on the right deck.",
                      "Start the right deck on the first beat of a phrase while you listen in the headphones.",
                      "Raise the right channel fader slowly while you lower the left over 16 bars."],
              goal: "The two tracks stay together for the whole blend, and you do not hear a clash.",
              tip: "SYNC is a fine tool. You still want the next drill, because tracks sometimes drift or have no clear grid."),
        Drill(id: "match-ear", title: "Beatmatch by Ear",
              summary: "Match two tracks yourself, with sync turned off.", needsPair: true,
              steps: ["Load the pair. Play the left deck through the speakers.",
                      "Put the right channel in your headphones only (headphone CUE on, fader down).",
                      "Press PLAY on the right deck on a beat. If it runs ahead, it is too fast: slide the TEMPO slider up a little. If it falls behind, slide it down, toward you.",
                      "Use the outer ring of the jog wheel to nudge the beats together. Do not touch the top.",
                      "When the beats stay together for 16 bars, bring the fader up."],
              goal: "Two tracks play together for 32 beats without drifting apart.",
              tip: "Change one thing at a time. Fix the tempo first, then nudge the position."),
        Drill(id: "bass-swap", title: "Swap the Bass",
              summary: "Move from one track to the next without a muddy low end.", needsPair: true,
              steps: ["Beatmatch the pair, with the right channel's LOW knob turned all the way down.",
                      "Raise the right fader fully while its bass is still off.",
                      "On the first beat of a new phrase, turn the left LOW down and the right LOW up at the same time.",
                      "A few bars later, lower the left channel fader and remove the left track."],
              goal: "The low end never doubles up and never disappears: one bassline at a time.",
              tip: "The bass swap is the single most useful transition in house and techno."),
        Drill(id: "key-safe", title: "Key-Safe Transition",
              summary: "Blend two tracks whose keys fit on the wheel.", needsPair: true,
              steps: ["Check the pair's keys. The card above shows the key move.",
                      "Beatmatch them, then bring the right track in over 16 bars with its HI and MID EQ lowered.",
                      "Slowly bring the HI and MID up, then swap the bass.",
                      "Listen for anything that sounds sour. If it does, choose another pair and try again."],
              goal: "You hear two tracks that sound like one piece of music, not two that fight.",
              tip: "Same key, one step on the wheel, or switching between A and B are safe. Key analysis can be a step out, so trust your ears."),
        Drill(id: "phrase-out", title: "Mix Out on the Phrase",
              summary: "Start and finish the blend exactly on a phrase.", needsPair: true,
              steps: ["Find where the left track's last phrase begins. It is usually where the drums drop out or change.",
                      "Start the right deck so its first beat lands on that moment.",
                      "Spend the whole phrase (32 beats) blending, and leave the left track on the last beat of the phrase.",
                      "Repeat with a 16-beat blend, then 8."],
              goal: "The new track's change lands exactly where the old track's phrase ends.",
              tip: "Count the bars aloud. Your counting is the clock."),
        Drill(id: "hotcues", title: "Set Hot Cues",
              summary: "Mark the places you want to jump to.", needsPair: false,
              steps: ["Press HOT CUE mode. Play a track.",
                      "Press pad 1 at the start of the first phrase, pad 2 at the first break, pad 3 at the drop.",
                      "Stop, then press each pad to jump straight there.",
                      "Practise jumping from the end of a phrase to pad 1 and back, in time."],
              goal: "You can jump to a marked spot on the beat, three times in a row, without a gap or a stumble.",
              tip: "Quantize keeps your cue on the beat. Mark cues in rekordbox's grid before a set."),
        Drill(id: "loops", title: "Loop and Release",
              summary: "Hold a section, then carry on.", needsPair: false,
              steps: ["Play a track. Press 4BEAT/EXIT to start a four-beat loop.",
                      "Press CALL ► to double the loop to 8 beats, then CALL ◄ to halve it.",
                      "Press 4BEAT/EXIT again to leave the loop on the first beat of a bar.",
                      "Switch the pads to BEAT LOOP (SHIFT with BEAT JUMP) and start loops of different lengths."],
              goal: "You can start a loop and exit it so the track carries on in time.",
              tip: "A loop buys time: use it to wait for the next phrase while you prepare the next track."),
        Drill(id: "filter", title: "Filter Sweep",
              summary: "Build and release energy with the CFX knob.", needsPair: false,
              steps: ["Play a track. Turn the CFX knob right, slowly, over eight bars.",
                      "Return the knob to the middle exactly on the first beat of a new phrase.",
                      "Now turn it left over eight bars and return it the same way.",
                      "Try the sweep as part of a transition: sweep the old track out as the new one comes in."],
              goal: "The sweep ends on the beat and the track sounds fresh when it returns.",
              tip: "Less is more. A slow sweep sounds better than a quick twist."),
    ]
}

public struct GlossaryTerm: Identifiable, Equatable, Sendable {
    public enum Group: String, CaseIterable, Sendable { case rhythm = "Rhythm", mixing = "Mixing", keys = "Keys", gear = "Gear and Software" }

    public var id: String { name }
    public let name: String
    public let group: Group
    public let summary: String
    public let detail: String
    public let related: [String]
}

public enum Glossary {
    public static let all: [GlossaryTerm] = [
        GlossaryTerm(name: "BPM", group: .rhythm, summary: "Beats per minute: how fast the track is.",
                     detail: "House usually sits between 120 and 130 BPM. Two tracks need nearly the same BPM to be mixed together.",
                     related: ["Beat", "Beatmatching", "Tempo slider"]),
        GlossaryTerm(name: "Beat", group: .rhythm, summary: "One pulse of the music: the kick drum in dance music.",
                     detail: "You tap your foot to it. Four beats make a bar.", related: ["Bar", "BPM"]),
        GlossaryTerm(name: "Bar", group: .rhythm, summary: "A group of four beats.",
                     detail: "Count 1 2 3 4, 1 2 3 4. Each group of four is one bar. Dance music changes on the first beat of a bar.",
                     related: ["Beat", "Phrase"]),
        GlossaryTerm(name: "Phrase", group: .rhythm, summary: "A group of bars, usually 8, 16 or 32.",
                     detail: "Tracks are built from phrases: an intro, a build, a drop. Start and end your mixes on a phrase so the changes line up.",
                     related: ["Bar", "Drop", "Intro and outro"]),
        GlossaryTerm(name: "Downbeat", group: .rhythm, summary: "The first beat of a bar.",
                     detail: "The beat you count as \"1\". Hot cues and mixes should land here.", related: ["Bar", "Hot cue"]),
        GlossaryTerm(name: "Drop", group: .rhythm, summary: "The moment the full beat and bass come back after a build.",
                     detail: "The loudest, most exciting part of a track. DJs often bring the next track in so its drop lands with the old track's end.",
                     related: ["Phrase", "Breakdown"]),
        GlossaryTerm(name: "Breakdown", group: .rhythm, summary: "A quiet section with little or no drums.",
                     detail: "Good for blending: with no kick drum, two tracks can overlap more easily.", related: ["Drop", "Phrase"]),
        GlossaryTerm(name: "Intro and outro", group: .rhythm, summary: "The start and the end of a track, built for mixing.",
                     detail: "Extended mixes have long drum-only intros and outros so two tracks can play together.", related: ["Phrase", "Beatmatching"]),
        GlossaryTerm(name: "Beatmatching", group: .mixing, summary: "Making two tracks play at the same speed, with their beats lined up.",
                     detail: "Set the tempo with the tempo slider, then nudge the jog wheel until the beats land together. SYNC does it for you.",
                     related: ["Tempo slider", "Nudge", "Sync"]),
        GlossaryTerm(name: "Sync", group: .mixing, summary: "A button that matches one deck's tempo and beats to the other.",
                     detail: "It is useful, but learning to beatmatch by ear means you are never stuck if sync fails.", related: ["Beatmatching", "Master deck"]),
        GlossaryTerm(name: "Master deck", group: .mixing, summary: "The deck the other deck follows when sync is on.",
                     detail: "Hold SYNC to make a deck the master.", related: ["Sync"]),
        GlossaryTerm(name: "Tempo slider", group: .mixing, summary: "The fader that speeds a track up or slows it down.",
                     detail: "Move it until the two BPM numbers match. Use a small range for fine control.", related: ["BPM", "Beatmatching"]),
        GlossaryTerm(name: "Nudge", group: .mixing, summary: "A brief push on the jog wheel to speed a track up or slow it down.",
                     detail: "Use the outer ring of the jog wheel, not the top. It moves the beats into line without changing the tempo.", related: ["Beatmatching"]),
        GlossaryTerm(name: "Cue point", group: .mixing, summary: "A spot you mark so the track starts from there.",
                     detail: "Press CUE to set one. The track returns to it when you press CUE again.", related: ["Hot cue"]),
        GlossaryTerm(name: "Hot cue", group: .mixing, summary: "A saved spot you can jump to with one pad.",
                     detail: "Rekordbox saves them with the track. Use them to jump to a drop or the start of a phrase.", related: ["Cue point", "Downbeat"]),
        GlossaryTerm(name: "Loop", group: .mixing, summary: "A section that repeats until you leave it.",
                     detail: "Loops let you hold a moment while you prepare the next track. 4BEAT/EXIT starts a four-beat loop.", related: ["Beat jump"]),
        GlossaryTerm(name: "Beat jump", group: .mixing, summary: "A jump forward or back by a set number of beats.",
                     detail: "Because it moves by whole beats, the track stays in time.", related: ["Loop", "Phrase"]),
        GlossaryTerm(name: "EQ", group: .mixing, summary: "Three knobs: treble (HI), middle (MID) and bass (LOW).",
                     detail: "Turn a band down to make room for the other track. It is the main way to blend two tracks cleanly.", related: ["Bass swap", "Trim"]),
        GlossaryTerm(name: "Bass swap", group: .mixing, summary: "Taking the bass from one track and giving it to the other on a beat.",
                     detail: "Two basslines at once sound muddy. Turn one LOW down while you turn the other up, on the first beat of a phrase.",
                     related: ["EQ", "Phrase"]),
        GlossaryTerm(name: "Trim", group: .mixing, summary: "A knob that sets how loud a track comes in before the fader.",
                     detail: "Set it so every track peaks at about the same level on the meter.", related: ["Channel fader"]),
        GlossaryTerm(name: "Channel fader", group: .mixing, summary: "The fader that sets how much of a deck the audience hears.",
                     detail: "Raise it to bring a track in and lower it to take it out.", related: ["Crossfader", "Trim"]),
        GlossaryTerm(name: "Crossfader", group: .mixing, summary: "A fader that blends between the left and right decks.",
                     detail: "Many DJs leave it in the middle and use the channel faders.", related: ["Channel fader"]),
        GlossaryTerm(name: "Filter", group: .mixing, summary: "An effect that cuts the highs or the lows of a track.",
                     detail: "On this controller the CFX knob is the filter. Sweeping it builds and releases energy.", related: ["CFX", "EQ"]),
        GlossaryTerm(name: "CFX", group: .gear, summary: "The Sound Color FX knob on each channel.",
                     detail: "The middle is off. Turn left or right for an effect, a filter by default.", related: ["Filter"]),
        GlossaryTerm(name: "Beat FX", group: .gear, summary: "Effects like echo and reverb that follow the tempo.",
                     detail: "Choose one with FX SELECT, set the length with the BEAT buttons, raise it with LEVEL/DEPTH.", related: ["Headphone cue"]),
        GlossaryTerm(name: "Headphone cue", group: .gear, summary: "Listening to a channel in your headphones before the audience does.",
                     detail: "Use it to line up the next track. Press the headphone CUE button on that channel.", related: ["Beatmatching"]),
        GlossaryTerm(name: "Camelot wheel", group: .keys, summary: "A circle of numbered keys that shows which tracks fit.",
                     detail: "Each key is a number from 1 to 12 and a letter. Keys next to each other sound good together.",
                     related: ["Harmonic mixing", "Key"]),
        GlossaryTerm(name: "Key", group: .keys, summary: "The set of notes a track is built on.",
                     detail: "Rekordbox shows it as a note (Am) or a Camelot code (8A). Segue shows both.", related: ["Camelot wheel"]),
        GlossaryTerm(name: "Harmonic mixing", group: .keys, summary: "Choosing the next track by its key so the two sound good together.",
                     detail: "Stay on the same key, move one step, or switch between A and B. These are the safe moves.", related: ["Camelot wheel", "Energy boost"]),
        GlossaryTerm(name: "Energy boost", group: .keys, summary: "Moving two steps up the wheel to lift the mood.",
                     detail: "It is a bold move. Use it for a lift, and listen first.", related: ["Harmonic mixing"]),
        GlossaryTerm(name: "Quantize", group: .gear, summary: "A setting that snaps your cues and loops to the beat.",
                     detail: "With it on, you cannot place a cue or loop slightly off the beat.", related: ["Hot cue", "Loop"]),
        GlossaryTerm(name: "Beat grid", group: .gear, summary: "The marks rekordbox puts on every beat of a track.",
                     detail: "If the grid is wrong, sync and quantize will be wrong. Check it on the waveform.", related: ["Sync", "Quantize"]),
        GlossaryTerm(name: "Waveform", group: .gear, summary: "The picture of the track's sound over time.",
                     detail: "Big blocks are loud sections. Gaps are breakdowns. Use it to see a phrase coming.", related: ["Breakdown", "Drop"]),
    ]

    public static func term(_ name: String) -> GlossaryTerm? { all.first { $0.name == name } }

    public static func search(_ text: String, in group: GlossaryTerm.Group? = nil) -> [GlossaryTerm] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.filter { term in
            (group == nil || term.group == group)
                && (query.isEmpty || term.name.lowercased().contains(query) || term.summary.lowercased().contains(query) || term.detail.lowercased().contains(query))
        }
    }
}
