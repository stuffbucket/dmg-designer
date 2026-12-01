import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DesignerView: View {
    private struct ResizeOrigin {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
    }

    private enum ScreenshotTarget {
        case finderWindow
        case overallScene
    }

    private enum ScreenshotCaptureError: LocalizedError {
        case renderingFailed

        var errorDescription: String? {
            "The screenshot could not be rendered."
        }
    }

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
    @State private var sidebarWidth: CGFloat = 220
    @State private var inspectorWidth: CGFloat = 320
    @State private var dragOrigins: [UUID: CGPoint] = [:]
    @State private var buildSheetPresented = false
    @State private var statusMessage: String?
    @State private var workspaceArtboardControlsPresented = false
    @State private var workspaceWebLoading = false
    @State private var workspaceWebFailure: String?
    @State private var dragSnapshot: DesignConfiguration?
    @State private var sidebarPanel: SidebarPanel = .layers
    @State private var resizeOrigin: ResizeOrigin?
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

    private var addItemMenu: some View {
        Menu {
            Section("Disk Image Contents") {
                Button("Application…", systemImage: "app") { buildSheetPresented = true }
                Button("Applications Link", systemImage: "folder") { itemCommands.addItem(.applicationsLink) }
                Button("File…", systemImage: "doc") { assetWorkflow.chooseContentItem(.file) }
                Button("Folder…", systemImage: "folder") { assetWorkflow.chooseContentItem(.folder) }
                Button("Symbolic Link…", systemImage: "arrow.trianglehead.branch") { assetWorkflow.chooseContentItem(.symlink) }
            }
            Section("Artwork") {
                Button("Image…", systemImage: "photo") {
                    assetWorkflow.chooseArtworkImage(reportError: reportStatus)
                }
                Button("Text", systemImage: "textformat") { itemCommands.addItem(.text) }
                Button("SF Symbol", systemImage: "sparkles") { itemCommands.addItem(.symbol) }
                Button("Shape", systemImage: "square.on.circle") { itemCommands.addItem(.shape) }
            }
        } label: {
            Image(systemName: "plus")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Add content or artwork")
    }

    private var canvasToolPalette: some View {
        HStack(spacing: 4) {
            Button {
                activeCanvasTool = .select
                clearSelection()
            } label: { Image(systemName: "cursorarrow") }
                .buttonStyle(CanvasToolbarButtonStyle(isSelected: activeCanvasTool == .select))
                .help("Select and clear the current selection")
                .accessibilityLabel("Select tool")

            canvasToolbarSeparator

            CanvasSplitToolButton(
                option: $contentToolOption,
                isSelected: isContentToolActive,
                mainAction: { activeCanvasTool = .content($0) },
                optionAction: { activeCanvasTool = .content($0) },
                help: "Finder content"
            )

            CanvasSplitToolButton(
                option: $artworkToolOption,
                isSelected: isArtworkToolActive,
                mainAction: activateArtworkTool,
                optionAction: activateArtworkTool,
                help: "Artwork"
            )

            CanvasSplitToolButton(
                option: $shapeToolOption,
                isSelected: isShapeToolActive,
                mainAction: { activeCanvasTool = .shape($0) },
                optionAction: { activeCanvasTool = .shape($0) },
                help: "Shape"
            )

            CanvasSplitToolButton(
                option: $pathToolOption,
                isSelected: isPathToolActive,
                mainAction: { activeCanvasTool = .path($0) },
                optionAction: { activeCanvasTool = .path($0) },
                help: "Path and stroke"
            )

            canvasToolbarSeparator

            Button {
                workspaceArtboardControlsPresented.toggle()
            } label: {
                Image(systemName: "rectangle.fill.on.rectangle.fill")
            }
            .buttonStyle(CanvasToolbarButtonStyle(isSelected: workspaceArtboardControlsPresented))
            .help("Edit the workspace artboard; it is not included in the DMG")
            .accessibilityLabel("Workspace artboard settings")
            .popover(isPresented: $workspaceArtboardControlsPresented, arrowEdge: .top) {
                workspaceArtboardControls
            }

            canvasToolbarSeparator

            Button {
                if canDeleteSelectedItems { itemCommands.deleteSelected() }
            } label: {
                Image(systemName: canDeleteSelectedItems ? "trash" : "trash.slash")
            }
            .buttonStyle(CanvasToolbarButtonStyle())
            .help(canDeleteSelectedItems ? "Delete selected items" : "Select a removable item to delete")
            .accessibilityLabel("Delete selected items")
            .disabled(!canDeleteSelectedItems)
        }
        .controlSize(.large)
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Color.primary, lineWidth: 1)
        }
        .shadow(color: Color(nsColor: .shadowColor).opacity(0.34), radius: 12, y: 5)
        .pointingHandOnHover()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Canvas tools")
    }

    private var isContentToolActive: Bool {
        if case .content = activeCanvasTool { return true }
        return false
    }

    private var isArtworkToolActive: Bool {
        if case .artwork = activeCanvasTool { return true }
        return false
    }

    private var isShapeToolActive: Bool {
        if case .shape = activeCanvasTool { return true }
        return false
    }

    private var isPathToolActive: Bool {
        if case .path = activeCanvasTool { return true }
        return false
    }

    private var canvasToolbarSeparator: some View {
        Rectangle()
            .fill(Color.primary)
            .frame(width: 1, height: 22)
            .accessibilityHidden(true)
    }

    private var canDeleteSelectedItems: Bool {
        document.items.contains { document.selectedItemIDs.contains($0.id) && $0.kind != .application }
    }

    private var workspaceArtboardControls: some View {
        ScrollView {
            VStack(spacing: DesignerTokens.spacingL) {
                InspectorSection("Workspace Artboard") {
                    Picker(
                        "Appearance",
                        selection: undoableDocumentBinding(\.workspaceArtboardAppearance, actionName: "Change Workspace Appearance")
                    ) {
                        ForEach(PreviewAppearance.allCases) { appearance in
                            Text(appearance.displayName).tag(appearance)
                        }
                    }
                    .pickerStyle(.segmented)

                    InspectorSwitch(
                        title: "Grid",
                        isOn: undoableDocumentBinding(\.workspaceGridVisible, actionName: "Toggle Workspace Grid")
                    )
                }

                FillInspector(
                    stack: workspaceArtboardFillsBinding,
                    capabilities: PaintOwner.workspaceArtboard.capabilities.fill,
                    onChooseImage: assetWorkflow.choosePaintImage
                )
            }
            .frame(width: 340 - DesignerTokens.inspectorPadding * 2)
            .padding(DesignerTokens.inspectorPadding)
        }
        .environment(\.inspectorSectionPresentation, .card)
        .controlSize(.regular)
        .scrollIndicators(.never)
        .frame(width: 340, height: workspaceArtboardControlsHeight)
    }

    private var workspaceArtboardControlsHeight: CGFloat { 430 }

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
                    workspaceGrid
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
                    itemGesture: { item in dragGesture(for: item, scale: scale) },
                    resizeGesture: { item, handle in resizeGesture(for: item, handle: handle, scale: scale) },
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

    private var finderWindowScreenshot: some View {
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
            selectedItemIDs: [],
            resizeHandleItemID: nil,
            finderPreviewAppearance: document.finderPreviewAppearance,
            iconProvider: { item in assets[item.id] },
            labelBackgroundProvider: { item in effectiveFinderBackgroundHex(for: item) },
            itemGesture: nil,
            resizeGesture: nil,
            onVolumeNameChange: nil,
            onCancelEditing: nil,
            onSelect: nil
        )
    }

    private var overallSceneScreenshot: some View {
        let outputSize = CGSize(width: 1920, height: 1080)
        let horizontalMargin: CGFloat = 160
        let verticalMargin: CGFloat = 160
        let maximumScale = min(
            (outputSize.width - horizontalMargin) / document.canvasWidth,
            (outputSize.height - verticalMargin) / (document.canvasHeight + 34)
        )
        // Prefer an integer 2× transform for the standard window so strokes, text, and vector icons
        // land on output pixels instead of being interpolated at an arbitrary fractional scale.
        let windowScale = min(2, maximumScale)

        return ZStack {
            WorkspaceArtboardView(
                fills: document.workspaceArtboardFills,
                appearance: document.workspaceArtboardAppearance
            )

            if document.workspaceGridVisible {
                workspaceGrid
            }

            finderWindowScreenshot
                .scaleEffect(windowScale)
        }
        .frame(width: outputSize.width, height: outputSize.height)
        .clipped()
    }

    private func captureScreenshot(_ target: ScreenshotTarget) {
        switch target {
        case .finderWindow where document.finderBackgroundFills.containsVisibleWebPage:
            statusMessage = "Web Finder backgrounds cannot currently be captured. Choose a template, color, gradient, or image background first."
            return
        case .overallScene where document.finderBackgroundFills.containsVisibleWebPage
            || document.workspaceArtboardFills.containsVisibleWebPage:
            statusMessage = "Web backgrounds cannot currently be captured in scene screenshots. Choose a color, gradient, or image first."
            return
        default:
            break
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = screenshotFilename(for: target)
        panel.message = target == .finderWindow
            ? "Save the composed Finder window as a Retina PNG."
            : "Save the workspace artboard and Finder window as a 1920 × 1080 PNG."

        guard panel.runModal() == .OK, let destination = panel.url else { return }

        do {
            let data: Data
            switch target {
            case .finderWindow:
                data = try screenshotPNGData(for: finderWindowScreenshot, scale: 2)
            case .overallScene:
                data = try screenshotPNGData(for: overallSceneScreenshot, scale: 1)
            }
            try data.write(to: destination, options: .atomic)
            statusMessage = "Saved screenshot to \(destination.lastPathComponent)."
        } catch {
            statusMessage = "Screenshot failed: \(error.localizedDescription)"
        }
    }

    private func screenshotPNGData<Content: View>(for content: Content, scale: CGFloat) throws -> Data {
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        guard let image = renderer.cgImage else {
            throw ScreenshotCaptureError.renderingFailed
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = NSSize(width: image.width, height: image.height)
        guard let data = bitmap.representation(using: .png, properties: [.compressionFactor: 1]) else {
            throw ScreenshotCaptureError.renderingFailed
        }
        return data
    }

    private func screenshotFilename(for target: ScreenshotTarget) -> String {
        let rawName = document.projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = (rawName.isEmpty ? "DMG Studio" : rawName)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        switch target {
        case .finderWindow: return "\(baseName)-finder-window.png"
        case .overallScene: return "\(baseName)-scene-1920x1080.png"
        }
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

    private var workspaceGrid: some View {
        Canvas { context, size in
            let spacing: CGFloat = 20
            var path = Path()
            stride(from: 0, through: size.width, by: spacing).forEach { x in
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            stride(from: 0, through: size.height, by: spacing).forEach { y in
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(workspaceGridColor), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }

    private var workspaceGridColor: Color {
        switch document.workspaceArtboardAppearance {
        case .light: .black.opacity(0.055)
        case .dark: .white.opacity(0.09)
        case .system:
            NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? .white.opacity(0.09)
                : .black.opacity(0.055)
        }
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

    private var workspaceArtboardFillsBinding: Binding<PaintStack> {
        undoableDocumentBinding(\.workspaceArtboardFills, actionName: "Edit Workspace Fill")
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

    private func registerUndo(_ snapshot: DesignConfiguration, actionName: String) {
        mutations.register(snapshot: snapshot, actionName: actionName)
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

    private func snappedCanvasValue(_ value: Double) -> Double {
        (value * 2).rounded() / 2
    }

    private func resizeGesture(for item: CanvasItem, handle: ResizeHandle, scale: CGFloat) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    guard let index = document.items.firstIndex(where: { $0.id == item.id }) else { return }
                    if resizeOrigin == nil {
                        let width = item.width > 0 ? item.width : document.iconSize
                        let height = item.height > 0 ? item.height : document.iconSize
                        resizeOrigin = ResizeOrigin(x: item.x, y: item.y, width: width, height: height)
                        dragSnapshot = document.configuration
                    }
                    guard let origin = resizeOrigin else { return }
                    let adjustedScale = max(scale, 0.01)
                    let dx = value.translation.width / adjustedScale
                    let dy = value.translation.height / adjustedScale
                    var left = origin.x - origin.width / 2
                    var right = origin.x + origin.width / 2
                    var top = origin.y - origin.height / 2
                    var bottom = origin.y + origin.height / 2

                    switch handle {
                    case .topLeft: left += dx; top += dy
                    case .top: top += dy
                    case .topRight: right += dx; top += dy
                    case .right: right += dx
                    case .bottomRight: right += dx; bottom += dy
                    case .bottom: bottom += dy
                    case .bottomLeft: left += dx; bottom += dy
                    case .left: left += dx
                    }

                    if right - left < 24 {
                        if [.topLeft, .left, .bottomLeft].contains(handle) { left = right - 24 } else { right = left + 24 }
                    }
                    if bottom - top < 24 {
                        if [.topLeft, .top, .topRight].contains(handle) { top = bottom - 24 } else { bottom = top + 24 }
                    }

                    document.items[index].width = snappedCanvasValue(right - left)
                    document.items[index].height = snappedCanvasValue(bottom - top)
                    document.items[index].x = snappedCanvasValue((left + right) / 2)
                    document.items[index].y = snappedCanvasValue((top + bottom) / 2)
                }
                .onEnded { _ in
                    resizeOrigin = nil
                    if let snapshot = dragSnapshot {
                        registerUndo(snapshot, actionName: "Resize Item")
                    }
                    dragSnapshot = nil
                }
        )
    }

    private func dragGesture(for item: CanvasItem, scale: CGFloat) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                                if dragOrigins.isEmpty {
                        if !document.selectedItemIDs.contains(item.id) {
                            document.selectedItemIDs = [item.id]
                        }
                        dragSnapshot = document.configuration
                        for selectedItem in document.items where document.selectedItemIDs.contains(selectedItem.id) {
                            dragOrigins[selectedItem.id] = CGPoint(x: selectedItem.x, y: selectedItem.y)
                        }
                    }

                    let adjustedScale = max(scale, 0.01)
                    for (id, origin) in dragOrigins {
                        guard let index = document.items.firstIndex(where: { $0.id == id }) else { continue }
                        document.items[index].x = snappedCanvasValue(min(640, max(20, origin.x + value.translation.width / adjustedScale)))
                        document.items[index].y = snappedCanvasValue(min(380, max(20, origin.y + value.translation.height / adjustedScale)))
                    }
                }
                .onEnded { _ in
                    dragOrigins.removeAll()
                    if let snapshot = dragSnapshot {
                        registerUndo(snapshot, actionName: "Move Items")
                    }
                    dragSnapshot = nil
                }
        )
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
