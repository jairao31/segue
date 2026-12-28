import SwiftUI
import SegueKit

/// More Like This: a page in Get Music with songs that go with one song, instead of with the whole Crate.
extension AppModel {
    func moreLike(_ song: FoundSong) {
        openMoreLike(SuggestionSeed(title: song.title, artist: song.artist, videoID: song.id), cover: song.cover, track: nil)
    }

    func moreLike(_ track: Track) {
        // Back comes to this song again.
        if sidebar == .crate { crateSelection = track.uuid }
        openMoreLike(SuggestionSeed(title: track.title, artist: track.artist, videoID: LinkParser.parse(track.source)?.videoID), cover: nil, track: track.uuid)
    }

    private func openMoreLike(_ seed: SuggestionSeed, cover: URL?, track: UUID?) {
        // A pasted link would keep its own Download button above a list that has nothing to do with it.
        if composer.link != nil { composer.clear() }
        composer.onlyNew = { [weak self] songs in
            guard let self else { return songs }
            await refreshOwned()
            return songs.filter { self.copy(of: $0)?.isSame != true }
        }
        var page = OpenPage(collection: FoundCollection(id: "like-\(seed.query)", title: "More Like “\(seed.title)”", detail: seed.artist, cover: cover))
        page.seed = seed
        page.track = track
        page.cameFrom = sidebar == .home ? nil : sidebar
        fullPlayer.close()
        sidebar = .home
        composer.open(page)
    }

    /// Back: to the page before, or to the page More Like This was asked on.
    func closeMusicPage() {
        let from = composer.pages.last?.cameFrom
        composer.closePage()
        guard let from else { return }
        sidebar = from
        if from == .crate { crateReveal = crateSelection }
    }

    /// What the menu command is about: the selected track, the found song that plays, or the song in the player.
    private enum Target { case track(Track), song(FoundSong) }
    private var likeTarget: Target? {
        if sidebar == .crate, let track = selectedTrack { return .track(track) }
        if let song = songPreview.song { return .song(song) }
        return player.id.flatMap(track).map(Target.track)
    }

    var canFindMoreLikeThis: Bool { likeTarget != nil }

    func moreLikeThis() {
        switch likeTarget {
        case .track(let track): moreLike(track)
        case .song(let song): moreLike(song)
        case nil: break
        }
    }
}

extension Composer {
    /// Fills a More Like This page, without the songs that are here already.
    func loadSongs(like seed: SuggestionSeed) async -> (songs: [FoundSong], problem: String?) {
        switch await Suggestions.radio(for: seed, ask: answer ?? YouTubeMusic.fetch) {
        case .unreachable: return ([], "Unable to reach YouTube Music. Check your internet connection and try again.")
        case .unknown: return ([], "YouTube Music has no songs to go with this one.")
        case .songs(let found):
            let new = await onlyNew?(found) ?? found
            return (new, new.isEmpty ? "You already have every song YouTube Music suggests for this one." : nil)
        }
    }
}
