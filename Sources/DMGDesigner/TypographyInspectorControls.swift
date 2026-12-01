import SwiftUI

struct InspectorLabeledColumn<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TypographyPopupField<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    @State private var presented = false

    var body: some View {
        InspectorField {
            InspectorFieldSegment(action: { presented.toggle() }) {
                Text(title(selection))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .padding(.horizontal, 9)
        }
        .popover(isPresented: $presented, arrowEdge: .trailing) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(options, id: \.self) { option in
                        Button {
                            selection = option
                            presented = false
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selection == option ? "checkmark" : "")
                                    .frame(width: 12)
                                Text(title(option))
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                    }
                }
                .padding(.vertical, 8)
            }
            .frame(width: 260, height: min(300, CGFloat(max(1, options.count)) * 30 + 16))
        }
    }
}

struct TypographyAlignmentControl: View {
    @Binding var selection: TextAlignmentOption

    private let options = TextAlignmentOption.allCases

    var body: some View {
        InspectorField {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                Button {
                    selection = option
                } label: {
                    Image(systemName: option.systemImage)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(selection == option ? Color.accentColor : Color.clear)
                        .foregroundStyle(selection == option ? Color.white : Color.primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if index < options.count - 1 {
                    InspectorFieldSeparator()
                }
            }
        }
    }
}

private extension TextAlignmentOption {
    var systemImage: String {
        switch self {
        case .leading: "text.alignleft"
        case .center: "text.aligncenter"
        case .trailing: "text.alignright"
        }
    }
}

struct TypographyNumericField: View {
    @Binding var value: Double
    let suffix: String
    @FocusState private var focused: Bool

    var body: some View {
        InspectorField(isFocused: focused) {
            InspectorFieldValueSegment(focus: $focused, unit: suffix) {
                TextField("", value: $value, format: .number.precision(.fractionLength(0...2)))
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .frame(minWidth: 34)
            }
        }
    }
}
