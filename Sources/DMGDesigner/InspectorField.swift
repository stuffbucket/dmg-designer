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
// Every compound field in the inspector is built from these, so they cannot drift apart.

/// One bordered field whose segments share chrome, hover, focus and hit testing.
struct InspectorField<Content: View>: View {
    /// True while any text segment inside has keyboard focus. Callers own the `@FocusState` and
    /// pass its value, since SwiftUI does not report a descendant's focus to its container.
    var isFocused: Bool = false
    @ViewBuilder var content: Content

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    static var height: CGFloat { 34 }
    static var cornerRadius: CGFloat { 7 }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
    }

    var body: some View {
        HStack(spacing: 0) { content }
            .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height)
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay {
                shape.strokeBorder(borderStyle, lineWidth: isFocused ? 1.5 : 1)
            }
            .contentShape(shape)
            .onHover { isHovered = $0 }
            .accessibilityElement(children: .contain)
    }

    private var borderStyle: AnyShapeStyle {
        if isFocused, isEnabled { return AnyShapeStyle(Color.accentColor) }
        if isHovered, isEnabled { return AnyShapeStyle(.separator) }
        return AnyShapeStyle(.separator.opacity(0.75))
    }
}

/// A pressable segment of an `InspectorField`. The whole segment, edge to edge and top to bottom,
/// is the hit target.
struct InspectorFieldSegment<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { label }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A text segment: a value and an optional unit. Clicking anywhere in the segment, including the
/// unit, focuses the value.
struct InspectorFieldValueSegment<Value: View>: View {
    var focus: FocusState<Bool>.Binding
    var unit: String? = nil
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 0) {
            value
                .focused(focus)
            if let unit {
                Text(unit)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 5)
            }
        }
        .padding(.horizontal, 8)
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
            .padding(.vertical, 6)
            .accessibilityHidden(true)
    }
}
