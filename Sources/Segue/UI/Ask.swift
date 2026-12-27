import SwiftUI

/// One button of a question.
struct AskAction {
    enum Kind { case main, plain, destructive, cancel }
    let title: String
    var kind = Kind.plain
    var run: () -> Void = {}

    static func cancel(_ title: String = "Cancel", _ run: @escaping () -> Void = {}) -> AskAction { AskAction(title: title, kind: .cancel, run: run) }
}

extension View {
    /// Asks a question in Segue's own look, in place of a system alert. Return picks the main action, Escape the cancel one.
    /// With `name`, it also asks for a name. `rows` are facts to decide on, like folders and how many songs each one has.
    func ask(_ title: String, isPresented: Binding<Bool>, message: String = "", rows: [(name: String, detail: String)] = [], name: Binding<String>? = nil, actions: [AskAction]) -> some View {
        sheet(isPresented: isPresented) { AskCard(title: title, message: message, rows: rows, name: name, actions: actions, isPresented: isPresented) }
    }
}

private struct AskCard: View {
    // Kept from when the question opened: the data behind it can be gone while the card slides away.
    @State var title: String
    @State var message: String
    @State var rows: [(name: String, detail: String)]
    let name: Binding<String>?
    @State var actions: [AskAction]
    @Binding var isPresented: Bool
    @FocusState private var isNaming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(title).font(.partTitle).accessibilityAddTraits(.isHeader)
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            }.fixedSize(horizontal: false, vertical: true)
            if !rows.isEmpty { facts }
            if let name {
                TextField("Name", text: name).wellField().focused($isNaming).controlSize(.large).onAppear { isNaming = true }
            }
            let row = actions.count > 3 ? AnyLayout(VStackLayout(alignment: .trailing, spacing: Space.sm)) : AnyLayout(HStackLayout(spacing: Space.sm))
            row {
                ForEach(actions.sorted { rank($0) < rank($1) }, id: \.title) { button($0) }
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(Space.xl).frame(width: 400, alignment: .leading)
        .sheetLook()
        .modifier(CalmUnlessNaming(isNaming: name != nil))
    }

    private var facts: some View {
        VStack(spacing: Space.sm) {
            ForEach(rows, id: \.name) { row in
                Divider()
                HStack(spacing: Space.md) {
                    Text(row.name).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(row.detail).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                }.accessibilityElement(children: .combine)
            }
        }
    }

    /// Cancel comes first and the main action last, at the right edge.
    private func rank(_ action: AskAction) -> Int {
        switch action.kind { case .cancel: 0; case .plain: 1; case .destructive: 2; case .main: 3 }
    }

    @ViewBuilder private func button(_ action: AskAction) -> some View {
        switch action.kind {
        case .main: Button(action.title) { pick(action) }.mainAction().controlSize(.large).keyboardShortcut(.defaultAction)
        case .cancel: Button(action.title) { pick(action) }.keyboardShortcut(.cancelAction)
        case .destructive: Button(action.title, role: .destructive) { pick(action) }
        case .plain: Button(action.title) { pick(action) }
        }
    }

    private func pick(_ action: AskAction) {
        action.run()
        // The action may have closed the question itself. Closing twice would count as Cancel.
        if isPresented { isPresented = false }
    }
}

private struct CalmUnlessNaming: ViewModifier {
    let isNaming: Bool
    func body(content: Content) -> some View { if isNaming { content } else { content.noInitialFocus() } }
}
