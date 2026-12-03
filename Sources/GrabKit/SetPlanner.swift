import Foundation

/// A track as the set planner sees it.
public struct SetItem: Hashable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let key: CamelotKey?
    public let bpm: Double?
    public let durationSeconds: Int
    public let path: String

    public init(id: String, title: String, artist: String = "", key: CamelotKey? = nil, bpm: Double? = nil,
                durationSeconds: Int = 0, path: String = "") {
        self.id = id; self.title = title; self.artist = artist; self.key = key
        self.bpm = bpm; self.durationSeconds = durationSeconds; self.path = path
    }
}

/// How one track follows another in a set.
public struct SetJoin: Equatable, Sendable {
    public enum Level: Int, Sendable { case smooth, bold, risky }

    public let level: Level
    public let move: MixMove?
    public let bpmDifference: Double?
    public let tempoPercent: Double?
    /// One line a beginner can read.
    public let note: String
}

public enum SetPlanner {
    /// Judges the join from `a` to `b`: a safe key move and a comfortable tempo gap is smooth.
    public static func join(from a: SetItem, to b: SetItem) -> SetJoin {
        let difference: Double? = (a.bpm != nil && b.bpm != nil) ? b.bpm! - a.bpm! : nil
        let percent = TempoMatch.percent(from: a.bpm, to: b.bpm)
        let farTempo = (percent ?? 0) > TempoMatch.comfortablePercent
        guard let ka = a.key, let kb = b.key else {
            return SetJoin(level: .risky, move: nil, bpmDifference: difference, tempoPercent: percent,
                           note: "A key is missing, so the join cannot be checked.")
        }
        guard let move = MixMove.between(ka, kb) else {
            return SetJoin(level: .risky, move: nil, bpmDifference: difference, tempoPercent: percent,
                           note: "\(ka.code) to \(kb.code) does not fit on the wheel. Expect a clash.")
        }
        if farTempo {
            return SetJoin(level: .risky, move: move, bpmDifference: difference, tempoPercent: percent,
                           note: "Tempos are \(Int((percent ?? 0).rounded()))% apart: hard to beatmatch.")
        }
        if !move.isCompatible {
            return SetJoin(level: .bold, move: move, bpmDifference: difference, tempoPercent: percent,
                           note: "\(move.title): \(move.reason).")
        }
        return SetJoin(level: .smooth, move: move, bpmDifference: difference, tempoPercent: percent,
                       note: "\(ka.code) to \(kb.code): \(move.reason).")
    }

    /// One join per track after the first.
    public static func joins(of items: [SetItem]) -> [SetJoin] {
        zip(items, items.dropFirst()).map { join(from: $0, to: $1) }
    }

    public static func riskyCount(_ items: [SetItem]) -> Int { joins(of: items).filter { $0.level == .risky }.count }

    public static func totalSeconds(_ items: [SetItem]) -> Int { items.reduce(0) { $0 + $1.durationSeconds } }

    // MARK: Order

    /// How awkward it is to play `b` after `a`. Lower is better.
    static func cost(_ a: SetItem, _ b: SetItem) -> Double {
        var cost: Double
        switch join(from: a, to: b).level {
        case .smooth:
            switch MixMove.between(a.key!, b.key!)! {
            case .sameKey: cost = 0
            default: cost = 1
            }
        case .bold: cost = 4
        case .risky: cost = 12
        }
        if let pa = a.bpm, let pb = b.bpm {
            cost += abs(pb - pa) * 0.3
            // A set that gently climbs feels better than one that falls.
            if pb < pa { cost += (pa - pb) * 0.3 }
        } else {
            cost += 3
        }
        return cost
    }

    /// An order that starts at the slowest track and keeps every join as smooth as it can.
    public static func suggestedOrder(_ items: [SetItem]) -> [SetItem] {
        guard items.count > 2 else { return items.sorted { ($0.bpm ?? .infinity) < ($1.bpm ?? .infinity) } }
        var remaining = items.sorted { ($0.bpm ?? .infinity) < ($1.bpm ?? .infinity) }
        var order = [remaining.removeFirst()]
        while !remaining.isEmpty {
            let last = order[order.count - 1]
            let next = remaining.indices.min { cost(last, remaining[$0]) < cost(last, remaining[$1]) }!
            order.append(remaining.remove(at: next))
        }
        // Improve it: reverse any stretch that makes the whole set smoother.
        func total(_ list: [SetItem]) -> Double { zip(list, list.dropFirst()).reduce(0) { $0 + cost($1.0, $1.1) } }
        var improved = true
        var rounds = 0
        while improved && rounds < 20 {
            improved = false
            rounds += 1
            for i in 1..<order.count - 1 {
                for j in (i + 1)..<order.count {
                    var candidate = order
                    candidate[i...j].reverse()
                    if total(candidate) + 0.001 < total(order) { order = candidate; improved = true }
                }
            }
        }
        return order
    }

    // MARK: Export

    /// An extended M3U playlist: a file rekordbox can load from its file browser.
    public static func m3u(_ items: [SetItem]) -> String {
        var lines = ["#EXTM3U"]
        for item in items where !item.path.isEmpty {
            let name = item.artist.isEmpty ? item.title : "\(item.artist) - \(item.title)"
            lines.append("#EXTINF:\(max(item.durationSeconds, 0)),\(name)")
            lines.append(item.path)
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
