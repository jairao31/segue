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

/// The pair on the Practice page, and the light it gives. A song that plays on any other page is on its own.
@Observable final class Decks {
    fileprivate(set) var a: DeckSong?
    fileprivate(set) var b: DeckSong?
    @ObservationIgnored fileprivate var lastPlayed: UUID?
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
    /// Two songs in the player only on the Practice page, and only while no song from outside the pair plays.
    var playerShowsPair: Bool {
        sidebar == .practice && decks.a != nil && decks.b != nil && (player.id == nil || decks.side(of: player.id) != nil)
    }

    /// Works out what is on the decks and what lights the window. Runs when a song starts, the pair or the page changes, or a track is edited.
    func refreshDecks() {
        let pair = practicePair.flatMap { ids in track(ids.0).flatMap { a in track(ids.1).map { (a, $0) } } }
        let first = pair.map { DeckSong($0.0) }, second = pair.map { DeckSong($0.1) }
        let isNew = [decks.a?.id, decks.b?.id] != [first?.id, second?.id] || (player.id != nil && player.id != decks.lastPlayed)
        decks.lastPlayed = player.id
        let isOnItsOwn = player.track != nil && !(sidebar == .practice && [first?.id, second?.id].contains(player.id))
        // The color first, so whatever draws the new songs already has it.
        if isOnItsOwn, let song = player.track { ThemeStore.shared.setDecks(song.key, nil) }
        else if pair != nil { ThemeStore.shared.setDecks(first?.key, second?.key) }
        // Nothing is on the decks yet: Studio's next pair lights the room.
        else if let due = duePairs.first { ThemeStore.shared.setDecks(track(due.a)?.key, track(due.b)?.key) }
        else { ThemeStore.shared.setDecks(nil, nil) }
        if decks.a != first { decks.a = first }
        if decks.b != second { decks.b = second }
        if isNew { decks.isHidden = false }
        if sidebar == .practice { readWaves() }
    }

    /// One after the other, and only for the songs that are still on the decks.
    private func readWaves() {
        let ids = [decks.a?.id, decks.b?.id].compactMap { $0 }
        decks.waves = decks.waves.filter { ids.contains($0.key) }
        decks.reading?.cancel()
        guard ids.contains(where: { decks.waves[$0] == nil }) else { return }
        decks.reading = Task {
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
