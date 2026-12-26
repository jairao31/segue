import SwiftUI
import SwiftData
import SegueKit

extension AppModel {
    func startPractice() {
        if practicePair == nil { nextPracticePair() }
        sidebar = .practice
    }

    /// Practice pairs that are due and can be played now.
    var duePairs: [PracticeMemory.Due] {
        let due = journal.due
        guard !due.isEmpty else { return [] }
        return due.filter { track($0.a)?.fileExists == true && track($0.b)?.fileExists == true }
    }

    /// The pair to play next: one that is due again, else a new one.
    func nextPracticePair() {
        let next = duePairs.first { !(practicePair?.0 == $0.a && practicePair?.1 == $0.b) }
        if let next {
            practicePair = (next.a, next.b)
            practiceMessage = nil
        } else {
            pickPracticePair(showCrate: false)
        }
    }
    func coach(_ a: Track, _ b: Track) {
        practicePair = (a.uuid, b.uuid)
        practiceMessage = nil
        sidebar = .practice
    }
}

struct PracticeView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Track.title) private var tracks: [Track]
    @State private var minutes = 15
    @State private var bars = 16
    @State private var note = ""
    @State private var started: Date?
    @State private var rated: Int?
    @State private var waves: [UUID: Envelope] = [:]
    @State private var showsAll = false
    private let ratings = ["Too hard", "Needs work", "Good", "Nailed it"]
    private let faces = ["tortoise", "wrench.adjustable", "hand.thumbsup", "star"]
    private var pair: [Track] {
        guard let ids = model.practicePair else { return [] }
        return [ids.0, ids.1].compactMap { id in tracks.first { $0.uuid == id } }
    }

    var body: some View {
        // Found once: every search of the library costs time on a big Crate.
        let pair = pair, due = model.duePairs
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                PageHeader(title: "Practice", detail: due.isEmpty ? "" : "\(due.count) \(due.count == 1 ? "pair is" : "pairs are") ready to play again") {
                    Button("Drills", systemImage: "graduationcap") { model.learnSection = .drills; model.sidebar = .learn }
                    Button("New Pair", systemImage: "shuffle") { model.pickPracticePair(showCrate: false) }.help("Pick two other tracks that fit (⇧⌘P)")
                }
                if !due.isEmpty { again(due) }
                if pair.count == 2 {
                    session(pair[0], pair[1])
                } else {
                    ContentUnavailableView {
                        Label("Find a practice pair", systemImage: "headphones")
                    } description: {
                        Text(model.practiceMessage ?? "Start with two compatible tracks within 3% tempo.")
                    } actions: {
                        Button("Choose for Me") { model.pickPracticePair(showCrate: false) }.mainAction()
                        Button("Open Crate") { model.showCrate() }
                    }.padding(Space.section).surface()
                }
                history
            }.padding(Space.section).frame(maxWidth: 1080).gridArea("practice", inset: 0)
        }
        .frame(maxWidth: .infinity)
        .toolbar(removing: .title)
        .onAppear { if model.practicePair == nil { model.nextPracticePair() } }
        .onChange(of: pair.map(\.uuid)) { started = nil; note = ""; rated = nil }
        .task(id: pair.map(\.uuid)) {
            // Both at once: a task each, so one long file does not hold up the other.
            for track in pair where waves[track.uuid] == nil {
                Task { waves[track.uuid] = await model.waves.envelope(for: track) }
            }
        }
    }

    /// Pairs that were hard last time, or have rested long enough.
    private func again(_ due: [PracticeMemory.Due]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.sm) {
                Text("Play again").foregroundStyle(.secondary)
                ForEach(due.prefix(8)) { item in
                    Chip(title: item.title, symbol: faces[min(3, max(0, item.rating - 1))],
                         isOn: model.practicePair?.0 == item.a && model.practicePair?.1 == item.b) {
                        model.practicePair = (item.a, item.b)
                    }.help("Last time: \(ratings[min(3, max(0, item.rating - 1))])")
                }
            }
        }.scrollIndicators(.never)
    }

    private func deck(_ t: Track, side: DeckSide, mix: ClosedRange<Double>?) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text(side.rawValue).eyebrow().foregroundStyle(.secondary)
                Spacer()
                Button("Change…") { model.pickingDeck = side }.controlSize(.small)
                    .help("Choose another track for this deck (\(side == .a ? "⌃⌘1" : "⌃⌘2"))")
            }
            HStack(spacing: Space.md) {
                Cover(track: t, size: 64)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(t.title).font(.title3.bold()).help(t.title)
                    Text(t.artist).foregroundStyle(.secondary)
                    HStack(spacing: Space.sm) {
                        KeyBadge(key: t.key, unsure: t.keyIsUnsure)
                        Text(t.bpmValue.map { "\($0.formatted(.number.precision(.fractionLength(0...2)))) BPM" } ?? "Check tempo").monospacedDigit()
                        if !t.fileExists { Label("Missing", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                    }
                }.lineLimit(1)
                Spacer(minLength: 0)
                Button { model.preview(t) } label: {
                    Label("Play \(t.title)", systemImage: "play.fill").labelStyle(.iconOnly).font(.title3).foregroundStyle(StudioStyle.ink)
                        .frame(width: 36, height: 36).gel(Circle(), tint: CamelotColor.tint(t.key)).contentShape(.circle)
                }.buttonStyle(.plain)
            }
            DeckWave(track: t, wave: waves[t.uuid], mix: mix)
            if !t.notes.isEmpty { Text(t.notes).lineLimit(2).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(Space.lg).surface()
    }

    @ViewBuilder private func session(_ a: Track, _ b: Track) -> some View {
        let join = SetPlanner.join(from: a.setItem, to: b.setItem)
        let steps = Transition.plan(a.setItem, b.setItem, bars: bars)
        let technique = steps.count == 4 ? "Bass swap" : steps.first?.hasPrefix("Large") == true ? "Phrase cut" : "Check the blend"
        let blend = Transition.seconds(beats: bars * 4, bpm: a.bpmValue) ?? 0
        let out = waves[a.uuid]?.structure?.mixOut, into = waves[b.uuid]?.structure?.mixIn
        VStack(spacing: Space.md) {
            // Side by side like the controller, or stacked in a small window.
            let decks = model.isNarrow ? AnyLayout(VStackLayout(spacing: Space.md)) : AnyLayout(HStackLayout(alignment: .top, spacing: Space.md))
            decks {
                deck(a, side: .a, mix: out.map { $0...min(Double(a.durationSeconds), $0 + blend) })
                deck(b, side: .b, mix: into.map { $0...min(Double(b.durationSeconds), $0 + blend) })
            }
            HStack(spacing: Space.md) {
                Label(join.note, systemImage: join.level == .smooth ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(join.level == .smooth ? Palette.accentText : .orange)
                if let out {
                    Text("Start B at \(StatusText.duration(Int(out))) of A").fontWeight(.semibold).monospacedDigit()
                        .help("Segue found a clear change there that leaves room for the blend. Trust your ears first")
                }
                Spacer()
                GoodMixButton(a: a, b: b, note: note)
                Button("Swap Decks", systemImage: "arrow.left.arrow.right") { model.coach(b, a) }
            }.padding(.horizontal, Space.lg).padding(.vertical, Space.md).surface()
        }
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack {
                Text(technique).font(.title2.bold())
                Spacer()
                if steps.count == 4 {
                    Picker("Length", selection: $bars) {
                        ForEach([8, 16, 32], id: \.self) { Text("\($0) bars") }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 212)
                }
            }
            Lanes(a: a, b: b, blend: Decks.blend(a.setItem, b.setItem, waves[a.uuid], waves[b.uuid], bars: bars), waveA: waves[a.uuid], waveB: waves[b.uuid])
            // Under the picture, in the order they happen. A small window puts them below each other.
            let row = model.isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.md)) : AnyLayout(HStackLayout(alignment: .top, spacing: Space.lg))
            row {
                ForEach(steps.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        Text("\(i + 1)").font(.callout.bold().monospacedDigit())
                            .frame(width: Space.xxl, height: Space.xxl).gel(Circle())
                        Text(steps[i]).fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Divider()
            HStack {
                Picker("Session", selection: $minutes) {
                    ForEach([5, 15, 30, 45], id: \.self) { Text("\($0) min") }
                }.fixedSize().disabled(started != nil)
                Button(started == nil ? "Start Timer" : "Reset", systemImage: started == nil ? "timer" : "arrow.counterclockwise") {
                    started = started == nil ? .now : nil; rated = nil
                }
                Spacer()
                if let started {
                    TimelineView(.periodic(from: started, by: 1)) { tick in
                        let elapsed = Int(tick.date.timeIntervalSince(started))
                        let stage = elapsed < minutes * 15 ? "Beatmatch" : elapsed < minutes * 45 ? "Blend" : "Review"
                        Text(elapsed >= minutes * 60 ? "Time’s up · Rate your mix" : "\(stage) · \(StatusText.duration(minutes * 60 - elapsed)) left")
                            .font(.headline).monospacedDigit()
                    }
                }
            }
        }.padding(Space.xl).surface().gridProbe("practice-plan", area: "practice", edge: nil)
        rating(a, b, technique)
    }

    private func rating(_ a: Track, _ b: Track, _ technique: String) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text(rated == nil ? "How did it go?" : "Saved").font(.title2.bold())
                Spacer()
                if let rated {
                    Text(rated <= 2 ? "This pair comes back soon." : "This pair comes back later.").foregroundStyle(.secondary)
                    Button("Next Pair", systemImage: "arrow.right") { model.nextPracticePair() }
                        .mainAction().help("Play a pair that is due, or a new one (⇧⌘J)")
                }
            }
            if rated == nil { TextField("What worked? What would you change?", text: $note).textFieldStyle(.roundedBorder).controlSize(.large) }
            HStack(spacing: Space.md) {
                ForEach(ratings.indices, id: \.self) { i in
                    Button {
                        let log = PracticeLog(a: a.uuid, b: b.uuid, title: "\(a.title) → \(b.title)", drill: technique, note: note, rating: i + 1,
                                              seconds: max(0, Int(-(started?.timeIntervalSinceNow ?? 0))))
                        do { try model.journal.add(log); rated = i + 1; started = nil; note = "" }
                        catch { model.problem = error.localizedDescription }
                    } label: {
                        Label(ratings[i], systemImage: faces[i]).frame(maxWidth: .infinity)
                    }.disabled(rated != nil)
                }
            }.controlSize(.large)
        }.padding(Space.xl).surface()
    }

    private var history: some View {
        let entries = model.journal.entries
        return VStack(alignment: .leading, spacing: Space.md) {
            if !entries.isEmpty {
                ProgressCard(progress: model.journal.progress).frame(height: 292)
                Text("History").font(.title2.bold()).padding(.top, Space.sm)
                VStack(spacing: 0) {
                    ForEach(entries.prefix(showsAll ? 200 : 6)) { log in
                        HStack(spacing: Space.md) {
                            Image(systemName: faces[min(3, max(0, log.rating - 1))]).foregroundStyle(log.rating >= 3 ? Palette.accentText : .secondary)
                                .frame(width: Space.xxl).help(ratings[min(3, max(0, log.rating - 1))])
                            VStack(alignment: .leading, spacing: 0) {
                                Text(log.title).fontWeight(.semibold).lineLimit(1)
                                Text([ratings[min(3, max(0, log.rating - 1))], log.drill, log.seconds > 0 ? StatusText.duration(log.seconds) : nil, log.note.isEmpty ? nil : log.note]
                                    .compactMap { $0 }.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            Text(log.date, format: .relative(presentation: .named)).font(.callout).foregroundStyle(.secondary)
                            Button("Repeat") { model.practicePair = (log.a, log.b); rated = nil }.controlSize(.small)
                                .disabled(model.track(log.a) == nil || model.track(log.b) == nil)
                        }.padding(.horizontal, Space.md).padding(.vertical, Space.sm).hoverRow()
                    }
                }.padding(Space.sm).surface()
                if entries.count > 6 { Button(showsAll ? "Show Less" : "Show All \(entries.count)") { showsAll.toggle() }.buttonStyle(.plain).foregroundStyle(Palette.accentText) }
            }
        }
    }
}
