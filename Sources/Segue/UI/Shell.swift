import AppKit
import SwiftUI

/// Segue draws its whole window: sidebar, top bar, and page. There is no system toolbar, because in full screen
/// macOS moves a toolbar to a window of its own with its own gray background, and the app would look different there.
enum Shell {
    static let barHeight: CGFloat = 52
    static let sidebarWidth: CGFloat = 208
    /// Room for the close, minimize, and zoom buttons.
    static let windowButtons: CGFloat = 100
}

extension View {
    /// The bar at the top of a page. Without content it is an empty strip to move the window by.
    func topBar<Content: View>(@ViewBuilder _ content: () -> Content) -> some View { modifier(TopBar(items: content())) }
    func topBar() -> some View { topBar { Spacer(minLength: 0) } }
}

private struct TopBar<Items: View>: ViewModifier {
    @Environment(AppModel.self) private var model
    let items: Items

    func body(content: Content) -> some View {
        content.safeAreaBar(edge: .top, spacing: 0) {
            HStack(spacing: Space.sm) {
                if !model.showsSidebar { SidebarButton().padding(.leading, Shell.windowButtons - Space.margin).padding(.trailing, Space.sm) }
                items
            }
            .padding(.horizontal, Space.margin)
            .frame(maxWidth: .infinity).frame(height: Shell.barHeight)
            .background { WindowHandle() }
        }
    }
}

/// An empty part of the window's top. Drag it to move the window, double-click it to zoom.
struct WindowHandle: View {
    var body: some View {
        Color.clear.contentShape(.rect)
            .gesture(WindowDragGesture())
            .simultaneousGesture(TapGesture(count: 2).onEnded { NSApp.keyWindow?.performZoom(nil) })
            .allowsWindowActivationEvents(true)
            .accessibilityHidden(true)
    }
}

/// The title of a page that has its controls in the top bar.
struct BarTitle: View {
    let title: String
    var detail = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(.secondary).monospacedDigit().help(detail) }
        }.lineLimit(1)
    }
}

struct SidebarButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var hovering = false

    var body: some View {
        Button { withAnimation(still ? nil : Light.quick) { model.showsSidebar.toggle() } } label: {
            Image(systemName: "sidebar.left").foregroundStyle(.secondary)
                .frame(width: 32, height: 24)
                .background(hovering ? Light.raisedHover : Light.raised, in: .rect(cornerRadius: Space.sm))
                .contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .help(model.showsSidebar ? "Hide the sidebar (⌃⌘S)" : "Show the sidebar (⌃⌘S)")
        .accessibilityLabel(model.showsSidebar ? "Hide Sidebar" : "Show Sidebar")
    }
}

/// A search field with a button that clears it. Escape clears it too.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    /// Changes when a menu command asks for the field.
    var focusRequest = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).textFieldStyle(.plain).focused($isFocused)
                .onExitCommand { if text.isEmpty { isFocused = false } else { text = "" } }
            if !text.isEmpty {
                Button("Clear Search", systemImage: "xmark.circle.fill") { text = "" }
                    .buttonStyle(.plain).labelStyle(.iconOnly).foregroundStyle(.secondary).help("Clear the search (Esc)")
            }
        }
        .padding(.horizontal, Space.md).frame(height: 32)
        .background(Light.raised, in: .capsule)
        .overlay { Capsule().strokeBorder(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 1).allowsHitTesting(false) }
        .contentShape(.capsule).onTapGesture { isFocused = true }
        .onChange(of: focusRequest) { isFocused = true }
    }
}

extension View {
    /// Puts the close, minimize, and zoom buttons in the middle of the top bar, inside the sidebar's pane.
    /// SwiftUI has no setting for it. If macOS changes these views, the buttons go back to the corner and nothing else changes.
    func windowButtonsInBar() -> some View { background(WindowButtons().accessibilityHidden(true)) }
}

private struct WindowButtons: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        private var observers: [any NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            // macOS puts them back in the corner at each of these moments.
            observers = [NSWindow.didResizeNotification, NSWindow.didExitFullScreenNotification, NSWindow.didBecomeKeyNotification,
                         NSWindow.didResignKeyNotification, NSWindow.didEndSheetNotification].map {
                NotificationCenter.default.addObserver(forName: $0, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.place() }
                }
            }
            // It also puts them back whenever it lays out its own bar.
            if let close = window.standardWindowButton(.closeButton) {
                close.postsFrameChangedNotifications = true
                observers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: close, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.placeSoon() }
                })
            }
            placeSoon()
        }

        /// After the layout that is running now.
        private func placeSoon() { Task { @MainActor [weak self] in self?.place() } }

        private func place() {
            guard let window, !window.styleMask.contains(.fullScreen), let bar = window.standardWindowButton(.closeButton)?.superview else { return }
            // macOS keeps its own bar at 32 points, so the buttons move inside it: their middle is the middle of Segue's bar.
            // They start where the sidebar's icons start.
            for (index, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
                guard let button = window.standardWindowButton(kind) else { continue }
                let y = bar.frame.height - (Shell.barHeight + button.frame.height) / 2
                let place = NSPoint(x: Space.xxl + CGFloat(index) * 23, y: max(0, y))
                if button.frame.origin != place { button.setFrameOrigin(place) }
            }
        }
    }
}
