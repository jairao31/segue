import Foundation
import SwiftData
import SegueKit
import AppKit

/// Short integration run on disposable music and an empty test store.
enum StudioCheck {
    static func runIfRequested(_ model: AppModel) {
        let env = ProcessInfo.processInfo.environment
        guard env["SEGUE_STUDIO_CHECK"] == "1", StubTools.requested,
              Store.url.path.hasPrefix("/tmp/"), env["APP_SEED"] == "1" else { return }
        Task {
            var passed = true
            func check(_ ok: Bool, _ label: String) {
                print(ok ? "PASS" : "FAIL", label)
                if !ok { passed = false }
            }
            guard let a = model.tracks.first(where: { $0.title == "Midnight Drive" }),
                  let b = model.tracks.first(where: { $0.title == "Glass Rooms" }) else { exit(1) }
            model.coach(a,b)
            check(model.sidebar == .practice && model.practicePair?.1 == b.uuid, "Coach keeps deck order")
            do {
                try model.player.load(a, at: 45, autoPlay: false)
                for _ in 0..<120 where model.player.wave == nil { try await Task.sleep(for: .milliseconds(50)) }
                check(model.player.time == 45 && (model.player.wave?.peak ?? 0) > 0, "Waveform and seek")
                model.player.close()
                let log = PracticeLog(a: a.uuid, b: b.uuid, title: "Pair", drill: "Bass swap", note: "Repeat", rating: 2, seconds: 10)
                try model.journal.add(log)
                check(Journal().revisit.contains(b.uuid), "Read saved practice rating")
            } catch { check(false, error.localizedDescription) }
            let set = model.createSet(named: "Smoke")
            model.add([a,b], to: set)
            let here = Store.url.deletingLastPathComponent()
            check(model.writePlaylist(for: set, to: here.appending(path: "Demo.m3u8")), "Playable set export")
            model.removeFromCrate(a)
            check(model.track(a.uuid) != nil && model.problem != nil, "Preserve a track used in a set")
            model.problem = nil
            let original = b.path
            b.path = here.appending(path: "missing.wav").path
            check(!model.validate(set), "Flag a missing file")
            b.path = original
            model.problem = nil
            model.asksAboutDuplicates = false
            model.queueLinks(MusicLinks.batch("https://youtu.be/newtrack01 https://youtu.be/newtrack02"), name: "Practice import")
            for _ in 0..<150 {
                if model.tracks.filter({ $0.collection == "Practice import" }).count == 2 { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            check(model.tracks.filter { $0.collection == "Practice import" }.count == 2, "Two stub downloads reach their collection")
            print(passed ? "STUDIO PASS" : "STUDIO FAIL")
            fflush(stdout)
            exit(passed ? 0 : 1)
        }
    }
}
