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
                InspectorSectionTitle("Appearance")
                Spacer()

                Button {
                    isVisible.toggle()
                } label: {
                    Image(systemName: isVisible ? "eye" : "eye.slash")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(InspectorHeaderIconButtonStyle(isSelected: !isVisible))
                .help(isVisible ? "Hide layer" : "Show layer")
                .accessibilityLabel(isVisible ? "Hide layer" : "Show layer")

                if let blendMode {
                    InspectorBlendModeButton(selection: blendMode)
                }
            }

            content
                .disabled(!isVisible)
                .opacity(isVisible ? 1 : 0.52)
        }
        .inspectorSectionSurface()
    }
}
