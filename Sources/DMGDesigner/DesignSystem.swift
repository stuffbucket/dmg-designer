import SwiftUI

enum DesignerTokens {
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacingM: CGFloat = 12
    static let spacingL: CGFloat = 16
    static let cornerRadius: CGFloat = 8
    static let controlHeight: CGFloat = 24
    static let inspectorPadding: CGFloat = 12
    static let numericFieldWidth: CGFloat = 56
}

/// A native form section shared by the sidebars and selection inspector.
struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Section {
            content
        } header: {
            Text(title)
        }
    }
}

/// Keeps custom inspector controls on the same label column as native form rows.
struct LabeledInspectorControl<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        LabeledContent(label) {
            content
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// A compact, directly editable numeric form row.
struct PrecisionField: View {
    let label: String
    @Binding var value: Double
    var suffix: String = ""
    var onCancel: () -> Void = {}

    var body: some View {
        HStack(spacing: DesignerTokens.spacingS) {
            Text(label)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            TextField(
                "",
                value: $value,
                format: .number.precision(.fractionLength(0...2))
            )
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: .infinity)
            .onExitCommand(perform: onCancel)
            .accessibilityLabel(label)

            if !suffix.isEmpty {
                Text(suffix)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 14, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct DraftTextField: View {
    let title: String
    @Binding var value: String
    var axis: Axis = .horizontal
    var alignment: TextAlignment = .leading
    var plainStyle = false
    var onCancel: () -> Void = {}

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if plainStyle {
                field.textFieldStyle(.plain)
            } else {
                field.textFieldStyle(.roundedBorder)
            }
        }
    }

    private var field: some View {
        TextField(title, text: $draft, axis: axis)
            .multilineTextAlignment(alignment)
            .focused($focused)
            .onAppear { draft = value }
            .onChange(of: value) { _, newValue in
                if !focused { draft = newValue }
            }
            .onSubmit(commit)
            .onChange(of: focused) { wasFocused, isFocused in
                if wasFocused && !isFocused { commit() }
            }
            .onExitCommand {
                draft = value
                focused = false
                onCancel()
            }
    }

    private func commit() {
        value = draft
    }
}
