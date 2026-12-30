import Foundation

/// A song's waveform in very few numbers, for a list with thousands of songs. The analysis makes it, so no list has to read the files.
public enum SmallWave {
    /// How many parts the song is cut into.
    public static let parts = 120

    /// The lows, mids and highs of each part, from 0 to 255. Nil for too little sound.
    public static func make(_ samples: [Float], rate: Double) -> Data? {
        guard samples.count >= parts * 10 else { return nil }
        var splitter = BandSplitter(rate: rate), power = [SIMD3<Double>](repeating: .zero, count: parts)
        splitter.add(samples, to: &power) { $0 * parts / samples.count }
        let levels = power.map { ($0 / Double(samples.count / parts)).squareRoot() }
        guard let top = levels.map({ $0.max() }).max(), top > 0 else { return nil }
        return Data(levels.flatMap { level -> [UInt8] in
            // The parts of a song differ little in level, so the difference is drawn larger, as in the big waveforms.
            let highest = level.max(), shown = highest > 0 ? level * (pow(highest / top, 1.4) / highest) : .zero
            return (0..<3).map { UInt8((shown[$0] * 255).rounded()) }
        })
    }

    /// The bands of a stretch of the song. `from` and `to` go from 0 to 1.
    public static func bands(_ data: Data, from: Double, to: Double) -> SIMD3<Double> {
        guard data.count == parts * 3 else { return .zero }
        let first = min(parts - 1, max(0, Int(from * Double(parts)))), last = min(parts, max(first + 1, Int((to * Double(parts)).rounded())))
        var sum = SIMD3<Double>.zero
        for part in first..<last { for band in 0..<3 { sum[band] += Double(data[data.startIndex + part * 3 + band]) } }
        return sum / Double(last - first) / 255
    }
}
