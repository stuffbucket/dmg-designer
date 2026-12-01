import SwiftUI

/// Finder window view and content-size settings.
struct FinderSettingsPanel: View {
    let mutations: DocumentMutationCoordinator
    let onCancelEditing: () -> Void

    var body: some View {
        Form {
            InspectorSection("Finder View") {
                precisionField(
                    "Icon size",
                    value: mutations.binding(\.iconSize, actionName: "Change Icon Size"),
                    suffix: "px"
                )
                precisionField(
                    "Label size",
                    value: mutations.binding(\.textSize, actionName: "Change Label Size"),
                    suffix: "px"
                )
            }

            InspectorSection("Window Content") {
                precisionField(
                    "Width",
                    value: mutations.binding(\.canvasWidth, actionName: "Change Finder Width"),
                    suffix: "px"
                )
                precisionField(
                    "Height",
                    value: mutations.binding(\.canvasHeight, actionName: "Change Finder Height"),
                    suffix: "px"
                )
            }
        }
        .formStyle(.grouped)
        .controlSize(.small)
    }

    private func precisionField(_ label: String, value: Binding<Double>, suffix: String) -> some View {
        PrecisionField(label: label, value: value, suffix: suffix, onCancel: onCancelEditing)
    }
}
