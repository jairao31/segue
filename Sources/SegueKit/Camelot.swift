import Foundation

/// A musical key on the Camelot wheel: a number from 1 to 12 and a letter.
/// A is minor, B is major. 8A is A minor, 8B is C major.
public struct CamelotKey: Hashable, Sendable {
    public let number: Int
    public let isMinor: Bool

    public init?(number: Int, isMinor: Bool) {
        guard (1...12).contains(number) else { return nil }
        self.number = number
        self.isMinor = isMinor
    }

    /// "8A"
    public var code: String { "\(number)\(isMinor ? "A" : "B")" }

    /// The musical name in the form rekordbox shows: "Am", "F#m", "Ab".
    public var name: String { Self.names[isMinor ? 0 : 1][number - 1] }

    /// "Am · 8A"
    public var display: String { "\(name) · \(code)" }

    public var relative: CamelotKey { CamelotKey(number: number, isMinor: !isMinor)! }

    /// The number moved around the wheel, wrapping from 12 to 1.
    public func shifted(by steps: Int) -> CamelotKey {
        CamelotKey(number: ((number - 1 + steps) % 12 + 12) % 12 + 1, isMinor: isMinor)!
    }

    // Index 0 is the minor ring (A), index 1 the major ring (B). Position n-1 is Camelot number n.
    private static let names: [[String]] = [
        ["Abm", "Ebm", "Bbm", "Fm", "Cm", "Gm", "Dm", "Am", "Em", "Bm", "F#m", "Dbm"],
        ["B", "F#", "Db", "Ab", "Eb", "Bb", "F", "C", "G", "D", "A", "E"],
    ]

    /// Other spellings of the same key.
    private static let aliases: [String: String] = [
        "g#m": "Abm", "d#m": "Ebm", "a#m": "Bbm", "gbm": "F#m", "c#m": "Dbm",
        "cb": "B", "gb": "F#", "c#": "Db", "g#": "Ab", "d#": "Eb", "a#": "Bb",
    ]

    /// Reads "8A", "Am", "F#m", "F♯ minor", "E flat major", "Bbm" and the like. Nil when it is not a key.
    public init?(_ text: String) {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "♯", with: "#").replacingOccurrences(of: "♭", with: "b")
        guard !t.isEmpty else { return nil }

        // Camelot code first: 1 to 12, then A or B.
        let upper = t.uppercased()
        if let letter = upper.last, letter == "A" || letter == "B", let n = Int(upper.dropLast()),
           let key = CamelotKey(number: n, isMinor: letter == "A") {
            self = key
            return
        }

        t = t.replacingOccurrences(of: " flat", with: "b", options: .caseInsensitive)
            .replacingOccurrences(of: " sharp", with: "#", options: .caseInsensitive)
        let lower = t.lowercased()
        var minor = false
        var root = lower
        for suffix in [" minor", "minor", " min", "min"] where lower.hasSuffix(suffix) {
            root = String(lower.dropLast(suffix.count)); minor = true; break
        }
        if !minor {
            for suffix in [" major", "major", " maj", "maj"] where lower.hasSuffix(suffix) {
                root = String(lower.dropLast(suffix.count)); break
            }
        }
        root = root.trimmingCharacters(in: .whitespaces)
        if !minor, root.hasSuffix("m"), root.count >= 2 { minor = true; root = String(root.dropLast()) }
        guard let first = root.first, "abcdefg".contains(first) else { return nil }
        let tail = root.dropFirst()
        guard tail.isEmpty || tail == "#" || tail == "b" else { return nil }

        var spelled = root + (minor ? "m" : "")
        if let alias = Self.aliases[spelled.lowercased()] { spelled = alias }
        let ring = minor ? 0 : 1
        let canonical = spelled.prefix(1).uppercased() + spelled.dropFirst()
        // "Bb" and "bb" both end up as "Bb"; "Ab" must not be read as "A" + "b".
        guard let index = Self.names[ring].firstIndex(where: { $0.lowercased() == canonical.lowercased() }) else { return nil }
        self.number = index + 1
        self.isMinor = minor
    }
}

/// A way to move from one key to another, with the words that explain it.
public enum MixMove: Equatable, Sendable, CaseIterable {
    case sameKey, oneStepDown, oneStepUp, relative, energyBoost, jawsMix, payAttention

    /// Safe for a first mix. The other moves are deliberate and best tried by ear.
    public var isCompatible: Bool {
        switch self {
        case .sameKey, .oneStepDown, .oneStepUp, .relative: true
        case .energyBoost, .jawsMix, .payAttention: false
        }
    }

    public var title: String {
        switch self {
        case .sameKey: "Same key"
        case .oneStepDown: "One step down"
        case .oneStepUp: "One step up"
        case .relative: "Minor and major"
        case .energyBoost: "Energy Boost"
        case .jawsMix: "Jaws Mix"
        case .payAttention: "Pay Attention Mix"
        }
    }

    /// One short line a beginner can read.
    public var reason: String {
        switch self {
        case .sameKey: "same key, safest"
        case .oneStepDown: "one step down, smooth"
        case .oneStepUp: "one step up, smooth"
        case .relative: "switches between minor and major, smooth"
        case .energyBoost: "up two steps: an energy boost, use it sparingly"
        case .jawsMix: "down five steps: a big lift, listen first"
        case .payAttention: "down three steps: a bold change, listen first"
        }
    }

    /// Safe moves come first, from the safest.
    var rank: Int {
        switch self {
        case .sameKey: 0
        case .oneStepDown: 1
        case .oneStepUp: 2
        case .relative: 3
        case .energyBoost: 4
        case .jawsMix: 5
        case .payAttention: 6
        }
    }

    /// The key a move leads to, from `key`.
    public func target(from key: CamelotKey) -> CamelotKey {
        switch self {
        case .sameKey: key
        case .oneStepDown: key.shifted(by: -1)
        case .oneStepUp: key.shifted(by: 1)
        case .relative: key.relative
        case .energyBoost: key.shifted(by: 2)
        case .jawsMix: key.shifted(by: -5)
        case .payAttention: key.shifted(by: -3)
        }
    }

    /// The move from one key to another, or nil when they do not fit by any of these rules.
    public static func between(_ from: CamelotKey, _ to: CamelotKey) -> MixMove? {
        allCases.first { $0.target(from: from) == to }
    }
}

/// Tempo difference between two tracks.
public enum TempoMatch {
    /// More than this and the tempo change is too big to beatmatch comfortably (a rule of thumb, not a law).
    public static let comfortablePercent = 6.0

    /// How far `other` is from `base`, in percent of `base`. Nil when either tempo is missing.
    public static func percent(from base: Double?, to other: Double?) -> Double? {
        guard let base, let other, base.isFinite, other.isFinite, base > 0, other > 0 else { return nil }
        return abs(other - base) / base * 100
    }
}

/// What the Mix Finder and the Practice Pair need to know about a track.
public struct MixCandidate: Hashable, Sendable {
    public let id: String
    public let key: CamelotKey?
    public let bpm: Double?

    public init(id: String, key: CamelotKey?, bpm: Double?) {
        self.id = id
        self.key = key
        self.bpm = bpm
    }
}

public struct MixSuggestion: Equatable, Sendable {
    public let id: String
    public let move: MixMove
    /// Target tempo minus the selected track's tempo. Nil when either is unknown.
    public let bpmDifference: Double?
    public let tempoPercent: Double?

    /// A relative ranking for practice, not a probability.
    public var score: Int? {
        guard let gap = tempoPercent else { return nil }
        let penalty = move == .sameKey ? 0 : (move.isCompatible ? 6 : 22)
        return max(0, 100 - penalty - Int(min(100, gap * 6).rounded()))
    }

    /// True when the tempo gap is more than `TempoMatch.comfortablePercent`.
    public var tempoIsFar: Bool { (tempoPercent ?? 0) > TempoMatch.comfortablePercent }
}

public enum MixFinder {
    /// Keep basic and advanced moves separate, then prefer playable tempo gaps.
    /// Inside each group the nearest tempo comes first; unknown tempos go last.
    public static func suggestions(for track: MixCandidate, in all: [MixCandidate], includeAdvanced: Bool = true) -> [MixSuggestion] {
        guard let key = track.key else { return [] }
        var found: [MixSuggestion] = []
        for other in all where other.id != track.id {
            guard let otherKey = other.key, let move = MixMove.between(key, otherKey) else { continue }
            if !move.isCompatible && !includeAdvanced { continue }
            let difference = track.bpm.flatMap { base in other.bpm.map { $0 - base } }
            found.append(MixSuggestion(id: other.id, move: move, bpmDifference: difference,
                                       tempoPercent: TempoMatch.percent(from: track.bpm, to: other.bpm)))
        }
        return found.sorted {
            if $0.move.isCompatible != $1.move.isCompatible { return $0.move.isCompatible }
            if $0.tempoPercent == nil || $1.tempoPercent == nil { return $0.tempoPercent != nil }
            if $0.tempoIsFar != $1.tempoIsFar { return !$0.tempoIsFar }
            if $0.score != $1.score { return ($0.score ?? 0) > ($1.score ?? 0) }
            return ($0.tempoPercent ?? .infinity) < ($1.tempoPercent ?? .infinity)
        }
    }

    /// The keys a wheel click should show: the chosen key and its safe neighbours.
    public static func compatibleKeys(of key: CamelotKey) -> Set<CamelotKey> {
        Set(MixMove.allCases.filter(\.isCompatible).map { $0.target(from: key) })
    }
}

public enum PracticePair {
    /// Two tracks with tempos within `maxPercent` and a safe key move between them.
    /// Nil when the crate has no such pair.
    public static func pick<G: RandomNumberGenerator>(
        from all: [MixCandidate], maxPercent: Double = 3, using generator: inout G
    ) -> (MixCandidate, MixCandidate)? {
        // Shuffle once. A sorted tempo window rules out most of the library
        // without ever allocating an array of all possible pairs.
        let usable = all.filter { $0.key != nil && ($0.bpm ?? 0) > 0 }.sorted { $0.bpm! < $1.bpm! }
        guard usable.count > 1 else { return nil }
        for i in usable.indices.shuffled(using: &generator) {
            let a = usable[i]
            var match: MixCandidate?
            var seen = 0
            for j in (i + 1)..<usable.count {
                let b = usable[j]
                guard let gap = TempoMatch.percent(from: a.bpm, to: b.bpm), gap <= maxPercent else { break }
                guard MixMove.between(a.key!, b.key!)?.isCompatible == true else { continue }
                seen += 1
                if Int.random(in: 0..<seen, using: &generator) == 0 { match = b }
            }
            if let match { return (a, match) }
        }
        return nil
    }
}
