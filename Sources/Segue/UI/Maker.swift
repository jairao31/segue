import SwiftUI
import SegueKit

/// Who made Segue, in Settings > About. The README ends with the same line.
struct MakerCredit: View {
    @Environment(AppModel.self) private var model

    static let name = "Jaiganesh Rao"
    static let gitHub = URL(string: "https://github.com/jairao31")!
    static let instagram = URL(string: "https://www.instagram.com/dj.dampoo/")!

    var body: some View {
        HStack(spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                Text("Made with")
                BeatingHeart()
                Text("by \(Self.name)")
            }
            .accessibilityElement().accessibilityLabel("Made with love by \(Self.name)")
            Spacer(minLength: Space.sm)
            Button("GitHub") { model.openLink(Self.gitHub) }.help("Open github.com/jairao31 in your browser")
            Button("Instagram") { model.openLink(Self.instagram) }.help("Open @dj.dampoo on Instagram in your browser")
        }
        .lineLimit(1).buttonStyle(QuietButton())
    }
}

/// Beats with the song that plays. It rests when the song does, and stays still with Reduce Motion.
private struct BeatingHeart: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let player = model.player
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || !player.playing)) { _ in
            let level = still || !player.playing ? 0 : player.wave?.pulse(at: player.now, of: player.duration) ?? 0
            Image(systemName: "heart.fill").foregroundStyle(Palette.accentText).scaleEffect(1 + 0.3 * level)
        }
    }
}

/// About Segue in the app menu opens the About tab.
struct AboutCommand: View {
    @Environment(\.openSettings) private var openSettings
    let model: AppModel

    var body: some View {
        Button("About Segue") {
            model.settingsTab = .about
            openSettings()
        }
    }
}
