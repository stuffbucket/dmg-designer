import CoreGraphics
import Foundation

/// Transient editor presentation state and the focused collaborators shared by the three columns.
@MainActor
@Observable
final class DesignerEditorState {
    let document: DesignDocument
    let mutations: DocumentMutationCoordinator
    let selection: EditorSelectionState
    let assets: DesignerAssetStore
    let itemCommands: CanvasItemCommands
    let applicationWorkflow: ApplicationWorkflow
    let assetWorkflow: DesignerAssetWorkflow
    let canvasInteraction: CanvasInteractionController

    var buildSheetPresented = false
    var statusMessage: String?
    var workspaceArtboardControlsPresented = false
    var workspaceWebLoading = false
    var workspaceWebFailure: String?
    var sidebarPanel: SidebarPanel = .layers
    var collapsedLayerGroupIDs: Set<UUID> = []
    var exportAfterBuildSheetDismisses = false

    init(document: DesignDocument) {
        self.document = document
        let mutations = DocumentMutationCoordinator(document: document)
        let assets = DesignerAssetStore()
        let itemCommands = CanvasItemCommands(
            document: document,
            mutations: mutations,
            assets: assets
        )
        self.mutations = mutations
        selection = EditorSelectionState(document: document, mutations: mutations)
        self.assets = assets
        self.itemCommands = itemCommands
        applicationWorkflow = ApplicationWorkflow(
            document: document,
            mutations: mutations,
            assets: assets
        )
        assetWorkflow = DesignerAssetWorkflow(
            document: document,
            mutations: mutations,
            assets: assets,
            itemCommands: itemCommands
        )
        canvasInteraction = CanvasInteractionController(
            document: document,
            mutations: mutations
        )
    }

    var activeCanvasTool: CanvasEditorTool {
        get { selection.activeTool }
        set { selection.activate(newValue) }
    }

    var displayedLayerTree: LayerTree {
        let tree = document.layerTree
        if tree.isValid(roles: document.layerRoles) { return tree }
        return tree.normalized(layers: document.items.map { ($0.id, $0.kind.layerRole) })
    }

    var canDeleteSelectedItems: Bool {
        document.items.contains {
            document.selectedItemIDs.contains($0.id) && $0.kind != .application
        }
    }

    func prepare(undoManager: UndoManager?) {
        mutations.updateUndoManager(undoManager)
        assetWorkflow.restoreArtwork()
        applicationWorkflow.refresh()
        repairLayerTreeIfNeeded()
    }

    func reconcileAssets(previous: [DesignerAssetStore.ItemIdentity]) {
        repairLayerTreeIfNeeded()
        assets.reconcile(document: document, previous: previous)
    }

    func repairLayerTreeIfNeeded() {
        guard !document.layerTree.isValid(roles: document.layerRoles) else { return }
        document.normalizeLayerTree()
    }

    func reportStatus(_ message: String) {
        statusMessage = message
    }

    func clearSelection() {
        selection.clear()
    }

    func reportWorkspaceWebFailure(_ error: Error) {
        let cocoaError = error as NSError
        guard !(cocoaError.domain == NSURLErrorDomain && cocoaError.code == NSURLErrorCancelled) else { return }
        workspaceWebLoading = false
        workspaceArtboardControlsPresented = true
        workspaceWebFailure = "Check the URL and your connection, then try again. \(error.localizedDescription)"
    }

    func finishWorkspaceWebFailure() {
        workspaceWebFailure = nil
        workspaceArtboardControlsPresented = true
    }

    func activateArtworkTool(_ option: ArtworkToolOption) {
        if option == .image {
            // File-backed artwork is chosen first, then placed at the Finder artboard center.
            activeCanvasTool = .select
            assetWorkflow.chooseArtworkImage(
                at: CGPoint(x: document.canvasWidth / 2, y: document.canvasHeight / 2),
                reportError: reportStatus
            )
        } else {
            activeCanvasTool = .artwork(option)
        }
    }

    func handleCanvasToolTap(_ point: CGPoint) {
        switch activeCanvasTool {
        case .select:
            clearSelection()
        case .content(let option):
            switch option {
            case .application:
                buildSheetPresented = true
            case .applicationsLink:
                itemCommands.addItem(.applicationsLink, at: point)
            case .file:
                assetWorkflow.chooseContentItem(.file, at: point)
            case .folder:
                assetWorkflow.chooseContentItem(.folder, at: point)
            case .symlink:
                assetWorkflow.chooseContentItem(.symlink, at: point)
            }
        case .artwork(let option):
            switch option {
            case .image:
                assetWorkflow.chooseArtworkImage(at: point, reportError: reportStatus)
            case .text:
                itemCommands.addItem(.text, at: point)
            case .symbol:
                itemCommands.addItem(.symbol, at: point)
            }
        case .shape(let option):
            itemCommands.addShape(option, at: point)
        case .path(let option):
            itemCommands.addPath(option, at: point)
        }
    }
}
