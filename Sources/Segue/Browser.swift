import AppKit
import UniformTypeIdentifiers

/// The browser that opens Segue's links. The Mac's default one, unless the person picks another in Settings > General.
struct Browser: Identifiable, Equatable {
    /// The app's bundle id, which stays the same after an update or a move.
    let id: String
    let name: String
    let app: URL

    /// The browsers on this Mac, by name. Test browsers that tools keep in their caches are left out.
    static func installed() -> [Browser] {
        let pages = Set(NSWorkspace.shared.urlsForApplications(toOpen: .html))
        var seen: Set<String> = []
        return NSWorkspace.shared.urlsForApplications(toOpen: probe)
            .filter { pages.contains($0) && !$0.path.contains("/Library/Caches/") }
            .compactMap(browser)
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static var macDefault: Browser? { NSWorkspace.shared.urlForApplication(toOpen: probe).flatMap(browser) }

    /// The picked browser. Nil for the Mac's default, and when the picked one is no longer on this Mac.
    static var chosen: Browser? {
        guard let id = Preferences.browser else { return nil }
        return installed().first { $0.id == id }
    }

    static func open(_ link: URL) {
        guard let chosen else { NSWorkspace.shared.open(link); return }
        Task {
            do { _ = try await NSWorkspace.shared.open([link], withApplicationAt: chosen.app, configuration: .init()) }
            catch { NSWorkspace.shared.open(link) }
        }
    }

    private static let probe = URL(string: "https://music.youtube.com")!

    private static func browser(_ app: URL) -> Browser? {
        guard let id = Bundle(url: app)?.bundleIdentifier else { return nil }
        let name = FileManager.default.displayName(atPath: app.path)
        return Browser(id: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, app: app)
    }
}
