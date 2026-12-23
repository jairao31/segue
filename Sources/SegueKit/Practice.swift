import Foundation

public enum Transition {
    /// Deck B's signed pitch adjustment to reach deck A, relative to B.
    public static func pitch(_ a: Double?, _ b: Double?) -> Double? {
        guard let a, let b, (1...999).contains(a), (1...999).contains(b) else { return nil }
        return (a / b - 1) * 100
    }

    public static func seconds(beats: Int, bpm: Double?) -> Double? {
        guard let bpm, (1...999).contains(bpm), beats > 0 else { return nil }
        return Double(beats) * 60 / bpm
    }

    public static func plan(_ a: SetItem, _ b: SetItem, bars: Int) -> [String] {
        let join = SetPlanner.join(from: a, to: b)
        guard let pitch = pitch(a.bpm, b.bpm), let tempo = a.bpm else {
            return ["Check both tempos and beat grids in rekordbox before matching by ear."]
        }
        let target = String(format: "Set B to %.2f BPM (%+.2f%%). Listen for drift in your headphones.", tempo, pitch)
        if abs(pitch) > TempoMatch.comfortablePercent {
            return ["Large tempo change. Try a phrase cut instead of stretching B.",
                    "Cue B at its first strong downbeat. Count the final eight bars of A.",
                    "On the next one, stop A and start B at its own tempo."]
        }
        if join.level != .smooth {
            return [target, "Choose a drum break on A. Avoid overlapping melodies until you check the keys by ear.",
                    "Bring B in on the one with its bass down. Swap the bass and take A out within four bars."]
        }
        return [target, "Cue the first clean downbeat of B. Start it on a new phrase of A with B’s LOW turned down.",
                "Raise B over \(bars / 2) bars. On the next one, bring A’s LOW down as you restore B’s bass.",
                "Fade A out over \(bars / 2) bars. Check that B holds the groove on its own."]
    }
}

public enum SetFlow: String, CaseIterable, Sendable {
    case rise = "Build", steady = "Steady", fall = "Cool down"
}

extension SetPlanner {
    /// The overlap cannot consume more than half of either track.
    public static func playingTime(_ items: [SetItem], bars: Int) -> Int {
        var duration = Double(totalSeconds(items))
        for (a, b) in zip(items, items.dropFirst()) {
            let seconds = Transition.seconds(beats: bars * 4, bpm: a.bpm) ?? 0
            duration -= min(seconds, Double(min(a.durationSeconds, b.durationSeconds)) / 2)
        }
        return max(0, Int(duration.rounded()))
    }

    public static func generate(_ items: [SetItem], minutes: Int, bars: Int, flow: SetFlow) -> [SetItem] {
        var pool = items.filter { $0.durationSeconds > 0 && $0.key != nil && $0.bpm != nil }
            .sorted { ($0.bpm ?? 0) < ($1.bpm ?? 0) }
        guard !pool.isEmpty, minutes > 0 else { return [] }
        if flow == .fall { pool.reverse() }
        let first = pool.remove(at: flow == .steady ? pool.count / 2 : 0)
        var result = [first]
        let target = minutes * 60
        var elapsed = first.durationSeconds
        while let last = result.last, elapsed < target, !pool.isEmpty {
            let fraction = min(1, Double(elapsed) / Double(target))
            let goal = (first.bpm ?? 0) + fraction * (flow == .rise ? 10 : flow == .fall ? -10 : 0)
            func score(_ t: SetItem) -> Double {
                let level = join(from: last, to: t).level
                let penalty = level == .smooth ? 0.0 : level == .bold ? 6.0 : 18.0
                let repeatArtist = !t.artist.isEmpty && last.artist == t.artist
                let gap = abs((t.bpm ?? 0) - goal)
                let extra = max(0, elapsed + playingTime([last,t], bars: bars) - last.durationSeconds - target)
                return penalty + gap + (repeatArtist ? 4 : 0) + Double(extra) / 25
            }
            guard let i = pool.indices.min(by: { score(pool[$0]) < score(pool[$1]) }) else { break }
            let next = pool.remove(at: i)
            let end = elapsed + playingTime([last, next], bars: bars) - last.durationSeconds
            guard abs(target - end) < target - elapsed else { continue }
            result.append(next)
            elapsed = end
        }
        return result
    }

    public static func exportIssues(_ items: [SetItem]) -> [String] {
        items.filter { item in
            let path = item.path
            guard !path.isEmpty, path.rangeOfCharacter(from: .newlines) == nil,
                  FileManager.default.isReadableFile(atPath: path),
                  let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, (values.fileSize ?? 0) > 0 else { return true }
            return false
        }.map(\.title)
    }
}

public struct PracticeLog: Codable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let a, b: UUID
    public let title, drill, note: String
    public let rating: Int
    public let seconds: Int
    public init(a: UUID, b: UUID, title: String, drill: String, note: String, rating: Int, seconds: Int, date: Date = .now) {
        id = UUID()
        self.date = date
        self.a = a
        self.b = b
        self.title = title
        self.drill = drill
        self.note = note
        self.rating = rating
        self.seconds = seconds
    }
}

public enum MusicLinks {
    public static func batch(_ text: String) -> [ParsedLink] {
        var seen = Set<URL>()
        return text.split(whereSeparator: \.isWhitespace).compactMap { line in
            guard let parsed = LinkParser.parse(String(line)), parsed.videoID != nil,
                  seen.insert(parsed.url).inserted else { return nil }
            return parsed
        }
    }
}
