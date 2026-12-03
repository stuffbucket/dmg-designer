import AppKit
import SwiftUI

// MARK: - Compound inspector fields
//
// A Figma-style inspector field is ONE control made of segments -- a swatch and a name, a divider,
// a value and its unit -- not several controls with a box painted behind them. The difference is
// what the parts share:
//
//   - Chrome: background, border and corner radius are drawn once, by the field.
//   - State: hovering anywhere over the field, or focusing any text segment in it, changes the
//     field's border. A focused opacity value lights the whole box, as a native field would.
//   - Hit testing: each segment fills the field's full height, and all of it is the target. A
//     plain Button only answers on its label's glyphs, so a name segment without a content shape
//     ignored clicks on the empty part of the box, and a value segment ignored clicks on its unit.
//   - Enablement and dimming: applied to the field, so every segment follows together.
//
// Every compound field in the inspector is built from these, so they cannot drift apart, and
// every size comes from DesignerTokens: height `controlHeight`, radius `fieldCornerRadius`,
// accessories (swatches, glyphs) `fieldAccessorySize`.

/// One bordered field whose segments share chrome, hover, focus and hit testing.
struct InspectorField<Content: View>: View {
    /// True while any text segment inside has keyboard focus. Callers own the `@FocusState` and
    /// pass its value, since SwiftUI does not report a descendant's focus to its container.
    var isFocused: Bool = false
    @ViewBuilder var content: Content

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    static var height: CGFloat { DesignerTokens.controlHeight }
    static var cornerRadius: CGFloat { DesignerTokens.fieldCornerRadius }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
    }

    var body: some View {
        HStack(spacing: 0) { content }
            .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
            .background(DesignerTokens.inspectorFieldBackgroundColor, in: shape)
            .overlay {
                shape.strokeBorder(borderStyle, lineWidth: isFocused ? DesignerTokens.fieldFocusLineWidth : 1)
            }
            .contentShape(shape)
            .onHover { isHovered = $0 }
            .accessibilityElement(children: .contain)
    }

    private var borderStyle: AnyShapeStyle {
        if isFocused, isEnabled { return AnyShapeStyle(Color.accentColor) }
        if isHovered, isEnabled { return AnyShapeStyle(.separator) }
        return AnyShapeStyle(Color.clear)
    }
}

/// A pressable segment of an `InspectorField`. The whole segment, edge to edge and top to bottom,
/// is the hit target.
struct InspectorFieldSegment<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignerTokens.spacingS) { label }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

enum InspectorInlineLabelTone {
    case primary
    case muted
}

struct InspectorInlineFieldLabel: View {
    let title: String
    var tone: InspectorInlineLabelTone = .muted

    var body: some View {
        Text(title)
            .font(DesignerTokens.inspectorFieldValueFont)
            .foregroundStyle(tone == .primary ? Color.primary : DesignerTokens.inspectorFieldLabelColor)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}

/// A text segment: an optional leading marker, a value and an optional unit. Clicking anywhere in
/// the segment, including the marker and unit, focuses the value.
struct InspectorFieldValueSegment<Value: View>: View {
    var focus: FocusState<Bool>.Binding
    var leading: String? = nil
    var leadingTone: InspectorInlineLabelTone = .muted
    var unit: String? = nil
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 0) {
            if let leading {
                InspectorInlineFieldLabel(title: leading, tone: leadingTone)
                    .padding(.trailing, DesignerTokens.spacingS)
            }
            value
                .font(DesignerTokens.inspectorFieldValueFont)
                .focused(focus)
            if let unit {
                Text(unit)
                    .font(DesignerTokens.inspectorFieldValueFont)
                    .foregroundStyle(DesignerTokens.inspectorFieldLabelColor)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.leading, DesignerTokens.spacingXS)
            }
        }
        .padding(.horizontal, DesignerTokens.inspectorFieldHorizontalPadding)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = true }
    }
}

/// The divider between two segments. Part of the field's drawing, inset from its border.
struct InspectorFieldSeparator: View {
    var body: some View {
        Rectangle()
            .fill(.separator)
            .frame(width: 1)
            .padding(.vertical, DesignerTokens.spacingXS)
            .accessibilityHidden(true)
    }
}

/// The small caption above a field or a group of fields ("Alignment", "Position", "Weight").
struct InspectorFieldCaption: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        InspectorFieldLabel(title)
    }
}

enum InspectorNumericAccessory {
    case marker(String, tone: InspectorInlineLabelTone)
    case systemImage(String)
}

/// One compact numeric control with a semantic marker or glyph, editable value, and optional unit.
struct InspectorCompactNumericField: View {
    let accessibilityLabel: String
    @Binding var value: Double
    var accessory: InspectorNumericAccessory? = nil
    var suffix = ""
    var valueAlignment: TextAlignment = .leading
    var onCancel: () -> Void = {}

    @FocusState private var focused: Bool

    private var valueWidth: CGFloat {
        guard !suffix.isEmpty else { return DesignerTokens.numericFieldWidth }
        let formatted = value.formatted(.number.precision(.fractionLength(0...2)))
        let font = NSFont.systemFont(ofSize: DesignerTokens.inspectorFieldValueSize)
        let measured = (formatted as NSString).size(withAttributes: [.font: font]).width
        return min(
            DesignerTokens.numericFieldWidth,
            max(DesignerTokens.compactNumericContentMinimumWidth, ceil(measured))
        )
    }

    var body: some View {
        InspectorField(isFocused: focused) {
            if let accessory {
                Group {
                    switch accessory {
                    case .marker(let title, let tone):
                        InspectorInlineFieldLabel(title: title, tone: tone)
                    case .systemImage(let name):
                        Image(systemName: name)
                            .font(.system(size: DesignerTokens.inspectorFieldValueSize, weight: .regular))
                            .foregroundStyle(DesignerTokens.inspectorFieldLabelColor)
                    }
                }
                .frame(width: DesignerTokens.fieldAccessorySize, height: DesignerTokens.fieldAccessorySize)
                .padding(.leading, DesignerTokens.inspectorFieldHorizontalPadding)
                .accessibilityHidden(true)
            }
            InspectorFieldValueSegment(
                focus: $focused,
                unit: suffix.isEmpty ? nil : suffix
            ) {
                TextField("", value: $value, format: .number.precision(.fractionLength(0...2)))
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(valueAlignment)
                    .frame(width: valueWidth)
                    .onExitCommand(perform: onCancel)
                    .accessibilityLabel(accessibilityLabel)
            }
        }
        .help("Edit \(accessibilityLabel.lowercased())")
    }
}

struct InspectorCaptionedField<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignerTokens.fieldCaptionSpacing) {
            InspectorFieldCaption(title)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InspectorPairedFieldRow<First: View, Second: View, Action: View>: View {
    @ViewBuilder let first: First
    @ViewBuilder let second: Second
    @ViewBuilder let action: Action

    init(
        @ViewBuilder first: () -> First,
        @ViewBuilder second: () -> Second,
        @ViewBuilder action: () -> Action
    ) {
        self.first = first()
        self.second = second()
        self.action = action()
    }

    var body: some View {
        HStack(spacing: DesignerTokens.inspectorPairSpacing) {
            first.frame(width: DesignerTokens.inspectorCompactFieldWidth)
            second.frame(width: DesignerTokens.inspectorCompactFieldWidth)
            action
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension InspectorPairedFieldRow where Action == EmptyView {
    init(@ViewBuilder first: () -> First, @ViewBuilder second: () -> Second) {
        self.init(first: first, second: second, action: { EmptyView() })
    }
}

struct InspectorActionButton: View {
    let systemImage: String
    let help: String
    var isSelected = false
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: DesignerTokens.inspectorActionSize, height: DesignerTokens.inspectorActionSize)
        }
        .buttonStyle(InspectorHeaderIconButtonStyle(isSelected: isSelected))
        .disabled(isDisabled)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A row of icon buttons sharing one field's chrome, e.g. the three horizontal alignments.
struct InspectorButtonCluster<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .frame(height: DesignerTokens.controlHeight)
            .background(
                Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: DesignerTokens.fieldCornerRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: DesignerTokens.fieldCornerRadius, style: .continuous)
                    .strokeBorder(.separator.opacity(0.75), lineWidth: 1)
            }
    }
}

/// One icon button in an `InspectorButtonCluster`. Its whole cell is the target and highlights on
/// hover.
struct InspectorClusterButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: DesignerTokens.controlHeight + DesignerTokens.spacingXS, height: DesignerTokens.controlHeight)
                .background(Color.primary.opacity(isHovered ? 0.08 : 0))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A numeric field across a multiple selection: shows the shared value, or "Mixed" when the
/// selected items disagree. Committing a value applies it to every selected item.
struct MixedPrecisionField: View {
    let label: String
    let values: [Double]
    var suffix: String = ""
    let onCommit: (Double) -> Void

    @FocusState private var isFocused: Bool

    /// The value every selected item shares, to within display precision; nil when they differ.
    private var common: Double? {
        guard let first = values.first, values.allSatisfy({ abs($0 - first) < 0.005 }) else { return nil }
        return first
    }

    var body: some View {
        InspectorField(isFocused: isFocused) {
            InspectorFieldValueSegment(focus: $isFocused, leading: label, unit: suffix.isEmpty ? nil : suffix) {
                TextField(
                    "",
                    value: Binding<Double?>(
                        get: { common },
                        set: { if let value = $0 { onCommit(value) } }
                    ),
                    format: .number.precision(.fractionLength(0...2)),
                    prompt: Text("Mixed")
                )
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: DesignerTokens.numericFieldWidth, maxWidth: .infinity)
                .accessibilityLabel(label)
                .accessibilityValue(common.map { "\($0)" } ?? "Mixed")
            }
        }
        .help(common == nil ? "\(label) differs across the selection; type a value to set it on all" : "Edit \(label.lowercased())")
    }
}
