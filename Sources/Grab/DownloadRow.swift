import AppKit
import SwiftData
import SwiftUI
import GrabKit

/// One download in the Queue or in History.
struct DownloadRow: View {
    @Environment(AppModel.self) private var model
    let download: Download
    /// History adds the kind and the date to the status line.
    var showsDetails = false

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
                Label(showsDetails ? "\(status) · \(details)" : status, systemImage: statusSymbol)
                    .font(.callout)
                    .foregroundStyle(statusStyle)
                    .lineLimit(1)
                if showsBar {
                    if download.state == .converting {
                        ProgressView().progressViewStyle(.linear)
                    } else {
                        ProgressView(value: download.progress).controlSize(.small)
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

    // MARK: Words

    private var details: String {
        "\(download.options.kind.title) · \(download.createdAt.formatted(date: .abbreviated, time: .shortened))"
    }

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
        if showsDetails {
            Divider()
            Button("Download Again") { model.downloadAgain(download) }
            Divider()
            Button("Remove from History") { model.remove(download, trashFile: false) }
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

/// History: every download Grab has made, newest first, with search and a filter.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Download.createdAt, order: .reverse) private var downloads: [Download]
    @State private var query = ""
    @State private var filter = HistoryFilter.all

    private var shown: [Download] {
        downloads.filter {
            HistorySearch.matches(title: $0.title, kind: $0.options.kind, state: $0.state, query: query, filter: filter)
        }
    }

    var body: some View {
        @Bindable var model = model
        List(shown, selection: $model.selection) { download in
            DownloadRow(download: download, showsDetails: true)
                .tag(download.uuid)
        }
        .overlay {
            if downloads.isEmpty {
                ContentUnavailableView {
                    Label("No History", systemImage: "clock")
                } description: {
                    Text("Downloads you make will show up here.")
                } actions: {
                    Button("Paste a Link") { model.sidebar = .home; model.pasteLink() }
                }
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .searchable(text: $query, prompt: "Search History")
        .toolbar {
            ToolbarItem {
                Picker("Filter", selection: $filter) {
                    ForEach(HistoryFilter.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.menu)
                .help("Show only video, audio, or failed downloads")
            }
        }
        .navigationTitle("History")
    }
}
