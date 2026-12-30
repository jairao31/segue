import Foundation

/// A place in a song to jump to, on one of eight pads, as on a controller.
public struct HotCue: Codable, Equatable, Sendable, Identifiable {
    /// 0 to 7, shown as A to H.
    public var pad: Int
    public var time: Double
    public var name: String
    /// Set, moved or named by a person. Segue never changes such a cue by itself.
    public var isMine: Bool

    public var id: Int { pad }
    public var letter: String { Self.letter(pad) }

    public static let pads = 0..<8
    public static func letter(_ pad: Int) -> String { String(UnicodeScalar(UInt8(65 + min(max(pad, 0), 25)))) }

    public init(pad: Int, time: Double, name: String, isMine: Bool) {
        self.pad = pad; self.time = time; self.name = name; self.isMine = isMine
    }
}

/// The hot cues of one song, and what to remember about them.
public struct CueSheet: Codable, Equatable, Sendable {
    public private(set) var cues: [HotCue] = []
    /// Pads whose suggestion a person deleted. Analysing the song again leaves them empty.
    public private(set) var refused: Set<Int> = []

    public init() {}

    /// The marks from before the pads had letters. Few of them go on the last pads, which suggestions never use.
    public init(marks: [Double]) {
        let marks = marks.sorted().prefix(HotCue.pads.count)
        let first = marks.count <= 2 ? HotCue.pads.upperBound - marks.count : 0
        cues = marks.enumerated().map { HotCue(pad: first + $0, time: $1, name: "Cue \(HotCue.letter(first + $0))", isMine: true) }
    }

    /// Reads what `data` wrote. Nil for anything else.
    public init?(data: Data) {
        guard let read = try? JSONDecoder().decode(CueSheet.self, from: data) else { return nil }
        self = read
    }

    public var data: Data? { try? JSONEncoder().encode(self) }

    public subscript(pad: Int) -> HotCue? { cues.first { $0.pad == pad } }
    public var freePad: Int? { HotCue.pads.first { self[$0] == nil } }
    public var hasSuggestions: Bool { cues.contains { !$0.isMine } }

    /// Puts a cue on a pad. The one that was there makes room.
    public mutating func set(_ pad: Int, at time: Double, name: String? = nil) {
        guard HotCue.pads.contains(pad), time.isFinite else { return }
        put(HotCue(pad: pad, time: max(0, time), name: name ?? self[pad]?.name ?? "Cue \(HotCue.letter(pad))", isMine: true))
        refused.remove(pad)
    }

    /// Moving a suggestion makes it the person's own.
    public mutating func move(_ pad: Int, to time: Double) {
        guard var cue = self[pad], time.isFinite, abs(cue.time - time) > 0.0005 else { return }
        cue.time = max(0, time)
        cue.isMine = true
        put(cue)
    }

    public mutating func rename(_ pad: Int, to name: String) {
        guard var cue = self[pad], cue.name != name else { return }
        cue.name = String(name.prefix(40))
        cue.isMine = true
        put(cue)
    }

    public mutating func remove(_ pad: Int) {
        guard let cue = self[pad] else { return }
        if !cue.isMine { refused.insert(pad) }
        cues.removeAll { $0.pad == pad }
    }

    /// Takes new suggestions. Cues of a person stay, and so do pads they emptied, unless they asked with Suggest Cues.
    public mutating func suggest(_ places: [CuePlace], asked: Bool = false) {
        if asked { refused = [] }
        cues.removeAll { !$0.isMine }
        for place in places where self[place.kind.pad] == nil && !refused.contains(place.kind.pad) {
            // The person has a cue here already, on another pad.
            guard !cues.contains(where: { $0.isMine && abs($0.time - place.time) < 0.1 }) else { continue }
            put(HotCue(pad: place.kind.pad, time: place.time, name: place.kind.name, isMine: false))
        }
    }

    /// Puts the suggestions on the bars of a grid that is more exact than Segue's own.
    public mutating func align(to bars: (Double) -> Double) {
        for i in cues.indices where !cues[i].isMine { cues[i].time = bars(cues[i].time) }
    }

    /// Takes out cues after the end of a song that got another file.
    public mutating func cut(at end: Double) { cues.removeAll { $0.time >= end } }

    private mutating func put(_ cue: HotCue) {
        cues.removeAll { $0.pad == cue.pad }
        cues.append(cue)
        cues.sort { $0.pad < $1.pad }
    }
}
