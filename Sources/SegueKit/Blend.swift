/// Two songs on one line of time: A plays, B comes in where A lets go. Every second of both songs is on it.
public struct Blend: Equatable, Sendable {
    public enum Side: Sendable { case a, b }

    public let aLength: Double
    public let bLength: Double
    /// The moment in A where B comes in.
    public let start: Double
    /// The moment in B that lands there.
    public let into: Double
    /// How long both play together.
    public let length: Double

    /// `out` and `into` come from the songs' structure. Without them, B starts at the end of A, from its beginning.
    public init(aLength: Double, bLength: Double, out: Double?, into: Double?, length: Double) {
        self.aLength = max(1, aLength)
        self.bLength = max(1, bLength)
        let overlap = min(max(4, length), min(self.aLength, self.bLength) / 2)
        self.length = overlap
        let start = min(max(0, out ?? self.aLength - overlap), self.aLength)
        self.start = start
        // B cannot begin before A does.
        self.into = min(max(0, into ?? 0), min(self.bLength / 2, start))
    }

    /// Where B's first second sits, counted from A's first second.
    public var offset: Double { start - into }
    public var total: Double { max(aLength, offset + bLength) }

    /// From 0 to 1 along the line.
    public func position(_ side: Side, at time: Double) -> Double {
        min(1, max(0, (side == .a ? time : time + offset) / total))
    }

    /// The moment of a song at a place on the line, or nil where the song is silent.
    public func time(_ side: Side, at position: Double) -> Double? {
        let time = position * total - (side == .a ? 0 : offset)
        return time >= 0 && time <= (side == .a ? aLength : bLength) ? time : nil
    }

    /// The song under the pointer: A above the line, B below, and the only one there is where just one plays.
    public func hit(position: Double, upper: Bool) -> (side: Side, time: Double)? {
        let first: Side = upper ? .a : .b, other: Side = upper ? .b : .a
        if let time = time(first, at: position) { return (first, time) }
        return time(other, at: position).map { (other, $0) }
    }

    /// How present a song is: full on its own, handing over during the blend, and faint on the other side of it.
    public func level(_ side: Side, at position: Double) -> Double {
        let gone = min(1, max(0, (position * total - start) / length))
        return 0.25 + 0.75 * (side == .a ? 1 - gone : gone)
    }

    /// The part of the line to show up close, with the blend in it.
    public var closeUp: ClosedRange<Double> {
        let low = max(0, start - length * 1.5)
        return low / total...max(low + 1, min(total, start + length * 2.5)) / total
    }
}
