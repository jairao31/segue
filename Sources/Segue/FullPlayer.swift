import AppKit
import SwiftUI
import SegueKit

/// Whether the player fills the screen. It takes the window to full screen, and gives the window back as it was.
@Observable final class FullPlayer {
    private(set) var isOpen = false
    /// Off in tests, where the player only fills the window.
    @ObservationIgnored var takesScreen = !Store.isOverridden
    /// The window was not in full screen before, so it goes back.
    @ObservationIgnored private var hasTakenScreen = false
    @ObservationIgnored private var isMoving = false
    @ObservationIgnored private var requests = 0
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private weak var window: NSWindow?

    /// Settings can be open too, so the first window is not always the right one.
    static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } ?? NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        guard takesScreen, let window = Self.mainWindow else { return }
        watch(window)
        if !hasTakenScreen { hasTakenScreen = !window.styleMask.contains(.fullScreen) }
        settle()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        settle()
    }

    /// macOS ignores a request while its own animation runs, so this runs again when that ends.
    private func settle() {
        guard hasTakenScreen, !isMoving, let window else { return }
        guard window.styleMask.contains(.fullScreen) != isOpen else {
            if !isOpen { hasTakenScreen = false }
            return
        }
        // From the request on, not from the first notice: that one comes a moment later, and the player can be closed before it.
        isMoving = true
        requests += 1
        let request = requests
        window.toggleFullScreen(nil)
        // macOS sends no notice when it refuses. Then the next click must work again.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if let self, requests == request { isMoving = false }
        }
    }

    /// macOS also ignores a request made while it sends the notice, so this waits a moment.
    private func arrive() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            self?.isMoving = false
            self?.settle()
        }
    }

    private func watch(_ window: NSWindow) {
        guard self.window !== window else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        self.window = window
        func on(_ name: Notification.Name, _ action: @escaping @MainActor (FullPlayer) -> Void) -> any NSObjectProtocol {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }
        }
        observers = [
            on(NSWindow.willEnterFullScreenNotification) { $0.isMoving = true },
            on(NSWindow.didEnterFullScreenNotification) { $0.arrive() },
            // Also when the person leaves full screen in another way, like the green button.
            on(NSWindow.willExitFullScreenNotification) { $0.isMoving = true; $0.isOpen = false },
            on(NSWindow.didExitFullScreenNotification) { $0.arrive() },
        ]
    }
}

extension AppModel {
    /// Only for one song. The pair on the Practice page stays in the small player.
    var canFillScreen: Bool { player.track != nil && !playerShowsPair }

    func toggleFullPlayer() {
        if fullPlayer.isOpen { fullPlayer.close() } else if canFillScreen { fullPlayer.open() }
    }
}

/// The song that plays, on the whole screen: its cover, its name, where it is, and the song itself as a wave behind them.
struct FullPlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpoken
    /// The mouse has not moved for a while, so the buttons go.
    @State private var isResting = false
    @State private var lastMove = 0
    @State private var mouse = CGPoint.zero
    private static let patience = Duration.seconds(3)

    var body: some View {
        if let track = model.player.track {
            GeometryReader { proxy in
                let cover = Self.coverSize(in: proxy.size), column = max(cover, 320)
                VStack(spacing: 0) {
                    Cover(track: track, size: cover)
                        .scaleEffect(model.player.playing || still ? 1 : 0.94)
                        .animation(still ? nil : .smooth, value: model.player.playing)
                        .shadow(color: Light.coverShadow, radius: Space.section, y: Space.lg)
                        .background { FullWave(player: model.player, column: column) .frame(width: proxy.size.width, height: proxy.size.height * 1.2) }
                    VStack(spacing: Space.xs) {
                        Text(track.title).font(.pageTitle).help(track.title).accessibilityAddTraits(.isHeader)
                        Text(details(track)).font(.title3).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .lineLimit(1).padding(.top, Space.section)
                    SeekLine(player: model.player).padding(.top, Space.xxl)
                    controls.padding(.top, Space.lg).opacity(hides ? 0 : 1)
                }
                .frame(width: column)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .overlay(alignment: .topTrailing) {
                Button("Minimize Player", systemImage: "arrow.down.right.and.arrow.up.left") { model.fullPlayer.close() }
                    .buttonStyle(RoundButton(size: 44)).keyboardShortcut(.cancelAction)
                    .help("Go back to the page (Esc)")
                    .padding(Space.xxl).opacity(hides ? 0 : 1)
            }
            .animation(still ? nil : Light.fade, value: hides)
            .background { Room() }
            .contentShape(.rect)
            .onContinuousHover { phase in
                // The same place again is not a move: macOS also reports the mouse when the views under it change.
                if case .active(let place) = phase, place != mouse { mouse = place; wake() }
            }
            .task(id: [lastMove, model.player.playing ? 1 : 0]) {
                try? await Task.sleep(for: Self.patience)
                guard !Task.isCancelled, model.player.playing, !isSpoken else { return }
                isResting = true
                NSCursor.setHiddenUntilMouseMoves(true)
            }
            .noInitialFocus()
            .accessibilityElement(children: .contain).accessibilityLabel("Player")
        }
    }

    private var hides: Bool { isResting && model.player.playing }

    private func wake() {
        isResting = false
        lastMove += 1
    }

    /// Almost half the height, on the grid.
    static func coverSize(in size: CGSize) -> CGFloat {
        (min(size.height * 0.46, size.width * 0.5, 520) / Space.xs).rounded(.down) * Space.xs
    }

    private func details(_ track: Track) -> String {
        let bpm = track.bpmValue.map { "\(($0 * model.player.rate).formatted(.number.precision(.fractionLength(0...1)))) BPM" }
        return [track.artist.isEmpty ? "Unknown artist" : track.artist, track.key?.code, bpm].compactMap(\.self).joined(separator: "  ·  ")
    }

    private var controls: some View {
        let player = model.player
        return HStack(spacing: 0) {
            LoopMenu(player: player) {
                Image(systemName: "repeat").foregroundStyle(player.loop == 0 ? Color.secondary : Palette.accentText)
                    .overlay(alignment: .topTrailing) {
                        if player.loop > 0 { Text("\(player.loop)").font(.caption.bold()).foregroundStyle(Palette.accentText).fixedSize().alignmentGuide(.trailing) { _ in 0 } }
                    }
                    .font(.title3).frame(width: 44, height: 44).contentShape(.circle)
            }.buttonStyle(.plain).help("Repeat a few beats")
            Spacer(minLength: 0)
            Button("Previous Phrase", systemImage: "backward.end.fill") { player.skipPhrase(-1) }
                .buttonStyle(RoundButton(size: 52, isMain: true)).help("Go back one phrase (⌥⌘←)")
            Spacer(minLength: 0)
            Button { player.toggle() } label: {
                Label(player.playing ? "Pause" : "Play", systemImage: player.playing ? "pause.fill" : "play.fill")
                    .labelStyle(.iconOnly).font(.title).foregroundStyle(StudioStyle.floor)
                    .frame(width: 72, height: 72).background(.primary, in: .circle).contentShape(.circle)
            }.buttonStyle(.plain).help("Play or pause (Space)")
            Spacer(minLength: 0)
            Button("Next Phrase", systemImage: "forward.end.fill") { player.skipPhrase(1) }
                .buttonStyle(RoundButton(size: 52, isMain: true)).help("Go to the next phrase (⌥⌘→)")
            Spacer(minLength: 0)
            Button("Show in Crate", systemImage: "music.note.list") { model.showPlayingInCrate() }
                .buttonStyle(RoundButton(size: 44)).help("See the songs that mix well with this one (⌃⌘L)")
        }
    }
}

/// An icon that gets a round background under the mouse.
private struct RoundButton: ButtonStyle {
    let size: CGFloat
    var isMain = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).font(isMain ? .title2 : .title3)
            .foregroundStyle(isMain || hovering ? .primary : .secondary)
            .frame(width: size, height: size)
            .background(hovering ? Light.raised : .clear, in: .circle)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.circle).onHover { hovering = $0 }
    }
}

/// Where the song is, as a thin line. It reads the time by itself, so the rest of the screen is not drawn again.
private struct SeekLine: View {
    let player: Monitor
    @State private var hovering = false
    /// The place under the hand, from 0 to 1.
    @State private var hand: Double?

    var body: some View {
        let length = max(player.duration, .ulpOfOne), place = hand ?? min(1, player.time / length)
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Light.raisedHover).frame(height: 4)
                    Capsule().fill(.primary).frame(width: max(4, width * place), height: 4)
                    Circle().fill(.primary).frame(width: 12, height: 12).offset(x: width * place - 6).opacity(hovering || hand != nil ? 1 : 0) // grid: ok the knob is where the song is
                }
                .frame(maxHeight: .infinity).contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { hand = min(1, max(0, $0.location.x / max(1, width))) }
                    .onEnded { player.seek(min(1, max(0, $0.location.x / max(1, width))) * length); hand = nil })
            }
            .frame(height: Space.xxl).onHover { hovering = $0 }
            HStack {
                Text(StatusText.duration(Int(place * length)))
                Spacer()
                Text(StatusText.duration(Int(player.duration)))
            }.font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement().accessibilityLabel("Position in the song")
        .accessibilityValue("\(StatusText.duration(Int(player.time))) of \(StatusText.duration(Int(player.duration)))")
        .accessibilityAdjustableAction { player.seek(player.time + ($0 == .increment ? 10 : -10)) }
    }
}
