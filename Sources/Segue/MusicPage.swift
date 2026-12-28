import AppKit
import SwiftData
import SegueKit

/// A song's page on YouTube Music, in the browser. The person is signed in there, so a playlist is one click away.
extension AppModel {
    func openInYouTubeMusic(_ song: FoundSong) { openPage(song.musicLink) }

    /// The page the song came from. For a song that came from somewhere else, a search for it.
    func openInYouTubeMusic(_ track: Track) { openPage(musicPage(of: track)) }

    /// The song in the player.
    func openPlayingInYouTubeMusic() {
        if let song = songPreview.song { openInYouTubeMusic(song) } else if let track = player.id.flatMap(track) { openInYouTubeMusic(track) }
    }

    func musicPage(of track: Track) -> URL {
        let path = track.path
        let download = try? context.fetch(FetchDescriptor<Download>(predicate: #Predicate { $0.filePath == path })).first
        let video = [track.source, download?.urlString].lazy.compactMap { $0.flatMap(LinkParser.parse)?.videoID }.first
        return MusicSearch.page(video: video, search: SuggestionSeed(title: track.title, artist: track.artist, videoID: nil).query)
    }

    private func openPage(_ page: URL) {
        // The page starts to play at once, and two songs must not sound together.
        if songPreview.state == .playing || songPreview.state == .loading { songPreview.toggle() }
        if player.playing { player.toggle() }
        openLink(page)
    }
}
