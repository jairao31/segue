import Foundation

/// One thing Segue can do, as the Guide explains it.
public struct GuideItem: Identifiable, Equatable, Sendable {
    /// The menu command that does it. The self-test looks it up in the real menus, so the Guide never shows an old shortcut.
    public struct Command: Equatable, Sendable {
        /// The command's name, or the part of it that never changes ("Sidebar" for Show Sidebar and Hide Sidebar).
        public let name: String
        /// The keys, as the menus write them: "⇧⌘F".
        public let keys: String
    }

    public let title: String
    public let symbol: String
    public let text: String
    public let command: Command?
    /// Where the step's button leads. Only steps have one.
    public let place: GuidePlace?

    public var id: String { title }

    init(_ title: String, _ symbol: String, _ text: String, _ name: String? = nil, _ keys: String = "", to place: GuidePlace? = nil) {
        self.title = title
        self.symbol = symbol
        self.text = text
        command = name.map { Command(name: $0, keys: keys) }
        self.place = place
    }
}

/// A place in Segue that the Guide can open.
public enum GuidePlace: String, CaseIterable, Sendable {
    case home, downloads, studio, crate, watchedFolders, practice, playlists, sets, learn, settings

    /// The words on the button that goes there.
    public var action: String {
        switch self {
        case .home: "Open Home"
        case .downloads: "Open Downloads"
        case .studio: "Open Studio"
        case .crate: "Open Crate"
        case .watchedFolders: "Choose Folders…"
        case .practice: "Open Practice"
        case .playlists: "Open Playlists"
        case .sets: "Open Sets"
        case .learn: "Open Learn"
        case .settings: "Open Settings"
        }
    }
}

/// One subject of the Guide.
public struct GuideTopic: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String
    public let summary: String
    public let place: GuidePlace?
    public let items: [GuideItem]
}

public enum Guide {
    public static let start = "start", colors = "colors", shortcuts = "shortcuts"

    public static let topics: [GuideTopic] = [
        GuideTopic(id: start, title: "Start Here", symbol: "flag", summary: "From an empty app to your first mix, in six steps.", place: nil, items: [
            GuideItem("Choose your music folders", "folder", "Pick the folder that holds your music and tick the subfolders you want. Segue adds their songs to the Crate, now and later.", to: .watchedFolders),
            GuideItem("Find a new song", "magnifyingglass", "On Home, search YouTube Music, paste a link, or browse the songs picked to go with your Crate.", to: .home),
            GuideItem("Listen, then download", "arrow.down.circle", "Click a cover to hear the song. Check the folder in Save to, then press the arrow. Downloads shows how far it is, and the song joins the Crate by itself.", to: .downloads),
            GuideItem("See what goes with it", "arrow.left.arrow.right", "Select a song in the Crate. The Mix Finder beside it lists the songs that mix well, and says why.", to: .crate),
            GuideItem("Practise the mix", "headphones", "Press Practise on any match. Both songs go on the decks, with the steps for the blend.", to: .practice),
            GuideItem("Plan a set", "list.number", "Put songs in order, or let Segue make a set as long as you need. Then export it.", to: .sets),
        ]),
        GuideTopic(id: "home", title: "Home", symbol: "house", summary: "Find new music, hear it, and download it.", place: .home, items: [
            GuideItem("Search YouTube Music", "magnifyingglass", "Type a song, album, artist or playlist and press Return. Tick several songs to download them together.", "Search YouTube Music", "⇧⌘F"),
            GuideItem("Paste a link", "link", "Paste the link of a song or a playlist. For a playlist you choose the songs you want.", "Paste Link", "⇧⌘V"),
            GuideItem("Several links at once", "square.stack", "Paste many links, one on each line, and download them as one group.", "Add Multiple Links…", "⇧⌘B"),
            GuideItem("Suggestions", "sparkles", "For You goes with your whole Crate. Click a folder's name at the top for songs like the ones in it. Refresh brings others.", "Refresh Suggestions", "⌃⌘R"),
            GuideItem("Listen first", "play.circle", "Click a cover to play the song before you download it. The player has the folder and the download button too."),
            GuideItem("More Like This", "like", "The records icon on a song makes a list of songs that go with that one.", "More Like This", "⌃⌘Y"),
            GuideItem("Open in YouTube Music", "arrow.up.right", "The slanted arrow opens the song in your browser, for example to save it to a playlist there.", "Open in YouTube Music", "⌃⌘U"),
            GuideItem("Songs you already have", "checkmark.circle", "A mark like “In House” means the song is on this Mac, in that folder. Click it to hear your file or show it in the Crate."),
            GuideItem("Songs of a DJ set", "waveform.badge.magnifyingglass", "Paste the link of a DJ set. If its page lists the songs, Segue finds each one, and you pick what to download.", "Find Songs in Set…", "⌥⌘F"),
        ]),
        GuideTopic(id: "downloads", title: "Downloads", symbol: "arrow.down.circle", summary: "Where songs go, and what happens on the way.", place: .downloads, items: [
            GuideItem("Save to", "folder", "The Save to menu on Home shows where new songs go. It lists your watched folders, and New Folder… makes another one. Segue remembers the last one."),
            GuideItem("Change the folder later", "folder.badge.gearshape", "Each download has a menu to move it to another folder, also when it is finished.", "Move Download To…", "⌃⌘M"),
            GuideItem("The list of downloads", "list.bullet", "Press Downloads at the top of Home to see what runs, waits, or just finished.", "Show Downloads", "⌥⌘L"),
            GuideItem("Pause everything", "pause.circle", "Hold all downloads, and go on later. If you quit halfway, Segue can resume them the next time.", "Queue", "⌥⌘P"),
            GuideItem("Show in Crate", "music.note.list", "On a finished song, this opens the Crate with the song selected, so you see what mixes with it.", "Show in Crate", "⌘L"),
            GuideItem("Skip Duplicates", "square.on.square.dashed", "Takes waiting songs off the list when you already have them, in any folder.", "Skip Duplicates", "⇧⌘K"),
        ]),
        GuideTopic(id: "crate", title: "Crate", symbol: "music.note.list", summary: "Your music library, with the key, BPM and energy of every song.", place: .crate, items: [
            GuideItem("Watched Folders", "folder.badge.plus", "Tick the folders Segue looks after. New songs in them join the Crate and are analysed by themselves.", "Watched Folders…", "⇧⌘M"),
            GuideItem("Add music by hand", "plus", "Add files or a folder without watching it. You can also drop them on the Studio page.", "Add Music to Crate…", "⇧⌘O"),
            GuideItem("Search and filter", "line.3.horizontal.decrease", "Search by title, artist or tag, and set a BPM range. The chips show Favourites, Added today, Warm up, Peak time and more.", "Search Crate", "⌘F"),
            GuideItem("Folders beside the songs", "sidebar.squares.left", "Click a folder to see only its songs. The folder of the song you play or select is marked.", "Folders in Crate", "⌃⌘E"),
            GuideItem("Make a folder", "folder.badge.plus", "Press + above the folders and type a name. The folder is a real one, inside your main music folder, and Segue watches it from the start.", "New Folder…", "⌥⇧⌘N"),
            GuideItem("Move songs to a folder", "folder", "Drag songs from the list onto a folder. The files move, and notes, cues and playlists stay. File > Undo Move to Folder puts them back.", "Move to Folder…", "⌥⇧⌘M"),
            GuideItem("Moved songs in rekordbox", "arrow.triangle.branch", "rekordbox still looks in the old folder. Choose File > Display All Missing Files there, then Auto Relocate. If it finds none, use Relocate."),
            GuideItem("Edit a song", "slider.horizontal.3", "Change the key, BPM, genre, tags or energy. Select several songs to edit them together.", "Edit", "⌘I"),
            GuideItem("Check a key by ear", "ear", "A “?” after a key means Segue is not sure of it. Play the song and correct the key if it is wrong. Your value stays."),
            GuideItem("Tidy Crate", "wand.and.sparkles", "Cleans names like “03_Artist_-_Title_[FREE DL]”, finds songs added twice, and fills in genres. Your files are never changed.", "Tidy Crate…", "⌥⌘T"),
            GuideItem("Songs you deleted", "trash", "When files are gone from your folders, Segue offers to take them out of the Crate. You can undo it.", "Remove Missing Songs…", "⌃⌥⌘⌫"),
        ]),
        GuideTopic(id: "mixfinder", title: "Mix Finder", symbol: "arrow.left.arrow.right", summary: "The panel beside the Crate. It answers one question: what can I play next?", place: .crate, items: [
            GuideItem("Mixes Well", "checkmark.circle", "Select a song. These songs have the same key or the next one on the wheel, and are easy to blend.", "Mix Finder", "⌃⌘I"),
            GuideItem("Bold Moves", "bolt", "Songs that change the mood. Try these by ear first."),
            GuideItem("Good Mixes", "hand.thumbsup", "Found two songs that sound great together? Save them, with a note. Segue shows the pair again when you select either song.", "Good With…", "⇧⌘G"),
            GuideItem("Try it on the decks", "headphones", "Press Practise on a match to open both songs on the Practice page."),
            GuideItem("Key Wheel", "circle.hexagongrid", "Open it at the bottom of the panel, and click a key to see only songs that mix with it."),
        ]),
        GuideTopic(id: "hotcues", title: "Hot Cues", symbol: "square.grid.4x3.fill", summary: "Places in a song to jump to, on the pads A to H. Set them here, then send them to rekordbox.", place: .crate, items: [
            GuideItem("See a song's cues", "flag", "Select a song in the Crate and open Hot Cues beside it. The waveform above the pads shows where each one is, and the time under the pointer.", "Show Hot Cues", "⇧⌘C"),
            GuideItem("Set by the analysis", "wand.and.stars", "Every analysed song gets Start, Build-up, Drop, Breakdown, Drop 2 and Mix out, where it has them. Listen to them once: they are suggestions."),
            GuideItem("What the letters mean", "character.book.closed", "A Start, B Build-up, C Drop, D Breakdown, E Drop 2, F Mix out. They are the same in every song. G and H are free for you."),
            GuideItem("Set your own", "hand.tap", "Play to the place and press an empty pad, or a key from 1 to 8. A pad with a cue plays from it."),
            GuideItem("Snap to Beat", "metronome", "A cue you set or move goes exactly on the nearest beat, so it starts in time when you hit the pad. Switch it off for a place between two beats.", "Snap to Beat", "⌥⇧⌘S"),
            GuideItem("Move, name, delete", "arrow.left.and.right", "Drag a letter on the waveform, or move the open cue beat by beat. Under the pads, choose a usual name or type your own.", "Move Cue One Beat Later", "⌃⌘→"),
            GuideItem("Outlined or filled", "a.square", "An outlined letter is Segue's suggestion. A filled one is yours, and no analysis changes it."),
            GuideItem("Start over", "arrow.uturn.backward", "Suggest Cues brings back what Segue suggested. It asks before it replaces a cue of yours. The curved arrow beside a name does it for one cue.", "Suggest Cues", "⌥⌘C"),
            GuideItem("See cues in the list", "waveform", "Every song in the Crate shows a small waveform with its cues. In a small window, a flag marks the songs with your own. My cues above the list shows only those."),
            GuideItem("Export to rekordbox", "square.and.arrow.up", "Press Export over the Crate. Send one song, a folder, a playlist, or the whole Crate with a playlist for each folder. Segue then says what to press in rekordbox.", "Export to rekordbox…", "⌥⌘X"),
            GuideItem("New songs in rekordbox", "plus.circle", "Export the whole Crate again. In rekordbox, press the round arrow beside rekordbox xml, right-click the playlist, choose Import Playlist and press OK."),
            GuideItem("Changed cues in rekordbox", "arrow.triangle.2.circlepath", "Export again and press the round arrow. Select the songs under rekordbox xml, right-click and choose Import To Collection. It replaces their cues there."),
            GuideItem("An extra cue on pad G", "g.square", "rekordbox adds it, on the first beat. In its Preferences > Analysis > CUE Analysis, switch off Set CUE during analysis. Then update the cues as above."),
            GuideItem("Keep what rekordbox has", "lock", "Save your library there with File > Export Collection in xml format and choose that file in the export. Its cues and ratings stay."),
        ]),
        GuideTopic(id: colors, title: "Keys and Colors", symbol: "paintpalette", summary: "In Segue a color always means a musical key. Songs with colors that look alike mix well.", place: nil, items: [
            GuideItem("Key", "circle.hexagongrid", "Shown as a name and a code, like “Em · 9A”. The same code, one number up or down, or the other letter with the same number all fit together."),
            GuideItem("BPM", "metronome", "The speed of a song in beats per minute. The closer two songs are, the easier it is to match their beats."),
            GuideItem("Energy", "flame", "From 1, calm, to 10, peak time. Segue works it out from the sound. Use it to sort your own songs."),
            GuideItem("The waveform", "waveform", "The shades show the lows, the mids and the highs. The highs stand out the most."),
            GuideItem("Phrases", "ruler", "The lines on a waveform mark every 8 bars. Small arrows mark a clear change, like a drop or a break. Start the next song on a line."),
        ]),
        GuideTopic(id: "player", title: "Player", symbol: "play.circle", summary: "Play a song on any page. The player at the bottom is about that one song.", place: nil, items: [
            GuideItem("Play and pause", "playpause", "Click a cover to play the song. Click the waveform to jump to a place in it.", "Play or Pause", "Space"),
            GuideItem("Jump by phrase", "forward.end", "Go 8 bars on or back, to find the drop or the end quickly.", "Next Phrase", "⌥⌘→"),
            GuideItem("Loop, cues and speed", "repeat", "Repeat a few beats, jump to a hot cue from the flag, and change the playing speed."),
            GuideItem("Full Player", "arrow.up.left.and.arrow.down.right", "Fills the window with the cover and the waveform behind it. Press Esc to go back.", "Full Player", "⌃⌘P"),
            GuideItem("Show in Crate", "music.note.list", "See the songs that mix well with the one that plays.", "Show Playing Song in Crate", "⌃⌘L"),
            GuideItem("The next song", "text.line.first.and.arrowtriangle.forward", "When a song from the Crate ends, the next one in the list plays, with your search and filters.", "Play Next Song in Crate", "⌃⌘N"),
        ]),
        GuideTopic(id: "practice", title: "Studio and Practice", symbol: "headphones", summary: "Studio shows what to do next. Practice puts two songs on the decks.", place: .practice, items: [
            GuideItem("Your next mix", "square.grid.2x2", "Studio shows a pair up close, with the time to start the second song. Start Practice opens it.", "Start Practice", "⌘J"),
            GuideItem("Choose the songs", "arrow.triangle.2.circlepath", "New Pair picks two songs that fit. Change… picks a song for one deck, with the best matches first.", "Change Deck A…", "⌃⌘1"),
            GuideItem("Follow the steps", "list.number", "Pick 8, 16 or 32 bars. The picture and the steps show when to start the second song and when to swap the bass."),
            GuideItem("Use a timer", "timer", "Practise for 5 to 45 minutes. The timer tells you when to beatmatch, blend and review."),
            GuideItem("Rate each mix", "face.smiling", "Say how it went. Hard pairs come back soon, good ones later.", "Next Practice Pair", "⇧⌘J"),
            GuideItem("Save the pair", "hand.thumbsup", "Sounds great? Save it as a Good Mix, with a note about where to start.", "Save Decks as Good Mix", "⌃⌘G"),
        ]),
        GuideTopic(id: "playlists", title: "Playlists", symbol: "rectangle.stack", summary: "Keep songs together. Playlists live in Segue, and your files stay where they are.", place: .playlists, items: [
            GuideItem("Make a playlist", "plus", "Give it a name, then add songs from the Crate. A song can be in as many playlists as you like.", "New Playlist…", "⇧⌘N"),
            GuideItem("Add a song", "text.badge.plus", "Select a song in the Crate and use the playlist button in the Mix Finder.", "Add Track to", "⇧⌘L"),
            GuideItem("Good Mixes", "hand.thumbsup", "All the pairs you saved, with your notes. Press Practise to play one again."),
            GuideItem("Make a set from it", "list.number", "The More menu of a playlist turns it into a set, ready to put in order."),
        ]),
        GuideTopic(id: "sets", title: "Sets", symbol: "list.number", summary: "Plan the order of the songs you will play, and check every join.", place: .sets, items: [
            GuideItem("Make a set", "plus", "Start with an empty one and add songs, in the order you want to play them.", "New Set…", "⌥⌘N"),
            GuideItem("Let Segue make one", "wand.and.sparkles", "Choose a length, tempo and genre. Segue builds a set from your Crate.", "Generate Set…", "⌥⌘G"),
            GuideItem("Check the joins", "checkmark.circle", "Between two songs you see if the change is smooth, bold or risky. Practise any join from there."),
            GuideItem("Suggest Order", "arrow.up.arrow.down", "Puts the songs in an order that keeps the joins smooth. Undo Order brings yours back.", "Suggest Set Order", "⌥⌘O"),
            GuideItem("Export as a playlist file", "square.and.arrow.up", "Saves the order as a file that other music apps can open.", "Export Set as Playlist…", "⇧⌘E"),
            GuideItem("Export with the music", "folder", "Copies the songs, numbered, into one folder with the playlist.", "Export Set as Folder…", "⌥⇧⌘E"),
        ]),
        GuideTopic(id: "learn", title: "Learn", symbol: "graduationcap", summary: "Get to know a DDJ-FLX4 controller, one control at a time.", place: .learn, items: [
            GuideItem("Deck", "dial.low", "A controller you can use on screen. Turn, push and press, and read what each part does. It makes no sound.", "Deck Guide", "⌥⌘1"),
            GuideItem("Drills", "checklist", "Short exercises for the real controller, with two songs from your Crate.", "Drills", "⌥⌘2"),
            GuideItem("Glossary", "character.book.closed", "What the words of DJs mean, from beatmatching to phrases.", "Glossary", "⌥⌘3"),
        ]),
        GuideTopic(id: "settings", title: "Settings", symbol: "gearshape", summary: "Make Segue fit the way you work.", place: .settings, items: [
            GuideItem("General", "gearshape", "The save folder, how many songs download at once, a speed limit, the audio format, and the browser for links."),
            GuideItem("Appearance", "circle.lefthalf.filled", "Light, dark, or like your Mac. The accent takes the key color of the song that plays, or one color you pick."),
            GuideItem("Downloader", "arrow.down.circle", "The tool that fetches songs. It updates by itself, once a day.", "Update Downloader", "⌥⌘U"),
            GuideItem("Hide the sidebar", "sidebar.left", "More room for the page, for example with Segue beside rekordbox.", "Sidebar", "⌃⌘S"),
        ]),
        GuideTopic(id: "help", title: "Fix a Problem", symbol: "lifepreserver", summary: "The usual problems, and what to do.", place: nil, items: [
            GuideItem("A download fails", "exclamationmark.triangle", "YouTube refuses some downloads at random. Segue tries again by itself, then shows Retry. Wait a little, then press it.", "Retry Download", "⇧⌘R"),
            GuideItem("Every download fails", "arrow.down.circle", "Update the Downloader first. If YouTube asks for a sign-in, try another network. Segue never signs in.", "Update Downloader", "⌥⌘U"),
            GuideItem("New songs are not in the Crate", "folder.badge.questionmark", "Check that their folder is ticked in Watched Folders, then look again.", "Check for New Songs", "⇧⌘U"),
            GuideItem("A key or BPM looks wrong", "ear", "It is an estimate. Correct it in Edit Track, or have the song analysed again.", "Analyse Track Again", "⌥⌘A"),
            GuideItem("A file is missing", "questionmark.folder", "If you moved it, press Relink in the Mix Finder and show Segue where it is. Renamed folders are followed by themselves."),
            GuideItem("What you may download", "hand.raised", "Segue is for learning and private practice. Download only music you are allowed to keep, and support the artists."),
        ]),
        GuideTopic(id: shortcuts, title: "Keyboard Shortcuts", symbol: "keyboard", summary: "The ones you will use most. The menus show all of them.", place: nil, items: []),
    ]

    public static func topic(_ id: String?) -> GuideTopic? { topics.first { $0.id == id } }

    /// Going from page to page. The other shortcuts come from the topics.
    public static let pages: [GuideItem.Command] = [
        .init(name: "Home", keys: "⌘1"), .init(name: "Studio", keys: "⌘0"), .init(name: "Show Crate", keys: "⌘2"),
        .init(name: "Practice", keys: "⌘5"), .init(name: "Show Playlists", keys: "⌘7"), .init(name: "Show Sets", keys: "⌘4"),
        .init(name: "Show Learn", keys: "⌘3"), .init(name: "Show Guide", keys: "⌘6"),
    ]

    public struct ShortcutGroup: Identifiable, Equatable, Sendable {
        public let title: String
        public let rows: [Row]
        public var id: String { title }

        public struct Row: Identifiable, Equatable, Sendable {
            public let title: String
            public let keys: String
            public var id: String { title + keys }
        }
    }

    /// Every shortcut of the Guide, once, under its topic.
    public static let shortcutGroups: [ShortcutGroup] = {
        var seen = Set<String>()
        let titles = ["Home", "Studio", "Crate", "Practice", "Playlists", "Sets", "Learn", "Guide"]
        var groups = [ShortcutGroup(title: "Pages", rows: zip(titles, pages).map { .init(title: $0, keys: $1.keys) })]
        for topic in topics {
            let rows = topic.items.compactMap { item -> ShortcutGroup.Row? in
                guard let command = item.command, seen.insert(command.keys).inserted else { return nil }
                return .init(title: item.title, keys: command.keys)
            }
            if !rows.isEmpty { groups.append(ShortcutGroup(title: topic.title, rows: rows)) }
        }
        return groups
    }()

    public struct Hit: Identifiable, Equatable, Sendable {
        public let topic: GuideTopic
        public let item: GuideItem
        public var id: String { topic.id + "/" + item.id }
    }

    /// The items that have every word, those with the words in the title first.
    public static func search(_ text: String) -> [Hit] {
        func plain(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = plain(text).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let hits = topics.flatMap { topic in topic.items.map { Hit(topic: topic, item: $0) } }
            .filter { hit in
                let all = plain([hit.item.title, hit.item.text, hit.topic.title, hit.item.command?.name ?? ""].joined(separator: " "))
                return words.allSatisfy(all.contains)
            }
        func isInTitle(_ hit: Hit) -> Bool { let title = plain(hit.item.title); return words.allSatisfy(title.contains) }
        return hits.filter(isInTitle) + hits.filter { !isInTitle($0) }
    }
}
