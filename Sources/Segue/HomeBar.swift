import SwiftUI
import SegueKit

/// The top of Home: one field for words and links, and the way to Downloads.
struct HomeBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var isFocused: Bool
    let unfinished: Int

    var body: some View {
        field
        Spacer(minLength: 0)
        Button("Multiple Links", systemImage: "square.stack") { model.showsBatch = true }
            .labelStyle(.iconOnly).help("Paste several links at once (⇧⌘B)")
        downloads
    }

    private var downloads: some View {
        let isOpen = model.musicTab == .downloads
        return Button { model.showMusic(isOpen ? .forYou : .downloads) } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: isOpen ? "arrow.down.circle.fill" : "arrow.down.circle")
                if !model.isNarrow { Text("Downloads") }
                if unfinished > 0 { Text("\(unfinished)").monospacedDigit().foregroundStyle(Palette.accentText) }
            }
        }
        .accessibilityLabel("Downloads").accessibilityValue(unfinished > 0 ? "\(unfinished) not finished" : "")
        .help(isOpen ? "Back to the suggestions (⌥⌘Y)" : "Show what is downloading and what just finished (⌥⌘L)")
    }

    private var field: some View {
        @Bindable var composer = model.composer
        return HStack(spacing: Space.sm) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search YouTube Music, or paste a link", text: $composer.text)
                .textFieldStyle(.plain)
                .accessibilityLabel("Song or link")
                .focused($isFocused)
                .onSubmit { submit() }
                .onExitCommand { if !composer.pages.isEmpty { model.closeMusicPage() } else { composer.clear() } }
            Group {
                if composer.needsSearch {
                    Button("Search", systemImage: "arrow.right.circle.fill") { composer.lookUpNow() }.help("Find songs on YouTube Music (↩)")
                }
                if !composer.text.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { composer.clear() }.help("Clear the field (⎋)")
                }
                Button("Paste Link", systemImage: "doc.on.clipboard") { model.pasteLink() }.help("Paste the link from the clipboard (⇧⌘V)")
            }
            .buttonStyle(.plain).labelStyle(.iconOnly).foregroundStyle(.secondary)
        }
        .padding(.horizontal, Space.md).frame(height: 32)
        .background(Light.raised, in: .capsule)
        .overlay { Capsule().strokeBorder(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 1).allowsHitTesting(false) }
        .contentShape(.capsule).onTapGesture { isFocused = true }
        .frame(maxWidth: 640)
        .gridProbe("link-field", area: "home", edge: nil)
        .onChange(of: composer.focusRequests, initial: true) { old, new in
            // The page may have opened just for this request, so take it back once it is used.
            if new > 0 { isFocused = true; composer.focusRequests = 0 }
        }
    }

    /// Return downloads when the link is ready, and looks the link up when it is not.
    private func submit() {
        // A list of songs like one song stays when there are no words to search for.
        if !model.composer.pages.isEmpty, model.composer.text.isEmpty { return }
        // With results up, Return searches. Downloading the ticked songs takes the button or Command-Return.
        if model.composer.hasResults { model.composer.lookUpNow(); return }
        if model.composer.canDownload {
            model.startFromComposer()
        } else {
            model.composer.lookUpNow()
        }
    }
}

/// For You and the watched folders. A folder's chip suggests songs like the ones in it and saves new downloads there.
struct FolderChips: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let suggestions = model.suggestions, folders = model.suggestionFolders
        HStack(spacing: Space.md) {
            ScrollViewReader { place in
                ScrollView(.horizontal) {
                    HStack(spacing: Space.sm) {
                        Chip(title: "For You", isOn: suggestions.folder == nil) { model.suggest(for: nil) }
                            .help("Songs that go with your whole Crate (⌥⌘Y)").id("")
                        ForEach(folders, id: \.self) { folder in
                            Chip(title: folder, isOn: suggestions.folder == folder) { model.suggest(for: folder) }
                                .help("Songs like the ones in “\(folder)”. Downloads go there too (⇧⌘])").id(folder)
                        }
                    }
                    // Room for the last chip beside the fade.
                    .padding(.trailing, Space.xl)
                }
                .scrollIndicators(.never)
                // Chips that do not fit fade out, so it is clear that there are more.
                .mask {
                    HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Space.xl)
                    }
                }
                // The chosen folder is always in view, also when a shortcut chose it.
                .onChange(of: [suggestions.folder ?? ""] + folders, initial: true) { place.scrollTo(suggestions.folder ?? "", anchor: .center) }
            }
            HStack(spacing: Space.sm) {
                // An open link has its own.
                if !model.composer.canDownload { SaveFolderMenu(showsTitle: !model.isNarrow, maxNameWidth: model.isNarrow ? 120 : nil) }
                Button("Refresh", systemImage: "arrow.clockwise") { model.refreshSuggestions() }
                    .labelStyle(.iconOnly)
                    .disabled(suggestions.isLoading || !model.hasTracks)
                    .help("Suggest songs from other tracks (⌃⌘R)")
            }.fixedSize()
        }
        .padding(.horizontal, Space.margin).padding(.top, Space.sm).padding(.bottom, Space.md)
    }
}

/// What a link leads to, with the choices before Download. Search results have the choices only.
struct LinkCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.composer.lookup {
        case .idle, .songs, .collections:
            if model.composer.hasResults, model.musicTab == .forYou {
                controls.padding(.horizontal, Space.margin).padding(.top, Space.sm).padding(.bottom, Space.md)
            }
        default:
            VStack(alignment: .leading, spacing: Space.lg) {
                lookup
                if model.composer.canDownload { controls }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.lg)
            .surface()
            .padding(.horizontal, Space.margin).padding(.top, Space.sm).padding(.bottom, Space.md)
        }
    }

    @ViewBuilder
    private var lookup: some View {
        switch model.composer.lookup {
        case .idle, .songs, .collections:
            EmptyView()
        case .searching:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Searching YouTube Music…").foregroundStyle(.secondary)
            }
        case .loading:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Looking up link…").foregroundStyle(.secondary)
            }
        case .loadingPlaylist:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Reading playlist…").foregroundStyle(.secondary)
            }
        case .loaded(let link, let preview):
            VStack(alignment: .leading, spacing: Space.sm) {
                PreviewRow(link: link, preview: preview)
                if !preview.songs.isEmpty {
                    HStack(spacing: Space.md) {
                        Label("This set lists \(preview.songs.count) songs", systemImage: "list.bullet.rectangle").fontWeight(.medium)
                        Spacer()
                        Button("Find Songs…") { model.findSetSongs() }
                            .help("Look for each song on YouTube and choose which to download (⌥⌘F)")
                    }.padding(Space.md).background(Palette.accent.opacity(0.12), in: .rect(cornerRadius: Space.md))
                } else if (preview.durationSeconds ?? 0) >= 1_800 {
                    Text("If this is a DJ set, its page does not list the songs, so Segue cannot split it.").font(.callout).foregroundStyle(.secondary)
                }
                if link.asPlaylist != nil {
                    HStack(spacing: Space.sm) {
                        Label("This song is part of a playlist.", systemImage: "list.bullet")
                            .foregroundStyle(.secondary)
                        Button("Use Playlist") { model.composer.usePlaylist() }
                            .controlSize(.small)
                            .help("Download the whole playlist instead of this song")
                    }
                }
            }
        case .playlist(_, let info):
            PlaylistRow(info: info)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }

    /// One line when it fits, two in a small window.
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.md) { choices; Spacer(); download }
            VStack(alignment: .leading, spacing: Space.md) {
                HStack(spacing: Space.md) { choices }
                HStack(spacing: Space.md) { Spacer(); download }
            }
        }
    }

    @ViewBuilder private var choices: some View {
        @Bindable var composer = model.composer
        PillPicker(title: "Format", selection: $composer.options.audioFormat, options: AudioFormat.allCases.map { ($0, $0.title) })
            .help("Choose the kind of file to save")
        SaveFolderMenu()
    }

    @ViewBuilder private var download: some View {
        if model.composer.canDownload {
            Button(downloadTitle, systemImage: "arrow.down.circle.fill") { model.startFromComposer() }
                .mainAction()
                .help(downloadHelp)
        }
    }

    private var downloadTitle: String {
        if case .playlist = model.composer.lookup {
            return model.composer.selection.count == 0 ? "Choose Items…" : model.composer.selection.buttonTitle
        }
        let songs = model.composer.chosenSongs.count
        return songs > 0 ? "Download \(songs) \(songs == 1 ? "Song" : "Songs")" : "Download"
    }

    private var downloadHelp: String {
        if model.composer.hasResults { return "Save the ticked songs to “\(model.saveFolder.lastPathComponent)” (⌘↩)" }
        return "Save this link to “\(model.saveFolder.lastPathComponent)” (↩)"
    }
}
