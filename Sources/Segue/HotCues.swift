import AppKit
import SegueKit

/// The tabs of the Mix Finder.
enum FinderTab: String, CaseIterable { case safe = "Mixes Well", bold = "Bold Moves", cues = "Hot Cues" }

/// Hot cues: eight places in a song to jump to. Segue suggests some with every analysis, and the person sets, moves and names them.
/// The rules are in `CueSheet` (SegueKit).
extension AppModel {
    /// The song whose pads are on screen.
    var cueSong: Track? { sidebar == .crate && showsMixFinder && !lacksMixFinderRoom && finderTab == .cues && !fullPlayer.isOpen ? selectedTrack : nil }

    /// The chosen moment of a song: where it plays, or where the person clicked in its waveform.
    func cueTime(_ track: Track) -> Double {
        player.id == track.uuid ? player.time : cueSpot?.song == track.uuid ? cueSpot?.time ?? 0 : 0
    }

    func goTo(_ time: Double, in track: Track) {
        let time = min(max(0, time), Double(max(1, track.durationSeconds)))
        if player.id == track.uuid { player.seek(time) } else { cueSpot = (track.uuid, time) }
    }

    /// The nearest beat, when cues snap to it and the beats are known.
    func snapped(_ time: Double, in track: Track) -> Double {
        snapsCues ? waves.known(track)?.structure?.snap(time) ?? time : time
    }

    /// What a pad does: it plays its cue, and an empty one takes the chosen moment.
    func press(pad: Int, of track: Track) {
        guard let cue = track.cues[pad] else { return setCue(pad, in: track) }
        cuePad = pad
        cueSpot = (track.uuid, cue.time)
        if player.id == track.uuid {
            player.seek(cue.time)
            if !player.playing { player.toggle() }
        } else { preview(track, at: cue.time) }
    }

    func setCue(_ pad: Int, in track: Track, at time: Double? = nil) {
        let time = snapped(time ?? cueTime(track), in: track)
        change(track) { $0.set(pad, at: time) }
        cuePad = pad
        cuesBefore = nil
    }

    /// Puts a cue somewhere else. Dragging calls this many times and saves at the end.
    func moveCue(_ pad: Int, in track: Track, to time: Double, saves: Bool = true) {
        let time = min(snapped(time, in: track), Double(max(1, track.durationSeconds)))
        change(track, saves: saves) { $0.move(pad, to: time) }
        cuePad = pad
        cuesBefore = nil
    }

    func renameCue(_ pad: Int, in track: Track, to name: String) { change(track) { $0.rename(pad, to: name) } }

    /// One beat earlier or later, or a tenth of a second when the beats are not known.
    func nudgeCue(_ direction: Double) {
        guard let track = cueSong, let pad = cuePad, let cue = track.cues[pad] else { return }
        let beat = waves.known(track)?.structure?.beat ?? track.bpmValue.map { 60 / $0 } ?? 0.1
        let time = min(max(0, cue.time + direction * beat), Double(max(1, track.durationSeconds)))
        change(track) { $0.move(pad, to: time) }
        goTo(time, in: track)
        cuesBefore = nil
    }

    func deleteCue() {
        guard let track = cueSong, let pad = cuePad, track.cues[pad] != nil else { return }
        cuesBefore = (track.uuid, "Cue \(HotCue.letter(pad)) deleted", track.cues)
        change(track) { $0.remove(pad) }
        cuePad = nil
    }

    func undoCueChange() {
        guard let before = cuesBefore, let track = track(before.song) else { return }
        change(track) { $0 = before.sheet }
        cuesBefore = nil
    }

    /// The Suggest Cues command: fills the empty pads again, also ones whose suggestion was deleted.
    /// When the person has cues of their own on the pads A to F, it asks whether those go back to the suggestions too.
    func suggestCues(for track: Track) async {
        guard let structure = await waves.envelope(for: track)?.structure, !structure.places.isEmpty else {
            return notice(track.bpmValue == nil ? "Cues need a BPM. Analyse the track first" : "No clear places found in this song")
        }
        let own = track.cues.ownInPlaceOfSuggestions
        if own.isEmpty { bringBackCues(structure.places, for: track, replacing: false) }
        else { cueQuestion = CueQuestion(song: track.uuid, letters: own.map(\.letter), places: structure.places) }
    }

    func bringBackCues(_ places: [CuePlace], for track: Track, replacing: Bool) {
        let before = track.cues
        change(track) { $0.suggest(places, asked: true, replacing: replacing) }
        cuePad = nil
        cuesBefore = before == track.cues ? nil : (track.uuid, "Suggested cues are back", before)
        if cuesBefore == nil { notice("Every suggestion is there already") }
    }

    /// What Segue suggests for a pad that has something else now. Nil when it has nothing for it.
    func suggestion(for pad: Int, of track: Track) -> CuePlace? {
        track.cues[pad]?.isMine == false ? nil : waves.known(track)?.structure?.places.first { $0.kind.pad == pad }
    }

    /// Puts one pad back to Segue's suggestion.
    func useSuggestion(for pad: Int, of track: Track) {
        guard let place = suggestion(for: pad, of: track) else { return }
        let before = track.cues
        change(track) { $0.reset(pad, to: place) }
        goTo(place.time, in: track)
        cuePad = nil
        cuesBefore = (track.uuid, "\(HotCue.letter(pad)) is Segue's suggestion again", before)
    }

    func showHotCues() {
        sidebar = .crate
        showsMixFinder = true
        finderTab = .cues
    }

    private func change(_ track: Track, saves: Bool = true, _ edit: (inout CueSheet) -> Void) {
        var sheet = track.cues
        edit(&sheet)
        if sheet != track.cues { track.cues = sheet }
        if saves { saveChanges() }
    }
}

/// Suggest Cues met cues the person set.
struct CueQuestion {
    let song: UUID
    let letters: [String]
    let places: [CuePlace]

    var title: String { letters.count == 1 ? "Replace Your Cue \(letters[0]) Too?" : "Replace Your \(letters.count) Cues Too?" }
    var message: String {
        "You set \(letters.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))) yourself. Replace puts the pads A to F back to what Segue suggests. G and H stay as they are. You can undo it."
    }
}

/// The keys 1 to 8 press the pads while the Hot Cues tab is open. In a field they stay numbers.
enum PadKeys {
    private static var monitor: Any?

    /// Stays for good. `cueSong` says whether the tab is open.
    static func listen(for model: AppModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in take(event, for: model) ? nil : event }
    }

    static func take(_ event: NSEvent, for model: AppModel) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]), let key = event.charactersIgnoringModifiers.flatMap(Int.init), (1...8).contains(key),
              let song = model.cueSong else { return false }
        if let window = event.window, !window.canBecomeMain || window.isSheet || window.attachedSheet != nil || window.firstResponder is NSText { return false }
        if !event.isARepeat { model.press(pad: key - 1, of: song) }
        return true
    }
}
