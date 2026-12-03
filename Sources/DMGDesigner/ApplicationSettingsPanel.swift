import AppKit
import SwiftUI

/// Selected application summary and bundle details.
struct ApplicationSettingsPanel: View {
    let sourceAppPath: String?
    let metadata: ApplicationMetadata?
    let displayName: String
    let applicationIcon: () -> NSImage?
    let onChooseApplication: () -> Void
    let onRevealApplication: () -> Void

    var body: some View {
        if let path = sourceAppPath {
            Form {
                InspectorSection("Application") {
                    HStack(spacing: DesignerTokens.spacingM) {
                        Group {
                            if let icon = applicationIcon() {
                                Image(nsImage: icon)
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                            } else {
                                Image(systemName: "app.dashed")
                                    .resizable()
                                    .scaledToFit()
                                    .foregroundStyle(.secondary)
                                    .padding(6)
                            }
                        }
                        .frame(width: 42, height: 42)
                        .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            Text(path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .help(path)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    ControlGroup {
                        Button("Replace…", action: onChooseApplication)
                            .help("Choose a different application bundle")
                        Button("Reveal in Finder", action: onRevealApplication)
                            .help("Reveal the selected application in Finder")
                    }
                }

                InspectorSection("Details") {
                    if let bundleIdentifier = metadata?.bundleIdentifier {
                        detail("Bundle ID", bundleIdentifier)
                    }
                    if let shortVersion = metadata?.shortVersion {
                        detail("Version", shortVersion)
                    }
                    if let buildVersion = metadata?.buildVersion {
                        detail("Build", buildVersion)
                    }
                    if let metadata {
                        detail("Signature", metadata.signatureStatus)
                        if let identity = metadata.signatureIdentity {
                            detail("Identity", identity)
                        }
                        if !metadata.architectures.isEmpty {
                            detail("Architectures", metadata.architectures.joined(separator: ", "))
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .controlSize(.small)
        } else {
            VStack(spacing: DesignerTokens.spacingM) {
                Spacer(minLength: DesignerTokens.spacingL)
                Image(systemName: "app.dashed")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("No Application Selected")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text("Choose the .app bundle to include in the disk image.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Choose Application…", action: onChooseApplication)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .fixedSize()
                    .help("Choose the application bundle to include")
                    .accessibilityLabel("Choose application bundle")
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(DesignerTokens.spacingL)
        }
    }

    private func detail(_ label: String, _ value: String) -> some View {
        LabeledContent(label) {
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}
