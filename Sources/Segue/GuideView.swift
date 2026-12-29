import SwiftUI
import SegueKit

extension AppModel {
    func showGuide(_ topic: String? = nil) {
        guideSearch = ""
        if let topic { guideTopic = topic }
        sidebar = .guide
    }

    /// Goes to the place a button of the Guide names. Settings is a window of its own, so the view opens it.
    func open(_ place: GuidePlace) {
        switch place {
        case .home: showMusic(.forYou)
        case .downloads: showMusic(.downloads)
        case .studio: sidebar = .studio
        case .crate: sidebar = .crate
        case .watchedFolders: sidebar = .crate; showsWatchedFolders = true
        case .practice: sidebar = .practice
        case .playlists: sidebar = .playlists
        case .sets: sidebar = .sets
        case .learn: sidebar = .learn
        case .settings: break
        }
    }
}

/// The Guide page: what Segue can do and how. The words are in `Guide` (SegueKit).
struct GuideView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            // A small window has the topics in a menu above, or the words would get too little room.
            if !model.isNarrow { topics; Divider() }
            // A new topic starts at its top.
            ScrollView {
                Group {
                    if !model.guideSearch.trimmingCharacters(in: .whitespaces).isEmpty { GuideResults(hits: Guide.search(model.guideSearch)) }
                    else if let topic = Guide.topic(model.guideTopic) { GuideTopicView(topic: topic) }
                }
                .padding(model.isNarrow ? Space.margin : Space.section)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .id(model.guideTopic)
        }
        .topBar {
            BarTitle(title: "Guide", detail: "How Segue works")
            if model.isNarrow {
                PillPicker(title: "Topic", selection: $model.guideTopic, options: Guide.topics.map { ($0.id, $0.title) }, showsTitle: false, maxNameWidth: 144)
                    .onChange(of: model.guideTopic) { model.guideSearch = "" }
            }
            Spacer(minLength: Space.lg)
            SearchField(prompt: "Search the Guide", text: $model.guideSearch).frame(maxWidth: 280)
                .accessibilityLabel("Search the Guide")
        }
        .navigationTitle("Guide")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gridArea("guide", inset: 0)
    }

    private var topics: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(Guide.topics) { topic in
                    let isOn = topic.id == model.guideTopic && model.guideSearch.isEmpty
                    Button { model.showGuide(topic.id) } label: {
                        HStack(spacing: Space.md) {
                            Image(systemName: topic.symbol).frame(width: 16).foregroundStyle(isOn ? AnyShapeStyle(Palette.accentText) : AnyShapeStyle(.secondary))
                            Text(topic.title).fontWeight(isOn ? .medium : .regular).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Space.md).frame(height: 32)
                        .gel(RoundedRectangle(cornerRadius: Space.sm), tint: Light.chosen, isShown: isOn)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }.padding(Space.md)
        }
        .frame(width: 232)
        .gridProbe("guide-topics", area: "guide", edge: nil)
    }
}

private struct GuideTopicView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    let topic: GuideTopic

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            HStack(alignment: .top, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(topic.title).font(.pageTitle).accessibilityAddTraits(.isHeader)
                    Text(topic.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let place = topic.place { Button(place.action) { go(place) }.mainAction().controlSize(.large) }
            }
            if topic.id == Guide.colors { KeyLesson() }
            if topic.id == Guide.shortcuts { shortcuts }
            else {
                VStack(spacing: 0) {
                    ForEach(Array(topic.items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider().padding(.leading, Space.lg) }
                        GuideRow(item: item, step: topic.id == Guide.start ? index + 1 : nil, go: go)
                    }
                }.surface()
            }
            if let index = Guide.topics.firstIndex(of: topic), index + 1 < Guide.topics.count {
                let next = Guide.topics[index + 1]
                HStack {
                    Spacer()
                    Button { model.showGuide(next.id) } label: {
                        HStack(spacing: Space.sm) { Text("Next: \(next.title)"); Image(systemName: "arrow.right") }
                    }
                }
            }
        }
    }

    private func go(_ place: GuidePlace) {
        if place == .settings { openSettings() } else { model.open(place) }
    }

    private var shortcuts: some View {
        ForEach(Guide.shortcutGroups) { group in
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(group.title).font(.partTitle).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(group.rows) { row in
                        if row != group.rows.first { Divider().padding(.leading, Space.lg) }
                        HStack { Text(row.title); Spacer(minLength: Space.lg); Keys(row.keys) }
                            .padding(.horizontal, Space.lg).padding(.vertical, Space.sm)
                            .accessibilityElement(children: .combine)
                    }
                }.surface()
            }
        }
    }
}

/// One thing Segue can do: its icon or the number of the step, how it works, and the keys or the button for it.
private struct GuideRow: View {
    let item: GuideItem
    var step: Int?
    /// In search results: where the item is. The whole row is a button there, so it has none of its own.
    var topic: String?
    var go: (GuidePlace) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .top, spacing: Space.lg) {
            Group {
                if let step { Text("\(step)").font(.partTitle).monospacedDigit() }
                else if item.symbol == "like" { LikeMark().frame(width: 16, height: 16) }
                else { Image(systemName: item.symbol) }
            }
            .frame(width: Space.section, height: Space.section).background(Light.raised, in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Text(item.title).font(.headline)
                    if let topic { Text(topic).font(.callout).foregroundStyle(.secondary) }
                }
                Text(item.text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if topic == nil, let place = item.place { Button(place.action) { go(place) } }
            else if let command = item.command { Keys(command.keys) }
        }
        .padding(Space.lg)
    }
}

/// The keys of a shortcut.
private struct Keys: View {
    let keys: String
    init(_ keys: String) { self.keys = keys }

    var body: some View {
        Text(keys).font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize()
            .padding(.horizontal, Space.sm).frame(height: 24)
            .background(Light.raised, in: .rect(cornerRadius: Space.sm))
            .accessibilityLabel("Shortcut \(keys)")
    }
}

private struct GuideResults: View {
    @Environment(AppModel.self) private var model
    let hits: [Guide.Hit]

    var body: some View {
        if hits.isEmpty {
            ContentUnavailableView("Nothing Found", systemImage: "magnifyingglass", description: Text("Try one simple word, like “folder” or “key”."))
        } else {
            VStack(spacing: 0) {
                ForEach(hits) { hit in
                    if hit != hits.first { Divider().padding(.leading, Space.lg) }
                    Button { model.showGuide(hit.topic.id) } label: {
                        GuideRow(item: hit.item, topic: hit.topic.title).hoverRow(radius: Space.xl).contentShape(.rect)
                    }
                    .buttonStyle(.plain).help("Open “\(hit.topic.title)”")
                }
            }.surface()
        }
    }
}

/// The key wheel to try out: click a key, and the ones that mix with it stay bright.
private struct KeyLesson: View {
    @State private var key = CamelotKey(number: 8, isMinor: true)

    var body: some View {
        HStack(spacing: Space.section) {
            CamelotWheel(base: key, chosen: nil) { key = $0 }
            VStack(alignment: .leading, spacing: Space.md) {
                Text("Click a key").font(.sectionTitle)
                Text("The bright ones mix with it. They have nearly the same color.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let key {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ForEach(MixFinder.compatibleKeys(of: key).sorted { ($0 == key ? 0 : 1, $0.code) < ($1 == key ? 0 : 1, $1.code) }, id: \.code) { KeyBadge(key: $0) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.xl).frame(maxWidth: .infinity, alignment: .leading).surface()
    }
}
