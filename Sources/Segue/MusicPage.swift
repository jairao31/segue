import AppKit
import SegueKit

/// A song's page on YouTube Music, in the browser. The person is signed in there, so a playlist is one click away.
/// Only for songs in Get Music: they are saved to a playlist when they are found, as the user asked.
extension AppModel {
    func openInYouTubeMusic(_ song: FoundSong) {
        // The page starts to play at once, and two songs must not sound together.
        if songPreview.state == .playing || songPreview.state == .loading { songPreview.toggle() }
        if player.playing { player.toggle() }
        openLink(song.musicLink)
    }
}
