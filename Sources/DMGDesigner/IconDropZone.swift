import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The icon well in the inspector: one dashed drop zone that is both the preview and the way to
/// change it. Click anywhere in it to choose a file, or drop exactly one local file onto it.
struct IconDropZone: View {
    let icon: NSImage?
    let customFilename: String?
    let hasApplication: Bool
    let onChoose: () -> Void
    let onDrop: (URL) -> Void
    let reportStatus: (String) -> Void

    @State private var isTargeted = false
    @State private var isHovered = false

    static let acceptedExtensions = IconArtworkLoader.importExtensions
    static let fileURLTypeIdentifier = UTType.fileURL.identifier

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 9, style: .continuous) }

    var body: some View {
        Button(action: onChoose) {
            Group {
                if let icon {
                    filled(icon)
                } else {
                    empty
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, icon == nil ? 18 : 12)
            .padding(.horizontal, 12)
            .background(fill, in: shape)
            .overlay {
                shape.strokeBorder(
                    border,
                    style: StrokeStyle(lineWidth: isTargeted ? 1.5 : 1, dash: isTargeted ? [] : [4, 3])
                )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onDrop(of: [Self.fileURLTypeIdentifier], isTargeted: $isTargeted, perform: handleDrop)
        .accessibilityLabel(customFilename.map { "Icon: \($0). Choose a file or drop one to replace it." }
            ?? "Choose an icon file, application, or disk image, or drop one here.")
        .help("Choose or drop \(IconArtworkLoader.acceptedInputsDescription).")
    }

    static func accepts(_ url: URL) -> Bool {
        url.isFileURL && acceptedExtensions.contains(url.pathExtension.lowercased())
    }

    /// `public.file-url` is URL metadata. Decode that representation directly so AppKit never asks
    /// an item provider to transfer the file or package contents.
    static func decodeFileURL(from data: Data) -> URL? {
        guard let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return nil }
        return url
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard providers.count == 1 else {
            reportStatus("Drop one file at a time. Accepted inputs: \(IconArtworkLoader.acceptedInputsDescription).")
            return true
        }
        let provider = providers[0]
        guard provider.hasItemConformingToTypeIdentifier(Self.fileURLTypeIdentifier) else {
            reportStatus("The dropped item is not a local file. Accepted inputs: \(IconArtworkLoader.acceptedInputsDescription).")
            return true
        }

        provider.loadDataRepresentation(forTypeIdentifier: Self.fileURLTypeIdentifier) { data, error in
            Task { @MainActor in
                guard error == nil, let data, let url = Self.decodeFileURL(from: data) else {
                    reportStatus("The dropped item did not contain a valid local file URL. Accepted inputs: \(IconArtworkLoader.acceptedInputsDescription).")
                    return
                }
                // The workflow owns source classification so click-to-choose and drag/drop share
                // one validation path and one accepted-input message.
                onDrop(url)
            }
        }
        return true
    }

    // MARK: - States

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
            prompt(
                lead: "Choose a file",
                rest: hasApplication ? " or drag one here to replace the app icon." : " or drag it here."
            )
            .multilineTextAlignment(.center)
        }
    }

    private func filled(_ icon: NSImage) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                if let customFilename {
                    Text(customFilename)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                prompt(lead: "Choose a file", rest: " or drag one here to replace it.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func prompt(lead: String, rest: String) -> Text {
        Text("\(Text(lead).fontWeight(.semibold).foregroundColor(.primary))\(Text(rest).foregroundColor(.secondary))")
    }

    // MARK: - Chrome

    private var fill: Color {
        if isTargeted { return Color.accentColor.opacity(0.14) }
        return Color.primary.opacity(isHovered ? 0.07 : 0.04)
    }

    private var border: AnyShapeStyle {
        if isTargeted { return AnyShapeStyle(Color.accentColor) }
        return AnyShapeStyle(Color.secondary.opacity(isHovered ? 0.7 : 0.45))
    }
}
