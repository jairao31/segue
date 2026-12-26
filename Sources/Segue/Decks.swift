import SwiftData
import SwiftUI
import SegueKit

/// A song on a deck, as plain values: a track that leaves the Crate cannot pull the player down with it.
struct DeckSong: Equatable, Identifiable {
    let id: UUID
    let title: String
    let artist: String
    let path: String
    let key: CamelotKey?
    let isUnsure: Bool
    let bpm: Double?
    let seconds: Double
    let item: SetItem

    init(_ t: Track) {
        id = t.uuid; title = t.title; artist = t.artist; path = t.path; key = t.key; isUnsure = t.keyIsUnsure
        bpm = t.bpmValue; seconds = Double(t.durationSeconds); item = t.setItem
    }
}

/// The two songs the whole app is lit by: the practice pair, or the song that plays and its best match.
@Observable final class Decks {
    fileprivate(set) var a: DeckSong?
    fileprivate(set) var b: DeckSong?
    /// Deck B holds a suggestion from the Mix Finder, not a pair the user chose.
    fileprivate(set) var isMatch = false
    /// The user closed the player. The next song or pair brings it back.
    var isHidden = false
    /// The songs' waveforms, once they are read.
    fileprivate(set) var waves: [UUID: Envelope] = [:]
    @ObservationIgnored fileprivate var reading: Task<Void, Never>?

    func side(of id: UUID?) -> Blend.Side? { id == nil ? nil : id == a?.id ? .a : id == b?.id ? .b : nil }

    /// How the two songs overlap, for 16 bars unless told otherwise.
    var blend: Blend? {
        guard let a, let b else { return nil }
        return Self.blend(a.item, b.item, waves[a.id], waves[b.id], bars: 16)
    }

    static func blend(_ a: SetItem, _ b: SetItem, _ waveA: Envelope?, _ waveB: Envelope?, bars: Int) -> Blend {
        Blend(aLength: Double(a.durationSeconds), bLength: Double(b.durationSeconds), out: waveA?.structure?.mixOut,
              into: waveB?.structure?.mixIn, length: Transition.seconds(beats: bars * 4, bpm: a.bpm) ?? 32)
    }
}

extension AppModel {
    /// Works out what is on the decks. Runs when a song starts, the pair changes, or a track is edited.
    func refreshDecks() {
        let pair = practicePair.flatMap { ids in track(ids.0).flatMap { a in track(ids.1).map { (a, $0) } } }
        let old = [decks.a?.id, decks.b?.id]
        if let song = player.track {
            if let pair, song.uuid == pair.0.uuid || song.uuid == pair.1.uuid {
                put(pair.0, pair.1, isMatch: false)
            } else if decks.isMatch, let a = decks.a, let b = decks.b, song.uuid == a.id || song.uuid == b.id, let first = track(a.id), let second = track(b.id) {
                put(first, second, isMatch: true)
            } else {
                put(song, bestMatch(for: song), isMatch: true)
            }
        } else if let pair {
            put(pair.0, pair.1, isMatch: false)
        } else {
            put(nil, nil, isMatch: false)
            // Nothing is on the decks yet: Studio's next pair lights the room.
            if let due = duePairs.first { ThemeStore.shared.setDecks(track(due.a)?.key, track(due.b)?.key) }
        }
        if old != [decks.a?.id, decks.b?.id] { decks.isHidden = false }
        readWaves()
    }

    private func put(_ a: Track?, _ b: Track?, isMatch: Bool) {
        let first = a.map(DeckSong.init), second = b.map(DeckSong.init)
        // The color first, so whatever draws the new songs already has it.
        ThemeStore.shared.setDecks(first?.key, second?.key)
        if decks.a != first { decks.a = first }
        if decks.b != second { decks.b = second }
        if decks.isMatch != isMatch { decks.isMatch = isMatch }
    }

    /// One after the other, and only for the songs that are still on the decks.
    private func readWaves() {
        let ids = [decks.a?.id, decks.b?.id].compactMap { $0 }
        decks.waves = decks.waves.filter { ids.contains($0.key) }
        decks.reading?.cancel()
        guard ids.contains(where: { decks.waves[$0] == nil }) else { return }
        decks.reading = Task {
            // The song that plays reads its own first. Its match can wait a moment.
            for id in ids where decks.waves[id] == nil {
                guard !Task.isCancelled, let song = track(id) else { return }
                let wave = await waves.envelope(for: song)
                guard !Task.isCancelled else { return }
                decks.waves[id] = wave
            }
        }
    }

    /// A song the user noted as a Good Mix, else the first safe match in the Mix Finder.
    func bestMatch(for song: Track) -> Track? {
        if let mix = goodMixes.first(where: { $0.a == song.uuid || $0.b == song.uuid }),
           let other = track(mix.a == song.uuid ? mix.b : mix.a), other.fileExists { return other }
        guard let key = song.key else { return nil }
        // Only songs with a fitting key and tempo leave the database: reading the whole Crate takes a second.
        let codes = MixFinder.compatibleKeys(of: key).map(\.code)
        let low = (song.bpmValue ?? 0) * 0.94, high = song.bpmValue.map { $0 * 1.06 } ?? 999
        let near = (try? context.fetch(FetchDescriptor<Track>(predicate: #Predicate { codes.contains($0.keyCode) && $0.bpm >= low && $0.bpm <= high }))) ?? []
        for item in suggestions(for: song, in: near, includeAdvanced: false).prefix(12) {
            if let id = UUID(uuidString: item.id), let other = track(id), other.fileExists { return other }
        }
        return nil
    }

    /// Puts a track on one deck. The other deck keeps its song, or gets the best match.
    func load(_ song: Track, on side: DeckSide) {
        let kept = side == .a ? decks.b : decks.a
        let other = kept.flatMap { $0.id == song.uuid ? nil : track($0.id) } ?? bestMatch(for: song)
        guard let other else {
            problem = "Nothing in the Crate mixes with “\(song.title)” yet. Select two tracks and choose Practise together."
            return
        }
        practiceMessage = nil
        practicePair = side == .a ? (song.uuid, other.uuid) : (other.uuid, song.uuid)
        refreshDecks()
    }

    func swapDecks() {
        guard let a = decks.a, let b = decks.b else { return }
        practicePair = (b.id, a.id)
        refreshDecks()
    }

    /// Plays or pauses a deck, from its beginning or from a moment in it.
    func playDeck(_ side: Blend.Side, at seconds: Double? = nil) {
        guard let song = side == .a ? decks.a : decks.b else { return }
        if player.id == song.id {
            if let seconds { player.seek(seconds) } else { player.toggle() }
        } else if let track = track(song.id) {
            preview(track, at: seconds ?? 0)
        }
    }
}
