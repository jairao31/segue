import AppKit
import SegueKit

/// The Crate's list, as the last look at it showed it: with its search, filters, folder and order.
/// It is not observed, so a new list draws nothing again.
final class CrateList { var tracks: [Track] = [] }

extension AppModel {
    /// Starts a song and remembers when.
    func start(_ track: Track, at seconds: Double = 0) throws {
        try player.load(track, at: seconds)
        // A changed track makes the whole Crate load again, which stops the app for half a second.
        // So while the Crate is open, the time waits until its page closes or something else is saved.
        played[track.uuid] = .now
        if sidebar != .crate { notePlayed() }
    }

    /// A song that was started on the Crate page ended: the one below it plays. The end of the list is the end.
    func playNext() {
        guard playsNext, followsCrate, sidebar != .practice, let ended = player.track else { return }
        // A song that left the Crate can still be in the list. Asking it for anything would crash.
        let list = crateList.tracks.filter { $0.modelContext != nil }
        let next = PlayOrder.after(ended.persistentModelID, in: list.map(\.persistentModelID))
        // A missing or broken file is skipped.
        for track in list[next.indices] where track.fileExists {
            guard (try? start(track)) != nil else { continue }
            if crateFocus == ended.uuid { crateFocus = track.uuid }
            // The selection goes along, unless the person is looking at another song.
            guard crateSelection == ended.uuid else { return }
            let wasInView = list.firstIndex { $0 === ended }.map { NSApp.pageTable?.shows(row: $0) == true } ?? false
            crateSelection = track.uuid
            if sidebar == .crate, wasInView { crateReveal = track.uuid }
            return
        }
    }
}
