import Foundation

/// Tells the beat from the off-beat, and finds the first beat of the bar.
/// The spacing of the beats alone cannot do that: a hi-hat or a bass between the beats is just as steady as the kick.
/// The weights were learned from the beats rekordbox found in 961 songs. In songs left out of the learning, the beat was
/// right in 91% of them (83% before) and the first beat of the bar in 75% (60% before).
enum BarFinder {
    /// The places tried: every quarter of a beat in one bar.
    static let places = 16

    /// `levels` are the lows, mids and highs of each step, `phase` is a place where the hits line up, `step` is one beat.
    /// Returns where a first beat of a bar is, from `phase` to one bar later. Nil for a song that is too short.
    static func firstBeat(_ levels: [[Double]], phase: Double, step: Double) -> Double? {
        let count = levels.count, bars = Int((Double(count) - phase) / (4 * step)) - 1
        guard bars >= 4, phase >= 0, step > 8 else { return nil }
        var sums = [SIMD3<Double>.zero], rises = [SIMD3<Double>.zero]
        sums.reserveCapacity(count + 1); rises.reserveCapacity(count)
        let level = levels.map { SIMD3($0[0], $0[1], $0[2]) }
        for i in 0..<count {
            sums.append(sums[i] + level[i])
            if i > 0 { rises.append(pointwiseMax(level[i] - level[i - 1], .zero)) }
        }
        func mean(_ a: Int, _ b: Int) -> SIMD3<Double> { (sums[b] - sums[a]) / Double(max(1, b - a)) }

        // What happens on average at each place of the bar: how much sound comes in, and how loud it is there.
        let part = Int(step / 4) + 1
        var hits = [SIMD3<Double>](repeating: .zero, count: places), loud = hits
        for place in 0..<places {
            for bar in 0..<bars {
                let i = min(max(Int(phase + (Double(bar * 4) + Double(place) / 4) * step), 1), count - 4)
                hits[place] += pointwiseMax(rises[i - 1], pointwiseMax(rises[i], rises[i + 1]))
                loud[place] += mean(i, min(i + part, count))
            }
        }
        let average = mean(0, count)
        let spread = level.reduce(SIMD3<Double>.zero) { $0 + ($1 - average) * ($1 - average) } / Double(count)
        let usualHit = hits.reduce(.zero, +) / Double(places), usualLoud = loud.reduce(.zero, +) / Double(places)
        for place in 0..<places {
            hits[place] = hits[place] / (usualHit + 1e-9)
            loud[place] = (loud[place] - usualLoud) / Double(bars) / (spread.squareRoot() + 1e-9)
        }

        // How much the music changes at each place, over one bar and over four: parts of a song start with a bar.
        var changes = [[Double]](repeating: [0, 0], count: places)
        let quarters = Int((Double(count) - phase) / step * 4)
        for (kind, reach) in [Int(4 * step), Int(16 * step)].enumerated() {
            for quarter in 0..<quarters {
                let i = Int(phase + Double(quarter) * step / 4)
                guard i * 4 >= reach, (count - i) * 4 >= reach else { continue }
                let gap = mean(max(0, i - reach), i) - mean(i, min(count, i + reach))
                let size = abs(gap.x) + abs(gap.y) + abs(gap.z)
                changes[quarter % places][kind] += size * size
            }
            let usual = changes.reduce(0) { $0 + $1[kind] } / Double(places)
            for place in 0..<places { changes[place][kind] /= usual + 1e-9 }
        }

        func score(_ first: Int) -> Double {
            var sum = changes[first][0] * weights[96] + changes[first][1] * weights[97]
            for k in 0..<places {
                let place = (first + k) % places
                for band in 0..<3 { sum += hits[place][band] * weights[k * 6 + band] + loud[place][band] * weights[k * 6 + 3 + band] }
            }
            return sum
        }
        let best = (0..<places).max { score($0) < score($1) } ?? 0
        return phase + Double(best) / 4 * step
    }

    /// For each quarter beat after the first beat: the hits and the loudness of the lows, mids and highs. Then the two changes.
    private static let weights: [Double] = [
        0.361, 0.531, -0.0376, 0.936, 0.225, -0.632,
        -0.0116, -0.294, -0.435, 0.558, -0.383, -0.316,
        -0.0182, -0.387, -0.351, -0.339, -0.128, -0.119,
        -0.02, -0.163, 0.0258, 0.17, 0.565, -0.333,
        0.0349, 0.0741, 0.112, 0.121, 0.125, 0.424,
        -0.00768, 0.0442, -0.269, -0.0874, -0.657, -0.358,
        0.0995, -0.259, 0.197, 0.279, -0.167, -0.111,
        0.0115, -0.0243, -0.142, 0.00966, 0.846, 0.0848,
        -0.056, 0.489, 0.323, 0.342, -0.404, -0.252,
        -0.213, 0.0222, 0.039, -0.628, -0.16, 0.0134,
        -0.0171, -0.164, 0.102, -0.351, -0.0197, 0.345,
        -0.0371, 0.174, -0.0131, -0.309, 0.459, 0.062,
        0.0276, 0.12, 0.392, -0.124, -0.106, 0.868,
        -0.187, -0.00543, 0.0346, -0.484, -0.313, -0.0309,
        0.00637, -0.0147, 0.189, -0.183, -0.185, 0.416,
        0.0272, -0.143, -0.169, 0.0894, 0.302, -0.0614,
        4.12, 1.77,
    ]
}
