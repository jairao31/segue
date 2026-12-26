import SwiftUI
import SegueKit

/// The Learn page: the controller, guided drills, and a glossary.
struct LearnView: View {
    @Environment(AppModel.self) private var model
    static let sectionPickerID = "learn-sections"
    @State private var deckControl: String? = "left.sync"
    @State private var glossary = GlossaryState()

    var body: some View {
        @Bindable var model = model
        // A Group forwards the toolbar to each branch, replacing the picker
        // on every click. Keep a single toolbar owner as the section changes.
        VStack(spacing: 0) {
            switch model.learnSection {
            case .deck: DeckGuideView(chosen: $deckControl)
            case .drills: DrillsView()
            case .glossary: GlossaryView(state: $glossary)
            }
        }
        .toolbar {
            ToolbarItem(id: Self.sectionPickerID, placement: .principal) {
                Picker("Learn section", selection: $model.learnSection) {
                    ForEach(LearnSection.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(Self.sectionPickerID)
                .help("Switch between the deck guide, drills, and glossary (⌥⌘1, ⌥⌘2, ⌥⌘3)")
            }
        }
        .navigationTitle("Learn")
        .navigationSubtitle("DDJ-FLX4 · rekordbox")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gridArea("learn", inset: 0)
    }
}

// MARK: Deck guide

/// A drawing of the controller. Choose any control to see what it does.
struct DeckGuideView: View {
    @Binding var chosen: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                Text("Controller guide").font(.largeTitle.bold())
                Text("PIONEER DJ   /   DDJ-FLX4").eyebrow().foregroundStyle(Palette.accentText)
                DeckDiagram(chosen: $chosen)
                detail.padding(Space.xl).surface()
            }.padding(Space.xxl).frame(maxWidth: 1040)
        }
        .frame(maxWidth: .infinity)
        .gridProbe("deck-guide", area: "learn", edge: nil)
    }

    @ViewBuilder
    private var detail: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            if let control = chosen.flatMap({ DeckLayout.control($0) }) {
                Text(section(of: control)).font(.callout).foregroundStyle(.secondary)
                Text(control.name).font(.title3.bold())
                Text(control.what)
                if let shift = control.shift {
                    Label(shift, systemImage: "arrow.up.square").foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView("Pick a Control", systemImage: "hand.tap",
                                       description: Text("Click any part of the controller to see what it does."))
            }
            Spacer(minLength: 0)
            Text("A simplified drawing of the controller's top face. The manual that came with your unit has the last word.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section(of control: DeckControl) -> String {
        switch control.place {
        case .left: "Left deck"
        case .right: "Right deck"
        case .centre: "Mixer"
        }
    }
}

struct DeckDiagram: View {
    @Binding var chosen: String?

    var body: some View {
        GeometryReader { proxy in
            let width = min(proxy.size.width, proxy.size.height * DeckControl.aspect)
            let height = width / DeckControl.aspect
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Space.xxl).fill(LinearGradient(colors: [Light.cardTop, Light.cardBottom], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: Space.xxl).strokeBorder(Rim.style)
                ForEach(DeckLayout.mixerRowLabels, id: \.text) { row in
                    Text(row.text)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: width * 0.06, height: height * 0.03)
                        .offset(x: width * (DeckLayout.mixerRowLabelX - 0.03), y: height * (row.y - 0.015)) // grid: ok drawing positions come from fractions of the picture
                }
                ForEach(DeckLayout.controls.filter { DeckLayout.captioned[$0.id] != nil }) { control in
                    Text(DeckLayout.captioned[control.id] ?? "")
                        .font(.system(size: 10, weight: .medium))
                        .fontWidth(.condensed)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: control.width * width + 16, height: height * 0.03)
                        .offset(x: (control.x + control.width / 2) * width - (control.width * width + 16) / 2, // grid: ok drawing positions come from fractions of the picture
                                y: (control.y + control.height) * height)
                }
                ForEach(DeckLayout.controls) { control in
                    ControlShape(control: control, selected: chosen == control.id, size: CGSize(width: width, height: height)) {
                        chosen = control.id
                    }
                }
            }
            .frame(width: width, height: height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .aspectRatio(DeckControl.aspect, contentMode: .fit)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pioneer DJ DDJ-FLX4 controller")
    }
}

private struct ControlShape: View {
    let control: DeckControl
    let selected: Bool
    let size: CGSize
    let action: () -> Void
    @State private var hovering = false

    private var frame: CGSize { CGSize(width: control.width * size.width, height: control.height * size.height) }

    // Keep a legible face label on small drawings. Help and VoiceOver
    // always use the full control name.
    private var faceLabel: String {
        switch control.id {
        case "left.shift", "right.shift": frame.width < 24 ? "⇧" : control.label
        case "mixer.smartcfx": frame.width < 24 ? "FX" : control.label
        case "mixer.smartfader": frame.width < 28 ? "SF" : control.label
        case "mixer.fxchannel": frame.width < 36 ? "1·2" : control.label
        default: control.label
        }
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                shape
                if !control.label.isEmpty {
                    Text(faceLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .fontWidth(frame.width < 28 ? .compressed : .condensed)
                        .minimumScaleFactor(0.65)
                        .lineLimit(1)
                        .foregroundStyle(selected ? Palette.onAccent : .primary)
                        .padding(.horizontal, 1)
                }
            }
            .frame(width: frame.width, height: frame.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .offset(x: control.x * size.width, y: control.y * size.height) // grid: ok drawing positions come from fractions of the picture
        .help(control.name)
        .accessibilityLabel(control.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var shape: some View {
        let tint: Color? = selected ? Palette.accent : nil
        Group { drawing(tint) }.overlay { if hovering, !selected { Color.clear.background(StudioStyle.hover, in: .rect(cornerRadius: Space.sm)) } }
    }

    @ViewBuilder
    private func drawing(_ tint: Color?) -> some View {
        switch control.shape {
        case .wheel:
            ZStack {
                Circle().fill(.clear).gel(Circle(), tint: tint)
                // The platter carries the color of the song on its deck.
                Circle().fill(.clear).gel(Circle(), tint: CamelotColor.tint(control.place == .right ? ThemeStore.shared.deckB : ThemeStore.shared.deckA))
                    .padding(min(frame.width, frame.height) * 0.22)
            }
            .frame(width: min(frame.width, frame.height), height: min(frame.width, frame.height))
        case .knob:
            Circle().fill(.clear).gel(Circle(), tint: tint)
                .frame(width: min(frame.width, frame.height), height: min(frame.width, frame.height))
        case .slider:
            Capsule().fill(.clear).gel(Capsule(), tint: tint)
        case .pad:
            Color.clear.gel(RoundedRectangle(cornerRadius: 4), tint: tint)
        case .button:
            Color.clear.gel(RoundedRectangle(cornerRadius: 8), tint: tint)
        }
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
                    Text(drill.title).font(.title2.bold())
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
                            .buttonStyle(.bordered)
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
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 320)
                    .accessibilityLabel("Search the glossary")
                Picker("Group", selection: $state.group) {
                    Text("All Groups").tag(GlossaryTerm.Group?.none)
                    ForEach(GlossaryTerm.Group.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }
                .frame(width: 220)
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
                Text(term.name).font(.title3.bold())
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
