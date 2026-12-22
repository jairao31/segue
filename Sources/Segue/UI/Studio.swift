import SwiftData
import SwiftUI
import SegueKit

enum StudioStyle {
    static let floor = Color(light: 0xF2F2F7, dark: 0x101016)
    static let panel = Color(light: 0xFFFFFF, dark: 0x1B1B24)
    static let rail = Color(light: 0xE9E9F1, dark: 0x15151D)
    static let line = Color.primary.opacity(0.08)
    static let ink = Color(hex: 0x141122)
    static let lilac = Color(hex: 0xB39BFF)
    static let aqua = Color(hex: 0x6BFFD1)
    static let sky = Color(hex: 0x6272FC)
    static let rose = Color(hex: 0xFF907A)
    static let gold = Color(hex: 0xF9D46B)
}

extension View {
    func surface() -> some View {
        background(StudioStyle.panel, in: .rect(cornerRadius: Space.lg))
            .overlay { RoundedRectangle(cornerRadius: Space.lg).stroke(StudioStyle.line) }
    }
    func eyebrow() -> some View {
        font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(1.6).textCase(.uppercase)
    }
}

struct Cover: View {
    let title: String
    var size: CGFloat = 40
    var body: some View {
        let n = title.utf8.reduce(0) { ($0 * 31 + Int($1)) % 997 }
        let colors = [StudioStyle.rose, StudioStyle.sky, StudioStyle.gold, StudioStyle.aqua, StudioStyle.lilac]
        Canvas { ctx, s in
            let color = colors[n % colors.count]
            let r = CGRect(origin: .zero, size: s)
            ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [color, colors[(n + 1) % 5]]), startPoint: .zero, endPoint: CGPoint(x: s.width, y: s.height)))
            ctx.translateBy(x: size * CGFloat(n % 7) / 7, y: size * 0.65)
            ctx.rotate(by: .degrees(Double(n % 180)))
            for i in 1...10 {
                let d = size * CGFloat(i) * 0.15
                ctx.stroke(Path(ellipseIn: CGRect(x: -d/2, y: -d/3, width: d, height: d*0.66)), with: .color(StudioStyle.ink.opacity(0.85)), lineWidth: size * 0.035)
            }
        }.frame(width: size, height: size).clipShape(.rect(cornerRadius: Space.sm)).accessibilityHidden(true)
    }
}

/// A stack of offset grooves, drawn at the current window resolution.
struct RecordArt: View {
    var body: some View {
        Canvas { ctx, size in
            let d = min(size.width, size.height * 1.35)
            ctx.translateBy(x: size.width * 0.62, y: size.height * 0.52)
            ctx.rotate(by: .degrees(-32))
            for i in (0..<72).reversed() {
                let t = CGFloat(i) / 72
                let r = d * (0.15 + t * 0.35)
                let y = d * 0.15 * sin(t * 6)
                let rect = CGRect(x: -r, y: -r * 0.60 + y, width: r * 2, height: r * 1.2)
                let gradient = Gradient(colors: [StudioStyle.aqua, StudioStyle.lilac, StudioStyle.sky, StudioStyle.rose])
                ctx.stroke(Path(ellipseIn: rect), with: .linearGradient(gradient, startPoint: CGPoint(x: -r, y: y-r), endPoint: CGPoint(x: r, y: y+r)), lineWidth: 1)
            }
        }.accessibilityHidden(true)
    }
}

struct SideRail: View {
    @Environment(AppModel.self) private var model
    let count: Int
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xxl) {
                HStack(spacing: Space.sm) {
                    Image(systemName: "waveform").font(.title.bold()).foregroundStyle(Palette.accentText)
                    Text("segue").font(.system(size: 28, weight: .black, design: .rounded)).tracking(-1.4)
                }.padding(.leading, Space.md)
                group("Workspace", [.studio,.home,.crate])
                group("On the decks", [.practice,.sets,.review,.learn])
                VStack(alignment: .leading, spacing: Space.md) {
                    Text("Quick access").eyebrow().foregroundStyle(.secondary)
                    quick(.favourites, "heart")
                    quick(.recent, "clock")
                    quick(.revisit, "repeat")
                }.padding(.horizontal, Space.md)
            }.padding(Space.md)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.sm) {
                if StubTools.requested && ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil {
                    Text("Preview · Temporary library").font(.caption).foregroundStyle(.secondary)
                }
                SettingsLink { Label("Settings", systemImage: "gearshape") }
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(Space.xxl)
            .background(StudioStyle.rail)
            .overlay(alignment: .top) { Divider() }
        }
        .background(StudioStyle.rail.ignoresSafeArea())
        .navigationSplitViewColumnWidth(min: 172, ideal: 200, max: 248)
    }

    private func group(_ name: String, _ pages: [SidebarItem]) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(name).eyebrow().foregroundStyle(.secondary).padding(.leading, Space.md).padding(.bottom, Space.xs)
            ForEach(pages) { page in
                let active = page == model.sidebar
                Button {
                    if page == .crate { model.showCrate() } else { model.sidebar = page }
                } label: {
                    HStack(spacing: Space.md) {
                        Image(systemName: page.symbol).frame(width: 16)
                        Text(page.title).fontWeight(.semibold)
                        Spacer()
                        if page == .home && count > 0 { Text("\(count)").monospacedDigit() }
                    }
                    .padding(.horizontal, Space.md).frame(height: 36)
                    .foregroundStyle(active ? Palette.accentText : Color.primary)
                    .background(active ? Palette.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: Space.sm))
                    .contentShape(.rect)
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
    private func quick(_ shelf: Shelf, _ icon: String) -> some View {
        Button { model.showCrate(shelf) } label: { Label(shelf.rawValue, systemImage: icon) }
            .buttonStyle(.plain).foregroundStyle(.secondary)
    }
}

struct StudioView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Track.title) private var tracks: [Track]
    @Query(sort: \MixSet.createdAt) private var sets: [MixSet]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xxl) {
                HStack {
                    Text("Your studio").font(.system(size: 32, weight: .bold)).tracking(-1)
                    Spacer()
                    Button("Add music", systemImage: "plus") { model.chooseMusicToAdd() }
                    Button("Paste link", systemImage: "link") { model.pasteLink() }.buttonStyle(.borderedProminent)
                }.controlSize(.large)
                hero.gridProbe("studio-hero", area: "studio", edge: nil)
                HStack(spacing: Space.lg) {
                    metric("Tracks", "\(tracks.count)", "music.note.list") { model.showCrate() }
                    metric("Sets", "\(sets.count)", "square.stack") { model.sidebar = .sets }
                    metric("Drills", "\(model.drillsDone.count) / \(Drills.all.count)", "graduationcap") {
                        model.learnSection = .drills; model.sidebar = .learn
                    }
                    metric("Attempts", "\(model.journal.entries.count)", "headphones") { model.sidebar = .practice }
                }
                HStack {
                    Text("Recently added").font(.title2.bold())
                    Spacer()
                    Button("View Crate →") { model.showCrate() }.buttonStyle(.link)
                }
                if tracks.isEmpty {
                    ContentUnavailableView("Add your first track", systemImage: "music.note", description: Text("Drop a music folder here or paste a YouTube Music link in Downloads."))
                } else {
                    VStack(spacing: 0) {
                        ForEach(tracks.sorted { $0.addedAt > $1.addedAt }.prefix(6), id: \.uuid) { track in
                            HStack(spacing: Space.md) {
                                Cover(title: track.title)
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text(track.title).font(.headline)
                                    Text(track.artist).foregroundStyle(.secondary)
                                }.lineLimit(1)
                                Spacer()
                                KeyBadge(key: track.key)
                                Text(track.bpmValue.map { String(format: "%.1f BPM",$0) } ?? "—").monospacedDigit().frame(width: 84)
                                Button("Preview", systemImage: "play.circle.fill") { model.preview(track) }
                                    .labelStyle(.iconOnly).font(.title).foregroundStyle(Palette.accentText)
                            }.padding(.horizontal, Space.lg).padding(.vertical, Space.sm).buttonStyle(.plain)
                                .contentShape(.rect).onTapGesture { model.showCrate(); model.crateSelection = track.uuid }
                        }
                    }.surface()
                }
            }.padding(Space.section).frame(maxWidth: 1200)
        }
        .frame(maxWidth: .infinity)
        .dropDestination(for: URL.self) { urls, _ in Task { await model.addMusic(urls) }; return !urls.isEmpty }
        .gridArea("studio", inset: 0)
    }
    private var hero: some View {
        let ready = tracks.count > 1
        return ZStack(alignment: .leading) {
            LinearGradient(colors: [StudioStyle.ink,Color(hex: 0x282051), Color(hex: 0x432D83)], startPoint: .leading, endPoint: .trailing)
            GeometryReader { bounds in
                RecordArt().frame(width: bounds.size.width * 0.48).frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: Space.md) {
                Text("DDJ-FLX4    /    \(ready ? "Practice" : "Get started")").eyebrow().foregroundStyle(StudioStyle.aqua)
                Text(ready ? "Mix two tracks" : "Build your Crate").font(.system(size: 36, weight: .bold)).tracking(-1).lineLimit(1).minimumScaleFactor(0.72)
                Text(ready ? "Match the beat. Swap the bass. Rate the blend." : "Start with audio files or a playlist link.").foregroundStyle(.white.opacity(0.8))
                Button {
                    if ready { model.startPractice() } else { model.chooseMusicToAdd() }
                } label: {
                    Label(ready ? "Start practice" : "Add music", systemImage: ready ? "play.fill" : "plus")
                        .font(.headline).padding(.horizontal, Space.xl).frame(height: 36)
                        .background(StudioStyle.aqua, in: .capsule).foregroundStyle(StudioStyle.ink)
                }.buttonStyle(.plain).padding(.top, Space.sm)
            }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white).padding(Space.section).containerRelativeFrame(.horizontal) { length, _ in max(300, length * 0.54) }
        }.frame(height: 212).clipShape(.rect(cornerRadius: Space.xl))
    }
    private func metric(_ name: String, _ value: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Label(name, systemImage: icon).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                Text(value).font(.title.bold()).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading).padding(Space.lg).surface()
        }.buttonStyle(.plain)
    }
}
