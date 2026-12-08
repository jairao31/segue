import AppKit
@preconcurrency import UserNotifications

/// Overall progress on the Dock icon, and a note when a run of downloads ends while Segue is in the background.
@MainActor
final class DockProgress {
    static let shared = DockProgress()

    private let bar = NSProgressIndicator()
    private let tile = NSImageView()
    /// True while the Dock icon shows a progress bar. The self-test reads this.
    private(set) var isShowing = false
    private var wasActive = false
    private var finishedInRun = 0

    private init() {
        bar.style = .bar
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1
    }

    /// Call whenever downloads change. `fraction` is nil when nothing is active.
    func update(fraction: Double?, finished: Int) {
        if let fraction {
            show(fraction)
            wasActive = true
            finishedInRun = max(finishedInRun, finished)
        } else {
            hide()
            if wasActive, finishedInRun > 0 { notify(count: finishedInRun) }
            wasActive = false
            finishedInRun = 0
        }
    }

    private func show(_ fraction: Double) {
        let dock = NSApp.dockTile
        if !isShowing {
            tile.image = NSApp.applicationIconImage
            let size = dock.size
            tile.frame = NSRect(origin: .zero, size: size)
            bar.frame = NSRect(x: 8, y: 8, width: size.width - 16, height: 16)
            tile.addSubview(bar)
            dock.contentView = tile
            isShowing = true
        }
        bar.doubleValue = fraction
        dock.display()
    }

    private func hide() {
        guard isShowing else { return }
        NSApp.dockTile.contentView = nil
        NSApp.dockTile.display()
        isShowing = false
    }

    private func notify(count: Int) {
        // Only when Segue is in the background, and never from tests or snapshots.
        guard !NSApp.isActive, !Store.isOverridden else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Segue"
            content.body = count == 1 ? "1 download finished" : "\(count) downloads finished"
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }
}
