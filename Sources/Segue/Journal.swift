import Foundation
import SegueKit
import Observation

@Observable final class Journal {
    private(set) var entries: [PracticeLog] = []
    private(set) var revisit = Set<UUID>()
    private let url: URL
    private var loadError: Error?
    init() {
        url = Store.url.appendingPathExtension("practice.json")
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                entries = try JSONDecoder().decode([PracticeLog].self, from: Data(contentsOf: url))
                update()
            } catch { loadError = error }
        }
    }
    func add(_ log: PracticeLog) throws {
        if let loadError { throw loadError }
        let next = [log] + entries
        try JSONEncoder().encode(next).write(to: url, options: .atomic)
        entries = next
        update()
    }
    /// Pairs whose time to play again has come, the most overdue first.
    var due: [PracticeMemory.Due] { PracticeMemory.due(entries) }
    var progress: PracticeMemory.Progress { PracticeMemory.progress(entries) }

    private func update() {
        var seen = Set<String>()
        revisit = []
        for row in entries where seen.insert(row.a.uuidString + row.b.uuidString).inserted && row.rating <= 2 {
            revisit.formUnion([row.a, row.b])
        }
    }
}
