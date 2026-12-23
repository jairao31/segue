import Foundation

/// How hard a track pushes, from 1 (calm) to 10 (peak time).
/// It weighs how loud, how busy, how bright, and how fast the music is.
/// There is no agreed scale for this, so treat it as a way to sort a library, not as a fact.
public enum Energy {
    struct Features: Equatable {
        /// Loudness in decibels below full scale.
        var loudness: Double
        /// New sound per step after levelling the volume: drums and stabs raise it.
        var activity: Double
        /// The part of the sound above 2.5 kHz: hats, claps, and noise raise it.
        var brightness: Double
    }

    static func features(_ samples: [Float]) -> Features? {
        let window = 1024, hop = 2048
        guard samples.count > window * 8 else { return nil }
        var sum: Double = 0
        for s in samples { sum += Double(s * s) }
        let rms = (sum / Double(samples.count)).squareRoot()
        guard rms > 1e-5 else { return nil }

        let fft = FFT(size: window), hann = FFT.hann(window)
        let split = Int(2_500 / (AudioAnalysis.sampleRate / Double(window)))
        let gain = Float(0.1 / rms)
        var re = [Float](repeating: 0, count: window), im = re
        var before = [Float](repeating: 0, count: window / 2)
        var rise: Double = 0, bright: Double = 0, frames = 0
        var start = 256
        while start + window <= samples.count {
            // Two looks 256 samples apart catch a hit without reading every step.
            for (pass, offset) in [start - 256, start].enumerated() {
                for i in 0..<window { re[i] = samples[offset + i] * hann[i] * gain; im[i] = 0 }
                fft.transform(re: &re, im: &im)
                var low: Float = 0, high: Float = 0
                for b in 1..<window / 2 {
                    let size = (re[b] * re[b] + im[b] * im[b]).squareRoot()
                    if pass == 0 { before[b] = log1p(size); continue }
                    if b < split { low += size } else { high += size }
                    rise += Double(max(0, log1p(size) - before[b]))
                }
                if pass == 1, low + high > 0 { bright += Double(high / (low + high)) }
            }
            frames += 1
            start += hop
        }
        guard frames > 0 else { return nil }
        return Features(loudness: 20 * log10(rms), activity: rise / Double(frames), brightness: bright / Double(frames))
    }

    static func estimate(_ samples: [Float], bpm: Double?) -> Int? {
        features(samples).map { score($0, bpm: bpm) }
    }

    /// The middle and spread of each value come from a sample of a real library, so scores use the whole scale.
    static func score(_ f: Features, bpm: Double?) -> Int {
        func place(_ value: Double, middle: Double, spread: Double) -> Double { min(2.5, max(-2.5, (value - middle) / spread)) }
        let z = 0.4 * place(f.loudness, middle: -8.5, spread: 2.7)
            + 0.3 * place(f.activity, middle: 25, spread: 7)
            + 0.15 * place(f.brightness, middle: 0.28, spread: 0.09)
            + 0.15 * place(bpm ?? 122, middle: 122, spread: 15)
        return min(10, max(1, Int((5.5 + z * 3.2).rounded())))
    }
}
