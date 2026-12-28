import AppKit
import SegueKit

/// A song's page on YouTube Music, in the browser. The person is signed in there, so a playlist is one click away.
extension AppModel {
    func openInYouTubeMusic(_ song: FoundSong) {
        // The page starts to play at once, and two songs must not sound together.
        if songPreview.state == .playing || songPreview.state == .loading { songPreview.toggle() }
        if player.playing { player.toggle() }
        openLink(song.musicLink)
    }
}
