import SwiftUI
import SegueKit

/// What the queue shows: a single download, or a playlist's downloads together.
enum QueueEntry: Identifiable {
    case single(Download)
    case batch(String, [Download])

    var id: String {
        switch self {
        case .single(let download): download.uuid.uuidString
        case .batch(let id, _): id
        }
    }

    /// Keeps the list's order. A batch sits where its newest item sits and lists items by playlist position.
    static func group(_ downloads: [Download]) -> [QueueEntry] {
        var result: [QueueEntry] = []
        var seen = Set<String>()
        for download in downloads {
            if download.batchID.isEmpty {
                result.append(.single(download))
            } else if seen.insert(download.batchID).inserted {
                let items = downloads.filter { $0.batchID == download.batchID }.sorted { $0.batchPosition < $1.batchPosition }
                result.append(.batch(download.batchID, items))
            }
        }
        return result
    }
}

/// Where a queue entry sits on Home.
enum QueueSection: CaseIterable {
    case running, waiting, finished

    var title: String {
        switch self {
        case .running: "Downloading"
        case .waiting: "Up Next"
        case .finished: "Finished"
        }
    }
}

extension QueueEntry {
    var downloads: [Download] {
        switch self {
        case .single(let download): [download]
        case .batch(_, let items): items
        }
    }

    var section: QueueSection {
        let states = downloads.map(\.state)
        if states.contains(where: \.isRunning) { return .running }
        if states.contains(where: \.isActive) { return .waiting }
        return .finished
    }
}

/// One playlist in the queue: a title, "3 of 12 done", an overall bar, and its items when opened.
struct BatchRow: View {
    @Environment(AppModel.self) private var model
    let batchID: String
    let items: [Download]
    /// Kept in the model: the row is made anew each time the playlist goes to another section, like Finished.
    private var expanded: Bool { model.openBatches.contains(batchID) }

    private var summary: BatchSummary {
        BatchSummary(items: items.map { (state: $0.state, progress: $0.progress) })
    }

    var body: some View {
        // The header and each song are rows of the list.
        Group {
            HStack(spacing: Space.md) {
                // The arrow, the cover and the name are one button: the arrow alone is too small to hit.
                Button { withAnimation(Light.quick) { model.openBatches.formSymmetricDifference([batchID]) } } label: {
                    HStack(spacing: Space.md) {
                        DisclosureArrow(isOpen: expanded)
                        Thumbnail(url: items.first?.thumbnailURL, square: items.first?.squareArt ?? false)
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(items.first?.batchTitle ?? "Playlist").lineLimit(1)
                            Label(summary.text, systemImage: "list.bullet")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            if summary.hasActive {
                                ProgressView(value: summary.fraction)
                            }
                        }
                        Spacer(minLength: Space.md)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(items.first?.batchTitle ?? "Playlist"), \(summary.text)")
                .accessibilityHint(expanded ? "Hides the songs" : "Shows the songs")
                .help(expanded ? "Hide the songs" : "Show the songs")
                if items.contains(where: \.joinsCrate) {
                    Button("Show in Crate") { Task { await model.showInCrate(batch: items) } }
                        .controlSize(.small)
                        .help("Show the tracks of this playlist in the Crate")
                }
                if (summary.hasFailures || summary.hasInterrupted) && !summary.hasActive {
                    Button(summary.hasInterrupted ? "Resume Playlist" : "Retry Failed") { model.resumeBatch(batchID) }
                        .controlSize(.small)
                        .help(summary.hasInterrupted ? "Download every item that did not finish" : "Try the items that failed again")
                } else if summary.hasActive {
                    Button("Cancel") { items.filter { $0.state.isActive }.forEach(model.cancel) }
                        .controlSize(.small)
                        .help("Stop every unfinished item in this playlist")
                }
            }
            .padding(.vertical, Space.xs)
            .contextMenu { MoveToMenu(downloads: items) }
            if expanded {
                ForEach(items) { download in
                    DownloadRow(download: download).padding(.leading, Space.xl).tag(download.uuid)
                }
            }
        }
    }
}
