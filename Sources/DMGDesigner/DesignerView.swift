import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct DesignerView: View {
    private enum ArtworkSelection {
        case finderBackground
        case arrow
    }

    private enum SidebarPanel: String, CaseIterable, Identifiable {
        case layers, finder, application, diskImage

        var id: String { rawValue }
        var title: String {
            switch self {
            case .layers: "Layers"
            case .finder: "Finder"
            case .application: "Application"
            case .diskImage: "Disk Image"
            }
        }
        var systemImage: String {
            switch self {
            case .layers: "square.3.layers.3d"
            case .finder: "face.smiling"
            case .application: "app"
            case .diskImage: "externaldrive"
            }
        }
        var help: String { "Show \(title) settings" }
    }

    private struct ResizeOrigin {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
    }

    private enum AlignmentAction {
        case left, horizontalCenter, right
        case top, verticalCenter, bottom
        case distributeHorizontally, distributeVertically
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

    @State private var sidebarWidth: CGFloat = 220
    @State private var inspectorWidth: CGFloat = 320
    @State private var dragOrigins: [UUID: CGPoint] = [:]
    @State private var buildSheetPresented = false
    @State private var statusMessage: String?
    @State private var resolvedIcons: [UUID: NSImage] = [:]
    @State private var finderBackgroundImage: NSImage?
    @State private var workspaceArtboardImage: NSImage?
    @State private var workspaceArtboardControlsPresented = false
    @State private var workspaceWebURL: URL?
    @State private var workspaceWebLoading = false
    @State private var workspaceWebFailure: String?
    @State private var workspaceURLFocusRequested = false
    @State private var volumeIconImage: NSImage?
    @State private var selectedArtwork: ArtworkSelection?
    @State private var dragSnapshot: DesignConfiguration?
    @State private var arrowDragOrigin: CGPoint?
    @State private var sidebarPanel: SidebarPanel = .layers
    @State private var applicationMetadata: ApplicationMetadata?
    @State private var resizeOrigin: ResizeOrigin?
    @State private var collapsedLayerGroupIDs: Set<UUID> = []
    @State private var resizeHandleItemID: UUID?
    @State private var arrowResizeArmed = false
    @State private var sizeStatusHovered = false
    @State private var exportAfterBuildSheetDismisses = false
    @State private var activeCanvasTool: CanvasEditorTool = .select
    @AppStorage("canvasTool.content") private var contentToolOption: ContentToolOption = .application
    @AppStorage("canvasTool.artwork") private var artworkToolOption: ArtworkToolOption = .image
    @AppStorage("canvasTool.shape") private var shapeToolOption: ShapeToolOption = .rectangle
    @AppStorage("canvasTool.path") private var pathToolOption: PathToolOption = .arrow

    private static let layerPasteboardType = NSPasteboard.PasteboardType("com.stuffbucket.dmg-studio.canvas-items")

    var body: some View {
        HStack(spacing: 0) {
            layersSidebar
                .frame(width: sidebarWidth)
            Divider()
            canvasWorkspace
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            inspector
                .frame(width: inspectorWidth)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar { toolbarContent }
        .modifier(HiddenToolbarTitle())
        .toolbarBackground(Color(nsColor: .windowBackgroundColor), for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .sheet(isPresented: $buildSheetPresented, onDismiss: {
            guard exportAfterBuildSheetDismisses else { return }
            exportAfterBuildSheetDismisses = false
            projectSession.exportDMG()
        }) {
            BuildReadinessSheet(document: document) { itemID, icon in
                resolvedIcons[itemID] = icon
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
            restoreArtwork()
            refreshApplicationMetadata()
            prepareWorkspaceWebURL()
            repairLayerTreeIfNeeded()
        }
        .onChange(of: document.items.map(\.id)) { _, _ in
            repairLayerTreeIfNeeded()
        }
        .onChange(of: document.sourceAppPath) { _, _ in
            refreshApplicationMetadata()
            refreshApplicationLayerIcon()
        }
        .onChange(of: document.customVolumeIconPath) { _, path in
            restoreVolumeIcon(at: path)
        }
        .onChange(of: document.workspaceArtboardSource) { _, _ in
            prepareWorkspaceWebURL()
        }
        .onChange(of: document.workspaceArtboardWebURL) { _, _ in
            prepareWorkspaceWebURL()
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
                cut: cutSelected,
                copy: copySelected,
                paste: pasteItems,
                delete: deleteSelected
            )
        )
        .onExitCommand(perform: clearSelection)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            TextField(
                "Project Name",
                text: undoableDocumentBinding(\.projectName, actionName: "Rename Project")
            )
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .multilineTextAlignment(.center)
                .frame(minWidth: 140, idealWidth: 220, maxWidth: 300)
                .accessibilityLabel("Project name")
        }
        // Design utilities share one group before Save and Build. On macOS 26 the spacer gives the
        // utility and document-action groups their own glass treatments.
        ToolbarItemGroup(placement: .primaryAction) {
            Button(action: onShowTemplates) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 24, height: 24, alignment: .center)
            }
            .help("Choose a template without replacing your app or volume name")

            Button {
                captureScreenshot(.finderWindow)
            } label: {
                Image(systemName: "camera")
                    .font(.system(size: 16, weight: .regular))
                    .frame(width: 24, height: 24, alignment: .center)
            }
            .help("Capture the Finder window composite")
            .accessibilityLabel("Capture Finder window screenshot")

            Button {
                captureScreenshot(.overallScene)
            } label: {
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
            Button(action: saveDesign) {
                Image(systemName: "square.and.arrow.down")
                    .frame(width: 24, height: 24)
            }
            .help("Save Design")
            Button {
                if document.sourceAppPath == nil || !document.hasReadableApplicationIcon {
                    buildSheetPresented = true
                } else {
                    projectSession.exportDMG()
                }
            } label: {
                Image(systemName: "externaldrive.badge.plus")
                    .frame(width: 24, height: 24)
            }
            .help("Build DMG")
        }
    }

    private var layersSidebar: some View {
        VStack(spacing: 0) {
            Picker("Navigation", selection: $sidebarPanel) {
                ForEach(SidebarPanel.allCases) { panel in
                    Label(panel.title, systemImage: panel.systemImage)
                        .labelStyle(.iconOnly)
                        .tag(panel)
                        .help(panel.help)
                        .accessibilityLabel(panel.title)
                        .accessibilityValue(sidebarPanel == panel ? "Selected" : "Not selected")
                        .accessibilityAddTraits(sidebarPanel == panel ? .isSelected : [])
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)

            Divider()

            switch sidebarPanel {
            case .layers:
                contentsSidebar
            case .finder:
                finderSidebar
            case .application:
                applicationSidebar
            case .diskImage:
                diskSidebar
            }
        }
        .background(.bar)
        .onChange(of: sidebarPanel) { _, destination in
            if destination != .layers { clearSelection() }
        }
    }

    /// The tree the outline shows. Items added or removed outside tree-aware code are folded in until
    /// `repairLayerTreeIfNeeded` persists the same normalization.
    private var displayedLayerTree: LayerTree {
        let tree = document.layerTree
        if tree.isValid(roles: document.layerRoles) { return tree }
        return tree.normalized(layers: document.items.map { ($0.id, LegacyDesignMigration.layerRole(for: $0.kind)) })
    }

    private func repairLayerTreeIfNeeded() {
        guard !document.layerTree.isValid(roles: document.layerRoles) else { return }
        document.normalizeLayerTree()
    }

    /// Outline selection: layers, groups, and the Finder Background. The Finder Background is
    /// mirrored into `selectedArtwork` because that is what drives its inspector.
    private var layerOutlineSelection: Set<UUID> {
        var ids = document.selectedLayerIDs
        if selectedArtwork == .finderBackground {
            ids = [LayerTree.finderBackgroundID]
        } else {
            ids.remove(LayerTree.finderBackgroundID)
        }
        return ids
    }

    private func setLayerOutlineSelection(_ ids: Set<UUID>) {
        activeCanvasTool = .select
        resizeHandleItemID = nil
        arrowResizeArmed = false
        document.selectedLayerIDs = ids
        selectedArtwork = ids == [LayerTree.finderBackgroundID] ? .finderBackground : nil
    }

    private var contentsSidebar: some View {
        let tree = displayedLayerTree
        return LayerOutlineView(
            tree: tree,
            roles: document.layerRoles,
            rows: layerRowContents(for: tree),
            selection: layerOutlineSelection,
            collapsedGroupIDs: $collapsedLayerGroupIDs,
            onSelectionChange: setLayerOutlineSelection,
            onToggleVisibility: toggleLayerVisibility,
            onMove: moveLayers,
            contextMenu: layerContextMenu
        )
    }

    private func layerRowContents(for tree: LayerTree) -> [UUID: LayerRowContent] {
        let itemsByID = Dictionary(document.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var rows: [UUID: LayerRowContent] = [:]

        func visit(_ nodes: [LayerTreeNode], ancestorsVisible: Bool) {
            for node in nodes {
                switch node {
                case .layer(let id):
                    guard let item = itemsByID[id] else { continue }
                    rows[id] = layerRowContent(for: item, dimmed: !ancestorsVisible)
                case .group(let group):
                    rows[group.id] = LayerRowContent(
                        title: group.name,
                        symbolName: group.isPinned ? "shippingbox" : "folder",
                        isVisible: group.isVisible,
                        isDimmed: !ancestorsVisible
                    )
                    visit(group.children, ancestorsVisible: ancestorsVisible && group.isVisible)
                case .finderBackground:
                    rows[node.id] = LayerRowContent(
                        title: "Finder Background \u{00B7} \(finderBackgroundLayerName)",
                        symbolName: "photo.on.rectangle.angled",
                        isVisible: document.finderBackgroundVisible,
                        isDimmed: !ancestorsVisible
                    )
                }
            }
        }
        visit(tree.roots, ancestorsVisible: true)
        return rows
    }

    private func layerRowContent(for item: CanvasItem, dimmed: Bool) -> LayerRowContent {
        var content = LayerRowContent(
            title: sidebarItemTitle(for: item),
            symbolName: item.systemImage,
            symbolTint: item.kind == .applicationsLink ? .systemBlue : nil,
            isVisible: item.isVisible,
            isDimmed: dimmed
        )
        if item.kind == .application && document.sourceAppPath == nil {
            content.symbolName = "app.dashed"
        } else if let image = resolvedIcons[item.id] {
            content.image = image
        }
        return content
    }

    private func toggleLayerVisibility(_ id: UUID) {
        performInspectorMutation("Toggle Layer Visibility") {
            if id == LayerTree.finderBackgroundID {
                document.finderBackgroundVisible.toggle()
            } else if let index = document.items.firstIndex(where: { $0.id == id }) {
                document.items[index].isVisible.toggle()
            } else {
                try? document.layerTree.updateGroup(id) { $0.isVisible.toggle() }
            }
        }
    }

    /// Applies a resolved drop as one undoable structural change.
    private func moveLayers(_ ids: [UUID], to point: InsertionPoint) {
        var tree = document.layerTree
        do {
            try tree.move(ids, to: point, roles: document.layerRoles)
        } catch {
            NSSound.beep()
            return
        }
        guard tree != document.layerTree else { return }
        let snapshot = document.configuration
        document.layerTree = tree
        registerUndo(snapshot, actionName: ids.count == 1 ? "Move Layer" : "Move Layers")
    }

    private func layerContextMenu(for id: UUID) -> [LayerMenuEntry] {
        guard let item = document.items.first(where: { $0.id == id }) else { return [] }
        return [
            LayerMenuEntry(title: "Cut", isEnabled: item.kind != .application) { cut(item) },
            LayerMenuEntry(title: "Copy") { copy(item) },
            LayerMenuEntry(title: "Paste", isEnabled: canPasteItems) { pasteItems() },
            LayerMenuEntry(title: ""),
            LayerMenuEntry(title: "Duplicate", isEnabled: item.kind != .application) { duplicateContextItems(item) },
            LayerMenuEntry(title: "Delete", isEnabled: item.kind != .application) { deleteContextItems(item) }
        ]
    }

    /// What the background layer shows, for its row in the layers list.
    private var finderBackgroundLayerName: String {
        switch document.finderBackgroundSource {
        case .template: document.style.displayName
        case .color: "Color"
        case .gradient: ArtboardGradient.preset(id: document.finderBackgroundGradientID).name
        case .image, .desktop: "Custom"
        case .web: "Web"
        }
    }

    private var finderSidebar: some View {
        Form {
            InspectorSection("Finder View") {
                precisionField(
                    "Icon size",
                    value: undoableDocumentBinding(\.iconSize, actionName: "Change Icon Size"),
                    suffix: "px"
                )
                precisionField(
                    "Label size",
                    value: undoableDocumentBinding(\.textSize, actionName: "Change Label Size"),
                    suffix: "px"
                )
            }

            InspectorSection("Window Content") {
                precisionField(
                    "Width",
                    value: undoableDocumentBinding(\.canvasWidth, actionName: "Change Finder Width"),
                    suffix: "px"
                )
                precisionField(
                    "Height",
                    value: undoableDocumentBinding(\.canvasHeight, actionName: "Change Finder Height"),
                    suffix: "px"
                )
            }
        }
        .formStyle(.grouped)
        .controlSize(.small)
    }

    @ViewBuilder
    private var applicationSidebar: some View {
        if let path = document.sourceAppPath {
            Form {
                InspectorSection("Application") {
                    HStack(spacing: DesignerTokens.spacingM) {
                        Group {
                            if let applicationBundleIcon {
                                Image(nsImage: applicationBundleIcon)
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
                            Text(applicationMetadata?.displayName ?? selectedApplicationName)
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
                        Button("Replace…", action: chooseApplicationSource)
                            .help("Choose a different application bundle")
                        Button("Reveal in Finder", action: revealApplicationInFinder)
                            .help("Reveal the selected application in Finder")
                    }
                }

                InspectorSection("Details") {
                    if let bundleIdentifier = applicationMetadata?.bundleIdentifier {
                        applicationDetail("Bundle ID", bundleIdentifier)
                    }
                    if let shortVersion = applicationMetadata?.shortVersion {
                        applicationDetail("Version", shortVersion)
                    }
                    if let buildVersion = applicationMetadata?.buildVersion {
                        applicationDetail("Build", buildVersion)
                    }
                    if let metadata = applicationMetadata {
                        applicationDetail("Signature", metadata.signatureStatus)
                        if let identity = metadata.signatureIdentity {
                            applicationDetail("Identity", identity)
                        }
                        if !metadata.architectures.isEmpty {
                            applicationDetail("Architectures", metadata.architectures.joined(separator: ", "))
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
                Button("Choose Application…", action: chooseApplicationSource)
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

    private func applicationDetail(_ label: String, _ value: String) -> some View {
        LabeledContent(label) {
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private var diskSidebar: some View {
        Form {
            InspectorSection("Output") {
                LabeledContent("Filename") {
                    DraftTextField(
                        title: "",
                        value: undoableDocumentBinding(\.outputFilename, actionName: "Rename Output DMG"),
                        onCancel: clearSelection
                    )
                    .accessibilityLabel("Output DMG filename")
                }

                LabeledContent("Folder") {
                    Button(action: chooseOutputLocation) {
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
                    diskImageIconPreview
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
                    selection: undoableDocumentBinding(\.diskImageFormat, actionName: "Change Disk Image Format")
                ) {
                    ForEach(DiskImageFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }

                Picker(
                    "Compression",
                    selection: undoableDocumentBinding(\.diskImageCompression, actionName: "Change Disk Image Compression")
                ) {
                    ForEach(DiskImageCompression.allCases) { compression in
                        Text(compression.displayName).tag(compression)
                    }
                }
                .disabled(!document.diskImageFormat.supportsCompression)

                Picker(
                    "Filesystem",
                    selection: undoableDocumentBinding(\.diskFilesystem, actionName: "Change Disk Filesystem")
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
        Button("Choose…", action: chooseVolumeIcon)
            .accessibilityLabel("Choose mounted volume icon")
        Button("Use App Icon", action: useApplicationVolumeIcon)
            .disabled(!applicationHasReadableIcon)
            .help(
                document.sourceAppPath == nil
                    ? "Choose an application bundle first."
                    : (!applicationHasReadableIcon
                        ? "The selected application has no readable icon."
                        : "Use the selected application’s icon for the mounted volume.")
            )
        Button("Reset", action: resetVolumeIcon)
            .disabled(document.volumeIconTreatment == .systemDisk && document.customVolumeIconPath == nil)
            .accessibilityLabel("Reset mounted volume icon")
    }

    @ViewBuilder
    private var diskImageIconPreview: some View {
        if document.volumeIconTreatment == .custom, let volumeIconImage {
            Image(nsImage: volumeIconImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        } else if document.volumeIconTreatment == .application, let applicationBundleIcon {
            Image(nsImage: applicationBundleIcon)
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

    private var applicationBundleIcon: NSImage? {
        guard let path = document.sourceAppPath else { return nil }
        return IconArtworkLoader.applicationIcon(at: URL(fileURLWithPath: path))
    }

    private var selectedApplicationName: String {
        document.sourceAppPath.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? "No Application Selected"
    }

    private var applicationHasReadableIcon: Bool {
        guard let path = document.sourceAppPath else { return false }
        return DesignDocument.hasReadableApplicationIcon(at: URL(fileURLWithPath: path))
    }

    private var estimatedImageSizeDescription: String {
        guard let bytes = document.estimatedImageSizeBytes else { return "Pending content" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func sidebarItemTitle(for item: CanvasItem) -> String {
        guard item.kind == .application else { return item.label }
        return document.sourceAppPath == nil
            ? "Choose App"
            : (applicationMetadata?.displayName ?? selectedApplicationName)
    }

    private var addItemMenu: some View {
        Menu {
            Section("Disk Image Contents") {
                Button("Application…", systemImage: "app") { buildSheetPresented = true }
                Button("Applications Link", systemImage: "folder") { addItem(.applicationsLink) }
                Button("File…", systemImage: "doc") { chooseContentItem(.file) }
                Button("Folder…", systemImage: "folder") { chooseContentItem(.folder) }
                Button("Symbolic Link…", systemImage: "arrow.trianglehead.branch") { chooseContentItem(.symlink) }
            }
            Section("Artwork") {
                Button("Image…", systemImage: "photo") { chooseArtworkImage() }
                Button("Text", systemImage: "textformat") { addItem(.text) }
                Button("SF Symbol", systemImage: "sparkles") { addItem(.symbol) }
                Button("Shape", systemImage: "square.on.circle") { addItem(.shape) }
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
                if canDeleteSelectedItems { deleteSelected() }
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
                    onChooseImage: choosePaintImageAsset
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

    private var arrowSystemImage: String {
        switch document.arrowStyle {
        case .curved: "arrowshape.turn.up.right"
        case .straight: "arrow.right"
        case .elbow: "arrow.turn.right.up"
        case .handDrawn: "arrow.up.right"
        case .none: "arrow.right.circle"
        }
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
                    source: document.workspaceArtboardSource,
                    colorHex: document.workspaceArtboardColorHex,
                    gradientID: document.workspaceArtboardGradientID,
                    image: workspaceArtboardImage,
                    imageScaleMode: document.workspaceArtboardScaleMode,
                    webURL: workspaceWebURL,
                    appearance: document.workspaceArtboardAppearance,
                    fills: document.workspaceArtboardFills,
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
                    showGrain: document.showGrain,
                    showInstruction: document.showInstruction,
                    finderBackgroundVisible: document.finderBackgroundVisible,
                    finderBackgroundOpacity: document.finderBackgroundOpacity,
                    finderBackgroundFills: document.finderBackgroundFills,
                    arrowVisible: document.arrowVisible,
                    arrowOpacity: document.arrowOpacity,
                    arrowBlendMode: document.arrowBlendMode,
                    arrowStyle: document.arrowStyle,
                    arrowColorHex: document.arrowColorHex,
                    arrowWidth: document.arrowWidth,
                    arrowX: document.arrowX,
                    arrowY: document.arrowY,
                    arrowCanvasWidth: document.arrowCanvasWidth,
                    arrowCanvasHeight: document.arrowCanvasHeight,
                    arrowSelected: selectedArtwork == .arrow,
                    arrowResizeHandlesVisible: arrowResizeArmed,
                    selectedItemIDs: document.selectedItemIDs,
                    resizeHandleItemID: resizeHandleItemID,
                    finderBackgroundImage: finderBackgroundImage,
                    finderBackgroundScaleMode: document.finderBackgroundScaleMode,
                    finderBackgroundSource: document.finderBackgroundSource,
                    finderBackgroundColorHex: document.finderBackgroundColorHex,
                    finderBackgroundGradientID: document.finderBackgroundGradientID,
                    finderBackgroundWebURL: document.finderBackgroundWebURL,
                    finderPreviewAppearance: document.finderPreviewAppearance,
                    iconProvider: { item in resolvedIcons[item.id] },
                    labelBackgroundProvider: { item in effectiveFinderBackgroundHex(for: item) },
                    arrowGesture: arrowDragGesture(scale: scale),
                    arrowResizeGesture: { handle in arrowResizeGesture(handle: handle, scale: scale) },
                    itemGesture: { item in dragGesture(for: item, scale: scale) },
                    resizeGesture: { item, handle in resizeGesture(for: item, handle: handle, scale: scale) },
                    onSelectArrow: {
                        let extending = NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)
                        let wasSelected = selectedArtwork == .arrow
                        selectedArtwork = .arrow
                        arrowResizeArmed = wasSelected && !extending
                        resizeHandleItemID = nil
                        if !extending { document.selectedItemIDs.removeAll() }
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
            showGrain: document.showGrain,
            showInstruction: document.showInstruction,
            finderBackgroundVisible: document.finderBackgroundVisible,
            finderBackgroundOpacity: document.finderBackgroundOpacity,
            finderBackgroundFills: document.finderBackgroundFills,
            arrowVisible: document.arrowVisible,
            arrowOpacity: document.arrowOpacity,
            arrowBlendMode: document.arrowBlendMode,
            arrowStyle: document.arrowStyle,
            arrowColorHex: document.arrowColorHex,
            arrowWidth: document.arrowWidth,
            arrowX: document.arrowX,
            arrowY: document.arrowY,
            arrowCanvasWidth: document.arrowCanvasWidth,
            arrowCanvasHeight: document.arrowCanvasHeight,
            arrowSelected: false,
            arrowResizeHandlesVisible: false,
            selectedItemIDs: [],
            resizeHandleItemID: nil,
            finderBackgroundImage: finderBackgroundImage,
            finderBackgroundScaleMode: document.finderBackgroundScaleMode,
            finderBackgroundSource: document.finderBackgroundSource,
            finderBackgroundColorHex: document.finderBackgroundColorHex,
            finderBackgroundGradientID: document.finderBackgroundGradientID,
            finderBackgroundWebURL: document.finderBackgroundWebURL,
            finderPreviewAppearance: document.finderPreviewAppearance,
            iconProvider: { item in resolvedIcons[item.id] },
            labelBackgroundProvider: { item in effectiveFinderBackgroundHex(for: item) },
            arrowGesture: nil,
            arrowResizeGesture: nil,
            itemGesture: nil,
            resizeGesture: nil,
            onSelectArrow: nil,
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
                source: document.workspaceArtboardSource,
                colorHex: document.workspaceArtboardColorHex,
                gradientID: document.workspaceArtboardGradientID,
                image: workspaceArtboardImage,
                imageScaleMode: document.workspaceArtboardScaleMode,
                webURL: workspaceWebURL,
                appearance: document.workspaceArtboardAppearance,
                fills: document.workspaceArtboardFills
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
        case .finderWindow where document.finderBackgroundSource == .web:
            statusMessage = "Web Finder backgrounds cannot currently be captured. Choose a template, color, gradient, or image background first."
            return
        case .overallScene where document.finderBackgroundSource == .web || document.workspaceArtboardSource == .web:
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

    private func effectiveFinderBackgroundHex(for item: CanvasItem) -> String {
        guard document.finderBackgroundVisible else { return "FFFFFF" }
        let backgroundHex: String
        if document.finderBackgroundSource == .image || document.finderBackgroundSource == .desktop,
           let sampled = finderBackgroundImage?.sampledHex(
               normalizedX: item.x / max(document.canvasWidth, 1),
               normalizedY: item.y / max(document.canvasHeight, 1)
           ) {
            backgroundHex = sampled
        } else {
            backgroundHex = FinderBackgroundContrast.approximateHex(
                source: document.finderBackgroundSource,
                style: document.style,
                colorHex: document.finderBackgroundColorHex,
                gradientID: document.finderBackgroundGradientID,
                x: item.x,
                y: item.y,
                width: document.canvasWidth,
                height: document.canvasHeight
            )
        }
        return AccessibleContrast.blendedHex(
            foregroundHex: backgroundHex,
            over: "FFFFFF",
            alpha: document.finderBackgroundOpacity
        )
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

    @ViewBuilder
    private var inspector: some View {
        if selectedArtwork == nil && selectionCount == 0 {
            ContentUnavailableView(
                "No Selection",
                systemImage: "cursorarrow",
                description: Text("Select an item on the canvas or in Layers.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.bar)
        } else {
            ScrollView {
                VStack(spacing: DesignerTokens.spacingL) {
                    if selectedArtwork == .finderBackground {
                        finderBackgroundInspector
                    } else if selectionCount > 1 {
                        InspectorSection("\(selectionCount) Selected Items") {
                            alignmentInspector
                        }
                    } else if selectedArtwork == .arrow {
                        arrowInspector
                    } else if let selectedID = document.selectedItemID {
                        selectedItemInspector(id: selectedID)
                    }
                }
                .frame(width: max(0, inspectorWidth - DesignerTokens.inspectorPadding * 2))
                .padding(DesignerTokens.inspectorPadding)
            }
            .environment(\.inspectorSectionPresentation, .card)
            .controlSize(.regular)
            .background(.bar)
        }
    }

    private var finderBackgroundInspector: some View {
        Group {
            InspectorSection("Window Content") {
                HStack(spacing: DesignerTokens.spacingM) {
                    precisionField(
                        "W",
                        value: undoableDocumentBinding(\.canvasWidth, actionName: "Change Finder Width"),
                        suffix: "px"
                    )
                    precisionField(
                        "H",
                        value: undoableDocumentBinding(\.canvasHeight, actionName: "Change Finder Height"),
                        suffix: "px"
                    )
                }
            }

            AppearanceInspector(
                isVisible: undoableDocumentBinding(\.finderBackgroundVisible, actionName: "Toggle Finder Background")
            ) {
                precisionField(
                    "Opacity",
                    value: Binding(
                        get: { document.finderBackgroundOpacity * 100 },
                        set: { value in
                            let normalized = min(1, max(0, value / 100))
                            guard document.finderBackgroundOpacity != normalized else { return }
                            performInspectorMutation("Change Finder Background Opacity") {
                                document.finderBackgroundOpacity = normalized
                            }
                        }
                    ),
                    suffix: "%"
                )
            }

            InspectorSection("Finder Background") {
                Picker(
                    "Appearance",
                    selection: undoableDocumentBinding(\.finderPreviewAppearance, actionName: "Change Finder Appearance")
                ) {
                    ForEach(PreviewAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
                Toggle(
                    "Install instruction",
                    isOn: undoableDocumentBinding(\.showInstruction, actionName: "Toggle Install Instruction")
                )
                .toggleStyle(.switch)
            }

            FillInspector(
                stack: finderBackgroundFillsBinding,
                capabilities: PaintOwner.finderBackground.capabilities.fill,
                onChooseImage: choosePaintImageAsset
            )
        }
    }

    @ViewBuilder
    private var finderBackgroundImageControls: some View {
        LabeledContent("Image") {
            Button(document.finderBackgroundAssetPath == nil ? "Choose…" : "Replace…", action: chooseFinderBackgroundImage)
        }
        if document.finderBackgroundAssetPath != nil { finderBackgroundSizingControl }
    }

    private var finderBackgroundSizingControl: some View {
        Picker("Image sizing", selection: $document.finderBackgroundScaleMode) {
            ForEach(ImageScaleMode.allCases) { mode in
                Text(mode.displayName).tag(mode)
            }
        }
    }

    private var arrowInspector: some View {
        Group {
            AppearanceInspector(
                isVisible: undoableDocumentBinding(\.arrowVisible, actionName: "Toggle Arrow"),
                blendMode: undoableDocumentBinding(\.arrowBlendMode, actionName: "Change Arrow Blend Mode")
            ) {
                precisionField(
                    "Opacity",
                    value: Binding(
                        get: { document.arrowOpacity * 100 },
                        set: { value in
                            let normalized = min(1, max(0, value / 100))
                            guard document.arrowOpacity != normalized else { return }
                            performInspectorMutation("Change Arrow Opacity") {
                                document.arrowOpacity = normalized
                            }
                        }
                    ),
                    suffix: "%"
                )
            }

            InspectorSection("Install Arrow") {
                Picker("Style", selection: $document.arrowStyle) {
                    ForEach(ArrowStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                StudioColorPicker("Color", hex: $document.arrowColorHex)
                precisionField(
                    "Stroke",
                    value: Binding(
                        get: { document.arrowWidth },
                        set: { document.arrowWidth = min(12, max(1, $0)) }
                    ),
                    suffix: "px"
                )
            }

            InspectorSection("Layout") {
                HStack(spacing: DesignerTokens.spacingM) {
                    precisionField("X", value: $document.arrowX, suffix: "px")
                    precisionField("Y", value: $document.arrowY, suffix: "px")
                }
                HStack(spacing: DesignerTokens.spacingM) {
                    precisionField("W", value: $document.arrowCanvasWidth, suffix: "px")
                    precisionField("H", value: $document.arrowCanvasHeight, suffix: "px")
                }
            }
        }
    }

    private var alignmentInspector: some View {
        Group {
            LabeledContent("Align") {
                ControlGroup {
                    alignmentButton("align.horizontal.left", help: "Align left", action: .left)
                    alignmentButton("align.horizontal.center", help: "Align horizontal centers", action: .horizontalCenter)
                    alignmentButton("align.horizontal.right", help: "Align right", action: .right)
                    alignmentButton("align.vertical.top", help: "Align top", action: .top)
                    alignmentButton("align.vertical.center", help: "Align vertical centers", action: .verticalCenter)
                    alignmentButton("align.vertical.bottom", help: "Align bottom", action: .bottom)
                }
            }

            LabeledContent("Distribute") {
                ControlGroup {
                    alignmentButton("distribute.horizontal.center", help: "Distribute horizontally", action: .distributeHorizontally)
                        .disabled(selectionCount < 3)
                    alignmentButton("distribute.vertical.center", help: "Distribute vertically", action: .distributeVertically)
                        .disabled(selectionCount < 3)
                }
            }
        }
    }

    private func alignmentButton(_ systemImage: String, help: String, action: AlignmentAction) -> some View {
        Button { alignSelection(action) } label: {
            Image(systemName: systemImage)
        }
        .help(help)
    }

    private func precisionField(_ label: String, value: Binding<Double>, suffix: String) -> some View {
        PrecisionField(label: label, value: value, suffix: suffix, onCancel: clearSelection)
    }


    @ViewBuilder
    private func selectedItemInspector(id: UUID) -> some View {
        let item = itemBinding(for: id)
        let kind = item.wrappedValue.kind

        AppearanceInspector(isVisible: item.isVisible, blendMode: item.blendMode) {
            precisionField(
                "Opacity",
                value: Binding(
                    get: { item.wrappedValue.opacity * 100 },
                    set: { item.opacity.wrappedValue = min(1, max(0, $0 / 100)) }
                ),
                suffix: "%"
            )
            precisionField("Radius", value: item.cornerRadius, suffix: "px")
        }

        InspectorSection("Layout") {
            alignmentInspector
            HStack(spacing: DesignerTokens.spacingM) {
                precisionField("X", value: item.x, suffix: "")
                precisionField("Y", value: item.y, suffix: "")
            }
            HStack(spacing: DesignerTokens.spacingM) {
                precisionField(
                    "W",
                    value: Binding(
                        get: { item.wrappedValue.width > 0 ? item.wrappedValue.width : document.iconSize },
                        set: { item.width.wrappedValue = $0 }
                    ),
                    suffix: ""
                )
                precisionField(
                    "H",
                    value: Binding(
                        get: { item.wrappedValue.height > 0 ? item.wrappedValue.height : document.iconSize },
                        set: { item.height.wrappedValue = $0 }
                    ),
                    suffix: ""
                )
            }
            precisionField("Rotation", value: item.rotation, suffix: "°")
        }

        if kind == .text {
            InspectorSection("Content") {
                LabeledInspectorControl("Text") {
                    DraftTextField(
                        title: "",
                        value: item.label,
                        axis: .vertical,
                        onCancel: clearSelection
                    )
                    .lineLimit(2...5)
                    .accessibilityLabel("Text content")
                }
            }
            typographyInspector(item: item)
            FillInspector(
                stack: itemFillsBinding(id: id),
                capabilities: PaintOwner.text.capabilities.fill,
                onChooseImage: choosePaintImageAsset
            )
        } else if kind == .symbol {
            InspectorSection("Symbol") {
                StudioSymbolPicker(
                    "SF Symbol",
                    symbolName: item.symbolName
                )
            }
            FillInspector(
                stack: itemFillsBinding(id: id),
                capabilities: PaintOwner.symbol.capabilities.fill,
                onChooseImage: choosePaintImageAsset
            )
        } else if kind == .shape {
            FillInspector(
                stack: itemFillsBinding(id: id),
                capabilities: PaintOwner.closedShape.capabilities.fill,
                onChooseImage: choosePaintImageAsset
            )
            if let geometry = item.wrappedValue.geometry {
                StrokeInspector(settings: itemStrokeBinding(id: id), geometry: geometry)
            }
        } else if kind == .path {
            if let geometry = item.wrappedValue.geometry {
                StrokeInspector(settings: itemStrokeBinding(id: id), geometry: geometry)
            }
        } else if kind == .image {
            FillInspector(
                stack: itemFillsBinding(id: id),
                capabilities: PaintOwner.imageLayer.capabilities.fill,
                onChooseImage: choosePaintImageAsset
            )
        } else {
            InspectorSection("Label") {
                LabeledInspectorControl("Text") {
                    DraftTextField(
                        title: "",
                        value: itemLabelBinding(id: id),
                        onCancel: clearSelection
                    )
                    .accessibilityLabel("Item label")
                }
                labelColorControl("Text color", id: id)
                Picker("Backdrop", selection: item.labelBackdrop) {
                    ForEach(LabelBackdropStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                if item.wrappedValue.labelBackdrop != .none {
                    colorPicker("Backdrop color", hex: item.labelBackdropHex)
                }
            }
            if kind == .application {
                iconArtworkEditor(id: id)
            }
        }
    }

    private func performInspectorMutation(_ actionName: String, _ mutation: () -> Void) {
        let snapshot = document.configuration
        mutation()
        guard document.configuration != snapshot else { return }
        registerUndo(snapshot, actionName: actionName)
    }

    private func undoableDocumentBinding<Value: Equatable>(
        _ keyPath: ReferenceWritableKeyPath<DesignDocument, Value>,
        actionName: String
    ) -> Binding<Value> {
        Binding(
            get: { document[keyPath: keyPath] },
            set: { newValue in
                guard document[keyPath: keyPath] != newValue else { return }
                performInspectorMutation(actionName) {
                    document[keyPath: keyPath] = newValue
                }
            }
        )
    }

    private var finderBackgroundFillsBinding: Binding<PaintStack> {
        undoableDocumentBinding(\.finderBackgroundFills, actionName: "Edit Finder Background Fill")
    }

    private var workspaceArtboardFillsBinding: Binding<PaintStack> {
        undoableDocumentBinding(\.workspaceArtboardFills, actionName: "Edit Workspace Fill")
    }

    private func itemFillsBinding(id: UUID) -> Binding<PaintStack> {
        Binding(
            get: {
                guard let item = document.items.first(where: { $0.id == id }) else { return .empty }
                return item.fills ?? item.legacyFills ?? .empty
            },
            set: { fills in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].fills != fills else { return }
                activeCanvasTool = .select
                performInspectorMutation("Edit Fill") {
                    document.items[index].fills = fills
                }
            }
        )
    }

    private func itemStrokeBinding(id: UUID) -> Binding<StrokeSettings> {
        Binding(
            get: {
                document.items.first(where: { $0.id == id })?.stroke
                    ?? StrokeSettings.solid(hex: "1F2024", weight: 2, join: .round)
            },
            set: { stroke in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].stroke != stroke else { return }
                performInspectorMutation("Edit Stroke") {
                    document.items[index].stroke = stroke
                }
            }
        )
    }

    private func choosePaintImageAsset() -> PaintAssetReference? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["svg", "pdf", "png", "tiff", "tif", "jpg", "jpeg"]
            .compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return PaintAssetReference(path: url.path)
    }

    private func itemLabelBinding(id: UUID) -> Binding<String> {
        Binding(
            get: { document.items.first(where: { $0.id == id })?.label ?? "" },
            set: { newValue in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].label != newValue else { return }
                performInspectorMutation("Rename Layer") {
                    let previous = document.items[index].label
                    document.items[index].label = newValue
                    if document.items[index].kind == .application,
                       document.volumeName == previous || ["Your App", "Install", "Aurora App", "Studio App", "Application Not Selected"].contains(document.volumeName) {
                        let oldVolumeName = document.volumeName
                        let usedDefaultFilename = document.outputFilename == DesignDocument.defaultOutputFilename(for: oldVolumeName)
                        document.volumeName = newValue
                        if usedDefaultFilename {
                            document.outputFilename = DesignDocument.defaultOutputFilename(for: newValue)
                        }
                    }
                }
            }
        )
    }

    private func typographyInspector(item: Binding<CanvasItem>) -> some View {
        InspectorSection("Typography") {
            TypographyPopupField(
                selection: item.fontFamily,
                options: ["System"] + NSFontManager.shared.availableFontFamilies,
                title: { $0 }
            )

            HStack(spacing: DesignerTokens.spacingM) {
                TypographyPopupField(
                    selection: item.fontWeight,
                    options: TextWeight.allCases,
                    title: { $0.displayName }
                )

                TypographyNumericField(value: item.fontSize, suffix: "px")
            }

            HStack(alignment: .top, spacing: DesignerTokens.spacingM) {
                InspectorLabeledColumn("Line height") {
                    TypographyNumericField(value: item.lineSpacing, suffix: "px")
                }
                InspectorLabeledColumn("Letter spacing") {
                    TypographyNumericField(value: item.letterSpacing, suffix: "px")
                }
            }

            InspectorLabeledColumn("Alignment") {
                TypographyAlignmentControl(selection: item.textAlignment)
            }
        }
    }

    private func colorPicker(_ label: String, hex: Binding<String>) -> some View {
        StudioColorPicker(label, hex: hex)
    }

    @ViewBuilder
    private func labelColorControl(_ label: String, id: UUID) -> some View {
        let automatic = document.items.first(where: { $0.id == id })?.labelTextColorIsAutomatic ?? true
        Toggle("Automatic contrast", isOn: automaticLabelColorBinding(for: id))
            .toggleStyle(.switch)
        if automatic {
            LabeledContent(label) {
                Label("Automatic", systemImage: "circle.lefthalf.filled")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Automatically selected for contrast")
            }
        } else {
            colorPicker(label, hex: labelColorBinding(for: id))
        }
    }

    private func automaticLabelColorBinding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { document.items.first(where: { $0.id == id })?.labelTextColorIsAutomatic ?? true },
            set: { automatic in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].labelTextColorIsAutomatic != automatic else { return }
                performInspectorMutation("Change Label Contrast") {
                    if !automatic && document.items[index].labelTextColorIsAutomatic {
                        document.items[index].labelTextHex = resolvedAutomaticLabelHex(for: document.items[index])
                    }
                    document.items[index].labelTextColorIsAutomatic = automatic
                }
            }
        )
    }

    private func resolvedAutomaticLabelHex(for item: CanvasItem) -> String {
        let background = effectiveFinderBackgroundHex(for: item)
        let effectiveBackground = item.labelBackdrop == .none
            ? background
            : AccessibleContrast.blendedHex(foregroundHex: item.labelBackdropHex, over: background, alpha: 0.88)
        return AccessibleContrast.foregroundHex(backgroundHex: effectiveBackground)
    }

    private func labelColorBinding(for id: UUID) -> Binding<String> {
        Binding(
            get: { document.items.first(where: { $0.id == id })?.labelTextHex ?? AccessibleContrast.darkForegroundHex },
            set: { newValue in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].labelTextHex != newValue || document.items[index].labelTextColorIsAutomatic else { return }
                performInspectorMutation("Change Label Color") {
                    document.items[index].labelTextHex = newValue
                    document.items[index].labelTextColorIsAutomatic = false
                }
            }
        )
    }

    private func iconArtworkEditor(id: UUID) -> some View {
        let item = itemBinding(for: id).wrappedValue
        let displayedIcon = resolvedIcons[item.id] ?? applicationBundleIcon
        let customFilename = item.customIconPath.map { URL(fileURLWithPath: $0).lastPathComponent }

        return InspectorSection("Icon") {
            HStack(spacing: DesignerTokens.spacingM) {
                Group {
                    if let displayedIcon {
                        Image(nsImage: displayedIcon)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                    } else {
                        Image(systemName: "app.dashed")
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(.secondary)
                            .padding(10)
                    }
                }
                .frame(width: 52, height: 52)
                .background(.quaternary.opacity(0.24), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(.separator.opacity(0.65), lineWidth: 1)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(customFilename ?? "Application icon")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(customFilename != nil
                         ? "Custom artwork"
                         : (document.sourceAppPath == nil ? "Choose an app or custom icon" : "From application bundle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: DesignerTokens.spacingS) {
                Button(customFilename == nil ? "Choose Custom…" : "Replace…") {
                    if let index = document.items.firstIndex(where: { $0.id == id }) {
                        chooseIconAsset(for: index)
                    }
                }
                .buttonStyle(.bordered)

                if customFilename != nil {
                    Button("Use App Icon") {
                        if let index = document.items.firstIndex(where: { $0.id == id }) {
                            restoreApplicationIcon(for: index)
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled(!applicationHasReadableIcon)
                    .help(
                        document.sourceAppPath == nil
                            ? "Choose an application bundle first."
                            : (!applicationHasReadableIcon
                                ? "The selected application has no readable icon."
                                : "Restore the selected application bundle’s icon.")
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var selectionCount: Int {
        document.selectedItemIDs.count + (selectedArtwork == .arrow ? 1 : 0)
    }

    private func itemBinding(for id: UUID) -> Binding<CanvasItem> {
        var fallback = CanvasItem(kind: .file, label: "", x: 0, y: 0)
        fallback.id = id
        return Binding(
            get: { document.items.first(where: { $0.id == id }) ?? fallback },
            set: { newValue in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index] != newValue else { return }
                performInspectorMutation("Edit Layer") {
                    document.items[index] = newValue
                }
            }
        )
    }

    private func selectCanvasItem(_ id: UUID, extending: Bool) {
        arrowResizeArmed = false
        let wasSoleSelection = document.selectedItemIDs == [id]
        selectItem(id, extending: extending)
        resizeHandleItemID = !extending && wasSoleSelection ? id : nil
    }

    private func selectItem(_ id: UUID, extending: Bool) {
        activeCanvasTool = .select
        selectedArtwork = nil
        if extending {
            if document.selectedItemIDs.contains(id) {
                document.selectedItemIDs.remove(id)
            } else {
                document.selectedItemIDs.insert(id)
            }
        } else {
            document.selectedItemIDs = [id]
        }
    }

    private func alignSelection(_ action: AlignmentAction) {
        struct Element {
            let index: Int?
            var x: Double
            var y: Double
            let width: Double
            let height: Double
        }

        let indices = document.items.indices.filter { document.selectedItemIDs.contains(document.items[$0].id) }
        var elements = indices.map { index -> Element in
            let item = document.items[index]
            let width = item.width > 0 ? item.width : document.iconSize
            let height = item.height > 0 ? item.height : document.iconSize
            return Element(
                index: index,
                x: item.x,
                y: item.y,
                width: item.kind.isArtwork ? width : width + 48,
                height: item.kind.isArtwork ? height : height + document.textSize + 34
            )
        }
        if selectedArtwork == .arrow {
            elements.append(Element(index: nil, x: document.arrowX, y: document.arrowY, width: document.arrowCanvasWidth, height: document.arrowCanvasHeight))
        }
        guard !elements.isEmpty else { return }
        let snapshot = document.configuration

        func apply(_ element: Element) {
            if let index = element.index {
                document.items[index].x = element.x
                document.items[index].y = element.y
            } else {
                document.arrowX = element.x
                document.arrowY = element.y
            }
        }

        switch action {
        case .left:
            let target = elements.count == 1 ? 20.0 : elements.map { $0.x - $0.width / 2 }.min()!
            for index in elements.indices { elements[index].x = target + elements[index].width / 2 }
        case .horizontalCenter:
            let target = elements.count == 1 ? document.canvasWidth / 2 : elements.map(\.x).reduce(0, +) / Double(elements.count)
            for index in elements.indices { elements[index].x = target }
        case .right:
            let target = elements.count == 1 ? document.canvasWidth - 20 : elements.map { $0.x + $0.width / 2 }.max()!
            for index in elements.indices { elements[index].x = target - elements[index].width / 2 }
        case .top:
            let target = elements.count == 1 ? 20.0 : elements.map { $0.y - $0.height / 2 }.min()!
            for index in elements.indices { elements[index].y = target + elements[index].height / 2 }
        case .verticalCenter:
            let target = elements.count == 1 ? document.canvasHeight / 2 : elements.map(\.y).reduce(0, +) / Double(elements.count)
            for index in elements.indices { elements[index].y = target }
        case .bottom:
            let target = elements.count == 1 ? document.canvasHeight - 20 : elements.map { $0.y + $0.height / 2 }.max()!
            for index in elements.indices { elements[index].y = target - elements[index].height / 2 }
        case .distributeHorizontally:
            elements.sort { $0.x < $1.x }
            guard elements.count > 2 else { return }
            let step = (elements.last!.x - elements.first!.x) / Double(elements.count - 1)
            let first = elements.first!.x
            for index in elements.indices { elements[index].x = first + Double(index) * step }
        case .distributeVertically:
            elements.sort { $0.y < $1.y }
            guard elements.count > 2 else { return }
            let step = (elements.last!.y - elements.first!.y) / Double(elements.count - 1)
            let first = elements.first!.y
            for index in elements.indices { elements[index].y = first + Double(index) * step }
        }
        elements.forEach(apply)
        registerUndo(snapshot, actionName: "Align Items")
    }

    private func clearSelection() {
        activeCanvasTool = .select
        NSApp.keyWindow?.makeFirstResponder(nil)
        document.selectedItemIDs.removeAll()
        resizeHandleItemID = nil
        arrowResizeArmed = false
        selectedArtwork = nil
    }

    private func registerUndo(_ snapshot: DesignConfiguration, actionName: String) {
        guard let undoManager else { return }
        registerDocumentUndo(undoManager, document: document, snapshot: snapshot, actionName: actionName)
    }

    private func chooseApplicationSource() {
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

        let replacing = document.sourceAppPath != nil
        let snapshot = document.configuration
        let attached = attachApplication(
            url,
            isSigned: isSigned,
            allowUnsigned: !isSigned,
            to: document
        )
        resolvedIcons[attached.itemID] = attached.icon
        refreshApplicationMetadata()
        registerUndo(snapshot, actionName: replacing ? "Replace Application" : "Choose Application")
    }

    private func revealApplicationInFinder() {
        guard let path = document.sourceAppPath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    private func refreshApplicationMetadata() {
        guard let path = document.sourceAppPath else {
            applicationMetadata = nil
            return
        }
        applicationMetadata = ApplicationMetadata.load(from: URL(fileURLWithPath: path))
    }

    private func refreshApplicationLayerIcon() {
        guard let item = document.items.first(where: { $0.kind == .application }) else { return }
        guard let path = document.sourceAppPath else {
            resolvedIcons[item.id] = nil
            return
        }
        resolvedIcons[item.id] = IconArtworkLoader.applicationIcon(at: URL(fileURLWithPath: path))
    }

    private func chooseOutputLocation() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: document.outputLocationPath)
        panel.prompt = "Choose"
        panel.message = "Choose where the finished DMG file will be written."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let snapshot = document.configuration
        document.outputLocationPath = url.path
        registerUndo(snapshot, actionName: "Change Output Location")
    }

    private func chooseVolumeIcon() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "icns") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose artwork for the mounted volume icon."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let snapshot = document.configuration
        Task { @MainActor in
            do {
                let image = try await IconArtworkLoader.assetIcon(at: url)
                volumeIconImage = image
                document.customVolumeIconPath = url.path
                document.volumeIconTreatment = .custom
                registerUndo(snapshot, actionName: "Change Volume Icon")
            } catch {
                statusMessage = "The volume icon artwork could not be loaded: \(error.localizedDescription)"
            }
        }
    }

    private func useApplicationVolumeIcon() {
        guard applicationHasReadableIcon else { return }
        let snapshot = document.configuration
        document.volumeIconTreatment = .application
        registerUndo(snapshot, actionName: "Use Application Volume Icon")
    }

    private func resetVolumeIcon() {
        let snapshot = document.configuration
        document.volumeIconTreatment = .systemDisk
        document.customVolumeIconPath = nil
        volumeIconImage = nil
        registerUndo(snapshot, actionName: "Reset Volume Icon")
    }

    private func chooseIconAsset(for index: Int) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["svg", "pdf", "png", "tiff", "tif", "jpg", "jpeg", "icns"]
            .compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = document.items[index].kind == .application
            ? "Choose vector or high-resolution artwork for this application icon."
            : "Choose artwork for this image layer."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let itemID = document.items[index].id
        document.items[index].customIconPath = url.path
        Task { @MainActor in
            do {
                resolvedIcons[itemID] = try await IconArtworkLoader.assetIcon(at: url)
            } catch {
                document.items[index].customIconPath = nil
                statusMessage = "The icon artwork could not be loaded: \(error.localizedDescription)"
            }
        }
    }

    private func restoreApplicationIcon(for index: Int) {
        let item = document.items[index]
        document.items[index].customIconPath = nil
        let sourcePath = item.sourcePath ?? document.sourceAppPath
        if let sourcePath,
           DesignDocument.hasReadableApplicationIcon(at: URL(fileURLWithPath: sourcePath)),
           let image = IconArtworkLoader.applicationIcon(at: URL(fileURLWithPath: sourcePath)) {
            resolvedIcons[item.id] = image
        } else {
            resolvedIcons[item.id] = nil
        }
    }

    private func useFinderBackgroundDesktopImage() {
        guard let screen = NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            statusMessage = "The current desktop image is unavailable."
            return
        }
        let snapshot = document.configuration
        Task { @MainActor in
            do {
                finderBackgroundImage = try await IconArtworkLoader.assetIcon(at: url)
                document.finderBackgroundAssetPath = url.path
                document.finderBackgroundSource = .desktop
                registerUndo(snapshot, actionName: "Use Desktop Image")
            } catch {
                statusMessage = "The desktop image could not be loaded: \(error.localizedDescription)"
            }
        }
    }

    private func chooseFinderBackgroundImage() {
        guard let url = runBackgroundPanel(message: "Choose background artwork. It will be cropped to fill the Finder window.") else { return }
        applyFinderBackgroundImage(at: url)
    }

    private func prepareWorkspaceWebURL() {
        guard document.workspaceArtboardSource == .web else {
            workspaceWebURL = nil
            workspaceWebLoading = false
            return
        }

        let normalized = WorkspaceWebURL.normalize(document.workspaceArtboardWebURL)
        if normalized != document.workspaceArtboardWebURL {
            document.workspaceArtboardWebURL = normalized
        }
        guard !normalized.isEmpty else {
            workspaceWebURL = nil
            workspaceWebLoading = false
            return
        }
        guard let url = WorkspaceWebURL.url(fromNormalized: normalized) else {
            workspaceWebURL = nil
            workspaceWebLoading = false
            reportWorkspaceWebFailure("Enter a valid URL, such as https://example.com.")
            return
        }
        guard workspaceWebURL != url else { return }
        workspaceWebURL = url
    }

    private func reportWorkspaceWebFailure(_ error: Error) {
        let cocoaError = error as NSError
        guard !(cocoaError.domain == NSURLErrorDomain && cocoaError.code == NSURLErrorCancelled) else { return }
        reportWorkspaceWebFailure("Check the URL and your connection, then try again. \(error.localizedDescription)")
    }

    private func reportWorkspaceWebFailure(_ message: String) {
        workspaceWebURL = nil
        workspaceWebLoading = false
        workspaceArtboardControlsPresented = true
        workspaceWebFailure = message
    }

    private func finishWorkspaceWebFailure() {
        workspaceWebFailure = nil
        workspaceArtboardControlsPresented = true
        DispatchQueue.main.async {
            workspaceURLFocusRequested = true
        }
    }

    private func useWorkspaceDesktopImage() {
        guard let screen = NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            statusMessage = "The current desktop image is unavailable."
            return
        }
        applyWorkspaceArtboardImage(at: url, source: .desktop, actionName: "Use Workspace Desktop Image")
    }

    private func chooseWorkspaceArtboardImage() {
        guard let url = runBackgroundPanel(message: "Choose SVG or image artwork for the editor workspace.") else { return }
        applyWorkspaceArtboardImage(at: url)
    }

    private func addSavedWorkspaceArtboard() {
        guard let url = runBackgroundPanel(message: "Choose an image to save as a workspace artboard.") else { return }
        WorkspaceArtboardLibrary.shared.add(url.path)
        applyWorkspaceArtboardImage(at: url)
    }

    private func runBackgroundPanel(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["svg", "pdf", "png", "tiff", "tif", "jpg", "jpeg"]
            .compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = message
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    private func applyFinderBackgroundImage(at url: URL) {
        let snapshot = document.configuration
        Task { @MainActor in
            do {
                finderBackgroundImage = try await IconArtworkLoader.assetIcon(at: url)
                document.finderBackgroundAssetPath = url.path
                document.finderBackgroundSource = .image
                registerUndo(snapshot, actionName: "Change Finder Background")
            } catch {
                statusMessage = "The Finder background could not be loaded: \(error.localizedDescription)"
            }
        }
    }

    private func applyWorkspaceArtboardImage(
        at url: URL,
        source: WorkspaceArtboardSource = .image,
        actionName: String = "Change Workspace Artboard"
    ) {
        let snapshot = document.configuration
        Task { @MainActor in
            do {
                workspaceArtboardImage = try await IconArtworkLoader.assetIcon(at: url)
                document.workspaceArtboardAssetPath = url.path
                document.workspaceArtboardSource = source
                registerUndo(snapshot, actionName: actionName)
            } catch {
                statusMessage = "The workspace artboard could not be loaded: \(error.localizedDescription)"
            }
        }
    }

    private func chooseContentItem(_ kind: CanvasItemKind, at position: CGPoint? = nil) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = kind != .folder
        panel.canChooseDirectories = kind == .folder || kind == .symlink
        panel.resolvesAliases = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let snapshot = document.configuration
        var item = CanvasItem(
            kind: kind,
            label: url.lastPathComponent,
            x: position.map { Double($0.x) } ?? 150 + Double((document.items.count % 4) * 120),
            y: position.map { Double($0.y) } ?? 280,
            sourcePath: url.path
        )
        if kind == .symlink { item.label = url.deletingPathExtension().lastPathComponent }
        insertItem(item)
        selectedArtwork = nil
        resolvedIcons[item.id] = NSWorkspace.shared.icon(forFile: url.path)
        document.refreshEstimatedImageSize()
        registerUndo(snapshot, actionName: "Add Item")
    }

    private func chooseArtworkImage(at position: CGPoint? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["svg", "pdf", "png", "tiff", "tif", "jpg", "jpeg"]
            .compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let snapshot = document.configuration
        let item = CanvasItem(
            kind: .image,
            label: url.deletingPathExtension().lastPathComponent,
            x: position.map { Double($0.x) } ?? 330,
            y: position.map { Double($0.y) } ?? 120,
            customIconPath: url.path,
            width: 220,
            height: 120
        )
        insertItem(item)
        selectedArtwork = nil
        registerUndo(snapshot, actionName: "Add Artwork")
        Task { @MainActor in
            do {
                resolvedIcons[item.id] = try await IconArtworkLoader.assetIcon(at: url)
            } catch {
                delete(item)
                statusMessage = "The artwork could not be loaded: \(error.localizedDescription)"
            }
        }
    }

    private func restoreArtwork() {
        if let path = document.finderBackgroundAssetPath {
            Task { @MainActor in
                finderBackgroundImage = try? await IconArtworkLoader.assetIcon(at: URL(fileURLWithPath: path))
            }
        }
        if let path = document.workspaceArtboardAssetPath {
            Task { @MainActor in
                workspaceArtboardImage = try? await IconArtworkLoader.assetIcon(at: URL(fileURLWithPath: path))
            }
        }

        restoreVolumeIcon(at: document.customVolumeIconPath)

        document.refreshEstimatedImageSize()

        for item in document.items {
            if let path = item.customIconPath {
                Task { @MainActor in
                    resolvedIcons[item.id] = try? await IconArtworkLoader.assetIcon(at: URL(fileURLWithPath: path))
                }
            } else if item.kind == .application, let path = item.sourcePath ?? document.sourceAppPath {
                resolvedIcons[item.id] = IconArtworkLoader.applicationIcon(at: URL(fileURLWithPath: path))
            } else if let path = item.sourcePath {
                resolvedIcons[item.id] = NSWorkspace.shared.icon(forFile: path)
            }
        }
    }

    private func restoreVolumeIcon(at path: String?) {
        guard let path else {
            volumeIconImage = nil
            return
        }
        Task { @MainActor in
            let image = try? await IconArtworkLoader.assetIcon(at: URL(fileURLWithPath: path))
            if document.customVolumeIconPath == path {
                volumeIconImage = image
            }
        }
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

    private func arrowResizeGesture(handle: ResizeHandle, scale: CGFloat) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if resizeOrigin == nil {
                        resizeOrigin = ResizeOrigin(
                            x: document.arrowX,
                            y: document.arrowY,
                            width: document.arrowCanvasWidth,
                            height: document.arrowCanvasHeight
                        )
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
                    document.arrowCanvasWidth = snappedCanvasValue(right - left)
                    document.arrowCanvasHeight = snappedCanvasValue(bottom - top)
                    document.arrowX = snappedCanvasValue((left + right) / 2)
                    document.arrowY = snappedCanvasValue((top + bottom) / 2)
                }
                .onEnded { _ in
                    resizeOrigin = nil
                    if let snapshot = dragSnapshot { registerUndo(snapshot, actionName: "Resize Arrow") }
                    dragSnapshot = nil
                }
        )
    }

    private func arrowDragGesture(scale: CGFloat) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    selectedArtwork = .arrow
                    document.selectedItemIDs.removeAll()
                    if arrowDragOrigin == nil {
                        arrowDragOrigin = CGPoint(x: document.arrowX, y: document.arrowY)
                        dragSnapshot = document.configuration
                    }
                    guard let origin = arrowDragOrigin else { return }
                    let adjustedScale = max(scale, 0.01)
                    document.arrowX = snappedCanvasValue(min(640, max(20, origin.x + value.translation.width / adjustedScale)))
                    document.arrowY = snappedCanvasValue(min(380, max(20, origin.y + value.translation.height / adjustedScale)))
                }
                .onEnded { _ in
                    arrowDragOrigin = nil
                    if let snapshot = dragSnapshot {
                        registerUndo(snapshot, actionName: "Move Arrow")
                    }
                    dragSnapshot = nil
                }
        )
    }

    private func dragGesture(for item: CanvasItem, scale: CGFloat) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    selectedArtwork = nil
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
            chooseArtworkImage(
                at: CGPoint(x: document.canvasWidth / 2, y: document.canvasHeight / 2)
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
                addItem(.applicationsLink, at: point)
            case .file:
                chooseContentItem(.file, at: point)
            case .folder:
                chooseContentItem(.folder, at: point)
            case .symlink:
                chooseContentItem(.symlink, at: point)
            }
        case .artwork(let option):
            switch option {
            case .image: chooseArtworkImage(at: point)
            case .text: addItem(.text, at: point)
            case .symbol: addItem(.symbol, at: point)
            }
        case .shape(let option):
            addShape(option, at: point)
        case .path(let option):
            addPath(option, at: point)
        }
    }

    private func insertItem(_ newItem: CanvasItem) {
        var item = newItem
        item.initializeLegacyFillsIfNeeded()
        let role = LegacyDesignMigration.layerRole(for: item.kind)
        let insertion = document.insertionPointForNewLayer(role: role)
        document.items.append(item)
        var tree = document.layerTree
        do {
            try tree.insert([.layer(item.id)], at: insertion, roles: document.layerRoles)
            document.layerTree = tree
        } catch {
            document.normalizeLayerTree()
        }
        document.selectedLayerIDs = [item.id]
    }

    private func addShape(_ option: ShapeToolOption, at point: CGPoint) {
        let snapshot = document.configuration
        let geometry: VectorGeometry = option == .ellipse ? .ellipse : .rectangle(cornerRadius: 0)
        var item = CanvasItem(
            kind: .shape,
            label: option.title,
            x: Double(point.x),
            y: Double(point.y),
            width: 180,
            height: 100,
            geometry: geometry,
            fills: PaintStack.solid(hex: document.accentHex)
        )
        item.initializeLegacyFillsIfNeeded()
        insertItem(item)
        selectedArtwork = nil
        registerUndo(snapshot, actionName: "Add \(option.title)")
    }

    private func addPath(_ option: PathToolOption, at point: CGPoint) {
        guard let preset = VectorPathPreset(rawValue: option.rawValue) else { return }
        let snapshot = document.configuration
        let size = CGSize(width: 180, height: 84)
        let color = document.style == .glass || document.style == .aurora ? "FFFFFF" : "1F2024"
        let stroke = preset.defaultStroke(colorHex: color, weight: 2.5)
        let item = CanvasItem(
            kind: .path,
            label: option.title,
            x: Double(point.x),
            y: Double(point.y),
            width: size.width,
            height: size.height,
            geometry: .path(preset.path(size: size, weight: stroke.weight)),
            fills: .empty,
            stroke: stroke
        )
        insertItem(item)
        selectedArtwork = nil
        registerUndo(snapshot, actionName: "Add \(option.title)")
    }

    private func addItem(_ kind: CanvasItemKind, at position: CGPoint? = nil) {
        if kind == .applicationsLink,
           let existing = document.items.first(where: { $0.kind == .applicationsLink }) {
            selectedArtwork = nil
            document.selectedItemID = existing.id
            return
        }

        let snapshot = document.configuration
        let count = document.items.count
        let label: String
        switch kind {
        case .application: label = "Your App"
        case .applicationsLink: label = "Applications"
        case .file: label = "Read Me"
        case .folder: label = "Folder"
        case .symlink: label = "Link"
        case .image: label = "Image"
        case .text: label = "New Text"
        case .symbol: label = "Symbol"
        case .shape: label = "Shape"
        case .path: label = "Path"
        }

        var item = CanvasItem(
            kind: kind,
            label: label,
            x: position.map { Double($0.x) } ?? (kind.isArtwork ? 330 : 130 + Double((count % 4) * 130)),
            y: position.map { Double($0.y) } ?? (kind.isArtwork ? 110 : 280)
        )
        if kind == .text {
            item.width = 280
            item.height = 54
            item.labelTextHex = document.style == .glass || document.style == .aurora ? "FFFFFF" : "1F2024"
        } else if kind == .symbol {
            item.width = 80
            item.height = 80
            item.labelTextHex = document.accentHex
        } else if kind == .shape {
            item.width = 180
            item.height = 100
            item.labelBackdropHex = document.accentHex
        }
        item.initializeLegacyFillsIfNeeded()
        insertItem(item)
        selectedArtwork = nil
        registerUndo(snapshot, actionName: "Add Item")
    }

    private var canPasteItems: Bool {
        NSPasteboard.general.data(forType: Self.layerPasteboardType) != nil
    }

    private func contextItemIDs(for item: CanvasItem) -> Set<UUID> {
        document.selectedItemIDs.contains(item.id) ? document.selectedItemIDs : [item.id]
    }

    private func copy(_ item: CanvasItem) {
        copyItems(withIDs: contextItemIDs(for: item))
    }

    private func cut(_ item: CanvasItem) {
        let ids = contextItemIDs(for: item)
        guard copyItems(withIDs: ids) else { return }
        deleteItems(withIDs: ids, actionName: ids.count == 1 ? "Cut Item" : "Cut Items")
    }

    private func copySelected() {
        _ = copyItems(withIDs: document.selectedItemIDs)
    }

    private func cutSelected() {
        let ids = document.selectedItemIDs
        guard copyItems(withIDs: ids) else { return }
        deleteItems(withIDs: ids, actionName: ids.count == 1 ? "Cut Item" : "Cut Items")
    }

    @discardableResult
    private func copyItems(withIDs ids: Set<UUID>) -> Bool {
        let items = document.items.filter { ids.contains($0.id) }
        guard !items.isEmpty, let data = try? JSONEncoder().encode(items) else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setData(data, forType: Self.layerPasteboardType)
    }

    private func pasteItems() {
        guard let data = NSPasteboard.general.data(forType: Self.layerPasteboardType),
              let decodedItems = try? JSONDecoder().decode([CanvasItem].self, from: data) else { return }
        let copiedItems = decodedItems.filter { $0.kind != .application }
        guard !copiedItems.isEmpty else { return }

        let snapshot = document.configuration
        var pastedIDs: Set<UUID> = []
        for copiedItem in copiedItems {
            var item = copiedItem
            item.id = UUID()
            item.x = min(document.canvasWidth - 20, item.x + 20)
            item.y = min(document.canvasHeight - 20, item.y + 20)
            document.items.append(item)
            pastedIDs.insert(item.id)

            if let path = item.customIconPath {
                Task { @MainActor in
                    resolvedIcons[item.id] = try? await IconArtworkLoader.assetIcon(at: URL(fileURLWithPath: path))
                }
            } else if let path = item.sourcePath {
                resolvedIcons[item.id] = item.kind == .application
                    ? IconArtworkLoader.applicationIcon(at: URL(fileURLWithPath: path))
                    : NSWorkspace.shared.icon(forFile: path)
            }
        }
        selectedArtwork = nil
        document.selectedItemIDs = pastedIDs
        document.refreshEstimatedImageSize()
        registerUndo(snapshot, actionName: copiedItems.count == 1 ? "Paste Item" : "Paste Items")
    }

    private func duplicateContextItems(_ item: CanvasItem) {
        let ids = contextItemIDs(for: item)
        let items = document.items.filter { ids.contains($0.id) }
        guard !items.isEmpty else { return }
        let snapshot = document.configuration
        var duplicatedIDs: Set<UUID> = []
        for original in items {
            var copy = original
            copy.id = UUID()
            copy.x += 24
            copy.y += 24
            copy.label += " Copy"
            document.items.append(copy)
            if let image = resolvedIcons[original.id] { resolvedIcons[copy.id] = image }
            duplicatedIDs.insert(copy.id)
        }
        selectedArtwork = nil
        document.selectedItemIDs = duplicatedIDs
        document.refreshEstimatedImageSize()
        registerUndo(snapshot, actionName: items.count == 1 ? "Duplicate Item" : "Duplicate Items")
    }

    private func deleteContextItems(_ item: CanvasItem) {
        let ids = contextItemIDs(for: item)
        deleteItems(withIDs: ids, actionName: ids.count == 1 ? "Delete Item" : "Delete Items")
    }

    private func delete(_ item: CanvasItem) {
        guard item.kind != .application else { return }
        let snapshot = document.configuration
        document.items.removeAll { $0.id == item.id }
        resolvedIcons[item.id] = nil
        document.selectedItemIDs.remove(item.id)
        if document.selectedItemIDs.isEmpty, let first = document.items.first?.id { document.selectedItemIDs = [first] }
        document.refreshEstimatedImageSize()
        registerUndo(snapshot, actionName: "Delete Item")
    }

    private func deleteSelected() {
        let ids = document.selectedItemIDs
        guard !ids.isEmpty else { return }
        deleteItems(withIDs: ids, actionName: ids.count == 1 ? "Delete Item" : "Delete Items")
    }

    private func deleteItems(withIDs ids: Set<UUID>, actionName: String) {
        let removableIDs = Set(document.items.lazy.filter { ids.contains($0.id) && $0.kind != .application }.map(\.id))
        guard !removableIDs.isEmpty else { return }
        let snapshot = document.configuration
        document.items.removeAll { removableIDs.contains($0.id) }
        for id in removableIDs { resolvedIcons[id] = nil }
        document.selectedItemIDs.subtract(removableIDs)
        document.refreshEstimatedImageSize()
        registerUndo(snapshot, actionName: actionName)
    }

    private func saveDesign() {
        _ = projectSession.save()
    }
}

/// SwiftUI draws the window title in the toolbar itself, whatever AppKit's titleVisibility says; the
/// toolbar shows the editable project name instead.
private struct HiddenToolbarTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbar(removing: .title)
        } else {
            content
        }
    }
}

private struct WindowIdentityConfigurator: NSViewRepresentable {
    let title: String
    let isEdited: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        updateWindow(for: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        updateWindow(for: view)
    }

    private func updateWindow(for view: NSView) {
        DispatchQueue.main.async { [title, isEdited, weak view] in
            guard let window = view?.window else { return }
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            window.title = trimmedTitle.isEmpty ? "Untitled" : trimmedTitle
            window.isDocumentEdited = isEdited
            // The title still names the window in the Window menu and Mission Control; the toolbar
            // shows the editable project name instead.
            window.titleVisibility = .hidden
        }
    }
}

@MainActor
func registerDocumentUndo(
    _ undoManager: UndoManager,
    document: DesignDocument,
    snapshot: DesignConfiguration,
    actionName: String
) {
    undoManager.registerUndo(withTarget: document) { target in
        let inverse = target.configuration
        target.restore(snapshot, markEdited: true)
        registerDocumentUndo(undoManager, document: target, snapshot: inverse, actionName: actionName)
    }
    undoManager.setActionName(actionName)
}

private struct InspectorLabeledColumn<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TypographyPopupField<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    @State private var presented = false

    var body: some View {
        InspectorField {
            InspectorFieldSegment(action: { presented.toggle() }) {
                Text(title(selection))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .padding(.horizontal, 9)
        }
        .popover(isPresented: $presented, arrowEdge: .trailing) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(options, id: \.self) { option in
                        Button {
                            selection = option
                            presented = false
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selection == option ? "checkmark" : "")
                                    .frame(width: 12)
                                Text(title(option))
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                    }
                }
                .padding(.vertical, 8)
            }
            .frame(width: 260, height: min(300, CGFloat(max(1, options.count)) * 30 + 16))
        }
    }
}

private struct TypographyAlignmentControl: View {
    @Binding var selection: TextAlignmentOption

    private let options = TextAlignmentOption.allCases

    var body: some View {
        InspectorField {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                Button {
                    selection = option
                } label: {
                    Image(systemName: option.systemImage)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(selection == option ? Color.accentColor : Color.clear)
                        .foregroundStyle(selection == option ? Color.white : Color.primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if index < options.count - 1 {
                    InspectorFieldSeparator()
                }
            }
        }
    }
}

private extension TextAlignmentOption {
    var systemImage: String {
        switch self {
        case .leading: "text.alignleft"
        case .center: "text.aligncenter"
        case .trailing: "text.alignright"
        }
    }
}

private struct TypographyNumericField: View {
    @Binding var value: Double
    let suffix: String
    @FocusState private var focused: Bool

    var body: some View {
        InspectorField(isFocused: focused) {
            InspectorFieldValueSegment(focus: $focused, unit: suffix) {
                TextField("", value: $value, format: .number.precision(.fractionLength(0...2)))
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .frame(minWidth: 34)
            }
        }
    }
}

private struct ApplicationSignatureDetails {
    let isSigned: Bool
    let status: String
    let identity: String?
}

private enum ApplicationSignatureVerifier {
    static func isSigned(at url: URL) -> Bool { inspect(at: url).isSigned }

    static func inspect(at url: URL) -> ApplicationSignatureDetails {
        let verification = Process()
        verification.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        verification.arguments = ["--verify", "--deep", "--strict", url.path]
        verification.standardOutput = FileHandle.nullDevice
        verification.standardError = FileHandle.nullDevice

        do {
            try verification.run()
            verification.waitUntilExit()
            guard verification.terminationStatus == 0 else {
                return ApplicationSignatureDetails(isSigned: false, status: "Unsigned or invalid", identity: nil)
            }

            let details = Process()
            let detailsPipe = Pipe()
            details.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            details.arguments = ["--display", "--verbose=4", url.path]
            details.standardOutput = FileHandle.nullDevice
            details.standardError = detailsPipe
            try details.run()
            let data = detailsPipe.fileHandleForReading.readDataToEndOfFile()
            details.waitUntilExit()
            let output = String(decoding: data, as: UTF8.self)
            let identity = output
                .split(whereSeparator: \.isNewline)
                .map(String.init)
                .first(where: { $0.hasPrefix("Authority=") })
                .map { String($0.dropFirst("Authority=".count)) }
            let isAdHoc = output.contains("Signature=adhoc")
            let isSigned = details.terminationStatus == 0 && !isAdHoc && identity != nil
            return ApplicationSignatureDetails(
                isSigned: isSigned,
                status: isSigned ? "Signed" : (isAdHoc ? "Ad hoc (treated as unsigned)" : "Unsigned"),
                identity: isSigned ? identity : nil
            )
        } catch {
            return ApplicationSignatureDetails(isSigned: false, status: "Unavailable", identity: nil)
        }
    }
}

private struct ApplicationMetadata {
    let displayName: String
    let bundleIdentifier: String?
    let shortVersion: String?
    let buildVersion: String?
    let signatureStatus: String
    let signatureIdentity: String?
    let architectures: [String]

    static func load(from url: URL) -> ApplicationMetadata {
        let bundle = Bundle(url: url)
        let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let signature = ApplicationSignatureVerifier.inspect(at: url)
        return ApplicationMetadata(
            displayName: displayName,
            bundleIdentifier: bundle?.bundleIdentifier,
            shortVersion: bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            buildVersion: bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            signatureStatus: signature.status,
            signatureIdentity: signature.identity,
            architectures: architectures(for: bundle?.executableURL)
        )
    }

    private static func architectures(for executableURL: URL?) -> [String] {
        guard let executableURL else { return [] }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/lipo")
        process.arguments = ["-archs", executableURL.path]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return [] }
            return String(decoding: data, as: UTF8.self)
                .split(whereSeparator: \.isWhitespace)
                .map(String.init)
        } catch {
            return []
        }
    }
}

@MainActor
private func attachApplication(
    _ url: URL,
    isSigned: Bool,
    allowUnsigned: Bool,
    to document: DesignDocument
) -> (itemID: UUID, icon: NSImage?) {
    document.sourceAppPath = url.path
    document.sourceAppIsSigned = isSigned
    document.allowUnsignedApp = allowUnsigned
    document.synchronizeApplicationItem()

    let appName = url.deletingPathExtension().lastPathComponent
    let index = document.items.firstIndex(where: { $0.kind == .application })!
    document.items[index].label = appName
    document.items[index].sourcePath = url.path
    document.items[index].customIconPath = nil
    let attachedIcon = IconArtworkLoader.applicationIcon(at: url)
    if ["Your App", "Install", "Aurora App", "Studio App", "Application Not Selected"].contains(document.volumeName) {
        let oldVolumeName = document.volumeName
        let usedDefaultFilename = document.outputFilename == DesignDocument.defaultOutputFilename(for: oldVolumeName)
        document.volumeName = appName
        if usedDefaultFilename {
            document.outputFilename = DesignDocument.defaultOutputFilename(for: appName)
        }
    }
    document.refreshEstimatedImageSize()
    return (document.items[index].id, attachedIcon)
}

private struct BuildReadinessSheet: View {
    private enum SignatureState: Equatable {
        case notChecked
        case signed
        case unsigned
    }

    @Bindable var document: DesignDocument
    let onAppAttached: (UUID, NSImage?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedAppURL: URL?
    @State private var signatureState: SignatureState = .notChecked
    @State private var confirmUnsigned = false

    private var canUseApp: Bool {
        guard let selectedAppURL,
              DesignDocument.hasReadableApplicationIcon(at: selectedAppURL) else { return false }
        return signatureState == .signed || (signatureState == .unsigned && confirmUnsigned)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                Image(systemName: "app.badge.checkmark")
                    .font(.system(size: 30))
                    .foregroundStyle(Color(hex: document.accentHex))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Add an application")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                    Text("Choose the app bundle for \(document.outputFilename), mounted as “\(document.volumeName)”.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                readinessRow("Design rendered", detail: "\(Int(document.canvasWidth)) × \(Int(document.canvasHeight)) px · Retina 2×", complete: true)
                Divider()
                readinessRow(
                    document.outputFilename,
                    detail: "\(document.diskImageFormat.displayName) · \(document.diskFilesystem.displayName)",
                    complete: true
                )
                Divider()
                readinessRow("Finder layout", detail: "\(document.items.count) items positioned", complete: true)
                Divider()
                applicationStatusRow
                Divider()
                applicationIconStatusRow
            }
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))

            if signatureState == .unsigned {
                VStack(alignment: .leading, spacing: 10) {
                    Label("This application is not signed", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text("macOS Gatekeeper may prevent other people from opening it. Building or signing the DMG does not sign the application inside it.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Toggle(isOn: $confirmUnsigned) {
                        Text("I understand and want to include this unsigned application")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .toggleStyle(.checkbox)
                }
                .padding(14)
                .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.orange.opacity(0.25))
                }
            }

            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button(selectedAppURL == nil ? "Choose App…" : "Choose Another…", action: chooseApp)
                Button("Use App") {
                    attachSelectedApp()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canUseApp)
            }
        }
        .padding(26)
        .frame(width: 540)
        .onAppear(perform: restoreSelection)
    }

    @ViewBuilder
    private var applicationStatusRow: some View {
        switch signatureState {
        case .notChecked:
            readinessRow("Application source", detail: "Choose a .app bundle", complete: false)
        case .signed:
            readinessRow(
                "Application source",
                detail: "\(selectedAppURL?.lastPathComponent ?? "Application") · Signature verified",
                complete: true
            )
        case .unsigned:
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Application source")
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(selectedAppURL?.lastPathComponent ?? "Application") · Unsigned — confirmation required")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(13)
        }
    }

    private var applicationIconStatusRow: some View {
        let applicationItem = document.items.first(where: { $0.kind == .application })
        if applicationItem?.customIconPath != nil {
            return readinessRow(
                "Application icon",
                detail: "Custom Finder item icons cannot be exported; use an app bundle with a readable icon",
                complete: false
            )
        }
        if let selectedAppURL, DesignDocument.hasReadableApplicationIcon(at: selectedAppURL) {
            return readinessRow(
                "Application icon",
                detail: "Readable from \(selectedAppURL.lastPathComponent)",
                complete: true
            )
        }
        let detail = selectedAppURL == nil
            ? "Select an app bundle with a readable icon"
            : "No readable bundle icon found; choose another app"
        return readinessRow("Application icon", detail: detail, complete: false)
    }

    private func readinessRow(_ title: String, detail: String, complete: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: complete ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(complete ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(13)
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        selectedAppURL = url
        signatureState = ApplicationSignatureVerifier.isSigned(at: url) ? .signed : .unsigned
        confirmUnsigned = false
    }

    private func attachSelectedApp() {
        guard let url = selectedAppURL else { return }
        let attached = attachApplication(
            url,
            isSigned: signatureState == .signed,
            allowUnsigned: signatureState == .unsigned && confirmUnsigned,
            to: document
        )
        onAppAttached(attached.itemID, attached.icon)
    }

    private func restoreSelection() {
        guard let path = document.sourceAppPath else { return }
        let url = URL(fileURLWithPath: path)
        selectedAppURL = url
        let isSigned = document.sourceAppIsSigned ?? ApplicationSignatureVerifier.isSigned(at: url)
        signatureState = isSigned ? .signed : .unsigned
        confirmUnsigned = document.allowUnsignedApp
    }
}

@MainActor
private enum IconArtworkLoader {
    enum LoaderError: LocalizedError {
        case unsupportedArtwork

        var errorDescription: String? {
            "The selected file is not a supported SVG, PDF, PNG, TIFF, JPEG, or ICNS image."
        }
    }

    static func applicationIcon(at appURL: URL) -> NSImage? {
        if let bundle = Bundle(url: appURL),
           let iconName = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String {
            let iconFile = (iconName as NSString).pathExtension.isEmpty ? "\(iconName).icns" : iconName
            if let resources = bundle.resourceURL {
                let iconURL = resources.appendingPathComponent(iconFile)
                if let image = NSImage(contentsOf: iconURL) {
                    return image
                }
            }
        }

        let workspaceIcon = NSWorkspace.shared.icon(forFile: appURL.path)
        return workspaceIcon.isValid ? workspaceIcon : nil
    }

    static func assetIcon(at url: URL) async throws -> NSImage {
        if let image = NSImage(contentsOf: url), image.isValid {
            return image
        }

        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 1024, height: 1024),
            scale: 2,
            representationTypes: .thumbnail
        )
        let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        let image = representation.nsImage
        guard image.isValid else { throw LoaderError.unsupportedArtwork }
        return image
    }
}
