import Foundation

/// Finds the first beat of the bar, the parts of a song, and the best places for hot cues.
/// Three small networks learned this from the phrases rekordbox found in 962 songs. They look at a song the way a
/// listener does: what comes in, what goes away, whether the bass is there, and whether a part comes back later.
/// On songs left out of the learning, with a tempo that was right: the first beat of the bar is right in 84% (79% with
/// rules alone), and a drop lies exactly on the start of a phrase in 74% (66%), a breakdown in 67% (50%).
struct SongParts {
    let sound: SongSound
    /// The steps between two beats.
    let step: Double
    private let net = Networks.shared

    // MARK: The first beat of the bar

    /// Moves `first`, a beat, to the first beat of a bar. It may be half a beat off, so eight places are tried.
    /// A bar starts where the hits, the bass and the notes change together, and most changes come eight bars apart.
    func firstBeat(near first: Double) -> Double {
        let lag = TrackStructure.lag, bar = 4 * step, half = step / 2
        var start = (first + lag + 0.5).truncatingRemainder(dividingBy: bar)
        if start < 0 { start += bar }
        start -= lag + 0.5
        let end = Double(sound.count), bars = Int((end - start - 8) / bar), halves = Int((end - start) / half)
        guard bars >= 8, halves >= 64 else { return first }

        // How much the music changes at each half beat, over four lengths, and how much the notes change over two.
        func changes(_ reach: Double, _ size: (Double) -> Double) -> [Double] {
            (0..<halves).map { n in
                let at = start + Double(n) * half
                guard at >= reach, at <= end - reach else { return 0 }
                let value = size(at)
                return value * value
            }
        }
        let all = [4.0, 8, 16, 32].map { beats in
            changes(beats * step) { at in zip(sound.mean(at, at + beats * step), sound.mean(at - beats * step, at)).reduce(0) { $0 + abs($1.0 - $1.1) } }
        } + [4.0, 16].map { beats in changes(beats * step) { sound.turn($0, reach: beats * step).reduce(0, +) } }
        let usual = all.map { $0.reduce(0, +) / Double(halves) }

        func score(_ place: Int) -> Double {
            let marks = (0..<bars).map { min(8, max(-8, net.first.run(beatFeatures(start + Double($0) * bar + Double(place) * half))[0])) }
            let sorted = marks.sorted(), quarter = (bars + 3) / 4
            var row = [marks.reduce(0, +) / Double(bars), Self.part(sorted, 0.5), sorted.suffix(quarter).reduce(0, +) / Double(quarter)]
            for (change, usual) in zip(all, usual) {
                for length in [8, 32, 64] {
                    let best = stride(from: place, to: length, by: 8).map { from -> Double in
                        let line = stride(from: from, to: halves, by: length)
                        return line.reduce(0) { $0 + change[$1] } / Double(max(1, Array(line).count))
                    }.max() ?? 0
                    row.append(log(best / (usual + 1e-9) + 1e-3))
                }
            }
            return zip(row, net.rank).reduce(0) { $0 + $1.0 * $1.1 }
        }
        let scores = (0..<8).map(score)
        let best = scores.indices.max { scores[$0] < scores[$1] } ?? 0
        let found = start + Double(best) * half
        return found >= bar - lag - 0.5 ? found - bar : found
    }

    private func beatFeatures(_ at: Double) -> [Double] {
        let half = step / 2
        var out: [Double] = []
        out.reserveCapacity(294)
        for k in -8...8 { out += sound.mean(at + Double(k) * half, at + Double(k + 1) * half) }
        for k in -2...2 { out += sound.hit(at: at + Double(k) * half) }
        for beats in [4.0, 16, 32] {
            let gap = zip(sound.mean(at, at + beats * step), sound.mean(at - beats * step, at)).map { $0 - $1 }
            out += gap
            out += gap.map(abs)
        }
        for beats in [1.0, 2, 4] { for k in [-2, -1, -0.5, 0, 0.5, 1, 2] { out += sound.turn(at + k * step, reach: beats * step) } }
        return out
    }

    // MARK: The parts

    /// What the networks think of each bar.
    struct Bars {
        /// The chance of each part: intro, middle, breakdown, main part, outro.
        var kinds: [[Double]]
        /// The chance that another part starts here, and that a phrase starts here.
        var change: [Double], phrase: [Double]
        var count: Int { kinds.count }

        /// The first bar of the eight-bar line that most phrases follow.
        var line: Int {
            let marks = zip(change, phrase).map { a, b in [a, b].reduce(0) { $0 + min(5, max(-5, SongParts.odds($1))) } }
            func mean(_ first: Int) -> Double { let on = stride(from: first, to: count, by: 8).map { marks[$0] }; return on.reduce(0, +) / Double(max(1, on.count)) }
            return (0..<min(8, count)).max { mean($0) < mean($1) } ?? 0
        }
    }

    /// `first` is the first beat of the first bar.
    func bars(from first: Double) -> Bars {
        let bar = 4 * step, count = max(0, Int((Double(sound.count) - first - 4) / bar))
        guard count > 16 else { return Bars(kinds: [], change: [], phrase: []) }
        let at = (0..<count).map { first + Double($0) * bar }, all = SongSound.bands
        let fours = at.map { sound.mean($0, $0 + 4 * bar) }
        let full = (0..<all).map { band in fours.map { $0[band] }.sorted()[Int(Double(count) * 0.9)] }

        // How much the eight bars from here sound like eight bars elsewhere: a main part comes back, a break rarely does.
        let long = at.map { sound.mean($0, $0 + 8 * bar) }
        let notes = at.map { sound.notes($0, $0 + 8 * bar) }
        func alike(_ i: Int) -> [Double] {
            var most = [-9.0, -9, -9]
            for j in 0..<count where abs(i - j) >= 8 {
                var same = 0.0, gap = 0.0
                for n in 0..<12 { same += notes[i][n] * notes[j][n] }
                for n in 12..<24 { same += notes[i][n] * notes[j][n] * 0.49 }
                for b in 0..<all { let d = long[i][b] - long[j][b]; gap += d * d }
                let value = same - gap / Double(all)
                if value > most[0] { most = [value, most[0], most[1]] } else if value > most[1] { most = [most[0], value, most[1]] } else if value > most[2] { most[2] = value }
            }
            return [most[0], most[2]]
        }
        let stretches: [(Double, Double)] = [(-16, -8), (-8, -4), (-4, -2), (-2, -1), (-1, 0), (0, 1), (1, 2), (2, 4), (4, 8), (8, 16)]
        var found = Bars(kinds: [], change: [], phrase: [])
        for i in 0..<count {
            var row: [Double] = []
            row.reserveCapacity(132)
            for (a, b) in stretches { row += zip(sound.mean(at[i] + a * bar, at[i] + b * bar), full).map { $0 - $1 } }
            for (a, b) in [(-4.0, 0.0), (0, 1), (0, 4), (4, 8)] { let hit = sound.hit(at[i] + a * bar, at[i] + b * bar); row += [hit[1], hit[4], hit[7]] }
            for beats in [4.0, 16, 32] { row += sound.turn(at[i], reach: beats * step) }
            row += alike(i)
            row += Self.place(i, of: count, near: 64)
            for value in sound.usual { row.append(value / 3) }
            for value in sound.spread { row.append(value / 3) }
            let input = net.partScale.apply(row.map { min(9, max(-9, $0)) })
            let kind = net.kind.run(input), most = kind.max() ?? 0, powers = kind.map { exp($0 - most) }, sum = powers.reduce(0, +)
            found.kinds.append(powers.map { $0 / sum })
            found.change.append(Self.chance(net.change.run(input)[0]))
            found.phrase.append(Self.chance(net.phrase.run(input)[0]))
        }
        return found
    }

    // MARK: The cues

    /// The best places for cues, as bars. The main part, the breakdown after it and the main part that comes back are
    /// chosen together, so one doubtful place does not pull the others along.
    func cues(_ bars: Bars, from first: Double) -> [(kind: CuePlace.Kind, bar: Int)] {
        let count = bars.count
        guard count > 16 else { return [] }
        let bar = 4 * step, at = (0..<count).map { first + Double($0) * bar }
        let heard = at.firstIndex { sound.loudness(max(0, $0), max(0, $0) + bar) > 0.12 } ?? 0
        let steps = levelSteps(at, bar: bar)
        // A song that is as loud all the way has no drop and no breakdown.
        guard steps.range > 0.3 else { return [(.start, heard)] }
        let marks = cueFeatures(bars, steps).map { row -> [CuePlace.Kind: Double] in
            let input = net.cueScale.apply(row)
            return net.cues.mapValues { $0.run(input)[0] }
        }

        // What the ear expects of a drop: the full bass is there, the song is as loud as it gets, and it is a clear step up.
        let up = (0..<count).map { i -> Double in
            let thin = min(2, max(0, (-0.35 - steps.bass[i]) * 2.5)), soft = min(2, max(0, (0.75 - steps.after[i]) * 3))
            return 2 * (min(1, max(-0.5, steps.rise[i] * 1.5)) - thin - soft)
        }
        let down = (0..<count).map { i -> Double in
            let busy = min(1.5, max(0, (steps.after[i] - 0.75) * 3))
            return min(1, max(-0.5, steps.fall[i] * 1.5)) - busy
        }
        let drops = (0..<count).map { marks[$0][.drop]! + up[$0] }, returns = (0..<count).map { marks[$0][.secondDrop]! + up[$0] + 0.5 }
        let breaks = (0..<count).map { marks[$0][.breakdown]! + down[$0] + 1 }
        /// The best place at least four bars after `bar`. Parts are usually 8, 16 or 32 bars long, and rarely an odd number.
        func after(_ bar: Int, _ value: [Double]) -> (bar: Int, value: Double)? {
            var best: (bar: Int, value: Double)?
            for i in (bar + 4)..<max(bar + 4, count) {
                let sum = value[i] + 0.3 * Self.lengths[(i - bar) % 8]
                if sum > best?.value ?? -.infinity { best = (i, sum) }
            }
            return best
        }
        let next = (0..<count).map { i in i < count - 4 ? after(i, returns).flatMap { $0.value > 0 ? $0 : nil } : nil }
        let breakValues = (0..<count).map { breaks[$0] + (next[$0]?.value ?? 0) }
        var best: (drop: Int, stop: Int?, value: Double)?
        for i in 4..<(count - 4) {
            let stop = after(i, breakValues).flatMap { $0.value > 0 ? $0 : nil }
            let value = drops[i] + (stop?.value ?? 0) + 0.25 * log(Self.dropShares[i * 10 / count])
            if value > best?.value ?? -.infinity { best = (i, stop?.bar, value) }
        }
        guard let best else { return [(.start, heard)] }

        var found: [(kind: CuePlace.Kind, bar: Int)] = []
        let build = (max(1, best.drop - 16)..<(best.drop - 1)).max { a, b in
            func value(_ i: Int) -> Double { marks[i][.buildUp]! + 0.3 * log(Self.buildLengths[best.drop - i]) }
            return value(a) < value(b)
        }
        if let build { found.append((.buildUp, build)) }
        found.append((.drop, best.drop))
        if let stop = best.stop {
            found.append((.breakdown, stop))
            if let again = next[stop] { found.append((.secondDrop, again.bar)) }
        }
        let last = found.map(\.bar).max() ?? 0, from = max(last + 4, Int(Double(count) * 0.45))
        if from < count - 3 {
            func value(_ i: Int) -> Double { marks[i][.mixOut]! + 0.25 * Self.lengths[(i - last) % 8] + 0.6 * log(Self.endLengths[min(40, count - i)]) }
            if let out = (from..<(count - 3)).max(by: { value($0) < value($1) }) { found.append((.mixOut, out)) }
        }
        return [(.start, heard < found.map(\.bar).min() ?? count ? heard : 0)] + found
    }

    /// How well a part fits that is 0, 1, 2 … bars longer than a whole number of eight bars.
    private static let lengths = [1.5, -1.1, -1, -1.1, 0.3, -1.1, -1, -1.1]
    /// How many of 100 songs have their first drop in each tenth of the song.
    private static let dropShares = [27.0, 31, 19, 10, 5, 3, 2, 2, 1, 1]
    /// How many of 100 songs have a last phrase of this many bars before the drop, and an end of this many bars.
    private static let buildLengths = [1.0, 1, 4, 4, 21, 4, 3, 4, 30, 1.5, 3, 1.5, 4, 1, 1, 1, 12]
    private static let endLengths = [0.2, 0.2, 0.2, 0.2, 5, 8, 7, 8, 16, 14, 10, 7, 4, 2.5, 2.5, 2.5, 3] + [Double](repeating: 1.2, count: 24)

    /// How the song gets louder or quieter at each bar, and where it stands between its quiet and its loud parts.
    private struct LevelSteps {
        var rise: [Double], fall: [Double], after: [Double], before: [Double], bass: [Double], bassBefore: [Double], jump: [Double]
        var range: Double
    }

    private func levelSteps(_ at: [Double], bar: Double) -> LevelSteps {
        func loud(_ a: Double, _ b: Double) -> Double { let m = sound.plain(a, b); return m[0] * 1.5 + m[1] + m[2] }
        let after = at.map { loud($0, $0 + 4 * bar) }, before = at.map { loud($0 - 4 * bar, $0) }
        let jump = at.indices.map { after[$0] - before[$0] + max(0, 0.7 * (loud(at[$0], at[$0] + bar) - loud(at[$0] - bar, at[$0]))) }
        let bass = at.map { sound.plain($0, $0 + 4 * bar)[0] }, bassBefore = at.map { sound.plain($0 - 4 * bar, $0)[0] }
        let most = max(jump.max() ?? 0, 0.5), least = max(-(jump.min() ?? 0), 0.5), full = Self.part(bass.sorted(), 0.9)
        func scaled(_ values: [Double]) -> [Double] {
            let sorted = values.sorted(), low = Self.part(sorted, 0.1), high = Self.part(sorted, 0.9)
            return values.map { ($0 - low) / (high - low + 0.3) }
        }
        let sorted = after.sorted()
        return LevelSteps(rise: jump.map { $0 / most }, fall: jump.map { -$0 / least }, after: scaled(after), before: scaled(before),
                          bass: bass.map { $0 - full }, bassBefore: bassBefore.map { $0 - full }, jump: jump,
                          range: Self.part(sorted, 0.95) - Self.part(sorted, 0.05))
    }

    /// What the last networks see of each bar: the chances around it and the steps in level around it.
    private func cueFeatures(_ bars: Bars, _ steps: LevelSteps) -> [[Double]] {
        let count = bars.count, main = bars.kinds.map { $0[3] }, calm = bars.kinds.map { $0[2] }
        func near(_ values: [Double], _ i: Int, _ by: Int) -> Double { values[min(count - 1, max(0, i + by))] }
        let changes = bars.change.map(Self.odds), phrases = bars.phrase.map(Self.odds), logs = bars.change.map { max(-5, log($0 + 1e-3)) }
        func line(_ every: Int) -> [Double] {
            let means = (0..<every).map { first -> Double in let on = stride(from: first, to: count, by: every).map { logs[$0] }; return on.reduce(0, +) / Double(on.count) }
            let most = means.max() ?? 0
            return means.map { $0 - most }
        }
        let eights = line(8), fours = line(4)
        var mostMain = 0.0, sumMain = 0.0, mostRise = 0.0
        var restRise = steps.rise
        for i in stride(from: count - 2, through: 0, by: -1) { restRise[i] = max(restRise[i], restRise[i + 1]) }
        return (0..<count).map { i in
            var row = bars.kinds[i]
            row += [-8, -4, -2, -1, 1, 2, 4, 7, 12].map { near(main, i, $0) }
            row += [-4, -1, 2, 6].map { near(calm, i, $0) }
            for values in [changes, phrases] {
                row += (-2...2).map { near(values, i, $0) }
                row.append(values[i] - ((-3...3).map { near(values, i, $0) }.max() ?? 0))
            }
            row += [eights[i % 8], fours[i % 4], mostMain, min(sumMain, 32) / 16]
            mostMain = max(mostMain, main[i]); sumMain += main[i]
            row.append(sumMain / Double(i + 1))
            row += [steps.rise[i], steps.fall[i], steps.after[i], steps.before[i], steps.bass[i], steps.bassBefore[i], steps.jump[i]]
            row += [-4, -2, -1, 1, 2, 4].map { near(steps.rise, i, $0) }
            row += [mostRise, restRise[i]]
            mostRise = i == 0 ? steps.rise[i] : max(mostRise, steps.rise[i])
            row += Self.place(i, of: count, near: 48)
            return row
        }
    }

    // MARK: Small sums

    /// Where a bar is in the song: the share, the bars from the start and to the end, and how long the song is.
    private static func place(_ bar: Int, of count: Int, near: Int) -> [Double] {
        let start = Double(min(bar, near)) / Double(near), end = Double(min(count - bar, near)) / Double(near)
        return [Double(bar) / Double(count), start, end, Double(count) / 128]
    }
    static func odds(_ chance: Double) -> Double { log(chance + 1e-3) - log(1 - chance + 1e-3) }
    static func chance(_ odds: Double) -> Double { 1 / (1 + exp(-odds)) }
    /// The value below which this part of the sorted values lies.
    static func part(_ sorted: [Double], _ part: Double) -> Double {
        guard let last = sorted.last else { return 0 }
        let at = part * Double(sorted.count - 1), i = Int(at)
        return i + 1 < sorted.count ? sorted[i] + (sorted[i + 1] - sorted[i]) * (at - Double(i)) : last
    }
}

/// The networks of `SongParts`: one layer in the middle each, small enough to run in a moment.
struct Networks: Sendable {
    struct Net: Sendable {
        var inputs: Int, middle: Int, outputs: Int
        var first: [Float], firstOffset: [Float], second: [Float], secondOffset: [Float]

        func run(_ input: [Double]) -> [Double] {
            let input = input.map(Float.init)
            var out = secondOffset
            for m in 0..<middle {
                var sum = firstOffset[m]
                for i in 0..<inputs { sum += first[m * inputs + i] * input[i] }
                guard sum > 0 else { continue }
                for o in 0..<outputs { out[o] += second[o * middle + m] * sum }
            }
            return out.map(Double.init)
        }
    }
    /// Brings every input to the same scale.
    struct Scale: Sendable {
        var middle: [Float], factor: [Float]
        func apply(_ row: [Double]) -> [Double] { row.indices.map { min(6, max(-6, (row[$0] - Double(middle[$0])) * Double(factor[$0]))) } }
    }

    var first: Net, rank: [Double], partScale: Scale, kind: Net, change: Net, phrase: Net, cueScale: Scale, cues: [CuePlace.Kind: Net]

    static let shared = Networks(SongParts.learned)
    static let size = 27_446

    init(_ text: String) {
        let data = Data(base64Encoded: text) ?? Data()
        precondition(data.count == Self.size * 2, "the learned numbers are not complete")
        var at = 0
        func take(_ count: Int) -> [Float] {
            defer { at += count }
            return (at..<at + count).map { Float(Float16(bitPattern: UInt16(data[$0 * 2]) | UInt16(data[$0 * 2 + 1]) << 8)) }
        }
        func net(_ inputs: Int, _ middle: Int, _ outputs: Int) -> Net {
            Net(inputs: inputs, middle: middle, outputs: outputs, first: take(inputs * middle), firstOffset: take(middle), second: take(middle * outputs), secondOffset: take(outputs))
        }
        first = net(294, 32, 1)
        rank = take(21).map(Double.init)
        partScale = Scale(middle: take(132), factor: take(132))
        kind = net(132, 32, 5); change = net(132, 24, 1); phrase = net(132, 24, 1)
        cueScale = Scale(middle: take(54), factor: take(54))
        cues = [:]
        for kind in [CuePlace.Kind.drop, .breakdown, .secondDrop, .mixOut, .buildUp] { cues[kind] = net(54, 24, 1) }
    }
}
