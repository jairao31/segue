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
}
