import Foundation
import SwiftData
import GrabKit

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
        let folder = URL(fileURLWithPath: "/tmp/Grab-seed-files", isDirectory: true)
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
        // Older downloads show only in History.
        make("Spring", .video, .done, minutesAgo: 60 * 26, progress: 1,
             path: file("Spring.mp4", bytes: 31_000_000), size: 31_000_000, finished: true)
        make("Caminandes 3: Llamigos", .audio, .done, minutesAgo: 60 * 50, progress: 1,
             path: file("Caminandes 3.mp3", bytes: 4_800_000), size: 4_800_000, finished: true)
        try? context.save()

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
