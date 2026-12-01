import SwiftUI

/// Shared right-inspector appearance card. Visibility and blend mode are layer-level actions, so they
/// live in the header; opacity/radius and other geometry-specific controls remain in the body.
struct AppearanceInspector<Content: View>: View {
    @Binding var isVisible: Bool
    var blendMode: Binding<LayerBlendMode>? = nil
    @ViewBuilder let content: Content

    init(
        isVisible: Binding<Bool>,
        blendMode: Binding<LayerBlendMode>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self._isVisible = isVisible
        self.blendMode = blendMode
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignerTokens.spacingM) {
            HStack(spacing: DesignerTokens.spacingS) {
                Text("Appearance")
                    .font(.headline)
                Spacer()

                Button {
                    isVisible.toggle()
                } label: {
                    Image(systemName: isVisible ? "eye" : "eye.slash")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(AppearanceHeaderButtonStyle(isSelected: !isVisible))
                .help(isVisible ? "Hide layer" : "Show layer")
                .accessibilityLabel(isVisible ? "Hide layer" : "Show layer")

                if let blendMode {
                    BlendModeButton(selection: blendMode)
                }
            }

            content
                .disabled(!isVisible)
                .opacity(isVisible ? 1 : 0.52)
        }
        .inspectorCardChrome()
    }
}

private struct BlendModeButton: View {
    @Binding var selection: LayerBlendMode
    @State private var presented = false

    var body: some View {
        Button {
            presented.toggle()
        } label: {
            Image(systemName: selection == .normal ? "drop" : "drop.fill")
                .frame(width: 24, height: 24)
        }
        .buttonStyle(AppearanceHeaderButtonStyle(isSelected: selection != .normal || presented))
        .help("Blend mode: \(selection.displayName)")
        .accessibilityLabel("Blend mode")
        .accessibilityValue(selection.displayName)
        .popover(isPresented: $presented, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(LayerBlendMode.menuSections.enumerated()), id: \.offset) { sectionIndex, modes in
                    if sectionIndex > 0 { Divider().padding(.vertical, 4) }
                    ForEach(modes) { mode in
                        Button {
                            selection = mode
                            presented = false
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selection == mode ? "checkmark" : "")
                                    .frame(width: 12)
                                Text(mode.displayName)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                    }
                }
            }
            .padding(.vertical, 8)
            .frame(width: 210)
        }
    }
}

private struct AppearanceHeaderButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .opacity(configuration.isPressed ? 0.68 : 1)
    }
}
