import Charts
import SwiftUI
import SegueKit

/// The title row every page starts with.
struct PageHeader<Actions: View>: View {
    let title: String
    var detail = ""
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                if !detail.isEmpty { Text(detail).foregroundStyle(.secondary) }
            }
            Spacer(minLength: Space.lg)
            GlassEffectContainer { HStack(spacing: Space.sm) { actions } }.buttonStyle(.glass).tint(nil)
        }
        .controlSize(.large)
    }
}

/// A choice in a row of filters.
struct Chip: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title)
            }
            .fontWeight(isOn ? .semibold : .regular)
            .lineLimit(1).fixedSize()
            .foregroundStyle(isOn ? Palette.onAccent : .primary)
            .padding(.horizontal, Space.md).frame(height: 28)
            .gel(tint: isOn ? Palette.accent : nil)
            .overlay { if hovering, !isOn { Capsule().fill(StudioStyle.hover).allowsHitTesting(false) } }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Energy from 1 to 10 as a small bar with its number.
struct EnergyMeter: View {
    let value: Int
    /// The bar takes the color of the song's key.
    let key: CamelotKey?

    var body: some View {
        if value > 0 {
            HStack(spacing: Space.sm) {
                Capsule().fill(StudioStyle.track).frame(width: 40, height: 8)
                    .overlay(alignment: .leading) {
                        Capsule().fill(LinearGradient(colors: [CamelotColor.light(key), CamelotColor.tint(key)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 40 * CGFloat(min(10, value)) / 10, height: 8)
                    }
                Text("\(value)").monospacedDigit().foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Energy \(value) of 10")
            .help("Energy \(value) of 10")
        } else {
            Text("–").foregroundStyle(.secondary).accessibilityLabel("Energy unknown")
        }
    }
}

/// Highlights a row under the pointer.
private struct HoverRow: ViewModifier {
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .background(hovering ? StudioStyle.hover : .clear, in: .rect(cornerRadius: Space.sm))
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverRow() -> some View { modifier(HoverRow()) }
}

/// Practice over the last weeks: how much, and how well it went.
struct ProgressCard: View {
    let progress: PracticeMemory.Progress

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Your progress").font(.headline)
            HStack(alignment: .top, spacing: Space.xl) {
                number("\(progress.streak)", "day streak")
                number("\(progress.attemptsThisWeek)", "this week")
                number(progress.goodPercent.map { "\($0)%" } ?? "–", "went well")
            }
            if progress.weeks.contains(where: { $0.good + $0.rough > 0 }) {
                Chart(progress.weeks) { week in
                    BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Attempts", week.good), width: .ratio(0.6))
                        .foregroundStyle(by: .value("Result", "Went well"))
                    BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Attempts", week.rough), width: .ratio(0.6))
                        .foregroundStyle(by: .value("Result", "Needs work"))
                }
                .chartForegroundStyleScale(["Went well": Palette.accent, "Needs work": Color.primary.opacity(0.18)])
                .chartXAxis { AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
                .chartLegend(position: .bottom, alignment: .leading)
                .frame(minHeight: 104)
                .accessibilityLabel("Practice attempts in each of the last eight weeks")
            } else {
                Spacer(minLength: 0)
                Text("Rate a mix on the Practice page and your weeks show up here.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(Space.xl).surface()
    }

    private func number(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title.bold()).monospacedDigit()
            Text(name).font(.callout).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
}
