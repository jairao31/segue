import Foundation

/// A place in a song where a hot cue is useful. Each kind has its own pad, so the pads mean the same in every song.
public struct CuePlace: Equatable, Sendable {
    public enum Kind: Int, CaseIterable, Sendable {
        case start, buildUp, drop, breakdown, secondDrop, mixOut

        public var pad: Int { rawValue }

        public var name: String {
            switch self {
            case .start: "Start"
            case .buildUp: "Build-up"
            case .drop: "Drop"
            case .breakdown: "Breakdown"
            case .secondDrop: "Drop 2"
            case .mixOut: "Mix out"
            }
        }

        /// What the place is for, in a few words.
        public var use: String {
            switch self {
            case .start: "The first beat. Bring the song in here"
            case .buildUp: "The tension grows before the drop"
            case .drop: "The main part starts, with full drums"
            case .breakdown: "The drums stop. A calm part"
            case .secondDrop: "The main part comes back"
            case .mixOut: "Start the next song here"
            }
        }
    }

    public var kind: Kind
    public var time: Double

    public init(kind: Kind, time: Double) { self.kind = kind; self.time = time }

    /// Looks at how loud the song is before and after each bar. A drop is where it gets much louder and stays loud,
    /// a breakdown where it gets much quieter. A kind the song does not clearly have is left out.
    /// The numbers were chosen on 220 songs against the phrases of rekordbox, and checked on 220 others.
    static func find(count: Int, line: Int, novelty: [Double], mean: (Int, Int) -> [Double]) -> [(kind: Kind, beat: Int)] {
        func loud(_ a: Int, _ b: Int) -> Double { let m = mean(a, b); return m[0] * 1.5 + m[1] + m[2] }
        let bars = Array(stride(from: line % 4, to: count - 8, by: 4))
        guard bars.count > 16 else { return [] }
        let levels = bars.map { loud($0, $0 + 16) }.sorted()
        let quiet = levels[levels.count / 10], full = levels[levels.count * 9 / 10]
        func level(_ part: Double) -> Double { quiet + (full - quiet) * part }
        // The bar after a drop is much louder than the one before it, which says best where the drop is.
        // Changes nearly always come on the 8-bar line, so a place on it wins from one beside it.
        func jump(_ beat: Int) -> Double {
            (loud(beat, beat + 16) - loud(beat - 16, beat) + max(0, 0.7 * (loud(beat, beat + 4) - loud(beat - 4, beat)))) * ((beat - line) % 32 == 0 ? 1.6 : (beat - line) % 16 == 0 ? 1.25 : 1)
        }
        let jumps = bars.map { $0 < 8 ? 0 : jump($0) }
        let rise = jumps.max() ?? 0, fall = -(jumps.min() ?? 0)
        /// The strongest places in their own neighbourhood of four bars.
        func peaks(_ sign: Double, atLeast least: Double) -> [Int] {
            bars.indices.filter { i in
                let value = jumps[i] * sign
                return value >= least && value > 0.25 && (max(0, i - 4)...min(bars.count - 1, i + 4)).allSatisfy { jumps[$0] * sign <= value }
            }.map { bars[$0] }
        }
        var ups = peaks(1, atLeast: rise * 0.4).filter { loud($0, $0 + 16) >= level(0.8) && $0 >= 16 }
        var downs = peaks(-1, atLeast: fall * 0.35)
        // Some songs are in full swing long before their biggest jump. Their first drop is a smaller step.
        let biggest = ups.first ?? count
        if let early = peaks(1, atLeast: rise * 0.15).first(where: { loud($0, $0 + 16) >= level(0.85) && $0 >= 16 && $0 <= biggest - 192 }) {
            ups.insert(early, at: 0)
            downs = Set(downs + peaks(-1, atLeast: fall * 0.15).filter { $0 > early && $0 < biggest }).sorted()
        }

        var found: [(kind: Kind, beat: Int)] = [(.start, bars.first { loud($0, $0 + 4) > 0.3 } ?? bars[0])]
        if let drop = ups.first {
            func build(_ beat: Int) -> Double { novelty[beat] * ((drop - beat) % 32 == 0 ? 1.6 : (drop - beat) % 16 == 0 ? 1.3 : 1) }
            let start = bars.filter { $0 >= drop - 64 && $0 <= drop - 16 && $0 >= 16 }.max { build($0) < build($1) }
            if let start { found.append((.buildUp, start)) }
            found.append((.drop, drop))
            if let down = downs.first(where: { $0 >= drop + 16 && count - $0 >= 64 }) {
                found.append((.breakdown, down))
                if let next = ups.first(where: { $0 >= down + 16 }) { found.append((.secondDrop, next)) }
            }
        }
        let last = found.last?.beat ?? 0
        // Room for a blend after it, and as late as possible.
        let out = downs.last { $0 > max(last, count * 6 / 10) && count - $0 >= 16 }
            ?? Array(stride(from: line, to: count, by: 32)).last { $0 > last && count - $0 >= 32 }
        if let out { found.append((.mixOut, out)) }
        return found
    }
}
