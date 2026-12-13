import SwiftData
import SwiftUI
import SegueKit

/// Tidy Crate: three small jobs on one sheet. Names, copies added twice, and missing genres.
struct TidySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Reading the Crate here makes the sheet redraw when a track changes.
    @Query private var tracks: [Track]

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            Picker("Tidy", selection: $model.tidyTab) {
                ForEach(TidyTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(Space.lg)
            Divider()
            Group {
                switch model.tidyTab {
                case .names: NamesTab(count: tracks.count)
                case .duplicates: DuplicatesTab(count: tracks.count)
                case .genres: GenresTab(count: tracks.count)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Text("Your music files and their tags are never changed.").foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(Space.lg)
        }
        .frame(width: 580, height: 500)
        .noInitialFocus()
    }
}

private struct NamesTab: View {
    @Environment(AppModel.self) private var model
    let count: Int

    var body: some View {
        let changes = model.nameChanges
        VStack(spacing: 0) {
            if changes.isEmpty {
                ContentUnavailableView {
                    Label("Names Look Clean", systemImage: "checkmark.circle")
                } description: {
                    Text("No track has junk like [FREE DL], 320kbps or a track number in its name.")
                }
            } else {
                List(changes) { change in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(change.newText).lineLimit(1)
                        Text(change.oldText).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    .help(change.oldText)
                }
            }
            if !changes.isEmpty || model.hasCleanedNames {
                Divider()
                HStack {
                    if model.hasCleanedNames {
                        Button("Restore Names") { model.restoreNames() }
                            .help("Put back the names the files had when they were added (⌥⇧⌘T)")
                    }
                    Spacer()
                    if !changes.isEmpty {
                        Button("Clean \(changes.count) \(changes.count == 1 ? "Name" : "Names")") { model.cleanNames() }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(Space.lg)
            }
        }
    }
}

private struct DuplicatesTab: View {
    @Environment(AppModel.self) private var model
    let count: Int

    var body: some View {
        let groups = model.duplicateGroups
        if groups.isEmpty {
            ContentUnavailableView {
                Label("No Duplicates", systemImage: "checkmark.circle")
            } description: {
                Text("No song is in the Crate twice. Different versions, like a Radio Edit and an Extended Mix, count as different.")
            }
        } else {
            List {
                ForEach(groups.indices, id: \.self) { index in
                    Section("\(heading(for: groups[index])) · \(groups[index].count) copies") {
                        ForEach(groups[index], id: \.uuid) { track in
                            HStack(spacing: Space.md) {
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text(track.title).lineLimit(1)
                                    Text(location(of: track)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                                }
                                Spacer()
                                Text(length(track.durationSeconds)).monospacedDigit().foregroundStyle(.secondary)
                                Button("Show in Finder", systemImage: "magnifyingglass") { model.revealTrack(track) }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.borderless)
                                    .help("Show this copy in Finder")
                                    .disabled(!track.fileExists)
                                Button("Remove from Crate", systemImage: "minus.circle") { model.removeFromCrate(track) }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.borderless)
                                    .help("Remove this copy from the Crate. The file stays where it is.")
                            }
                        }
                    }
                }
            }
        }
    }

    /// The cleanest name in the group, so a messy copy does not name it.
    private func heading(for group: [Track]) -> String {
        let names = group.map { track -> String in
            NameCleaner.suggestion(id: "", artist: track.artist, title: track.title)?.newText
                ?? (track.artist.isEmpty ? track.title : "\(track.artist) - \(track.title)")
        }
        return names.min { $0.count < $1.count } ?? ""
    }

    private func location(of track: Track) -> String {
        let folder = track.fileURL.deletingLastPathComponent()
        return "\(folder.lastPathComponent)/\(track.fileURL.lastPathComponent)"
    }

    private func length(_ seconds: Int) -> String {
        seconds > 0 ? "\(seconds / 60):" + String(format: "%02d", seconds % 60) : "–"
    }
}

private struct GenresTab: View {
    @Environment(AppModel.self) private var model
    let count: Int

    var body: some View {
        let missing = model.tracksMissingGenre
        VStack(spacing: Space.lg) {
            if missing.isEmpty && model.tidyStatus == nil {
                ContentUnavailableView {
                    Label("Every Track Has a Genre", systemImage: "checkmark.circle")
                } description: {
                    Text("Tracks with no artist can't be looked up.")
                }
            } else {
                VStack(spacing: Space.md) {
                    Image(systemName: "music.note.list").font(.largeTitle).foregroundStyle(.tint)
                    Text(missing.isEmpty ? "Done" : "\(missing.count) \(missing.count == 1 ? "track has" : "tracks have") no genre")
                        .font(.title3.bold())
                    Text("Segue asks MusicBrainz, a free music database, for the genre people use most for each song. Only the artist and title are sent, one song a second. Genres you already have are never replaced.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 420)
                    if let status = model.tidyStatus {
                        HStack(spacing: Space.sm) {
                            if model.tidyTask != nil { ProgressView().controlSize(.small) }
                            Text(status).foregroundStyle(.secondary)
                        }
                    }
                    if model.tidyTask != nil {
                        Button("Stop") { model.stopFindingGenres() }
                    } else if !missing.isEmpty {
                        Button("Find Genres") { model.findGenres() }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
        .padding(Space.xl)
    }
}
