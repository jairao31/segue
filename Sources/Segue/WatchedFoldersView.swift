import SegueKit
import SwiftUI

/// Pick the main music folder, then tick the subfolders whose new songs join the Crate.
struct WatchedFoldersSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var root: String?
    @State private var choices: [SubfolderChoice] = []
    @State private var isLoading = false
    private var isNaming: Bool { model.newFolderPlace == .watchedFolders }

    private var newSongs: Int { choices.filter(\.isOn).map(\.newSongs).reduce(0, +) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Watched Folders").font(.sectionTitle)
                Text("New songs in the folders you tick join the Crate and get their key, BPM and energy by themselves.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.md) {
                Label(root.map { $0.replacingOccurrences(of: NSHomeDirectory(), with: "~") } ?? "No main folder", systemImage: "folder")
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(root == nil ? "Choose…" : "Change…") {
                    if let picked = model.pickMusicFolder(from: root) { root = picked }
                }.help("Pick the main folder that holds your music")
            }
            if root != nil {
                if isLoading {
                    ProgressView("Looking through your folders…").frame(maxWidth: .infinity, minHeight: 280)
                } else if choices.isEmpty {
                    ContentUnavailableView("No Folders or Songs", systemImage: "folder", description: Text("Songs you put here later are found by themselves."))
                        .frame(minHeight: 280)
                    newFolder.controlSize(.small)
                } else {
                    List($choices) { $choice in
                        Toggle(isOn: $choice.isOn) {
                            HStack {
                                Text(choice.name.isEmpty ? "Songs not in a subfolder" : choice.name).lineLimit(1)
                                Spacer()
                                Text(detail(choice)).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }.toggleStyle(TickBox())
                    }
                    .listStyle(.inset).background(Light.well, in: .rect(cornerRadius: Space.sm))
                    .frame(height: 320)
                    HStack {
                        Button("Tick All") { for i in choices.indices { choices[i].isOn = true } }
                        Button("Untick All") { for i in choices.indices { choices[i].isOn = false } }
                        newFolder
                        Spacer()
                        Text(newSongs == 0 ? "Nothing new to add" : "\(newSongs.formatted()) new \(newSongs == 1 ? "song" : "songs") to add").monospacedDigit()
                    }.controlSize(.small)
                }
                if isNaming {
                    NewFolderField(folder: root.map { WatchedFolder(root: $0, skipped: Set(choices.filter { !$0.isOn }.map(\.name))) }, make: { model.makeFolder($0, in: root) }) { add($0) }
                }
                Text("Folders you make later are ticked for you. Unticking a folder keeps the songs that are already in the Crate.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if model.watched != nil {
                    Button("Stop Watching") { model.setWatched(nil); dismiss() }
                        .help("Songs already in the Crate stay")
                }
                Spacer()
                // While a folder is named, Return and Escape belong to the field.
                Button("Cancel") { dismiss() }.keyboardShortcut(isNaming ? nil : .cancelAction)
                Button(newSongs == 0 ? "Watch Folders" : "Watch and Add \(newSongs.formatted())") { save() }
                    .mainAction()
                    .keyboardShortcut(isNaming ? nil : .defaultAction)
                    .disabled(root == nil || isLoading)
            }
        }
        .padding(Space.xl)
        .frame(width: 520)
        .noInitialFocus()
        .onAppear { if root == nil { root = model.suggestedMusicFolder } }
        .onDisappear { model.newFolderPlace = nil }
        .task(id: root) {
            guard let root else { return }
            isLoading = true
            let found = await model.subfolders(of: root)
            guard !Task.isCancelled else { return }
            choices = found
            isLoading = false
        }
    }

    private var newFolder: some View {
        Button("New Folder", systemImage: "plus") { model.newFolderPlace = .watchedFolders }.disabled(isNaming).help("Make a folder in the main folder")
    }

    /// A new folder is ticked, and so is one that was there under this name.
    private func add(_ name: String?) {
        model.newFolderPlace = nil
        guard let name else { return }
        if let index = choices.firstIndex(where: { $0.name == name }) { choices[index].isOn = true; return }
        choices.append(SubfolderChoice(name: name, songs: 0, newSongs: 0, isOn: true))
        choices.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func detail(_ choice: SubfolderChoice) -> String {
        if choice.songs == 0 { return "No songs yet" }
        let songs = "\(choice.songs.formatted()) \(choice.songs == 1 ? "song" : "songs")"
        return choice.newSongs == 0 ? songs : "\(songs) · \(choice.newSongs.formatted()) new"
    }

    private func save() {
        guard let root else { return }
        if let old = model.watched?.root, AppModel.holdsSameMusic(root, as: old, songs: model.tracks.map(\.path)) { model.reconnect(to: root) }
        let ignored = model.watched?.root == root ? model.watched?.ignored ?? [] : []
        model.setWatched(WatchedFolder(root: root, skipped: Set(choices.filter { !$0.isOn }.map(\.name)), ignored: ignored))
        dismiss()
    }
}

/// The Settings rows for Watched Folders.
struct WatchedFoldersSettings: View {
    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    var body: some View {
        Section {
            LabeledContent("Main folder") {
                HStack(spacing: Space.sm) {
                    Text(model.watched.map { $0.root.replacingOccurrences(of: NSHomeDirectory(), with: "~") } ?? "Off")
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Button("Choose Folders…") { isOpen = true }.help("Pick the folders whose new songs join the Crate (⇧⌘M)")
                }
            }
        } header: { Text("Watched folders") } footer: {
            Text("New songs in these folders join the Crate and are analysed by themselves.")
        }
        .sheet(isPresented: $isOpen) { WatchedFoldersSheet().sheetLook() }
    }
}
