import Foundation

/// Finds a track's tempo and key from its sound. Input is mono audio at `sampleRate`.
/// Everything here runs on this Mac and needs nothing but the samples.
public enum AudioAnalysis {
    /// The rate the Converter is asked to decode to.
    public static let sampleRate = 22_050.0

    public struct Result: Equatable, Sendable {
        public var bpm: Double?
        public var key: CamelotKey?
        /// 0 to 1: how likely the key is to match rekordbox. Under `unsure`, check it by ear.
        public var keyConfidence: Double
        /// 1 (calm) to 10 (peak time), or nil when the audio is too short or silent.
        public var energy: Int?
        /// What Segue would have answered before it measured tempo against rekordbox. It tells an old automatic
        /// tempo from one that came from somewhere else.
        public var earlierBPM: Double?
        /// Where hot cues could go. Nil when nobody looked, as in a recorded set. Empty when the song has no clear places.
        public var places: [CuePlace]?
        /// The waveform for lists. Nil when only a part of the song was heard.
        public var wave: Data?

        public init(bpm: Double? = nil, key: CamelotKey? = nil, keyConfidence: Double = 0, energy: Int? = nil, earlierBPM: Double? = nil,
                    places: [CuePlace]? = nil) {
            self.bpm = bpm
            self.key = key
            self.keyConfidence = keyConfidence
            self.energy = energy
            self.earlierBPM = earlierBPM
            self.places = places
        }
    }

    /// Shorter than this and a file is a one-shot sample, not a track.
    public static let minimumSeconds = 5.0

    /// A key this unsure is more likely wrong than right.
    public static let unsure = 0.45

    /// `samples` is the whole song, or the middle twelve minutes of a longer one.
    public static func analyse(_ samples: [Float]) -> Result {
        guard Double(samples.count) / sampleRate >= minimumSeconds else { return Result() }
        // The middle two minutes say enough about the tempo and the energy. The key needs the whole song.
        let part = middle(samples, seconds: 120)
        let onsets = Tempo.onsets(normalize(part))
        let tempo = Tempo.estimate(onsets)
        let key = KeyFinder.estimate(samples)
        return Result(bpm: tempo, key: key?.key, keyConfidence: key?.confidence ?? 0,
                      energy: Energy.estimate(part, bpm: tempo), earlierBPM: Tempo.earlier(onsets.all))
    }

    /// The same sound at `sampleRate`, so a beat is found at the same place whatever the rate of the file is.
    public static func resample(_ samples: [Float], from rate: Double) -> [Float] {
        guard abs(rate - sampleRate) > 1, rate > 0, samples.count > 1 else { return samples }
        let step = rate / sampleRate
        return (0..<Int(Double(samples.count - 1) / step)).map { i in
            let place = Double(i) * step, k = Int(place), part = Float(place - Double(k))
            return samples[k] * (1 - part) + samples[k + 1] * part
        }
    }

    static func middle(_ samples: [Float], seconds: Double) -> [Float] {
        let length = Int(seconds * sampleRate)
        guard samples.count > length + Int(30 * sampleRate) else { return Array(samples.prefix(length)) }
        let start = (samples.count - length) / 2
        return Array(samples[start..<start + length])
    }

    /// Scales the audio to a steady level so quiet and loud files behave alike.
    static func normalize(_ samples: [Float]) -> [Float] {
        var sum: Float = 0
        for s in samples { sum += s * s }
        let rms = (sum / Float(max(samples.count, 1))).squareRoot()
        guard rms > 1e-6 else { return samples }
        let gain = 0.1 / rms
        return samples.map { $0 * gain }
    }
}

/// A plain radix-2 Fourier transform. Slower than a tuned library but exact, and easy to test.
final class FFT {
    let size: Int
    private let rev: [Int]
    private let cosTable: [Float]
    private let sinTable: [Float]

    init(size: Int) {
        precondition(size > 1 && size & (size - 1) == 0, "size must be a power of two")
        self.size = size
        let bits = size.trailingZeroBitCount
        var reversed = [Int](repeating: 0, count: size)
        for i in 0..<size {
            var x = i, r = 0
            for _ in 0..<bits { r = (r << 1) | (x & 1); x >>= 1 }
            reversed[i] = r
        }
        rev = reversed
        cosTable = (0..<size / 2).map { Float(cos(2 * Double.pi * Double($0) / Double(size))) }
        sinTable = (0..<size / 2).map { Float(-sin(2 * Double.pi * Double($0) / Double(size))) }
    }

    /// In place. `re` and `im` hold `size` values each.
    func transform(re: inout [Float], im: inout [Float]) {
        let n = size
        re.withUnsafeMutableBufferPointer { re in
            im.withUnsafeMutableBufferPointer { im in
                for i in 0..<n {
                    let j = rev[i]
                    if j > i { swap(&re[i], &re[j]); swap(&im[i], &im[j]) }
                }
                var length = 2
                while length <= n {
                    let half = length / 2
                    let step = n / length
                    var start = 0
                    while start < n {
                        var k = 0
                        for j in start..<start + half {
                            let wr = cosTable[k], wi = sinTable[k]
                            let xr = re[j + half] * wr - im[j + half] * wi
                            let xi = re[j + half] * wi + im[j + half] * wr
                            re[j + half] = re[j] - xr
                            im[j + half] = im[j] - xi
                            re[j] += xr
                            im[j] += xi
                            k += step
                        }
                        start += length
                    }
                    length <<= 1
                }
            }
        }
    }

    static func hann(_ n: Int) -> [Float] {
        (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n))) }
    }
}

enum Tempo {
    static let window = 1024
    static let hop = 256
    static let lowest = 70.0
    static let highest = 180.0
    /// Dance music sits around here. It decides between a tempo and its double or half.
    static let centre = 130.0
    static let spread = 0.9

    /// The start of new sounds over time: in the low and middle part of the spectrum, and in the kick and bass alone.
    struct Onsets {
        var all: [Double]
        var low: [Double]
    }

    static func estimate(_ samples: [Float]) -> Double? { estimate(onsets(samples)) }

    /// Beats per minute, to two decimals, or nil when the audio has no steady beat.
    ///
    /// Picked by checking 2,018 songs against rekordbox: 93 in 100 give the same tempo (within 0.1), and 96 in 100
    /// the same or its exact double or half. The earlier way gave 84 and 89.
    static func estimate(_ onsets: Onsets) -> Double? {
        let all = onsets.all
        guard all.count > 200, let low = Rhythm(onsets.low), let whole = Rhythm(all) else { return nil }
        let fps = AudioAnalysis.sampleRate / Double(hop)
        let acf = autocorrelation(smooth(all), maxLag: Int(60 / lowest * fps * 4) + 8)
        guard acf[0] > 0 else { return nil }

        // First pass: which tempo. The sound repeats after one to four beats, and the kick keeps the time.
        let steps = Int((highest - lowest) * 10) + 1
        let scores = (0..<steps).map { step in
            let bpm = lowest + Double(step) / 10
            var score = 0.0
            for beats in 1...4 { score += value(acf, at: 60 / bpm * fps * Double(beats)) / acf[0] }
            for part in [0.5, 1, 2, 4] { score += low.peak(at: bpm / 60 * part) }
            return score
        }
        let floor = scores.min() ?? 0
        var best: (bpm: Double, score: Double) = (0, 0)
        for (step, score) in scores.enumerated() {
            let bpm = lowest + Double(step) / 10
            let octaves = log2(bpm / centre) / spread
            let weighted = (score - floor) * exp(-0.5 * octaves * octaves)
            if weighted > best.score { best = (bpm, weighted) }
        }
        guard best.score > 0 else { return nil }

        // Second pass: exactly how fast. The beat is counted over the whole piece, so a small error shows.
        var fine = (bpm: best.bpm, score: -Double.infinity)
        for step in -150...150 {
            let bpm = best.bpm + Double(step) / 100
            var score = 0.0
            for part in [1.0, 2, 4] { score += whole.strength(at: bpm / 60 * part) }
            if score > fine.score { fine = (bpm, score) }
        }
        return rounded(fine.bpm, within: 0.1)
    }

    /// What Segue answered before. It tells an old automatic tempo from one that came with the file.
    static func earlier(_ envelope: [Double]) -> Double? {
        guard envelope.count > 200 else { return nil }
        let fps = AudioAnalysis.sampleRate / Double(hop)
        let acf = autocorrelation(envelope, maxLag: Int(60 / lowest * fps * 8) + 8)
        guard acf[0] > 0 else { return nil }
        var best: (bpm: Double, score: Double) = (0, -.infinity)
        var bpm = lowest
        while bpm <= highest {
            let lag = 60 / bpm * fps
            var score = 0.0
            for k in 1...4 { score += value(acf, at: lag * Double(k)) / Double(k).squareRoot() }
            let octaves = log2(bpm / 124) / 0.7
            score *= exp(-0.5 * octaves * octaves)
            if score > best.score { best = (bpm, score) }
            bpm += 0.1
        }
        guard best.score > 0 else { return nil }
        var fine = (bpm: best.bpm, score: -Double.infinity)
        var candidate = best.bpm - 0.4
        while candidate <= best.bpm + 0.4 {
            let lag = 60 / candidate * fps
            var score = 0.0
            for k in 1...8 { score += value(acf, at: lag * Double(k)) / Double(k) }
            if score > fine.score { fine = (candidate, score) }
            candidate += 0.01
        }
        return rounded(fine.bpm, within: 0.25)
    }

    /// Two decimals. A tempo this close to a whole number is one: most dance tracks are made at one.
    private static func rounded(_ bpm: Double, within limit: Double) -> Double {
        let result = (bpm * 100).rounded() / 100
        return abs(result - result.rounded()) < limit ? result.rounded() : result
    }

    /// The value between two steps of a list.
    private static func value(_ list: [Double], at place: Double) -> Double {
        let i = Int(place)
        guard i >= 0, i + 1 < list.count else { return 0 }
        let f = place - Double(i)
        return list[i] * (1 - f) + list[i + 1] * f
    }

    /// Softens the envelope a little, so a beat that falls between two steps counts as much as one on a step.
    private static func smooth(_ x: [Double]) -> [Double] {
        let radius = 6
        var kernel = (-radius...radius).map { exp(-0.5 * pow(Double($0) / 1.5, 2)) }
        let sum = kernel.reduce(0, +)
        kernel = kernel.map { $0 / sum }
        return x.indices.map { i in
            var total = 0.0
            for (k, weight) in kernel.enumerated() { total += weight * x[min(max(i + k - radius, 0), x.count - 1)] }
            return total
        }
    }

    /// How strongly the sound pulses at each speed, over the whole piece.
    private struct Rhythm {
        private let strengths: [Double]
        private let peaks: [Double]
        private let binsPerHertz: Double

        init?(_ envelope: [Double]) {
            let n = envelope.count
            guard n > 200 else { return nil }
            var size = 1
            while size < n * 8 { size <<= 1 }
            let mean = envelope.reduce(0, +) / Double(n)
            var re = [Float](repeating: 0, count: size), im = re
            for i in 0..<n {
                re[i] = Float((envelope[i] - mean) * (0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(n - 1))))
            }
            FFT(size: size).transform(re: &re, im: &im)
            var found = (0...size / 2).map { Double((re[$0] * re[$0] + im[$0] * im[$0]).squareRoot()) }
            let level = (found.reduce(0) { $0 + $1 * $1 } / Double(found.count)).squareRoot() * 10
            guard level > 0 else { return nil }
            found = found.map { $0 / level }
            strengths = found
            // The highest value close by: the first pass moves in steps too coarse to hit every peak.
            peaks = found.indices.map { found[max(0, $0 - 4)...min(found.count - 1, $0 + 4)].max() ?? 0 }
            binsPerHertz = Double(size) / (AudioAnalysis.sampleRate / Double(hop))
        }

        func strength(at hertz: Double) -> Double { Tempo.value(strengths, at: hertz * binsPerHertz) }
        func peak(at hertz: Double) -> Double { Tempo.value(peaks, at: hertz * binsPerHertz) }
    }

    /// How much new sound starts in each step: the rise in the low and middle part of the spectrum.
    static func onsets(_ samples: [Float]) -> Onsets {
        let fft = FFT(size: window)
        let hann = FFT.hann(window)
        let binWidth = AudioAnalysis.sampleRate / Double(window)
        let highBin = Int(5_000 / binWidth)
        // Kick and bass: up to about 170 Hz.
        let lowBin = Int(170 / binWidth) + 1
        var re = [Float](repeating: 0, count: window)
        var im = [Float](repeating: 0, count: window)
        var previous = [Float](repeating: 0, count: highBin)
        var flux: [Double] = [], lowFlux: [Double] = []
        var start = 0
        while start + window <= samples.count {
            for i in 0..<window { re[i] = samples[start + i] * hann[i]; im[i] = 0 }
            fft.transform(re: &re, im: &im)
            var rise: Float = 0, lowRise: Float = 0
            for b in 1..<highBin {
                let level = log1p(0.5 * (re[b] * re[b] + im[b] * im[b]).squareRoot())
                let diff = level - previous[b]
                if diff > 0 {
                    rise += diff
                    if b < lowBin { lowRise += diff }
                }
                previous[b] = level
            }
            flux.append(Double(rise))
            lowFlux.append(Double(lowRise))
            start += hop
        }
        return Onsets(all: beatsOnly(flux), low: beatsOnly(lowFlux))
    }

    /// Takes away the slow average, so only the beats stand out.
    private static func beatsOnly(_ flux: [Double]) -> [Double] {
        let radius = 20
        var cumulative = [Double](repeating: 0, count: flux.count + 1)
        for i in 0..<flux.count { cumulative[i + 1] = cumulative[i] + flux[i] }
        return flux.indices.map { i in
            let lo = max(0, i - radius), hi = min(flux.count, i + radius + 1)
            let mean = (cumulative[hi] - cumulative[lo]) / Double(hi - lo)
            return max(0, flux[i] - mean)
        }
    }

    static func autocorrelation(_ x: [Double], maxLag: Int) -> [Double] {
        let n = x.count
        var out = [Double](repeating: 0, count: maxLag + 2)
        x.withUnsafeBufferPointer { p in
            for lag in 0...maxLag where lag < n {
                var sum = 0.0
                for i in 0..<(n - lag) { sum += p[i] * p[i + lag] }
                // Longer lags have fewer pairs; make them comparable.
                out[lag] = sum * Double(n) / Double(n - lag)
            }
        }
        return out
    }
}

/// Finds the key from how much each of the 12 notes sounds, in the bass, the chords, and the melody apart.
enum KeyFinder {
    static let window = 16_384

    /// The lowest and highest note that count, as MIDI numbers: 41 Hz to 2.6 kHz.
    static let lowestNote = 28
    static let highestNote = 100
    /// Where the parts begin: bass, low chords, high chords, melody.
    private static let parts = [28, 48, 64, 80]

    // How much each note speaks for a key, starting from the key's own note, one line for each part.
    // Learned from 2,016 songs with rekordbox's keys. On songs left out of the learning, 78 in 100 get rekordbox's
    // key and 92 in 100 a key that mixes with it. The earlier way, with textbook weights, gave 73 and 91.
    static let major: [[Double]] = [
        [0.54, 0.11, -0.38, 0.04, -0.02, 0.10, 0.00, 0.04, 0.09, -0.19, -0.13, -0.21],
        [1.00, -0.42, 0.20, -0.88, 0.75, -0.06, -0.47, 0.71, -0.32, -0.04, -0.44, -0.04],
        [1.12, -0.32, -0.19, -0.52, 0.90, -0.15, -0.16, 0.62, -0.40, -0.39, -0.40, -0.11],
        [0.64, -0.45, 0.20, -0.48, 0.61, -0.05, -0.30, 0.58, -0.26, 0.02, -0.50, 0.00],
    ]
    static let minor: [[Double]] = [
        [0.66, -0.02, -0.41, 0.25, 0.05, -0.40, 0.29, 0.07, -0.16, -0.39, -0.03, 0.08],
        [1.09, -0.63, 0.02, 0.18, -0.09, -0.14, -0.41, 0.81, -0.17, -0.44, -0.01, -0.21],
        [1.06, -0.72, 0.18, 0.64, -0.51, -0.24, -0.06, 0.84, -0.31, -0.70, -0.13, -0.06],
        [0.69, -0.28, -0.04, 0.40, -0.22, 0.06, -0.31, 0.45, 0.07, -0.31, 0.15, -0.65],
    ]
    /// Dance music is mostly minor.
    static let minorLean = 2.2

    private static let minorNames = ["Cm", "Dbm", "Dm", "Ebm", "Em", "Fm", "F#m", "Gm", "Abm", "Am", "Bbm", "Bm"]
    private static let majorNames = ["C", "Db", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

    /// The most likely key, and how likely it is.
    static func estimate(_ samples: [Float]) -> (key: CamelotKey, confidence: Double)? {
        guard let notes = noteStrengths(samples) else { return nil }
        let chroma = parts.indices.map { part -> [Double] in
            let end = part + 1 < parts.count ? parts[part + 1] : highestNote + 1
            var twelve = [Double](repeating: 0, count: 12)
            for note in parts[part]..<end { twelve[note % 12] += notes[note - lowestNote] }
            return level(twelve)
        }
        var scores: [(name: String, score: Double)] = []
        for tonic in 0..<12 {
            scores.append((majorNames[tonic], match(chroma, major, tonic)))
            scores.append((minorNames[tonic], match(chroma, minor, tonic) + minorLean))
        }
        guard let best = scores.max(by: { $0.score < $1.score }), let key = CamelotKey(best.name) else { return nil }
        let total = scores.reduce(0) { $0 + exp($1.score - best.score) }
        // 1 is kept for a key that a person or the file gave.
        return (key, min(0.99, 1 / total))
    }

    /// Mean 0 and spread 1, so a loud bass does not outweigh the chords.
    private static func level(_ values: [Double]) -> [Double] {
        let mean = values.reduce(0, +) / Double(values.count)
        let spread = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot() + 1e-9
        return values.map { ($0 - mean) / spread }
    }

    private static func match(_ chroma: [[Double]], _ weights: [[Double]], _ tonic: Int) -> Double {
        var sum = 0.0
        for part in chroma.indices {
            for step in 0..<12 { sum += chroma[part][(tonic + step) % 12] * weights[part][step] }
        }
        return sum
    }

    /// The strength of every note over the whole song. Each moment counts the same, loud or quiet.
    static func noteStrengths(_ samples: [Float]) -> [Double]? {
        let count = highestNote - lowestNote + 1
        let fft = FFT(size: window), hann = FFT.hann(window)
        let binWidth = AudioAnalysis.sampleRate / Double(window)
        // Which note each frequency belongs to. Close to a note's centre it counts fully, between two notes a third.
        var bins: [(bin: Int, note: Int, weight: Float)] = []
        for bin in 1...window / 2 {
            let third = Int(((69 + 12 * log2(Double(bin) * binWidth / 440) - Double(lowestNote)) * 3).rounded()) + 1
            guard third >= 0, third < count * 3 else { continue }
            bins.append((bin, third / 3, third % 3 == 1 ? 1 : 1.0 / 3))
        }
        var re = [Float](repeating: 0, count: window), im = re
        var total = [Double](repeating: 0, count: count)
        var moments = 0
        var start = 0
        while start + window <= samples.count {
            for i in 0..<window { re[i] = samples[start + i] * hann[i]; im[i] = 0 }
            fft.transform(re: &re, im: &im)
            var now = [Float](repeating: 0, count: count)
            for (bin, note, weight) in bins { now[note] += (re[bin] * re[bin] + im[bin] * im[bin]).squareRoot() * weight }
            let sum = now.reduce(0, +)
            if sum > 1e-3 {
                for note in 0..<count { total[note] += Double(now[note] / sum) }
                moments += 1
            }
            start += window / 2
        }
        return moments > 0 ? total.map { $0 / Double(moments) } : nil
    }
}
