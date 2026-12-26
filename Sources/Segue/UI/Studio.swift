import SwiftData
import SwiftUI
import SegueKit

enum StudioStyle {
    static let floor = Color(light: 0xF0F1F4, dark: 0x131418)
    static let panel = Color(light: 0xFFFFFF, dark: 0x1B1B24)
    static let line = Color.primary.opacity(0.08)
    static let hover = Color.primary.opacity(0.06)
    /// The empty part of a bar.
    static let track = Light.well
    static let ink = Color(hex: 0x141122)
    static let lilac = Color(hex: 0xB39BFF)
    static let aqua = Color(hex: 0x6BFFD1)
    static let sky = Color(hex: 0x6272FC)
    static let rose = Color(hex: 0xFF907A)
    static let gold = Color(hex: 0xF9D46B)
}

extension View {
    func eyebrow() -> some View {
        font(.subheadline.weight(.semibold))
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
        let due = model.duePairs.count
        VStack(spacing: 0) {
            HStack { Spacer(); SidebarButton() }.padding(.trailing, Space.lg)
                .frame(height: Shell.barHeight).background { WindowHandle() }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xxl) {
                HStack(spacing: Space.sm) {
                    Image(systemName: "waveform").font(.title.bold()).foregroundStyle(Palette.accentText)
                    Text("segue").font(.system(size: 28, weight: .black, design: .rounded)).tracking(-1.4)
                }.padding(.leading, Space.md)
                group("Workspace", [.studio, .home, .crate], due)
                group("On the decks", [.practice, .playlists, .sets, .review, .learn], due)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Quick access").eyebrow().foregroundStyle(.secondary).padding(.bottom, Space.xs)
                    quick(.favourites, "heart")
                    quick(.recent, "clock")
                    quick(.revisit, "repeat")
                }.padding(.horizontal, Space.md)
            }.padding(Space.md)
        }
            VStack(alignment: .leading, spacing: Space.sm) {
                if StubTools.requested && ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil {
                    Text("Preview · Temporary library").font(.caption).foregroundStyle(.secondary)
                }
                SettingsLink { row("Settings", "gearshape") }
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Space.xxl).padding(.top, Space.sm).padding(.bottom, Space.lg)
        }
        // A quiet pane in the room, with the window's buttons on it.
        .background {
            RoundedRectangle(cornerRadius: Space.xl).fill(Light.side)
                .overlay { RoundedRectangle(cornerRadius: Space.xl).strokeBorder(Light.line, lineWidth: 1) }
                .padding(Space.xs)
        }
    }

    private func group(_ name: String, _ pages: [SidebarItem], _ due: Int) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(name).eyebrow().foregroundStyle(.secondary).padding(.leading, Space.md).padding(.bottom, Space.xs)
            ForEach(pages) { page in
                let active = page == model.sidebar
                Button {
                    if page == .crate { model.showCrate() } else { model.sidebar = page }
                } label: {
                    HStack(spacing: Space.md) {
                        Image(systemName: page.symbol).frame(width: 16).foregroundStyle(active ? Palette.accentText : Color.primary)
                        Text(page.title).fontWeight(.medium)
                        Spacer()
                        let badge = page == .home ? count : page == .practice ? due : 0
                        if badge > 0 {
                            Text("\(badge)").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                                .help(page == .practice ? "Pairs to play again" : "Downloads running")
                        }
                    }
                    .padding(.horizontal, Space.md).frame(height: 32)
                    .gel(RoundedRectangle(cornerRadius: Space.sm), tint: Light.chosen, isShown: active)
                    .contentShape(.rect)
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
    private func quick(_ shelf: Shelf, _ icon: String) -> some View {
        Button { model.showCrate(shelf) } label: { row(shelf.rawValue, icon) }
            .buttonStyle(.plain).foregroundStyle(.secondary)
    }

    /// A small link. Its icon and name line up with the pages above it.
    private func row(_ name: String, _ icon: String) -> some View {
        HStack(spacing: Space.md) {
            Image(systemName: icon).frame(width: 16).accessibilityHidden(true)
            Text(name)
            Spacer(minLength: 0)
        }.frame(height: 28).contentShape(.rect)
    }
}

/// Shows or hides the sidebar. It sits in the sidebar, and over the page while the sidebar is hidden.
struct StudioView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Track.title) private var tracks: [Track]
    @Query(sort: \MixSet.createdAt) private var sets: [MixSet]

    /// The pair to show first: one that is due again, or the one already on the decks.
    private var next: (a: Track, b: Track, isDue: Bool)? {
        if let due = model.duePairs.first, let a = model.track(due.a), let b = model.track(due.b) { return (a, b, true) }
        if let pair = model.practicePair, let a = model.track(pair.0), let b = model.track(pair.1) { return (a, b, false) }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xxl) {
                PageHeader(title: "Studio", detail: tracks.isEmpty ? "" : "\(tracks.count.formatted()) tracks · \(sets.count) \(sets.count == 1 ? "set" : "sets") · \(model.drillsDone.count) of \(Drills.all.count) drills done") {
                    Button("Add Music", systemImage: "plus") { model.chooseMusicToAdd() }.help("Add music files or a folder (⇧⌘O)")
                    Button("Paste Link", systemImage: "link") { model.pasteLink() }.help("Download from the link on the clipboard (⇧⌘V)")
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.lg) {
                        hero.frame(minWidth: 520)
                        ProgressCard(progress: model.journal.progress).frame(width: 316)
                    }.frame(height: 292)
                    VStack(spacing: Space.lg) {
                        hero.frame(height: 292)
                        ProgressCard(progress: model.journal.progress).frame(height: 292)
                    }
                }.gridProbe("studio-hero", area: "studio", edge: nil)
                recent
                if !tracks.isEmpty { shelves }
            }.padding(Space.section).frame(maxWidth: 1240).gridArea("studio", inset: 0)
        }
        .frame(maxWidth: .infinity)
        .dropDestination(for: URL.self) { urls, _ in Task { await model.addMusic(urls) }; return !urls.isEmpty }
    }

    @ViewBuilder private var recent: some View {
        if tracks.isEmpty {
            ContentUnavailableView {
                Label("Add your first track", systemImage: "music.note")
            } description: {
                Text("Drop a music folder here, or search for a song in Get Music.")
            } actions: {
                Button("Add Music…") { model.chooseMusicToAdd() }
            }
        } else {
            VStack(alignment: .leading, spacing: Space.md) {
                HStack {
                    Text("Recently added").font(.title2.bold())
                    Spacer()
                    Button("Show All") { model.showCrate(.recent) }.buttonStyle(.plain).foregroundStyle(Palette.accentText)
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Space.lg) {
                        ForEach(tracks.sorted { $0.addedAt > $1.addedAt }.prefix(14), id: \.uuid) { TrackCard(track: $0) }
                    }
                }.scrollIndicators(.never).scrollClipDisabled()
            }
        }
    }

    private var shelves: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Find music for the moment").font(.title2.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: Space.lg)], spacing: Space.lg) {
                shelf(.warm, "sunrise", "Energy 1 to 4")
                shelf(.peak, "flame", "Energy 8 to 10")
                shelf(.favourites, "heart", "Tracks you love")
                shelf(.incomplete, "ear", "Listen first")
            }
        }
    }

    private func shelf(_ shelf: Shelf, _ symbol: String, _ detail: String) -> some View {
        let count = tracks.count { shelf.includes($0, model: model) }
        return Button { model.showCrate(shelf) } label: {
            HStack(spacing: Space.md) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Palette.accentText).frame(width: Space.section)
                VStack(alignment: .leading, spacing: 0) {
                    Text(shelf.rawValue).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }.lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text(count.formatted()).font(.title3.bold()).monospacedDigit()
            }
            .padding(Space.lg).surface().hoverRow(radius: Space.xl).contentShape(.rect)
        }.buttonStyle(.plain)
    }

    /// What to practise next, on the same quiet card as the rest of the page. The color comes from the two songs.
    private var hero: some View {
        let ready = tracks.count > 1, next = next
        let title = !ready ? "Build your Crate" : next?.isDue == true ? "Play this pair again" : "Mix two tracks"
        return VStack(alignment: .leading, spacing: Space.lg) {
            HStack(alignment: .top, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(ready ? "Up next" : "Get started").eyebrow().foregroundStyle(.secondary)
                    Text(title).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.72)
                }
                Spacer(minLength: 0)
                Button {
                    if !ready { model.chooseMusicToAdd() }
                    else if let next { model.coach(next.a, next.b) }
                    else { model.startPractice() }
                } label: {
                    Label(ready ? "Start Practice" : "Add Music", systemImage: ready ? "play.fill" : "plus").padding(.horizontal, Space.xs)
                }
                .mainAction().controlSize(.large)
                .help(ready ? "Open the Practice page (⌘J)" : "Add music files or a folder (⇧⌘O)")
            }
            if ready, let next {
                HeroSeam(a: next.a, b: next.b)
                ViewThatFits(in: .horizontal) {
                    pair(next.a, next.b, hasVerdict: true)
                    pair(next.a, next.b, hasVerdict: false)
                }
            } else {
                Text(ready ? "Match the beat. Swap the bass. Rate the blend." : "Start with audio files or a playlist link.").foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if !ready || next == nil {
                GeometryReader { bounds in
                    RecordArt().frame(width: bounds.size.width * 0.28).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, Space.section * 2)
                }.opacity(0.6)
            }
        }
        .clipShape(.rect(cornerRadius: Space.xl))
        .surface()
    }

    private func pair(_ a: Track, _ b: Track, hasVerdict: Bool) -> some View {
        HStack(spacing: Space.lg) {
            deck(a, isA: true)
            Spacer(minLength: 0)
            if hasVerdict {
                JoinNote(join: SetPlanner.join(from: a.setItem, to: b.setItem)).font(.callout).foregroundStyle(.secondary).fixedSize()
                Spacer(minLength: 0)
            }
            deck(b, isA: false)
        }
    }

    /// Deck A on the left, Deck B on the right, as in the player.
    private func deck(_ track: Track, isA: Bool) -> some View {
        HStack(spacing: Space.md) {
            if isA { Cover(track: track, size: 56) }
            VStack(alignment: isA ? .leading : .trailing, spacing: Space.xs) {
                Text(track.title).font(.headline).help(track.title)
                HStack(spacing: Space.sm) {
                    KeyBadge(key: track.key, unsure: track.keyIsUnsure)
                    if let bpm = track.bpmValue { Text("\(bpm.formatted(.number.precision(.fractionLength(0...1)))) BPM").font(.callout).foregroundStyle(.secondary).monospacedDigit() }
                }
            }.lineLimit(1)
            if !isA { Cover(track: track, size: 56) }
        }.frame(maxWidth: 240, alignment: isA ? .leading : .trailing)
    }
}

/// The real blend of the pair, once both waveforms are read.
private struct HeroSeam: View {
    @Environment(AppModel.self) private var model
    let a: Track
    let b: Track
    @State private var waves: (Envelope, Envelope)?

    var body: some View {
        ZStack {
            if let waves {
                SeamDrawing(blend: Decks.blend(a.setItem, b.setItem, waves.0, waves.1, bars: 16), a: waves.0, b: waves.1, keyA: a.key, keyB: b.key)
                    .transition(.opacity)
            } else {
                Capsule().fill(Light.line).frame(height: 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: [a.uuid, b.uuid]) {
            waves = nil
            // The page comes first. This also makes Practice open with its waveforms ready.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let first = await model.waves.envelope(for: a), !Task.isCancelled,
                  let second = await model.waves.envelope(for: b), !Task.isCancelled else { return }
            withAnimation(Light.fade) { waves = (first, second) }
        }
    }
}

/// A track as a large cover. A click shows it in the Crate; the round button plays it.
private struct TrackCard: View {
    @Environment(AppModel.self) private var model
    let track: Track
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Cover(track: track, size: 152)
                .overlay(alignment: .bottomTrailing) {
                    Button { model.preview(track) } label: { PlayDisc { Label("Play \(track.title)", systemImage: "play.fill") } }
                        .buttonStyle(.plain).labelStyle(.iconOnly)
                        .padding(Space.sm).opacity(hovering ? 1 : 0)
                }
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title).fontWeight(.semibold).help(track.title)
                Text(track.artist.isEmpty ? "Unknown artist" : track.artist).font(.callout).foregroundStyle(.secondary)
            }.lineLimit(1)
            HStack(spacing: Space.sm) {
                if track.key != nil { KeyBadge(key: track.key, unsure: track.keyIsUnsure) }
                if let bpm = track.bpmValue {
                    Text("\(bpm.formatted(.number.precision(.fractionLength(0)))) BPM").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                }
            }.lineLimit(1)
        }
        .frame(width: 152, alignment: .leading)
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture { model.showCrate(); model.crateSelection = track.uuid }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
