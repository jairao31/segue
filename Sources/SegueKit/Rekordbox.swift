import Foundation

/// The library file that rekordbox writes with File > Export Collection in xml format.
/// Segue reads it to keep what is already set there, and writes one in the same format for rekordbox to import.
public struct RekordboxLibrary: @unchecked Sendable {
    /// Read once and never changed after that. Songs that go into a new file are copied.
    private let songs: [String: XMLElement]
    private let byName: [String: [String]]
    public let version: String

    public var count: Int { songs.count }

    public enum Trouble: Error { case notALibrary }

    public init(data: Data) throws {
        let document = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
        guard let root = document.rootElement(), root.name == "DJ_PLAYLISTS", let collection = root.elements(forName: "COLLECTION").first else { throw Trouble.notALibrary }
        version = root.elements(forName: "PRODUCT").first?.attribute(forName: "Version")?.stringValue ?? ""
        var songs: [String: XMLElement] = [:], byName: [String: [String]] = [:]
        for song in collection.elements(forName: "TRACK") {
            guard let path = song.attribute(forName: "Location")?.stringValue.flatMap(Self.path(of:)) else { continue }
            let key = Self.key(path)
            if songs.updateValue(song, forKey: key) == nil { byName[(key as NSString).lastPathComponent, default: []].append(key) }
        }
        self.songs = songs
        self.byName = byName
    }

    /// What rekordbox knows about the file of a song.
    public enum Match: Equatable, Sendable {
        case known
        /// The same file name, in a folder where it is no longer: its old path. Importing makes a second song in rekordbox.
        case moved(from: String)
        case new
    }

    public func match(_ path: String, exists: (String) -> Bool) -> Match {
        let key = Self.key(path)
        if songs[key] != nil { return .known }
        guard let old = byName[(key as NSString).lastPathComponent]?.first(where: { !exists($0) }) else { return .new }
        return .moved(from: old)
    }

    fileprivate func song(at path: String) -> XMLElement? { songs[Self.key(path)] }

    /// The bars of a song as rekordbox has them. Nil when it is not there, or its tempo changes.
    public func grid(of path: String) -> RekordboxGrid? {
        guard let song = song(at: path) else { return nil }
        let marks = song.elements(forName: "TEMPO")
        guard marks.count == 1, let mark = marks.first, let start = Self.number(mark, "Inizio"), let bpm = Self.number(mark, "Bpm"), bpm > 0,
              mark.attribute(forName: "Metro")?.stringValue ?? "4/4" == "4/4", let beat = Self.number(mark, "Battito") else { return nil }
        return RekordboxGrid(first: start - (beat - 1) * 60 / bpm, bpm: bpm)
    }

    private static func number(_ element: XMLElement, _ name: String) -> Double? { element.attribute(forName: name)?.stringValue.flatMap(Double.init) }

    // MARK: File locations

    /// "file://localhost/Users/me/#DJ/A%20song.mp3" for /Users/me/#DJ/A song.mp3, spelled the way rekordbox does.
    public static func location(of path: String) -> String {
        "file://localhost" + path.precomposedStringWithCanonicalMapping.utf8.map { byte in
            plain.contains(byte) ? String(UnicodeScalar(byte)) : "%" + String(format: "%02x", byte)
        }.joined()
    }

    public static func path(of location: String) -> String? {
        guard location.hasPrefix("file://localhost/") else { return nil }
        return String(location.dropFirst("file://localhost".count)).removingPercentEncoding
    }

    private static let plain = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/-.#:,()+@!$_~".utf8)
    /// macOS does not tell capitals apart, and spells é in two ways.
    private static func key(_ path: String) -> String { path.precomposedStringWithCanonicalMapping.lowercased() }
}

/// A steady beat: the first beat of a bar, and the tempo.
public struct RekordboxGrid: Equatable, Sendable {
    public var first: Double
    public var bpm: Double

    public init(first: Double, bpm: Double) { self.first = first; self.bpm = bpm }

    /// The nearest line of this many beats.
    public func nearest(_ time: Double, beats: Double) -> Double {
        let length = beats * 60 / bpm
        let place = first + ((time - first) / length).rounded() * length
        // A song can start before the first full bar.
        return place < 0 ? place + length : place
    }
}

/// One song for the file, with its cues.
public struct RekordboxSong: Sendable {
    public var path: String
    public var title: String
    public var artist: String
    public var genre: String
    public var seconds: Int
    public var cues: [HotCue]
    /// Where rekordbox last saw the file, when it moved.
    public var oldPath: String?

    public init(path: String, title: String, artist: String, genre: String = "", seconds: Int, cues: [HotCue], oldPath: String? = nil) {
        self.oldPath = oldPath; self.path = path; self.title = title; self.artist = artist; self.genre = genre; self.seconds = seconds; self.cues = cues
    }
}

/// One playlist in the file, with the paths of its songs.
public struct RekordboxPlaylist: Equatable, Sendable {
    public var name: String
    public var paths: [String]

    public init(_ name: String, _ songs: [RekordboxSong]) { self.name = name; paths = songs.map(\.path) }

    /// One playlist for each folder, in the order of the folders. Songs outside all of them go into a last one,
    /// or into one with everything when there are no folders. rekordbox allows each name only once.
    public static func perFolder(_ songs: [RekordboxSong], folders: [String], folder: [String: String]) -> [RekordboxPlaylist] {
        let named = folders.filter { !$0.isEmpty }
        let inside = Dictionary(grouping: songs) { song in folder[song.path].flatMap { named.contains($0) ? $0 : nil } ?? "" }
        var lists = named.compactMap { name in inside[name].map { RekordboxPlaylist(name, $0) } }
        if let rest = inside[""] {
            let name = lists.isEmpty ? "Segue" : "Other Songs"
            if let same = lists.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) { lists[same].paths += rest.map(\.path) }
            else { lists.append(RekordboxPlaylist(name, rest)) }
        }
        return lists
    }
}

public enum RekordboxFile {
    /// Each kind of cue gets its own color in rekordbox, the same in every song. These are from rekordbox's own palette.
    static func color(_ cue: HotCue) -> (Int, Int, Int) {
        switch cue.pad {
        case 0: (40, 226, 20)
        case 1: (170, 114, 255)
        case 2, 4: (255, 140, 0)
        case 3: (69, 172, 219)
        case 5: (125, 193, 61)
        default: (255, 55, 111)
        }
    }

    /// The file for rekordbox: each song once, and the playlists they are in.
    public static func make(_ songs: [RekordboxSong], playlists: [RekordboxPlaylist], library: RekordboxLibrary?) -> Data {
        let root = element("DJ_PLAYLISTS", [("Version", "1.0.0")])
        root.addChild(element("PRODUCT", [("Name", "rekordbox"), ("Version", library?.version ?? ""), ("Company", "AlphaTheta")]))
        let collection = element("COLLECTION", [("Entries", "\(songs.count)")])
        var ids: [String: String] = [:]
        var used = Set<String>(), next = 1
        for song in songs {
            let known = song.oldPath ?? song.path
            let track = library?.song(at: known).flatMap { $0.copy() as? XMLElement } ?? new(song)
            if song.oldPath != nil {
                track.removeAttribute(forName: "Location")
                track.addAttribute(attribute("Location", RekordboxLibrary.location(of: song.path)))
            }
            var id = track.attribute(forName: "TrackID")?.stringValue ?? ""
            while id.isEmpty || used.contains(id) { id = "\(next)"; next += 1 }
            used.insert(id)
            track.removeAttribute(forName: "TrackID")
            track.addAttribute(attribute("TrackID", id))
            put(song.cues, into: track, grid: library?.grid(of: known))
            collection.addChild(track)
            ids[song.path] = id
        }
        root.addChild(collection)
        let lists = element("PLAYLISTS", []), top = element("NODE", [("Type", "0"), ("Name", "ROOT"), ("Count", "\(playlists.count)")])
        for playlist in playlists {
            let keys = playlist.paths.compactMap { ids[$0] }
            let list = element("NODE", [("Name", playlist.name), ("Type", "1"), ("KeyType", "0"), ("Entries", "\(keys.count)")])
            for key in keys { list.addChild(element("TRACK", [("Key", key)])) }
            top.addChild(list)
        }
        lists.addChild(top); root.addChild(lists)
        let document = XMLDocument(rootElement: root)
        document.version = "1.0"
        document.characterEncoding = "UTF-8"
        return document.xmlData(options: [.nodePrettyPrint])
    }

    /// Segue's cues go on their pads. A pad keeps what rekordbox has when Segue only has a suggestion for it,
    /// except the cue that rekordbox itself puts at the start of every song. Memory cues are never touched.
    private static func put(_ cues: [HotCue], into track: XMLElement, grid: RekordboxGrid?) {
        for cue in cues {
            let there = track.elements(forName: "POSITION_MARK").filter { $0.attribute(forName: "Num")?.stringValue == "\(cue.pad)" }
            if !cue.isMine, there.contains(where: { $0.attribute(forName: "Name")?.stringValue != "1.1Bars" }) { continue }
            for mark in there { track.removeChild(at: mark.index) }
            var time = cue.time
            // Segue's beat can be a few milliseconds off. A cue beside a beat goes on it, one between two beats stays there.
            // A suggestion always belongs to the start of a bar, and rekordbox knows the bars better.
            if let grid, !cue.isMine { time = grid.nearest(time, beats: 4) }
            else if let beat = grid?.nearest(time, beats: 1), abs(beat - time) < 0.03 { time = beat }
            let color = color(cue)
            track.addChild(element("POSITION_MARK", [
                ("Name", cue.name), ("Type", "0"), ("Start", String(format: "%.3f", time)), ("Num", "\(cue.pad)"),
                ("Red", "\(color.0)"), ("Green", "\(color.1)"), ("Blue", "\(color.2)"),
            ]))
        }
    }

    private static func new(_ song: RekordboxSong) -> XMLElement {
        let kinds = ["mp3": "MP3 File", "m4a": "M4A File", "aac": "M4A File", "wav": "WAV File", "aif": "AIFF File", "aiff": "AIFF File", "flac": "FLAC File"]
        return element("TRACK", [
            ("Name", song.title), ("Artist", song.artist), ("Genre", song.genre),
            ("Kind", kinds[(song.path as NSString).pathExtension.lowercased()] ?? ""), ("TotalTime", "\(song.seconds)"),
            ("Location", RekordboxLibrary.location(of: song.path)),
        ])
    }

    private static func element(_ name: String, _ attributes: [(String, String)]) -> XMLElement {
        let new = XMLElement(name: name)
        for (name, value) in attributes { new.addAttribute(attribute(name, value)) }
        return new
    }

    private static func attribute(_ name: String, _ value: String) -> XMLNode {
        // Letters XML does not allow would make rekordbox refuse the whole file.
        let clean = String(String.UnicodeScalarView(value.unicodeScalars.filter { $0.value >= 32 && $0.value != 0xFFFE && $0.value != 0xFFFF }))
        return XMLNode.attribute(withName: name, stringValue: clean) as! XMLNode
    }
}
