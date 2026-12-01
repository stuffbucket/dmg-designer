import AppKit
import SwiftUI

struct DesignerView: View {
    @Bindable var document: DesignDocument
    let onShowTemplates: () -> Void
    @Environment(\.undoManager) private var undoManager
    @Environment(ProjectSession.self) private var projectSession

    @State private var mutations: DocumentMutationCoordinator
    @State private var selection: EditorSelectionState
    @State private var assets: DesignerAssetStore
    @State private var itemCommands: CanvasItemCommands
    @State private var applicationWorkflow: ApplicationWorkflow
    @State private var assetWorkflow: DesignerAssetWorkflow
    @State private var canvasInteraction: CanvasInteractionController
    @State private var sidebarWidth: CGFloat = 220
    @State private var inspectorWidth: CGFloat = 320
    @State private var buildSheetPresented = false
    @State private var statusMessage: String?
    @State private var workspaceArtboardControlsPresented = false
    @State private var workspaceWebLoading = false
    @State private var workspaceWebFailure: String?
    @State private var sidebarPanel: SidebarPanel = .layers
    @State private var collapsedLayerGroupIDs: Set<UUID> = []
    @State private var sizeStatusHovered = false
    @State private var exportAfterBuildSheetDismisses = false
    @AppStorage("canvasTool.content") private var contentToolOption: ContentToolOption = .application
    @AppStorage("canvasTool.artwork") private var artworkToolOption: ArtworkToolOption = .image
    @AppStorage("canvasTool.shape") private var shapeToolOption: ShapeToolOption = .rectangle
    @AppStorage("canvasTool.path") private var pathToolOption: PathToolOption = .arrow

    private var activeCanvasTool: CanvasEditorTool {
        get { selection.activeTool }
        nonmutating set { selection.activeTool = newValue }
    }

    private var resizeHandleItemID: UUID? {
        get { selection.resizeHandleItemID }
        nonmutating set { selection.resizeHandleItemID = newValue }
    }

    init(document: DesignDocument, onShowTemplates: @escaping () -> Void) {
        self.document = document
        self.onShowTemplates = onShowTemplates
        let mutations = DocumentMutationCoordinator(document: document)
        let assets = DesignerAssetStore()
        let itemCommands = CanvasItemCommands(
            document: document,
            mutations: mutations,
            assets: assets
        )
        _mutations = State(initialValue: mutations)
        _selection = State(initialValue: EditorSelectionState(document: document))
        _assets = State(initialValue: assets)
        _itemCommands = State(initialValue: itemCommands)
        _applicationWorkflow = State(initialValue: ApplicationWorkflow(
            document: document,
            mutations: mutations,
            assets: assets
        ))
        _assetWorkflow = State(initialValue: DesignerAssetWorkflow(
            document: document,
            mutations: mutations,
            assets: assets,
            itemCommands: itemCommands
        ))
        _canvasInteraction = State(initialValue: CanvasInteractionController(
            document: document,
            mutations: mutations
        ))
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: sidebarWidth)
            Divider()
            canvasWorkspace
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            inspector
                .frame(width: inspectorWidth)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            DesignerToolbarContent(
                projectName: undoableDocumentBinding(\.projectName, actionName: "Rename Project"),
                onShowTemplates: onShowTemplates,
                onCaptureFinderWindow: { captureScreenshot(.finderWindow) },
                onCaptureOverallScene: { captureScreenshot(.overallScene) },
                onSave: saveDesign,
                onBuild: {
                    if document.sourceAppPath == nil || !document.hasReadableApplicationIcon {
                        buildSheetPresented = true
                    } else {
                        projectSession.exportDMG()
                    }
                }
            )
        }
        .modifier(HiddenToolbarTitle())
        .toolbarBackground(Color(nsColor: .windowBackgroundColor), for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .sheet(isPresented: $buildSheetPresented, onDismiss: {
            guard exportAfterBuildSheetDismisses else { return }
            exportAfterBuildSheetDismisses = false
            projectSession.exportDMG()
        }) {
            BuildReadinessSheet(document: document) { itemID, icon in
                assets[itemID] = icon
                exportAfterBuildSheetDismisses = true
            }
        }
        .alert("DMG Studio", isPresented: Binding(
            get: { statusMessage != nil },
            set: { if !$0 { statusMessage = nil } }
        )) {
            Button("OK") { statusMessage = nil }
        } message: {
            Text(statusMessage ?? "")
        }
        .alert("Workspace Web Page Couldn’t Load", isPresented: Binding(
            get: { workspaceWebFailure != nil },
            set: { if !$0 { finishWorkspaceWebFailure() } }
        )) {
            Button("OK", action: finishWorkspaceWebFailure)
        } message: {
            Text(workspaceWebFailure ?? "Check the URL and try again.")
        }
        .frame(minWidth: 1100, minHeight: 700)
        .onAppear {
            mutations.updateUndoManager(undoManager)
            assetWorkflow.restoreArtwork()
            applicationWorkflow.refresh()
            repairLayerTreeIfNeeded()
        }
        .onChange(of: assets.itemIdentities(in: document)) { previous, _ in
            repairLayerTreeIfNeeded()
            assets.reconcile(document: document, previous: previous)
        }
        .onChange(of: document.sourceAppPath) { _, _ in
            applicationWorkflow.refresh()
        }
        .onChange(of: document.customVolumeIconPath) { _, path in
            assets.restoreVolumeIcon(path: path, document: document)
        }
        .onChange(of: document.configuration) { oldValue, newValue in
            var oldUserValues = oldValue
            var newUserValues = newValue
            oldUserValues.estimatedImageSizeBytes = nil
            newUserValues.estimatedImageSizeBytes = nil
            if oldUserValues != newUserValues {
                document.isEdited = true
            }
        }
        .background(WindowIdentityConfigurator(title: document.projectName, isEdited: document.isEdited))
        .background(EscapeKeyMonitor(action: clearSelection))
        .focusedSceneValue(
            \.editorCommandActions,
            EditorCommandActions(
                cut: itemCommands.cutSelected,
                copy: itemCommands.copySelected,
                paste: itemCommands.paste,
                delete: itemCommands.deleteSelected
            )
        )
        .onExitCommand(perform: clearSelection)
    }

    private var sidebar: some View {
        DesignerSidebar(
            panel: $sidebarPanel,
            document: document,
            mutations: mutations,
            selection: selection,
            layerTree: displayedLayerTree,
            resolvedIcons: assets.resolvedIcons,
            collapsedLayerGroupIDs: $collapsedLayerGroupIDs,
            applicationMetadata: applicationWorkflow.metadata,
            applicationDisplayName: applicationWorkflow.displayName,
            volumeIconImage: assets.volumeIconImage,
            applicationIcon: { applicationWorkflow.bundleIcon },
            applicationHasReadableIcon: { applicationWorkflow.hasReadableIcon },
            canPasteItems: itemCommands.canPaste,
            actions: DesignerSidebarActions(
                cut: itemCommands.cut,
                copy: itemCommands.copy,
                paste: itemCommands.paste,
                duplicate: itemCommands.duplicate,
                delete: itemCommands.deleteContextItems,
                chooseApplicationSource: applicationWorkflow.chooseSource,
                revealApplicationInFinder: applicationWorkflow.revealInFinder,
                chooseOutputLocation: assetWorkflow.chooseOutputLocation,
                chooseVolumeIcon: {
                    assetWorkflow.chooseVolumeIcon { statusMessage = $0 }
                },
                useApplicationVolumeIcon: assetWorkflow.useApplicationVolumeIcon,
                resetVolumeIcon: assetWorkflow.resetVolumeIcon,
                clearSelection: clearSelection
            )
        )
    }

    /// The tree the outline shows. Items added or removed outside tree-aware code are folded in until
    /// `repairLayerTreeIfNeeded` persists the same normalization.
    private var displayedLayerTree: LayerTree {
        let tree = document.layerTree
        if tree.isValid(roles: document.layerRoles) { return tree }
        return tree.normalized(layers: document.items.map { ($0.id, $0.kind.layerRole) })
    }

    private func repairLayerTreeIfNeeded() {
        guard !document.layerTree.isValid(roles: document.layerRoles) else { return }
        document.normalizeLayerTree()
    }

    private var canvasToolPalette: some View {
        CanvasToolPaletteView(
            activeTool: Binding(
                get: { activeCanvasTool },
                set: { activeCanvasTool = $0 }
            ),
            contentOption: $contentToolOption,
            artworkOption: $artworkToolOption,
            shapeOption: $shapeToolOption,
            pathOption: $pathToolOption,
            workspaceControlsPresented: $workspaceArtboardControlsPresented,
            canDelete: canDeleteSelectedItems,
            onClearSelection: clearSelection,
            onActivateArtwork: activateArtworkTool,
            onDelete: itemCommands.deleteSelected
        ) {
            WorkspaceArtboardControls(
                document: document,
                mutations: mutations,
                onChooseImage: assetWorkflow.choosePaintImage
            )
        }
    }

    private var canDeleteSelectedItems: Bool {
        document.items.contains { document.selectedItemIDs.contains($0.id) && $0.kind != .application }
    }

    private var canvasWorkspace: some View {
        GeometryReader { proxy in
            let availableWidth = max(300, proxy.size.width - 80)
            let availableHeight = max(300, proxy.size.height - 110)
            let scale = min(1.18, min(availableWidth / document.canvasWidth, availableHeight / (document.canvasHeight + 34)))

            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: clearSelection)

                WorkspaceArtboardView(
                    fills: document.workspaceArtboardFills,
                    appearance: document.workspaceArtboardAppearance,
                    onWebLoadingChange: { loading in
                        workspaceWebLoading = loading
                    },
                    onWebFailure: reportWorkspaceWebFailure
                )
                if document.workspaceGridVisible {
                    WorkspaceGridOverlay(appearance: document.workspaceArtboardAppearance)
                }
                FinderWindowPreview(
                    style: document.style,
                    accentHex: document.accentHex,
                    volumeName: document.volumeName,
                    canvasWidth: document.canvasWidth,
                    canvasHeight: document.canvasHeight,
                    items: document.items,
                    layerTree: displayedLayerTree,
                    iconSize: document.iconSize,
                    textSize: document.textSize,
                    showInstruction: document.showInstruction,
                    finderBackgroundVisible: document.finderBackgroundVisible,
                    finderBackgroundOpacity: document.finderBackgroundOpacity,
                    finderBackgroundFills: document.finderBackgroundFills,
                    selectedItemIDs: document.selectedItemIDs,
                    resizeHandleItemID: resizeHandleItemID,
                    finderPreviewAppearance: document.finderPreviewAppearance,
                    iconProvider: { item in assets[item.id] },
                    labelBackgroundProvider: { item in effectiveFinderBackgroundHex(for: item) },
                    itemGesture: { item in canvasInteraction.dragGesture(for: item, scale: scale) },
                    resizeGesture: { item, handle in
                        canvasInteraction.resizeGesture(for: item, handle: handle, scale: scale)
                    },
                    onSelectBackground: clearSelection,
                    onCanvasTap: handleCanvasToolTap,
                    onVolumeNameChange: { document.volumeName = $0 },
                    onCancelEditing: clearSelection,
                    onSelect: { selectCanvasItem($0, extending: NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)) }
                )
                .scaleEffect(scale)

                if workspaceWebLoading {
                    VStack {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                                .padding(8)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                                .accessibilityLabel("Loading workspace web page")
                        }
                        Spacer()
                    }
                    .padding(16)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .overlay(alignment: .top) {
                canvasToolPalette
                    .padding(.top, 14)
            }
            .overlay(alignment: .bottom) {
                Button {
                    clearSelection()
                    sidebarPanel = .finder
                } label: {
                    HStack(spacing: 10) {
                        Label("\(Int(document.canvasWidth)) × \(Int(document.canvasHeight)) px", systemImage: "rectangle.dashed")
                        Rectangle()
                            .fill(Color.primary)
                            .frame(width: 1, height: 12)
                            .accessibilityHidden(true)
                        Label("Retina 2×", systemImage: "sparkles")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.regularMaterial, in: Capsule())
                    .overlay {
                        Capsule()
                            .stroke(Color.primary, lineWidth: sizeStatusHovered ? 1.5 : 1)
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { sizeStatusHovered = $0 }
                .pointingHandOnHover()
                .help("Open Finder settings to edit window width and height")
                .accessibilityLabel("Finder window size, \(Int(document.canvasWidth)) by \(Int(document.canvasHeight)) pixels, Retina two times")
                .accessibilityHint("Opens the editable Finder width and height controls")
                .zIndex(20)
                .padding(.bottom, 14)
            }
        }
    }

    private func captureScreenshot(_ target: DesignerScreenshotTarget) {
        DesignerScreenshots(document: document, assets: assets).capture(
            target,
            layerTree: displayedLayerTree,
            reportStatus: reportStatus
        )
    }

    private var finderBackgroundResolver: FinderBackgroundResolver {
        FinderBackgroundResolver(
            document: document,
            sampleImage: { asset, item in
                assets.sampledHex(asset: asset, at: item, document: document)
            }
        )
    }

    private func effectiveFinderBackgroundHex(for item: CanvasItem) -> String {
        finderBackgroundResolver.effectiveHex(for: item)
    }

    private var inspector: some View {
        DesignerInspector(
            document: document,
            width: inspectorWidth,
            selection: selection,
            mutations: mutations,
            resolvedIcons: assets.resolvedIcons,
            applicationIcon: { applicationWorkflow.bundleIcon },
            applicationHasReadableIcon: { applicationWorkflow.hasReadableIcon },
            backgroundResolver: finderBackgroundResolver,
            onChooseImage: assetWorkflow.choosePaintImage,
            onChooseIcon: { itemID in
                assetWorkflow.chooseIconAsset(for: itemID, reportError: reportStatus)
            },
            onRestoreIcon: assetWorkflow.restoreApplicationIcon
        )
    }

    private func undoableDocumentBinding<Value: Equatable>(
        _ keyPath: ReferenceWritableKeyPath<DesignDocument, Value>,
        actionName: String
    ) -> Binding<Value> {
        mutations.binding(keyPath, actionName: actionName)
    }

    private func reportStatus(_ message: String) {
        statusMessage = message
    }

    private func selectCanvasItem(_ id: UUID, extending: Bool) {
        selection.selectCanvasItem(id, extending: extending)
    }

    private func selectItem(_ id: UUID, extending: Bool) {
        selection.selectLayer(id, extending: extending)
    }

    private func clearSelection() {
        selection.clear()
    }

    private func reportWorkspaceWebFailure(_ error: Error) {
        let cocoaError = error as NSError
        guard !(cocoaError.domain == NSURLErrorDomain && cocoaError.code == NSURLErrorCancelled) else { return }
        workspaceWebLoading = false
        workspaceArtboardControlsPresented = true
        workspaceWebFailure = "Check the URL and your connection, then try again. \(error.localizedDescription)"
    }

    private func finishWorkspaceWebFailure() {
        workspaceWebFailure = nil
        workspaceArtboardControlsPresented = true
    }

    private func activateArtworkTool(_ option: ArtworkToolOption) {
        if option == .image {
            // File-backed artwork is chosen first, then placed at the Finder artboard center. Unlike
            // drawing tools, it does not need a second canvas click just to open the file panel.
            activeCanvasTool = .select
            assetWorkflow.chooseArtworkImage(
                at: CGPoint(x: document.canvasWidth / 2, y: document.canvasHeight / 2),
                reportError: reportStatus
            )
        } else {
            activeCanvasTool = .artwork(option)
        }
    }

    private func handleCanvasToolTap(_ point: CGPoint) {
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
            case .text: itemCommands.addItem(.text, at: point)
            case .symbol: itemCommands.addItem(.symbol, at: point)
            }
        case .shape(let option):
            itemCommands.addShape(option, at: point)
        case .path(let option):
            itemCommands.addPath(option, at: point)
        }
    }

    private func saveDesign() {
        _ = projectSession.save()
    }
}
