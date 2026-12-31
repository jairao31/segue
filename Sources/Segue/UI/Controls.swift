import SwiftUI

/// Segue's own controls: flat, quiet shapes with plain text. Color is left for the main action and for keys.
/// What stays Apple's: the menus that open, the menu bar, the file panels, and the three round window buttons.

/// Every ordinary button on a page.
struct QuietButton: ButtonStyle {
    /// No fill until the pointer is on it, for a row of icons beside a main button.
    var isBare = false
    func makeBody(configuration: Configuration) -> some View { Pill(isBare: isBare, configuration: configuration) }

    private struct Pill: View {
        @Environment(\.controlSize) private var size
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false
        let isBare: Bool
        let configuration: Configuration

        var body: some View {
            configuration.label
                .font(ControlHeight.isSmall(size) ? .callout.weight(.medium) : .body.weight(.medium)).lineLimit(1)
                .foregroundStyle(!isEnabled ? AnyShapeStyle(.tertiary) : configuration.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                .padding(.horizontal, ControlHeight.isSmall(size) ? Space.sm : Space.md)
                .frame(minWidth: ControlHeight.of(size), minHeight: ControlHeight.of(size))
                .background(hovering && isEnabled ? Light.raisedHover : isBare ? .clear : Light.raised, in: .capsule)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .contentShape(.capsule)
                .onHover { hovering = $0 }
        }
    }
}

enum ControlHeight {
    static func isSmall(_ size: ControlSize) -> Bool { size == .small || size == .mini }
    static func of(_ size: ControlSize) -> CGFloat { isSmall(size) ? 24 : size == .large || size == .extraLarge ? 32 : 28 }
}

extension View {
    /// Gives a window's pages and sheets Segue's own buttons and menus.
    func quietControls() -> some View { buttonStyle(QuietButton()).menuStyle(.button).toggleStyle(QuietSwitch()).disclosureGroupStyle(QuietDisclosure()).labeledContentStyle(QuietRow()) }

    /// What every sheet has in common: Segue's controls and one background. A sheet does not take these from its window.
    func sheetLook() -> some View {
        quietControls().scrollContentBackground(.hidden).presentationBackground { ZStack { StudioStyle.panel; Light.card } }
    }

    /// A text field that lies in the page.
    func wellField() -> some View { modifier(WellField()) }
}

private struct WellField: ViewModifier {
    @Environment(\.controlSize) private var size
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Space.sm)
        content
            .textFieldStyle(.plain).focused($isFocused)
            .padding(.horizontal, Space.md).padding(.vertical, Space.xs)
            .frame(minHeight: ControlHeight.of(size))
            .background(Light.well, in: shape)
            .overlay { shape.strokeBorder(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(Light.line), lineWidth: 1).allowsHitTesting(false) }
    }
}

/// One choice out of a few, side by side.
struct Segments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, name: String)]
    /// Shares the whole width between the choices.
    var fills = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button { selection = option.value } label: {
                    // Three choices in a panel need the room: numbers can have three digits.
                    Text(option.name).font(fills && options.count > 2 ? .callout.weight(.medium) : .body.weight(.medium)).lineLimit(1)
                        .foregroundStyle(isOn ? .primary : .secondary)
                        .padding(.horizontal, fills && options.count > 2 ? Space.xs : Space.md)
                        .frame(maxWidth: fills ? .infinity : nil).frame(height: 24)
                        .background(isOn ? Light.chosen : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2).background(Light.well, in: .capsule)
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// One choice out of many, in a menu that shows the current one.
struct PillPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, name: String)]
    var showsTitle = true
    /// A longer name is cut on the button. The menu shows all of it.
    var maxNameWidth: CGFloat?
    /// Commands under the choices.
    var more: [(name: String, run: () -> Void)] = []

    var body: some View {
        let current = options.first { $0.value == selection }?.name ?? "–"
        HStack(spacing: Space.sm) {
            if showsTitle { Text(title).foregroundStyle(.secondary).accessibilityHidden(true) }
            Menu {
                Picker(title, selection: $selection) {
                    ForEach(options, id: \.value) { Text($0.name).tag($0.value) }
                }.pickerStyle(.inline).labelsHidden()
                if !more.isEmpty {
                    Divider()
                    ForEach(more, id: \.name) { command in Button(command.name) { command.run() } }
                }
            } label: { MenuName(current, maxWidth: maxNameWidth) }
            .menuIndicator(.hidden)
            .accessibilityLabel(title).accessibilityValue(current)
        }
        .fixedSize()
    }
}

/// The words on a menu button, with a small arrow.
struct MenuName: View {
    let name: String
    var symbol: String?
    var maxWidth: CGFloat?
    init(_ name: String, symbol: String? = nil, maxWidth: CGFloat? = nil) { self.name = name; self.symbol = symbol; self.maxWidth = maxWidth }

    var body: some View {
        HStack(spacing: Space.sm) {
            if let symbol { Image(systemName: symbol) }
            Text(name).lineLimit(1).frame(maxWidth: maxWidth, alignment: .leading)
            Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
        }
    }
}

/// A round mark on a picture: play, download, or how far the download is.
struct CoverDisc<Mark: View>: View {
    var size: CGFloat = 32
    var isBright = false
    @ViewBuilder var mark: Mark

    var body: some View {
        mark
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(isBright ? Light.scrimHover : Light.scrim, in: .circle)
            .contentShape(.circle)
            .environment(\.colorScheme, .dark)
    }
}

/// A name on the left and its value or control on the right, on one line.
struct QuietRow: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.md) {
            configuration.label
            Spacer(minLength: Space.md)
            configuration.content.foregroundStyle(.secondary)
        }
    }
}

/// A switch after its label.
struct QuietSwitch: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button { withAnimation(Light.quick) { configuration.isOn.toggle() } } label: {
            HStack(spacing: Space.md) {
                configuration.label
                Spacer(minLength: 0)
                Capsule().fill(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Light.raisedHover))
                    .frame(width: 36, height: 20)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.secondary)).padding(4)
                    }
            }.contentShape(.rect).opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

/// A box to tick before its label, for lists.
struct TickBox: ToggleStyle {
    /// Off when the row has the words already. VoiceOver still reads the label.
    var showsLabel = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                if showsLabel { configuration.label }
            }.contentShape(.rect).opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox) }
    }
}

/// A number that goes up and down one step at a time.
struct Steps: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var name: (Int) -> String = { "\($0)" }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: Space.sm) {
                Button("Less", systemImage: "minus") { value = max(range.lowerBound, value - 1) }.disabled(value <= range.lowerBound)
                Text(name(value)).monospacedDigit().frame(minWidth: 64)
                Button("More", systemImage: "plus") { value = min(range.upperBound, value + 1) }.disabled(value >= range.upperBound)
            }.labelStyle(.iconOnly).controlSize(.small)
        }
        .accessibilityRepresentation { Stepper("\(title): \(name(value))", value: $value, in: range) }
    }
}

/// A thin line to drag along, for volume and for the place in a song.
struct Fader: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    /// Called when the drag ends.
    var onEnd: () -> Void = {}
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { proxy in
            let knob: CGFloat = 12, room = max(1, proxy.size.width - knob)
            let part = min(1, max(0, (value - range.lowerBound) / max(range.upperBound - range.lowerBound, .ulpOfOne)))
            ZStack(alignment: .leading) {
                Capsule().fill(Light.raisedHover).frame(height: 4)
                Capsule().fill(.tint).frame(width: part * room + knob / 2, height: 4)
                Circle().fill(.primary).frame(width: knob, height: knob).offset(x: part * room) // grid: ok the knob is where the value is
            }
            .frame(maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let part = min(1, max(0, (drag.location.x - knob / 2) / room))
                value = range.lowerBound + part * (range.upperBound - range.lowerBound)
            }.onEnded { _ in onEnd() })
        }
        .frame(height: 16).opacity(isEnabled ? 1 : 0.4)
        .accessibilityRepresentation { Slider(value: $value, in: range) { Text(title) } onEditingChanged: { if !$0 { onEnd() } } }
    }
}

/// A heading that opens and closes what is under it.
struct QuietDisclosure: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(Light.quick) { configuration.isExpanded.toggle() } } label: {
                HStack(spacing: Space.sm) { DisclosureArrow(isOpen: configuration.isExpanded); configuration.label; Spacer(minLength: 0) }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityValue(configuration.isExpanded ? "Open" : "Closed")
            if configuration.isExpanded { configuration.content }
        }
    }
}

struct DisclosureArrow: View {
    let isOpen: Bool
    var body: some View {
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12).accessibilityHidden(true)
    }
}
