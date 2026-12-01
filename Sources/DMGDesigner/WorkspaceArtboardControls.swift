import SwiftUI

/// Appearance and Fill controls for the editor-only workspace behind the Finder window.
struct WorkspaceArtboardControls: View {
    let document: DesignDocument
    let mutations: DocumentMutationCoordinator
    let onChooseImage: () -> PaintAssetReference?

    var body: some View {
        ScrollView {
            VStack(spacing: DesignerTokens.spacingL) {
                InspectorSection("Workspace Artboard") {
                    Picker(
                        "Appearance",
                        selection: mutations.binding(
                            \.workspaceArtboardAppearance,
                            actionName: "Change Workspace Appearance"
                        )
                    ) {
                        ForEach(PreviewAppearance.allCases) { appearance in
                            Text(appearance.displayName).tag(appearance)
                        }
                    }
                    .pickerStyle(.segmented)

                    InspectorSwitch(
                        title: "Grid",
                        isOn: mutations.binding(
                            \.workspaceGridVisible,
                            actionName: "Toggle Workspace Grid"
                        )
                    )
                }

                FillInspector(
                    stack: mutations.binding(
                        \.workspaceArtboardFills,
                        actionName: "Edit Workspace Fill"
                    ),
                    capabilities: PaintOwner.workspaceArtboard.capabilities.fill,
                    onChooseImage: onChooseImage
                )
            }
            .frame(width: 340 - DesignerTokens.inspectorPadding * 2)
            .padding(DesignerTokens.inspectorPadding)
        }
        .environment(\.inspectorSectionPresentation, .card)
        .controlSize(.regular)
        .scrollIndicators(.never)
        .frame(width: 340, height: 430)
    }
}
