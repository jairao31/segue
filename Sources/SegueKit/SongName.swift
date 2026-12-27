import Foundation

/// A song's name taken apart, so the same song is found under different spellings:
/// "Lane 8 - Run (feat. Kasablanca) [Official Audio]" and "Run" by "Lane 8, Kasablanca".
/// Written without regular expressions: they took ten times as long, and every download reads the whole Crate.
struct SongName: Equatable, Sendable {
    /// The name alone, as letters and digits.
    var core: String
    /// What makes this version special: "extendedmix", "timengelhardtremix". Empty for the plain song.
    var version: String
    var artists: Set<String>

    init(artist: String, title: String) {
        var title = title, named: String?
        // "Artist - Title", unless what comes after the dash only names a version: "Run - Extended Mix".
        while let dash = title.range(of: " - ") {
            let after = String(title[dash.upperBound...])
            if Self.isVersion(after) { title = title[..<dash.lowerBound] + " (" + after + ")"; continue }
            named = String(title[..<dash.lowerBound])
            title = after
        }
        // A title that names its artist was often posted by a label, and a label has many songs of one name.
        var people = [named ?? artist], versions: [String] = []
        var (plain, extras) = Self.brackets(in: title)
        for extra in extras {
            if let guests = Self.guests(in: extra), guests.before.isEmpty { people.append(guests.names) }
            else if !Self.isNoise(extra) { versions.append(extra) }
        }
        if let guests = Self.guests(in: plain) { people.append(guests.names); plain = guests.before }
        let name = DuplicateFinder.normalize(plain)
        // A name that is all in brackets stays as it is.
        core = name.isEmpty ? DuplicateFinder.normalize(title) : name
        version = name.isEmpty ? "" : DuplicateFinder.normalize(versions.joined())
        artists = Set(people.flatMap(Self.split))
    }

    private static let versionWords: Set<String> = ["mix", "remix", "edit", "version", "extended", "radio", "original", "dub", "instrumental", "acoustic", "live", "rework", "remaster", "remastered", "bootleg", "vip"]
    private static let noise: Set<String> = ["official", "video", "audio", "visualizer", "visualiser", "lyric", "lyrics", "hd", "hq", "4k", "explicit", "music", "clip"]
    private static let guestWords: Set<String> = ["feat", "feat.", "ft", "ft.", "featuring"]
    private static let joiners: Set<String> = guestWords.union(["x", "and", "vs", "vs.", "with"])
    private static let commas: Set<Character> = [",", "，", ";", "&", "+"]

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// "Extended Mix", but not "Glacier [Extended Mix]", which is a name with its version.
    private static func isVersion(_ text: String) -> Bool {
        !text.contains(where: { "([".contains($0) }) && words(text).last.map(versionWords.contains) == true
    }

    /// "Official Video" and "Siona Records" say nothing about the song.
    private static func isNoise(_ text: String) -> Bool {
        let words = words(text)
        return words.allSatisfy(noise.contains) || ["records", "recordings"].contains(words.last)
    }

    /// The text outside round and square brackets, and what each pair holds.
    private static func brackets(in text: String) -> (plain: String, extras: [String]) {
        var plain = "", extras: [String] = [], inside = "", depth = 0
        for letter in text {
            switch letter {
            case "(", "[":
                depth += 1
                if depth > 1 { inside.append(" ") }
            case ")" where depth > 0, "]" where depth > 0:
                depth -= 1
                if depth == 0 { extras.append(inside); inside = ""; plain.append(" ") }
            default:
                if depth > 0 { inside.append(letter) } else { plain.append(letter) }
            }
        }
        // A bracket that never closes.
        return (depth > 0 ? plain + " " + inside : plain, extras)
    }

    private static func guests(in text: String) -> (before: String, names: String)? {
        let parts = text.split(whereSeparator: \.isWhitespace)
        guard let mark = parts.firstIndex(where: { guestWords.contains($0.lowercased()) }), mark + 1 < parts.count else { return nil }
        return (parts[..<mark].joined(separator: " "), parts[(mark + 1)...].joined(separator: " "))
    }

    private static func split(_ people: String) -> [String] {
        let people = people.hasSuffix(" - Topic") ? String(people.dropLast(8)) : people
        return people.split(whereSeparator: commas.contains).flatMap { part in
            part.split(whereSeparator: \.isWhitespace).split { joiners.contains($0.lowercased()) }.map { DuplicateFinder.normalize($0.joined()) }
        }.filter { !$0.isEmpty }
    }
}
