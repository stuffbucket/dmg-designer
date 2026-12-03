import SwiftUI

struct DesignerToolbarContent: ToolbarContent {
    @Binding var projectName: String
    let onShowTemplates: () -> Void
    let onCaptureFinderWindow: () -> Void
    let onCaptureOverallScene: () -> Void
    let onSave: () -> Void
    let onBuild: () -> Void

    @ToolbarContentBuilder
    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            TextField("Project Name", text: $projectName)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .multilineTextAlignment(.center)
                .frame(minWidth: 140, idealWidth: 220, maxWidth: 300)
                .accessibilityLabel("Project name")
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button(action: onShowTemplates) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 24, height: 24, alignment: .center)
            }
            .help("Choose a template without replacing your app or volume name")

            Button(action: onCaptureFinderWindow) {
                Image(systemName: "camera")
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 24, height: 24, alignment: .center)
            }
            .help("Capture the Finder window composite")
            .accessibilityLabel("Capture Finder window screenshot")

            Button(action: onCaptureOverallScene) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 24, height: 24, alignment: .center)
            }
            .help("Capture the 1920 × 1080 overall scene")
            .accessibilityLabel("Capture overall scene screenshot")
        }

        if #available(macOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .primaryAction)
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button(action: onSave) {
                Image(systemName: "square.and.arrow.down")
                    .frame(width: 24, height: 24)
            }
            .help("Save Design")

            Button(action: onBuild) {
                Image(systemName: "externaldrive.badge.plus")
                    .frame(width: 24, height: 24)
            }
            .help("Build DMG")
        }
    }
}
