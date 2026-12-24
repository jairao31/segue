import AppKit

extension NSApplication {
    /// The list or table of the page in the main window, not the sidebar.
    var pageTable: NSTableView? {
        func table(in view: NSView?) -> NSTableView? {
            guard let view else { return nil }
            if let table = view as? NSTableView, table.enclosingScrollView?.frame.width ?? 0 > 400 { return table }
            return view.subviews.lazy.compactMap { table(in: $0) }.first
        }
        return table(in: windows.first { $0.canBecomeMain && !$0.isSheet }?.contentView)
    }
}

extension NSTableView {
    func shows(row: Int) -> Bool { row >= 0 && row < numberOfRows && visibleRect.contains(rect(ofRow: row)) }

    /// Scrolls a row to the middle. True when it was in view already, so call it until then:
    /// rows that are not drawn yet have a guessed height, and the first try can land a few rows off.
    func center(row: Int) -> Bool {
        guard row >= 0, row < numberOfRows else { return false }
        if shows(row: row) { return true }
        let place = rect(ofRow: row)
        scrollToVisible(place.insetBy(dx: 0, dy: -max(0, (visibleRect.height - place.height) / 2)))
        return false
    }
}
