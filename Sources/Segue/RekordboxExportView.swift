import SegueKit
import SwiftUI

/// Choose the songs, then Segue writes them with their cues into one file for rekordbox.
struct RekordboxExportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var scope = RekordboxScope.song
    @State private var folder = ""
    @State private var playlist: UUID?
    @State private var suggestions = Preferences.exportsSuggestions
    @State private var takesMoved = false
    @State private var library: Rekordbox.Library?
    @State private var libraryProblem: String?
    @State private var libraryEdition = 0
    @State private var isReading = true
    @State private var plan: Rekordbox.Plan?
    @State private var isWriting = false

    var body: some View {
        Group { if let done = model.rekordboxDone { finished(done) } else { choose } }
            .padding(Space.xl).frame(width: 480, alignment: .leading)
            .noInitialFocus()
            .onAppear {
                scope = model.rekordboxScope
                folder = model.crateFolder ?? model.selectedTrack.flatMap(model.crateFolder(of:)) ?? model.crateFolders.first ?? ""
                playlist = model.playlistID ?? model.playlists.last?.uuid
            }
            .task(id: libraryEdition) {
                isReading = true
                do { library = try await model.rekordboxLibrary(); libraryProblem = nil } catch { library = nil; libraryProblem = "That is not a library file from rekordbox." }
                isReading = false
            }
            .task(id: PlanKey(scope: scope, folder: folder, playlist: playlist, suggestions: suggestions, library: library?.url, edition: libraryEdition, isReading: isReading)) {
                guard !isReading else { return }
                let new = await model.rekordboxPlan(for: model.songs(for: scope, folder: folder, playlist: playlist), suggestions: suggestions, library: library?.content)
                if !Task.isCancelled { plan = new }
            }
    }

    private struct PlanKey: Hashable {
        let scope: RekordboxScope, folder: String, playlist: UUID?, suggestions: Bool, library: URL?, edition: Int, isReading: Bool
    }

    private var songs: [RekordboxSong] { (plan?.songs ?? []) + (takesMoved ? plan?.moved ?? [] : []) }

    // MARK: Choose

    private var choose: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Export to rekordbox").font(.sectionTitle).accessibilityAddTraits(.isHeader)
                Text("Songs go there with their hot cues, all at once.").foregroundStyle(.secondary)
            }
            VStack(spacing: Space.sm) {
                let chosen = model.songsForRekordbox
                option(.song, chosen.count > 1 ? "\(chosen.count) selected songs" : "This song",
                       chosen.count == 1 ? chosen[0].title : chosen.isEmpty ? "Select a song in the Crate first" : "The ones marked in the Crate", isOn: !chosen.isEmpty) {}
                option(.folder, "A folder", model.crateFolders.isEmpty ? "Choose your watched folders first" : "Every song in it", isOn: !model.crateFolders.isEmpty) {
                    PillPicker(title: "Folder", selection: $folder, options: model.crateFolders.map { ($0, $0.isEmpty ? "Not in a subfolder" : $0) }, showsTitle: false, maxNameWidth: 160)
                }
                option(.playlist, "A playlist", model.playlists.isEmpty ? "You have no playlists yet" : "Every song in it", isOn: !model.playlists.isEmpty) {
                    PillPicker(title: "Playlist", selection: $playlist, options: model.playlists.map { ($0.uuid, $0.name) }, showsTitle: false, maxNameWidth: 160)
                }
                option(.crate, "The whole Crate", "\(count(model.tracks.count, "song"))\(model.crateFolders.count > 1 ? ", with a playlist for each folder" : "")", isOn: model.hasTracks) {}
            }
            Toggle("Include cues suggested by Segue", isOn: $suggestions).toggleStyle(TickBox())
                .onChange(of: suggestions) { Preferences.exportsSuggestions = suggestions }
            Divider()
            libraryRow
            if let plan, !plan.moved.isEmpty { moved(plan) }
            HStack(spacing: Space.md) {
                Text(summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isWriting ? "Exporting…" : "Export") { export() }.mainAction().controlSize(.large).keyboardShortcut(.defaultAction)
                    .disabled(songs.isEmpty || isWriting || isReading)
            }
        }
    }

    private func option(_ value: RekordboxScope, _ title: String, _ detail: String, isOn: Bool, @ViewBuilder picker: () -> some View) -> some View {
        let isChosen = scope == value, shape = RoundedRectangle(cornerRadius: Space.md)
        return HStack(spacing: Space.md) {
            Button { scope = value } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
            if isOn, isChosen { picker() }
        }
        .padding(.horizontal, Space.lg).frame(height: 52)
        .background(isChosen ? Light.raised : Light.well, in: shape)
        .overlay { if isChosen { shape.strokeBorder(.tint, lineWidth: 2) } }
        .opacity(isOn ? 1 : 0.5).disabled(!isOn)
    }

    /// The file rekordbox wrote, so what is set there comes along.
    private var libraryRow: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.md) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your rekordbox library").fontWeight(.medium)
                    Text(isReading ? "Reading…" : libraryProblem ?? library.map { "\($0.content.count.formatted()) songs, saved \($0.date.formatted(.dateTime.day().month().hour().minute()))" } ?? "Not chosen")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(library == nil ? "Choose…" : "Change…") { if model.chooseRekordboxLibrary() { libraryEdition += 1 } }
                    .help("In rekordbox: File > Export Collection in xml format. Then choose that file here")
            }
            Text(library == nil ? "Save it in rekordbox with File > Export Collection in xml format. Without it, an import can replace cues and ratings you set there."
                                : "Cues, ratings and beats in it go along, so nothing is lost. Changed something in rekordbox since? Save it there again first.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func moved(_ plan: Rekordbox.Plan) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Label("rekordbox has \(plan.moved.count.formatted()) of these songs in an old folder", systemImage: "exclamationmark.triangle").fontWeight(.medium)
            Text("Let it find them first: File > Display All Missing Files, then Auto Relocate. Save the library again and choose it here.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Export them anyway. rekordbox will list them twice", isOn: $takesMoved).toggleStyle(TickBox()).font(.callout)
        }
        .padding(Space.md).frame(maxWidth: .infinity, alignment: .leading).background(Light.well, in: .rect(cornerRadius: Space.md))
    }

    private var summary: String {
        guard let plan, !isReading else { return "Counting…" }
        if songs.isEmpty, plan.withoutCues > 0 { return "No cues yet. Set some in Hot Cues, or press Suggest Cues there." }
        var parts = [count(songs.count, "song") + ", " + count(songs.reduce(0) { $0 + $1.cues.count }, "cue")]
        if plan.withoutCues > 0 { parts.append("\(plan.withoutCues.formatted()) without cues") }
        if plan.missing > 0 { parts.append("\(plan.missing.formatted()) without a file") }
        return parts.joined(separator: " · ")
    }

    private func count(_ number: Int, _ name: String) -> String { "\(number.formatted()) \(name)\(number == 1 ? "" : "s")" }

    private func export() {
        guard let plan else { return }
        let songs = songs, playlists = model.rekordboxPlaylists(of: songs, scope: scope, folder: folder, playlist: playlist)
        isWriting = true
        Task {
            let done = await model.exportToRekordbox(songs, left: plan.withoutCues + plan.missing + (takesMoved ? 0 : plan.moved.count), playlists: playlists, library: library?.content)
            isWriting = false
            model.rekordboxDone = done
            if done == nil { dismiss() }
        }
    }

    // MARK: Done

    private func finished(_ done: Rekordbox.Done) -> some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Ready for rekordbox").font(.sectionTitle).accessibilityAddTraits(.isHeader)
                Text("\(count(done.songs, "song")) with \(count(done.cues, "cue"))\(done.left > 0 ? ". \(done.left.formatted()) left out" : "")").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: Space.md) {
                step(1, "In rekordbox, open rekordbox xml in the list on the left and press the round arrow beside it.")
                if done.playlists.count > 1 {
                    step(2, "Open Playlists under it. Your \(done.playlists.count.formatted()) playlists are there, one for each folder of the Crate.")
                    step(3, "Right-click a playlist and choose Import Playlist. Do this for each one. If rekordbox asks to replace the list, press OK: it adds the new songs.")
                } else {
                    step(2, "Open Playlists > \(done.playlists.first ?? "Segue"). Click a song and press ⌘A for all of them.")
                    step(3, "Right-click them and choose Import To Collection.")
                }
            }
            if done.playlists.count > 1 {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("Changed cues of songs that are there already").fontWeight(.medium)
                    Text("Import Playlist leaves those songs as they are. Select them under rekordbox xml, right-click and choose Import To Collection.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Only the first time").fontWeight(.medium)
                Text("In rekordbox > Preferences: tick rekordbox xml under View > Layout. Then under Advanced > Database, choose this file as Imported Library.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Under Analysis > CUE Analysis, switch off Set CUE during analysis. Otherwise rekordbox adds a cue of its own, often on pad G.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Space.md) {
                    Label(Rekordbox.file.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), systemImage: "doc").lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Rekordbox.file]) }.controlSize(.small).help("Show the file in Finder")
                }
            }
            HStack(spacing: Space.sm) {
                Spacer(minLength: 0)
                Button("Open rekordbox") { model.openRekordbox() }.help("Bring rekordbox to the front")
                Button("Done") { dismiss() }.mainAction().controlSize(.large).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func step(_ number: Int, _ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            Text("\(number)").font(.partTitle).foregroundStyle(Palette.accentText).frame(width: 12)
            Text(words).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
}
