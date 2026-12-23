import Foundation

/// Decides when a pair of tracks is worth playing again, from how the last attempts went.
/// A hard pair comes back the next day. Each good attempt doubles the wait.
public enum PracticeMemory {
    public struct Due: Identifiable, Equatable, Sendable {
        public let a, b: UUID
        public let title: String
        /// 1 (too hard) to 4 (nailed it), from the latest attempt.
        public let rating: Int
        public let attempts: Int
        public let date: Date
        public var id: String { a.uuidString + b.uuidString }
    }

    public struct Week: Identifiable, Equatable, Sendable {
        public let start: Date
        /// Attempts rated Good or Nailed it.
        public let good: Int
        public let rough: Int
        public var id: Date { start }
    }

    public struct Progress: Equatable, Sendable {
        public var attemptsThisWeek = 0
        public var minutesThisWeek = 0
        /// Days in a row with practice, up to today or yesterday.
        public var streak = 0
        /// Good attempts out of a hundred, over the last 20.
        public var goodPercent: Int?
        public var weeks: [Week] = []
    }

    static let day = 86_400.0

    /// Days until a pair is due again. `streak` counts the good attempts in a row, latest first.
    static func wait(rating: Int, streak: Int) -> Double {
        switch rating {
        case ...1: 1
        case 2: 2
        case 3: min(90, 4 * pow(2, Double(max(0, streak - 1))))
        default: min(90, 10 * pow(2, Double(max(0, streak - 1))))
        }
    }

    /// Every pair with the date it should come back, the most overdue first.
    public static func schedule(_ entries: [PracticeLog]) -> [Due] {
        let byPair = Dictionary(grouping: entries) { $0.a.uuidString + $0.b.uuidString }
        return byPair.values.compactMap { logs in
            let logs = logs.sorted { $0.date > $1.date }
            guard let last = logs.first else { return nil }
            let streak = logs.prefix { $0.rating >= 3 }.count
            return Due(a: last.a, b: last.b, title: last.title, rating: last.rating, attempts: logs.count,
                       date: last.date.addingTimeInterval(wait(rating: last.rating, streak: streak) * day))
        }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    public static func due(_ entries: [PracticeLog], now: Date = .now) -> [Due] {
        schedule(entries).filter { $0.date <= now }
    }

    public static func progress(_ entries: [PracticeLog], now: Date = .now, calendar: Calendar = .current, weeks: Int = 8) -> Progress {
        var result = Progress()
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return result }
        let recent = entries.filter { $0.date >= thisWeek }
        result.attemptsThisWeek = recent.count
        result.minutesThisWeek = recent.reduce(0) { $0 + $1.seconds } / 60
        let last = entries.sorted { $0.date > $1.date }.prefix(20)
        if !last.isEmpty { result.goodPercent = last.filter { $0.rating >= 3 }.count * 100 / last.count }

        let days = Set(entries.map { calendar.startOfDay(for: $0.date) })
        var cursor = calendar.startOfDay(for: now)
        if !days.contains(cursor) { cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor }
        while days.contains(cursor) {
            result.streak += 1
            guard let before = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = before
        }

        result.weeks = (0..<weeks).reversed().compactMap { back in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { return nil }
            let logs = entries.filter { $0.date >= start && $0.date < end }
            let good = logs.filter { $0.rating >= 3 }.count
            return Week(start: start, good: good, rough: logs.count - good)
        }
        return result
    }
}
