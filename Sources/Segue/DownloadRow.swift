import AppKit
import SwiftData
import SwiftUI
import SegueKit

/// One download in the Queue.
struct DownloadRow: View {
    /// Room for the tallest row: a title, a status, and a progress bar, with the space around them.
    static let minHeight = Space.section * 2 + Space.xs
    @Environment(AppModel.self) private var model
    let download: Download
    var body: some View {
        HStack(spacing: Space.md) {
            Thumbnail(url: download.thumbnailURL, square: download.squareArt)
                .overlay(alignment: .bottomTrailing) { badge }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(download.title)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(download.title)
                DownloadProgress(download: download)
            }
            Spacer(minLength: Space.md)
            actions
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
        .contextMenu { menu }
    }

    /// A small mark on the picture, so the state reads before the words do.
    @ViewBuilder
    private var badge: some View {
        switch download.state {
        case .done where download.fileExists:
            Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .green)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.palette).foregroundStyle(.black, .yellow)
        default:
            EmptyView()
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        if download.state.isActive {
            Button("Cancel") { model.cancel(download) }
                .controlSize(.small)
                .help("Stop this download and remove the unfinished file (⌘.)")
        } else if download.state.canRetry {
            Button("Retry") { model.retry(download) }
                .controlSize(.small)
                .help("Try this download again (⇧⌘R)")
        } else if download.state == .done {
            if download.joinsCrate {
                Button("Show in Crate") { Task { await model.showInCrate(download) } }
                    .controlSize(.small)
                    .disabled(!download.fileExists)
                    .help("Select this track in the Crate and see what mixes with it (⌘L)")
            }
            Button("Show in Finder") { reveal() }
                .controlSize(.small)
                .disabled(!download.fileExists)
                .help("Reveal the file in Finder (⌘R)")
        }
    }

    @ViewBuilder
    private var menu: some View {
        if download.state == .done {
            if download.joinsCrate {
                Button("Show in Crate") { Task { await model.showInCrate(download) } }.disabled(!download.fileExists)
            }
            Button("Show in Finder") { reveal() }.disabled(!download.fileExists)
        }
        if download.state.isActive || (download.state == .done && download.fileExists) { MoveToMenu(downloads: [download]) }
        if download.state.canRetry { Button("Retry") { model.retry(download) } }
        if download.state.isActive { Button("Cancel") { model.cancel(download) } }
        if !download.state.isActive {
            Divider()
            Button("Download Again") { model.downloadAgain(download) }
            Divider()
            Button("Remove from List") { model.remove(download, trashFile: false) }
                .disabled(download.state.isActive)
            Button("Remove and Move File to Trash") { model.remove(download, trashFile: true) }
                .disabled(download.state.isActive || !download.fileExists)
        }
    }

    private func reveal() {
        guard let url = download.fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

/// What a download is doing in words, with a bar while it runs. The Queue and the search results share it.
struct DownloadProgress: View {
    let download: Download

    var body: some View {
        Label(status, systemImage: symbol)
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        if download.state.isRunning { DownloadBar(download: download) }
    }

    private var status: String {
        switch download.state {
        case .queued: "Queued for \(download.folder.lastPathComponent)"
        case .downloading: download.statusLine.isEmpty ? "Downloading…" : "Downloading · \(download.statusLine)"
        case .converting: "Converting"
        case .paused: "Paused"
        case .done:
            if !download.fileExists { "File not found" } else {
                ["Done", download.fileSize > 0 ? StatusText.size(download.fileSize) : nil, download.fileURL.map { "in \($0.deletingLastPathComponent().lastPathComponent)" }]
                    .compactMap { $0 }.joined(separator: " · ")
            }
        case .failed: download.errorMessage.isEmpty ? FailureMessage.generic : download.errorMessage
        case .cancelled: "Cancelled"
        case .interrupted: "Interrupted"
        }
    }

    private var symbol: String {
        switch download.state {
        case .queued: "clock"
        case .downloading: "arrow.down.circle"
        case .converting: "gearshape"
        case .paused: "pause.circle"
        case .done: download.fileExists ? "checkmark.circle" : "questionmark.circle"
        case .failed: "exclamationmark.triangle"
        case .cancelled: "xmark.circle"
        case .interrupted: "pause.circle"
        }
    }
}

/// The bar alone. Converting has no known length, so the bar only moves.
struct DownloadBar: View {
    let download: Download

    var body: some View {
        if download.state == .converting {
            ProgressView().progressViewStyle(.linear).controlSize(.small)
        } else {
            ProgressView(value: download.progress).controlSize(.small)
        }
    }
}
