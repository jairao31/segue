import Foundation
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
        guard ((try? context.fetchCount(FetchDescriptor<Download>())) ?? 0) == 0 else { return }

        // Real files, so "Show in Finder" is enabled for the done rows.
        let folder = URL(fileURLWithPath: "/tmp/Segue-seed-files", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func file(_ name: String, bytes: Int) -> String {
            let url = folder.appending(path: name)
            try? Data(count: bytes).write(to: url)
            return url.path
        }

        @discardableResult
        func make(_ title: String, _ kind: MediaKind, _ state: DownloadState, minutesAgo: Double,
                  progress: Double = 0, status: String = "", error: String = "", path: String = "", size: Int64 = 0,
                  finished: Bool = false) -> Download {
            let download = Download(
                url: URL(string: "https://www.youtube.com/watch?v=aqz-KE-bpKQ")!, title: title, thumbnail: nil,
                durationSeconds: 635, options: DownloadOptions(kind: kind, videoQuality: .p1080, audioFormat: .mp3High)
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

        make("Big Buck Bunny 60fps 4K - Official Blender Foundation Short Film", .video, .downloading, minutesAgo: 1,
             progress: 0.42, status: "12.4 MB/s · 1 min left")
        make("Sintel - Third Open Movie by Blender Foundation", .audio, .converting, minutesAgo: 2, progress: 1)
        // Finished since launch, so it shows on Home.
        make("Tears of Steel", .video, .done, minutesAgo: 4, progress: 1,
             path: file("Tears of Steel.mp4", bytes: 48_000_000), size: 48_000_000).finishedAt = .now
        make("A very long title for a talk about how local-first software changes the way people keep their own files and notes", .audio, .failed,
             minutesAgo: 6, error: "This video is private.")
        make("Elephants Dream", .video, .cancelled, minutesAgo: 8)
        make("Cosmos Laundromat - First Cycle", .video, .interrupted, minutesAgo: 10)
        // A playlist in progress: two done, one failed, one running, two waiting.
        let batch = UUID().uuidString
        let items: [(String, DownloadState, Double)] = [
            ("Sintel", .done, 1), ("Spring", .done, 1), ("Cosmos Laundromat", .failed, 0.3),
            ("Caminandes 1: Llama Drama", .downloading, 0.5), ("Caminandes 2: Gran Dillama", .queued, 0), ("Agent 327: Operation Barbershop", .queued, 0),
        ]
        for (index, item) in items.enumerated() {
            let download = make(item.0, .video, item.1, minutesAgo: 12 - Double(index) * 0.1, progress: item.2,
                                status: item.1 == .downloading ? "9.1 MB/s · 40 s left" : "",
                                error: item.1 == .failed ? "This video is unavailable." : "")
            download.batchID = batch
            download.batchTitle = "Blender Open Movies"
            download.batchPosition = index
            if item.1 == .done { download.finishedAt = .now }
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
        for item in sampleTracks {
            context.insert(Track(TrackInfo(path: "/tmp/Segue-seed-files/\(item.0).mp3", title: item.0, artist: item.1, genre: item.2,
                                           bpm: item.4 > 0 ? item.4 : nil, key: CamelotKey(item.3), durationSeconds: item.5)))
        }
        try? context.save()
        // A set with one join of each kind.
        let seeded = (try? context.fetch(FetchDescriptor<Track>())) ?? []
        let order = ["Sunday Light", "Low Tide", "Midnight Drive", "Backseat", "Paper Planes", "Static", "Warehouse 12"]
        let warmUp = MixSet(name: "Friday Warm-Up")
        warmUp.trackIDs = order.compactMap { title in seeded.first { $0.title == title }?.uuid.uuidString }
        context.insert(warmUp)
        model.currentSetID = warmUp.uuid
        try? context.save()
        if let first = (try? context.fetch(FetchDescriptor<Track>()))?.first(where: { $0.title == "Midnight Drive" }) {
            model.crateSelection = first.uuid
        }
        // Older downloads do not show on Home.
        make("Spring", .video, .done, minutesAgo: 60 * 26, progress: 1,
             path: file("Spring.mp4", bytes: 31_000_000), size: 31_000_000, finished: true)
        make("Caminandes 3: Llamigos", .audio, .done, minutesAgo: 60 * 50, progress: 1,
             path: file("Caminandes 3.mp3", bytes: 4_800_000), size: 4_800_000, finished: true)
        try? context.save()

        if ProcessInfo.processInfo.environment["APP_SEED_PLAYLIST"] == "1" {
            let link = LinkParser.parse("https://www.youtube.com/playlist?list=PLstub123")!
            let titles = ["Sintel", "Tears of Steel", "Spring", "Big Buck Bunny", "Elephants Dream", "Cosmos Laundromat",
                          "Caminandes 1: Llama Drama", "Caminandes 2: Gran Dillama"]
            let entries = titles.enumerated().map { index, title in
                PlaylistEntry(id: "seed\(index)", title: title, url: URL(string: "https://www.youtube.com/watch?v=seed\(index)")!,
                              thumbnail: nil, durationSeconds: 300 + index * 97, isAvailable: index != 5)
            }
            model.composer.setLookupForTesting(
                .playlist(link, PlaylistInfo(title: "Blender Open Movies", uploader: "Blender", entries: entries)),
                text: link.url.absoluteString
            )
            model.composer.selection.selectAll()
            model.composer.selection.toggle("seed3")
            return
        }
        let link = LinkParser.parse("https://www.youtube.com/watch?v=aqz-KE-bpKQ")!
        model.composer.setLookupForTesting(
            .loaded(link, MediaPreview(title: "Big Buck Bunny 60fps 4K - Official Blender Foundation Short Film",
                                       thumbnail: nil, durationSeconds: 635, uploader: "Blender")),
            text: link.url.absoluteString
        )
        for download in (try? context.fetch(FetchDescriptor<Download>())) ?? [] where download.state == .downloading {
            download.statusLine = "12.4 MB/s · 1 min left"
        }
    }
}
