import AppKit
import SwiftData
import SwiftUI
import GrabKit

/// One download in the Queue or in History.
struct DownloadRow: View {
    @Environment(AppModel.self) private var model
    let download: Download

    var body: some View {
        HStack(spacing: Space.md) {
            Thumbnail(url: download.thumbnailURL)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(download.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(download.title)
                Label(status, systemImage: statusSymbol)
                    .font(.callout)
                    .foregroundStyle(statusStyle)
                    .lineLimit(1)
                if showsBar {
                    if download.state == .converting {
                        ProgressView().progressViewStyle(.linear)
                    } else {
                        ProgressView(value: download.progress)
                    }
                }
            }
            Spacer(minLength: Space.md)
            actions
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
        .contextMenu { menu }
    }

    // MARK: Words

    private var showsBar: Bool { download.state == .downloading || download.state == .converting }

    private var status: String {
        switch download.state {
        case .queued: "Queued"
        case .downloading: download.statusLine.isEmpty ? "Downloading…" : "Downloading · \(download.statusLine)"
        case .converting: "Converting"
        case .paused: "Paused"
        case .done:
            if !download.fileExists { "File not found" } else {
                ["Done", download.fileSize > 0 ? StatusText.size(download.fileSize) : nil]
                    .compactMap { $0 }.joined(separator: " · ")
            }
        case .failed: download.errorMessage.isEmpty ? FailureMessage.generic : download.errorMessage
        case .cancelled: "Cancelled"
        case .interrupted: "Interrupted"
        }
    }

    private var statusSymbol: String {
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

    private var statusStyle: HierarchicalShapeStyle {
        .secondary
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
            Button("Show in Finder") { reveal() }
                .controlSize(.small)
                .disabled(!download.fileExists)
                .help("Reveal the file in Finder (⌘R)")
        }
    }

    @ViewBuilder
    private var menu: some View {
        if download.state == .done {
            Button("Show in Finder") { reveal() }.disabled(!download.fileExists)
        }
        if download.state.canRetry { Button("Retry") { model.retry(download) } }
        if download.state.isActive { Button("Cancel") { model.cancel(download) } }
    }

    private func reveal() {
        guard let url = download.fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

/// History: every download Grab has made, newest first.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Download.createdAt, order: .reverse) private var downloads: [Download]

    var body: some View {
        @Bindable var model = model
        List(downloads, selection: $model.selection) { download in
            DownloadRow(download: download)
                .tag(download.uuid)
        }
        .overlay {
            if downloads.isEmpty {
                ContentUnavailableView(
                    "No History",
                    systemImage: "clock",
                    description: Text("Downloads you make will show up here.")
                )
            }
        }
        .navigationTitle("History")
    }
}
