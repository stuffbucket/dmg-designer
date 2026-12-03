import AppKit
import Foundation
import UniformTypeIdentifiers

/// Application selection, inspection and Finder integration for the editor.
@MainActor
@Observable
final class ApplicationWorkflow {
    private let document: DesignDocument
    private let mutations: DocumentMutationCoordinator
    private let assets: DesignerAssetStore

    private(set) var metadata: ApplicationMetadata?

    init(
        document: DesignDocument,
        mutations: DocumentMutationCoordinator,
        assets: DesignerAssetStore
    ) {
        self.document = document
        self.mutations = mutations
        self.assets = assets
    }

    var displayName: String {
        metadata?.displayName
            ?? document.sourceAppPath.map {
                URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent
            }
            ?? "No Application Selected"
    }

    var bundleIcon: NSImage? {
        guard let path = document.sourceAppPath else { return nil }
        return IconArtworkLoader.applicationIcon(at: URL(fileURLWithPath: path))
    }

    var hasReadableIcon: Bool {
        guard let path = document.sourceAppPath else { return false }
        return DesignDocument.hasReadableApplicationIcon(at: URL(fileURLWithPath: path))
    }

    func chooseSource() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose the application bundle to include in the disk image."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let isSigned = ApplicationSignatureVerifier.isSigned(at: url)
        if !isSigned {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "This application is not signed"
            alert.informativeText = "macOS Gatekeeper may prevent other people from opening it. Building or signing the DMG does not sign the application inside it."
            alert.addButton(withTitle: "Use Unsigned Application")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        let actionName = document.sourceAppPath == nil ? "Choose Application" : "Replace Application"
        mutations.perform(actionName) {
            let attached = attachApplication(
                url,
                isSigned: isSigned,
                allowUnsigned: !isSigned,
                to: document
            )
            assets[attached.itemID] = attached.icon
            refreshMetadata()
        }
    }

    func revealInFinder() {
        guard let path = document.sourceAppPath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func refresh() {
        refreshMetadata()
        refreshLayerIcon()
    }

    private func refreshMetadata() {
        guard let path = document.sourceAppPath else {
            metadata = nil
            return
        }
        metadata = ApplicationMetadata.load(from: URL(fileURLWithPath: path))
    }

    private func refreshLayerIcon() {
        guard let item = document.items.first(where: { $0.kind == .application }) else { return }
        guard let path = document.sourceAppPath else {
            assets[item.id] = nil
            return
        }
        assets[item.id] = IconArtworkLoader.applicationIcon(at: URL(fileURLWithPath: path))
    }
}
