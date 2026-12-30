import Foundation
import AVFoundation
import Accelerate
import SwiftData
import SegueKit

/// Sample data for snapshots: APP_SEED=1 with APP_STORE in /tmp fills an empty
/// store with downloads in every state a person can reach, and a link ready to download.
/// Seed only what a person can create in the app, or the snapshots show features no one can use.
@MainActor
enum SeedData {
    static func insertIfRequested(into model: AppModel) {
        guard ProcessInfo.processInfo.environment["APP_SEED"] == "1" else { return }
        guard Store.isOverridden else {
            print("APP_SEED ignored: APP_STORE must be a file in /tmp")
            return
        }
        let context = model.container.mainContext
        guard ((try? context.fetchCount(FetchDescriptor<Download>())) ?? 0) == 0,
              ((try? context.fetchCount(FetchDescriptor<Track>())) ?? 0) == 0 else { return }

        // Real files, so "Show in Finder" is enabled for the done rows.
        let folder = Store.url.deletingLastPathComponent().appendingPathComponent("audio-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A short path, because the Watched Folders sheet shows it.
        let music = Store.url.deletingLastPathComponent().appending(path: "Segue-sample/DJ Music")
        try? FileManager.default.removeItem(at: music)
        func file(_ name: String, bytes: Int) -> String {
            let url = folder.appending(path: name)
            try? Data(count: bytes).write(to: url)
            return url.path
        }

        @discardableResult
        func make(_ title: String, _ state: DownloadState, minutesAgo: Double,
                  progress: Double = 0, status: String = "", error: String = "", path: String = "", size: Int64 = 0,
                  finished: Bool = false) -> Download {
            let download = Download(
                url: URL(string: "https://www.youtube.com/watch?v=aqz-KE-bpKQ")!, title: title, thumbnail: nil,
                durationSeconds: 384, options: DownloadOptions(audioFormat: .mp3High)
            )
            download.state = state
            download.progress = progress
            download.statusLine = status
            download.errorMessage = error
            download.filePath = path
            download.fileSize = size
            download.createdAt = Date.now.addingTimeInterval(-minutesAgo * 60)
            if finished { download.finishedAt = Date.now.addingTimeInterval(-minutesAgo * 60 + 30) }
            context.insert(download)
            return download
        }

        let showQueue = ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil
        if showQueue {
            make("Nova Lane - Neon Harbour (Extended Mix)", .downloading, minutesAgo: 1,
                 progress: 0.42, status: "2.4 MB/s · 4 s left")
            make("Pier 9 - Salt and Signal", .converting, minutesAgo: 2, progress: 1)
            // Finished since launch, so it shows on Home.
            make("Cassia Rowe - Northbound", .done, minutesAgo: 4, progress: 1,
                 path: file("Cassia Rowe - Northbound.mp3", bytes: 14_800_000), size: 14_800_000).finishedAt = .now
            make("The Long Name Orchestra - Driving After Midnight With the Windows Down and the Radio Up All the Way to the Coast", .failed,
                 minutesAgo: 6, error: "This song is private.")
            make("Odd Hours - Second Floor", .cancelled, minutesAgo: 8)
            make("Tala Wren - Slow Orbit", .interrupted, minutesAgo: 10)
            // A playlist in progress: two done, one failed, one running, two waiting.
            let batch = UUID().uuidString
            let items: [(String, DownloadState, Double)] = [
                ("Salt and Signal", .done, 1), ("First Light", .done, 1), ("Slow Orbit", .failed, 0.3),
                ("Paper Lantern", .downloading, 0.5), ("Copper Sky", .queued, 0), ("Last Train Dub", .queued, 0),
            ]
            for (index, item) in items.enumerated() {
                let download = make(item.0, item.1, minutesAgo: 12 - Double(index) * 0.1, progress: item.2,
                                    status: item.1 == .downloading ? "2.1 MB/s · 3 s left" : "",
                                    error: item.1 == .failed ? "This song is unavailable." : "")
                download.batchID = batch
                download.batchTitle = "Late Night House"
                download.batchPosition = index
                if item.1 == .done { download.finishedAt = .now }
            }
        }
        // Tracks for the Crate: names are made up, keys and tempos are the kind a house set has.
        let sampleTracks: [(String, String, String, String, Double, Int)] = [
            ("Midnight Drive", "Nova Lane", "Tech House", "Am", 126, 372), ("Glass Rooms", "Nova Lane", "Tech House", "Em", 127, 330),
            ("Low Tide", "Pier 9", "Deep House", "Dm", 124, 401), ("Paper Planes", "The Hollows", "House", "Am", 128, 359),
            ("Static", "Pier 9", "Techno", "Fm", 132, 412), ("Sunday Light", "Mara Quill", "Melodic House", "Bbm", 122, 388),
            ("Ocean Floor", "Mara Quill", "Deep House", "Bm", 125, 350), ("Neon Alley", "Kite & Co", "Tech House", "C", 126, 296),
            ("Backseat", "Kite & Co", "House", "Em", 126, 341), ("Warehouse 12", "The Hollows", "Techno", "Abm", 135, 445),
            ("Slow Burn", "Nova Lane", "Deep House", "Gm", 120, 367), ("Afterglow", "Mara Quill", "Melodic House", "F#m", 123, 402),
            ("Untitled 4", "Unknown", "", "", 0, 280),
            // What a download folder looks like: a junk-filled name, a copy of a track, a track with no genre.
            ("03_Nova_Lane_-_Midnight_Drive_[FREE DL]_320kbps", "", "", "Am", 126, 372),
            ("Pier 9 - Static (Promo)", "", "Techno", "Fm", 132, 412),
            ("Marble Steps", "Mara Quill", "", "Dm", 124, 365),
        ]
        let roots = [110.0, 82.41, 73.42, 110, 87.31, 116.54, 123.47, 130.81, 82.41, 103.83, 98, 92.50, 110]
        // SEGUE_SEED_MUSIC=<folder> uses real files, to look at covers and waveforms.
        let real = ProcessInfo.processInfo.environment["SEGUE_SEED_MUSIC"].map { AppModel.audioFiles(in: URL(fileURLWithPath: $0)) } ?? []
        for (index, item) in sampleTracks.enumerated() {
            // One subfolder for each genre, like a music folder, for the Watched Folders sheet.
            let genreFolder = music.appending(path: item.2.isEmpty ? "Unsorted" : item.2)
            try? FileManager.default.createDirectory(at: genreFolder, withIntermediateDirectories: true)
            let path = index < real.count ? URL(fileURLWithPath: real[index]) : genreFolder.appending(path: item.0 + ".wav")
            if index >= real.count { try? loop(at: path, bpm: item.4 > 0 ? item.4 : 120, root: roots[index % roots.count], variant: index, seconds: item.5) }
            let track = Track(TrackInfo(path: path.path, title: item.0, artist: item.1, genre: item.2,
                                        bpm: item.4 > 0 ? item.4 : nil, key: CamelotKey(item.3), durationSeconds: item.5))
            track.energy = max(1, min(10, Int(item.4) - 119))
            track.favourite = index == 0 || index == 3
            track.addedAt = Date.now.addingTimeInterval(Double(-index))
            // The analysis does this for real songs.
            if let audio = try? AVAudioFile(forReading: path), let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)),
               (try? audio.read(into: buffer)) != nil, let samples = buffer.floatChannelData?[0] {
                track.smallWave = SmallWave.make(Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))), rate: audio.processingFormat.sampleRate)
            }
            context.insert(track)
        }
        // Songs that are in the folder and not in the Crate yet.
        for (name, count) in [("Deep House", 2), ("Practice Loops", 6)] {
            let place = music.appending(path: name)
            try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            for number in 1...count { try? Data(count: 1000).write(to: place.appending(path: "Sample \(number).mp3")) }
        }
        // A finished song that has its track in the Crate.
        if showQueue, let song = (try? context.fetch(FetchDescriptor<Track>()))?.first(where: { $0.title == "Low Tide" }) {
            make("Low Tide", .done, minutesAgo: 3, progress: 1, path: song.path, size: 7_300_000).finishedAt = .now
        }
        try? context.save()
        // A set with one join of each kind.
        let seeded = (try? context.fetch(FetchDescriptor<Track>())) ?? []
        let order = ["Sunday Light", "Low Tide", "Midnight Drive", "Backseat", "Paper Planes", "Static", "Warehouse 12"]
        // Some weeks of practice, with two pairs that are due again.
        func id(_ title: String) -> UUID { seeded.first { $0.title == title }?.uuid ?? UUID() }
        let attempts: [(String, String, Int, Double)] = [
            ("Low Tide", "Afterglow", 1, 1.1), ("Midnight Drive", "Glass Rooms", 3, 0.1), ("Neon Alley", "Backseat", 2, 2.5), ("Midnight Drive", "Paper Planes", 4, 3),
            ("Glass Rooms", "Backseat", 3, 9), ("Low Tide", "Ocean Floor", 2, 10), ("Midnight Drive", "Glass Rooms", 2, 16), ("Static", "Warehouse 12", 1, 23),
            ("Neon Alley", "Glass Rooms", 3, 24), ("Midnight Drive", "Backseat", 2, 31), ("Low Tide", "Ocean Floor", 1, 38),
        ]
        for item in attempts.reversed() where ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil {
            try? model.journal.add(PracticeLog(a: id(item.0), b: id(item.1), title: "\(item.0) → \(item.1)", drill: "Bass swap", note: "", rating: item.2, seconds: 540,
                                               date: .now.addingTimeInterval(-item.3 * 86_400)))
        }
        let warmUp = MixSet(name: "Friday Warm-Up")
        warmUp.trackIDs = order.compactMap { title in seeded.first { $0.title == title }?.uuid.uuidString }
        context.insert(warmUp)
        model.currentSetID = warmUp.uuid
        for (name, titles) in [("Sunset", ["Afterglow", "Ocean Floor", "Low Tide", "Sunday Light"]), ("Peak Hour", ["Static", "Warehouse 12"])] {
            let list = Playlist(name: name)
            list.trackIDs = titles.map(id)
            context.insert(list)
        }
        context.insert(GoodMix(a: id("Low Tide"), b: id("Ocean Floor")))
        context.insert(GoodMix(a: id("Midnight Drive"), b: id("Paper Planes"), note: "Swap the bass on the second drop. Paper Planes 2% down."))
        try? context.save()
        if let first = (try? context.fetch(FetchDescriptor<Track>()))?.first(where: { $0.title == "Midnight Drive" }) {
            model.crateSelection = first.uuid
        }
        guard showQueue else { return }
        // Older downloads do not show on Home.
        make("First Light", .done, minutesAgo: 60 * 26, progress: 1,
             path: file("First Light.mp3", bytes: 9_600_000), size: 9_600_000, finished: true)
        make("Tala Wren - Blue Hour", .done, minutesAgo: 60 * 50, progress: 1,
             path: file("Tala Wren - Blue Hour.mp3", bytes: 4_800_000), size: 4_800_000, finished: true)
        try? context.save()

        if ProcessInfo.processInfo.environment["APP_SEED_PLAYLIST"] == "1" {
            let link = LinkParser.parse("https://www.youtube.com/playlist?list=PLstub123")!
            let titles = ["Salt and Signal", "Cassia Rowe - Northbound", "Pier 9 - Low Tide", "Neon Harbour", "Nova Lane - Glass Rooms (Extended Mix)", "Slow Orbit",
                          "Paper Lantern", "Copper Sky"]
            let entries = titles.enumerated().map { index, title in
                PlaylistEntry(id: "seed\(index)", title: title, url: URL(string: "https://www.youtube.com/watch?v=seedlist00\(index)")!,
                              thumbnail: nil, durationSeconds: index == 2 ? 401 : 300 + index * 97, isAvailable: index != 5)
            }
            model.composer.setLookupForTesting(
                .playlist(link, PlaylistInfo(title: "Late Night House", uploader: "Nova Lane", entries: entries)),
                text: link.url.absoluteString
            )
            model.composer.selection.selectAll()
            model.composer.selection.toggle("seed3")
            return
        }
        let link = LinkParser.parse("https://www.youtube.com/watch?v=aqz-KE-bpKQ")!
        model.composer.setLookupForTesting(
            .loaded(link, MediaPreview(title: "Nova Lane - Neon Harbour (Extended Mix)",
                                       thumbnail: nil, durationSeconds: 384, uploader: "Nova Lane")),
            text: link.url.absoluteString
        )
        for download in (try? context.fetch(FetchDescriptor<Download>())) ?? [] where download.state == .downloading {
            download.statusLine = "2.4 MB/s · 4 s left"
        }
    }
}

extension SeedData {
    /// A quiet original drum and synth pattern, so the preview works offline.
    private static func loop(at url: URL, bpm: Double, root: Double, variant: Int, seconds: Int) throws {
        let rate = 12000.0
        let count = Int((rate * 60 * 8 / bpm).rounded())
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let output = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
        ])
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
        let notes = [1.0,1.5,2,1,1.5,1,2,3]
        let beat = 60 / bpm
        for i in 0..<count {
            let phase = Double(i) * 8 / Double(count)
            let t = phase.truncatingRemainder(dividingBy: 1) * beat
            let kick = sin(2 * .pi * (54 * t + 1.8 * (1 - exp(-45*t)))) * exp(-18*t)
            let note = notes[(Int(phase) + variant) % notes.count] * root
            let bass = sin(2 * .pi * note * t) * exp(-7*t) * min(1,t * 60)
            let off = max(0, t - beat/2)
            let hat = sin(23717 * off) * sin(5123 * off) * exp(-95*off)
            buffer.floatChannelData![0][i] = Float(0.32 * kick + 0.18 * bass + 0.1 * hat)
        }
        let original = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: count))
        var left = seconds * Int(rate)
        var phrase = 0
        while left > 0 {
            // Vary the dynamics every eight beats, with a quiet break every 16 bars.
            let levels: [Float] = [0.5, 0.67, 0.85, 1, 0.94, 0.42, 0.35, 0.65]
            var gain = levels[(phrase + variant) % levels.count]
            vDSP_vsmul(original, 1, &gain, buffer.floatChannelData![0], 1, vDSP_Length(count))
            phrase += 1
            buffer.frameLength = AVAudioFrameCount(min(left, count))
            try output.write(from: buffer)
            left -= count
        }
    }
}
