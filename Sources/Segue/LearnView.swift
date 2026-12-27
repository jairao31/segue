import SwiftUI
import SegueKit

/// The Learn page: the controller, guided drills, and a glossary.
struct LearnView: View {
    @Environment(AppModel.self) private var model
    @State private var glossary = GlossaryState()

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            switch model.learnSection {
            case .deck: DeckGuideView(panel: model.deckPanel)
            case .drills: DrillsView()
            case .glossary: GlossaryView(state: $glossary)
            }
        }
        .topBar {
            BarTitle(title: "Learn", detail: "DDJ-FLX4 · rekordbox").frame(maxWidth: .infinity, alignment: .leading)
            Segments(title: "Learn section", selection: $model.learnSection, options: LearnSection.allCases.map { ($0, $0.title) }).fixedSize()
                .help("Switch between the deck guide, drills, and glossary (⌥⌘1, ⌥⌘2, ⌥⌘3)")
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1).allowsHitTesting(false)
        }
        .navigationTitle("Learn")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gridArea("learn", inset: 0)
    }
}

// MARK: Drills

struct DrillsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        let chosen = model.learnDrill
        HStack(spacing: 0) {
            VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("\(model.drillsDone.count) of \(Drills.all.count) done").font(.headline).monospacedDigit()
                ProgressView(value: Double(min(model.drillsDone.count, Drills.all.count)), total: Double(Drills.all.count)).accessibilityLabel("Drills done")
            }.padding(Space.lg)
            List(Drills.all, selection: $model.learnDrill) { drill in
                HStack {
                    Label(drill.title, systemImage: model.drillsDone.contains(drill.id) ? "checkmark.circle.fill" : "circle")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(model.drillsDone.contains(drill.id) ? Palette.accentText : .primary)
                }
                .tag(drill.id)
            }
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, Space.section)
            }
            .containerRelativeFrame(.horizontal) { width, _ in width < 720 ? 208 : 260 }
            Divider()
            if let drill = Drills.all.first(where: { $0.id == chosen }) {
                DrillDetail(drill: drill).id(drill.id)
            } else {
                ContentUnavailableView("Pick a Drill", systemImage: "list.number")
            }
        }
        .gridProbe("drills", area: "learn", edge: nil)
    }
}

private struct DrillDetail: View {
    @Environment(AppModel.self) private var model
    let drill: Drill

    private var done: Bool { model.drillsDone.contains(drill.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(drill.title).font(.sectionTitle)
                    Text(drill.summary).foregroundStyle(.secondary)
                }
                if drill.needsPair { tracks }
                VStack(alignment: .leading, spacing: Space.md) {
                    Text("Steps").font(.headline)
                    ForEach(Array(drill.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                            Text("\(index + 1)").font(.body.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Palette.accentText).frame(width: Space.xl, alignment: .trailing)
                            Text(step)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("You've got it when").font(.headline)
                    Text(drill.goal)
                }
                if let tip = drill.tip {
                    Label(tip, systemImage: "lightbulb").foregroundStyle(.secondary)
                }
                Group {
                    if done {
                        Button("Mark as Not Done", systemImage: "arrow.uturn.backward") { model.drillsDone.remove(drill.id) }
                    } else {
                        Button("Mark as Done", systemImage: "checkmark.circle") { model.drillsDone.insert(drill.id) }
                            .mainAction()
                    }
                }
                .help("Toggle drill completion (⇧⌘Return)")
            }
            .padding(Space.margin)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var tracks: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Your tracks").font(.headline)
            if let pair = model.practicePair, let a = model.track(pair.0), let b = model.track(pair.1) {
                PairCard(a: a, b: b)
                Button("Open transition coach") { model.coach(a, b) }
                Text("Load A on the left deck and B on the right.").foregroundStyle(.secondary)
            } else if let message = model.practiceMessage {
                Text(message).foregroundStyle(.secondary)
            } else {
                Text("This drill needs two tracks that fit together.").foregroundStyle(.secondary)
            }
            Button(model.practicePair == nil ? "Pick Two Tracks" : "Pick Another Pair", systemImage: "dice") {
                model.pickPracticePair(showCrate: false)
            }
            .help("Choose two tracks with close tempos and a safe key move (⇧⌘P)")
        }
    }
}

// MARK: Glossary

private struct GlossaryState {
    var search = ""
    var group: GlossaryTerm.Group?
    var focused: String?
    var topTerm: String?
}

private struct GlossaryView: View {
    @Binding var state: GlossaryState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.md) {
                TextField("Search the glossary", text: $state.search)
                    .wellField()
                    .frame(maxWidth: 320)
                    .accessibilityLabel("Search the glossary")
                PillPicker(title: "Group", selection: $state.group, options: [(nil, "All Groups")] + GlossaryTerm.Group.allCases.map { (Optional($0), $0.rawValue) })
                Spacer()
            }
            .padding(.horizontal, Space.margin)
            .padding(.vertical, Space.md)
            Divider()
            let terms = Glossary.search(state.search, in: state.group)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.xl) {
                    ForEach(terms) { term in
                        TermCard(term: term, highlighted: state.focused == term.name) { name in
                            // Restore the full list and its destination together, even
                            // when the related term was excluded by the search.
                            state = GlossaryState(focused: name, topTerm: name)
                        }
                    }
                    if terms.isEmpty {
                        ContentUnavailableView.search(text: state.search)
                    }
                }
                .scrollTargetLayout()
                .padding(Space.margin)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollPosition(id: $state.topTerm, anchor: .top)
        }
        .gridProbe("glossary", area: "learn", edge: nil)
    }
}

private struct TermCard: View {
    let term: GlossaryTerm
    let highlighted: Bool
    let jump: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(term.name).font(.partTitle)
                Text(term.group.rawValue).font(.callout).foregroundStyle(.secondary)
            }
            Text(term.summary).font(.body.weight(.medium))
            Text(term.detail).foregroundStyle(.secondary)
            if !term.related.isEmpty {
                HStack(spacing: Space.sm) {
                    Text("See also").foregroundStyle(.secondary)
                    ForEach(term.related, id: \.self) { name in
                        Button(name) { jump(name) }.buttonStyle(.plain).foregroundStyle(Palette.accentText)
                    }
                }
                .padding(.top, Space.xs)
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlighted ? Palette.accent.opacity(0.12) : .clear, in: .rect(cornerRadius: 8))
    }
}
