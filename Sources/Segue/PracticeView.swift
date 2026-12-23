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
    @State private var rated = false
    private let ratings = ["Too hard", "Needs work", "Good", "Nailed it"]
    private var pair: [Track] {
        guard let ids = model.practicePair else { return [] }
        return [ids.0,ids.1].compactMap { id in tracks.first { $0.uuid == id } }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                HStack {
                    Text("Practice").font(.largeTitle.bold())
                    Spacer()
                    Button("Shuffle pair", systemImage: "shuffle") { model.pickPracticePair(showCrate: false) }
                    Button("Drills", systemImage: "graduationcap") { model.learnSection = .drills; model.sidebar = .learn }
                }
                // Found once: every search of the library costs time on a big Crate.
                let pair = pair
                if pair.count == 2 {
                    session(pair[0], pair[1])
                } else {
                    ContentUnavailableView {
                        Label("Find a practice pair", systemImage: "headphones")
                    } description: {
                        Text(model.practiceMessage ?? "Start with two compatible tracks within 3% tempo.")
                    } actions: {
                        Button("Choose for me") { model.pickPracticePair(showCrate: false) }.buttonStyle(.borderedProminent)
                        Button("Open Crate") { model.showCrate() }
                    }.padding(Space.section).surface()
                }
                history
            }.padding(Space.xxl).frame(maxWidth: 1000).gridArea("practice", inset: 0)
        }
        .frame(maxWidth: .infinity)
        .onAppear { if model.practicePair == nil { model.pickPracticePair(showCrate: false) } }
        .onChange(of: pair.map(\.uuid)) { started = nil; note = ""; rated = false }
    }

    private func deck(_ t: Track, label: String, partner: Track) -> some View {
        let taken: Set<UUID> = [t.uuid, partner.uuid]
        return VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text(label).eyebrow().foregroundStyle(Palette.accentText)
                Spacer()
                Menu("Change") {
                    ForEach(tracks.filter { !taken.contains($0.uuid) }, id: \.uuid) { other in
                        Button(other.title) {
                            if label == "Deck A" { model.coach(other, partner) } else { model.coach(partner, other) }
                        }
                    }
                }.fixedSize()
            }
            HStack(spacing: Space.md) {
                Cover(title: t.title, size: 52)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(t.title).font(.title3.bold())
                    Text(t.artist).foregroundStyle(.secondary)
                }.lineLimit(1)
                Spacer()
                Button("Preview", systemImage: "play.circle.fill") { model.preview(t) }
                    .buttonStyle(.plain).labelStyle(.iconOnly).font(.title).foregroundStyle(Palette.accentText)
            }
            HStack {
                KeyBadge(key: t.key)
                Text(t.bpmValue.map { String(format: "%.2f BPM", $0) } ?? "Check tempo").monospacedDigit()
                if !t.fileExists { Label("Missing", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            if !t.notes.isEmpty { Text(t.notes).lineLimit(2).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(Space.lg).surface()
    }

    @ViewBuilder private func session(_ a: Track, _ b: Track) -> some View {
        HStack(spacing: Space.md) {
            deck(a, label: "Deck A", partner: b)
            Button("Swap decks", systemImage: "arrow.left.arrow.right") { model.coach(b,a) }.labelStyle(.iconOnly)
            deck(b, label: "Deck B", partner: a)
        }
        let join = SetPlanner.join(from: a.setItem, to: b.setItem)
        let steps = Transition.plan(a.setItem, b.setItem, bars: bars)
        let technique = steps.count == 4 ? "Bass swap" : steps.first?.hasPrefix("Large") == true ? "Phrase cut" : "Check the blend"
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack {
                Text(technique).font(.title2.bold())
                Spacer()
                if steps.count == 4 {
                    Picker("Length", selection: $bars) {
                        ForEach([8,16,32], id: \.self) { Text("\($0) bars") }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 212)
                }
            }
            Text(join.note).foregroundStyle(.secondary)
            ForEach(steps.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                    Text("0\(i + 1)").font(.body.monospaced().bold()).foregroundStyle(Palette.accentText)
                    Text(steps[i]).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            HStack {
                Picker("Session", selection: $minutes) {
                    ForEach([5,15,30,45], id: \.self) { Text("\($0) min") }
                }.fixedSize().disabled(started != nil)
                Spacer()
                if let started {
                    TimelineView(.periodic(from: started, by: 1)) { tick in
                        let elapsed = Int(tick.date.timeIntervalSince(started))
                        let stage = elapsed < minutes * 15 ? "Beatmatch" : elapsed < minutes * 45 ? "Blend" : "Review"
                        Text(elapsed >= minutes * 60 ? "Time’s up · Rate your mix" : "\(stage) · \(StatusText.duration(minutes * 60 - elapsed)) left").monospacedDigit()
                    }
                }
                Button(started == nil ? "Start timer" : "Reset") { started = started == nil ? .now : nil; rated = false }.buttonStyle(.borderedProminent)
            }
            TextField("What worked? What would you change?", text: $note).textFieldStyle(.roundedBorder)
            HStack {
                Text(rated ? "Saved ✓" : "Log attempt").foregroundStyle(.secondary)
                ForEach(ratings.indices, id: \.self) { i in
                    Button(ratings[i]) {
                        let log = PracticeLog(a: a.uuid, b: b.uuid, title: "\(a.title) → \(b.title)", drill: technique, note: note, rating: i + 1, seconds: max(0,Int(-(started?.timeIntervalSinceNow ?? 0))))
                        do { try model.journal.add(log); rated = true; started = nil; note = "" }
                        catch { model.problem = error.localizedDescription }
                    }
                }
            }
        }.padding(Space.xl).surface().gridProbe("practice-plan", area: "practice", edge: nil)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Practice history").font(.title2.bold())
            if model.journal.entries.isEmpty { Text("Rate a transition to save it here.").foregroundStyle(.secondary) }
            ForEach(model.journal.entries.prefix(30)) { log in
                HStack {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(log.title).fontWeight(.semibold)
                        Text("\(log.date.formatted()) · \(log.drill) · \(StatusText.duration(log.seconds)) · \(ratings[min(3,max(0,log.rating - 1))])").foregroundStyle(.secondary)
                        if !log.note.isEmpty { Text(log.note) }
                    }
                    Spacer()
                    Button("Repeat") { model.practicePair = (log.a,log.b); rated = false }
                        .disabled(!tracks.contains { $0.uuid == log.a } || !tracks.contains { $0.uuid == log.b })
                }.padding(Space.lg).surface()
            }
        }
    }
}
