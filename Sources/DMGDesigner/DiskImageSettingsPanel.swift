import AppKit
import SwiftUI

/// Disk image output, volume icon and general format settings.
struct DiskImageSettingsPanel: View {
    let document: DesignDocument
    let mutations: DocumentMutationCoordinator
    let volumeIconImage: NSImage?
    let applicationIcon: () -> NSImage?
    let applicationHasReadableIcon: () -> Bool
    let onCancelEditing: () -> Void
    let onChooseOutputLocation: () -> Void
    let onChooseVolumeIcon: () -> Void
    let onUseApplicationVolumeIcon: () -> Void
    let onResetVolumeIcon: () -> Void

    var body: some View {
        Form {
            InspectorSection("Output") {
                LabeledContent("Filename") {
                    DraftTextField(
                        title: "",
                        value: mutations.binding(\.outputFilename, actionName: "Rename Output DMG"),
                        onCancel: onCancelEditing
                    )
                    .accessibilityLabel("Output DMG filename")
                }

                LabeledContent("Folder") {
                    Button(action: onChooseOutputLocation) {
                        HStack(spacing: DesignerTokens.spacingXS) {
                            Image(systemName: "folder")
                            Text(URL(fileURLWithPath: document.outputLocationPath).lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .buttonStyle(.borderless)
                    .help(document.outputLocationPath)
                    .accessibilityLabel("Choose output folder")
                }
            }

            InspectorSection("Volume Icon") {
                HStack(spacing: DesignerTokens.spacingM) {
                    iconPreview
                        .frame(width: 42, height: 42)
                        .accessibilityLabel("Mounted volume icon preview")

                    VStack(alignment: .leading, spacing: 2) {
                        Text(document.outputFilename.isEmpty ? "Untitled.dmg" : document.outputFilename)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(document.volumeIconTreatment.displayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Menu("Icon") {
                        volumeIconButtons
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel("Volume icon actions")
                }
            }

            InspectorSection("General") {
                LabeledContent("Mounted as") {
                    Text(document.volumeName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help("Edit the mounted volume name in the Finder preview titlebar.")
                }

                Picker(
                    "Format",
                    selection: mutations.binding(\.diskImageFormat, actionName: "Change Disk Image Format")
                ) {
                    ForEach(DiskImageFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }

                Picker(
                    "Compression",
                    selection: mutations.binding(\.diskImageCompression, actionName: "Change Disk Image Compression")
                ) {
                    ForEach(DiskImageCompression.allCases) { compression in
                        Text(compression.displayName).tag(compression)
                    }
                }
                .disabled(!document.diskImageFormat.supportsCompression)

                Picker(
                    "Filesystem",
                    selection: mutations.binding(\.diskFilesystem, actionName: "Change Disk Filesystem")
                ) {
                    ForEach(DiskFilesystem.allCases) { filesystem in
                        Text(filesystem.displayName).tag(filesystem)
                    }
                }

                LabeledContent("Estimated size") {
                    Text(estimatedImageSizeDescription)
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Status") {
                    Label(
                        document.diskImageStatus.displayName,
                        systemImage: document.diskImageStatus == .ready ? "checkmark.circle.fill" : "circle.dashed"
                    )
                    .foregroundStyle(document.diskImageStatus == .ready ? Color.green : Color.secondary)
                    .labelStyle(.titleAndIcon)
                }
            }
        }
        .formStyle(.grouped)
        .controlSize(.small)
    }

    @ViewBuilder
    private var volumeIconButtons: some View {
        let hasReadableIcon = applicationHasReadableIcon()
        Button("Choose…", action: onChooseVolumeIcon)
            .accessibilityLabel("Choose mounted volume icon")
        Button("Use App Icon", action: onUseApplicationVolumeIcon)
            .disabled(!hasReadableIcon)
            .help(
                document.sourceAppPath == nil
                    ? "Choose an application bundle first."
                    : (!hasReadableIcon
                        ? "The selected application has no readable icon."
                        : "Use the selected application’s icon for the mounted volume.")
            )
        Button("Reset", action: onResetVolumeIcon)
            .disabled(document.volumeIconTreatment == .systemDisk && document.customVolumeIconPath == nil)
            .accessibilityLabel("Reset mounted volume icon")
    }

    @ViewBuilder
    private var iconPreview: some View {
        if document.volumeIconTreatment == .custom, let volumeIconImage {
            Image(nsImage: volumeIconImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        } else if document.volumeIconTreatment == .application, let icon = applicationIcon() {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        } else {
            Image(systemName: "externaldrive.fill")
                .resizable()
                .scaledToFit()
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.accentColor, Color.secondary.opacity(0.35))
                .padding(5)
        }
    }

    private var estimatedImageSizeDescription: String {
        guard let bytes = document.estimatedImageSizeBytes else { return "Pending content" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
