import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct DesignerView: View {
    private enum ArtworkSelection {
        case background
        case arrow
    }

    private enum SidebarPanel: String, CaseIterable, Identifiable {
        case contents, finder, disk
        var id: String { rawValue }
        var systemImage: String {
            switch self {
            case .contents: "square.3.layers.3d"
            case .finder: "face.smiling"
            case .disk: "externaldrive"
            }
        }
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

    @Bindable var document: DesignDocument
    let onShowTemplates: () -> Void
    @Environment(\.undoManager) private var undoManager

    @State private var sidebarWidth: CGFloat = 220
    @State private var inspectorWidth: CGFloat = 278
    @State private var dragOrigins: [UUID: CGPoint] = [:]
    @State private var buildSheetPresented = false
    @State private var statusMessage: String?
    @State private var resolvedIcons: [UUID: NSImage] = [:]
    @State private var backgroundImage: NSImage?
    @State private var selectedArtwork: ArtworkSelection?
    @State private var dragSnapshot: DesignConfiguration?
    @State private var arrowDragOrigin: CGPoint?
    @State private var sidebarPanel: SidebarPanel = .contents
    @State private var resizeOrigin: ResizeOrigin?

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
        .toolbarBackground(Color(nsColor: .windowBackgroundColor), for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .sheet(isPresented: $buildSheetPresented) {
            BuildReadinessSheet(document: document) { itemID, icon in
                resolvedIcons[itemID] = icon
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
        .frame(minWidth: 1050, minHeight: 700)
        .onAppear(perform: restoreArtwork)
        .onExitCommand(perform: clearSelection)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button(action: onShowTemplates) {
                Image(systemName: "square.grid.2x2")
                    .frame(width: 24, height: 24)
            }
            .help("Choose a template without replacing your app or volume name")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button(action: saveDesign) {
                Image(systemName: "square.and.arrow.down")
                    .frame(width: 24, height: 24)
            }
            .help("Save Design")
            Button {
                buildSheetPresented = true
            } label: {
                Image(systemName: "externaldrive.badge.plus")
                    .frame(width: 24, height: 24)
            }
            .help("Build DMG")
        }
    }

    private var layersSidebar: some View {
        VStack(spacing: 0) {
            Picker("Sidebar", selection: $sidebarPanel) {
                ForEach(SidebarPanel.allCases) { panel in
                    Image(systemName: panel.systemImage).tag(panel)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)

            Divider()

            switch sidebarPanel {
            case .contents:
                contentsSidebar
            case .finder:
                finderSidebar
            case .disk:
                diskSidebar
            }
        }
        .background(.bar)
    }

    private var contentsSidebar: some View {
        VStack(spacing: 0) {
            List(selection: $document.selectedItemIDs) {
                Section("Contents") {
                    sidebarArtworkRow(
                        title: document.backgroundAssetPath == nil ? "Background · \(document.style.displayName)" : "Background · Custom",
                        systemImage: "photo.on.rectangle.angled",
                        selection: .background
                    )
                    sidebarArtworkRow(
                        title: "Install Arrow",
                        systemImage: arrowSystemImage,
                        selection: .arrow
                    )
                    ForEach(document.items) { item in
                        sidebarItemRow(item)
                    }
                }
            }
            .listStyle(.sidebar)
            .onChange(of: document.selectedItemIDs) { _, selection in
                let extending = NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)
                if !selection.isEmpty && !(selectedArtwork == .arrow && extending) {
                    selectedArtwork = nil
                }
            }
        }
    }

    private var finderSidebar: some View {
        Form {
            InspectorSection("Finder View") {
                precisionField("Icon size", value: $document.iconSize, suffix: "pt")
                precisionField("Label size", value: $document.textSize, suffix: "pt")
            }

            InspectorSection("Window Content") {
                HStack(spacing: DesignerTokens.spacingM) {
                    precisionField("W", value: $document.canvasWidth, suffix: "pt")
                    precisionField("H", value: $document.canvasHeight, suffix: "pt")
                }
                Picker("Window style", selection: $document.windowChromePreset) {
                    ForEach(WindowChromePreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                LabeledContent("Corner radius") {
                    Text("\(Int(document.windowChromePreset.cornerRadius)) pt")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .controlSize(.small)
    }

    private var diskSidebar: some View {
        Form {
            InspectorSection("Disk Image") {
                Picker("Background", selection: $document.style) {
                    ForEach(BackgroundStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .frame(minHeight: DesignerTokens.controlHeight)

                StudioColorPicker("Accent", hex: $document.accentHex)

                Toggle("Texture grain", isOn: $document.showGrain)
                    .frame(minHeight: DesignerTokens.controlHeight)
                Toggle("Install instruction", isOn: $document.showInstruction)
                    .frame(minHeight: DesignerTokens.controlHeight)

                LabeledInspectorControl("Background layer") {
                    Button("Edit…") {
                        selectedArtwork = .background
                        document.selectedItemIDs.removeAll()
                        sidebarPanel = .contents
                    }
                    .accessibilityLabel("Edit Background Layer")
                }
                .frame(minHeight: DesignerTokens.controlHeight)
            }
        }
        .formStyle(.grouped)
        .controlSize(.small)
    }

    private func sidebarArtworkRow(
        title: String,
        systemImage: String,
        selection: ArtworkSelection
    ) -> some View {
        Button {
            let extending = NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)
            selectedArtwork = selection
            if selection == .background || !extending {
                document.selectedItemIDs.removeAll()
            }
        } label: {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(selectedArtwork == selection ? Color.accentColor.opacity(0.16) : Color.clear)
    }

    private func sidebarItemRow(_ item: CanvasItem) -> some View {
        HStack(spacing: 9) {
            Image(systemName: item.systemImage)
                .frame(width: 18)
                .foregroundStyle(item.kind == .applicationsLink ? .blue : .primary)
            Text(item.label)
                .lineLimit(1)
            Spacer()
        }
        .contentShape(Rectangle())
        .tag(item.id)
        .contextMenu {
            Button("Duplicate") { duplicate(item) }
            Button("Delete", role: .destructive) { delete(item) }
        }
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
            Button { clearSelection() } label: { Image(systemName: "cursorarrow") }
                .help("Select")
            Divider().frame(height: 22)
            Menu {
                Button("Application…", systemImage: "app") { buildSheetPresented = true }
                Button("Applications Link", systemImage: "folder") { addItem(.applicationsLink) }
                Button("File…", systemImage: "doc") { chooseContentItem(.file) }
                Button("Folder…", systemImage: "folder") { chooseContentItem(.folder) }
                Button("Symbolic Link…", systemImage: "arrow.trianglehead.branch") { chooseContentItem(.symlink) }
            } label: { Image(systemName: "shippingbox") }
            Menu {
                Button("SVG or Image…", systemImage: "photo") { chooseArtworkImage() }
                Button("Text", systemImage: "textformat") { addItem(.text) }
                Button("SF Symbol", systemImage: "sparkles") { addItem(.symbol) }
                Button("Shape", systemImage: "square.on.circle") { addItem(.shape) }
            } label: { Image(systemName: "square.on.circle") }
            Button {
                selectedArtwork = .arrow
                document.selectedItemIDs.removeAll()
            } label: { Image(systemName: arrowSystemImage) }
            .help("Install Arrow")
            Divider().frame(height: 22)
            Button(role: .destructive, action: deleteSelected) { Image(systemName: "trash") }
                .disabled(document.selectedItemIDs.isEmpty)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(.black.opacity(0.1))
        }
        .shadow(color: .black.opacity(0.14), radius: 12, y: 5)
    }

    private var arrowSystemImage: String {
        switch document.arrowStyle {
        case .curved, .handDrawn: "arrowshape.turn.up.right"
        case .straight: "arrow.right"
        case .elbow: "arrow.turn.right.up"
        case .none: "arrow.right.circle"
        }
    }

    private var canvasWorkspace: some View {
        GeometryReader { proxy in
            let availableWidth = max(300, proxy.size.width - 80)
            let availableHeight = max(300, proxy.size.height - 110)
            let scale = min(1.18, min(availableWidth / document.canvasWidth, availableHeight / (document.canvasHeight + 34)))

            ZStack {
                workspaceGrid
                FinderWindowPreview(
                    style: document.style,
                    accentHex: document.accentHex,
                    volumeName: document.volumeName,
                    canvasWidth: document.canvasWidth,
                    canvasHeight: document.canvasHeight,
                    items: document.items,
                    iconSize: document.iconSize,
                    textSize: document.textSize,
                    showGrain: document.showGrain,
                    showInstruction: document.showInstruction,
                    arrowStyle: document.arrowStyle,
                    arrowColorHex: document.arrowColorHex,
                    arrowWidth: document.arrowWidth,
                    arrowX: document.arrowX,
                    arrowY: document.arrowY,
                    arrowCanvasWidth: document.arrowCanvasWidth,
                    arrowCanvasHeight: document.arrowCanvasHeight,
                    arrowSelected: selectedArtwork == .arrow,
                    selectedItemIDs: document.selectedItemIDs,
                    backgroundImage: backgroundImage,
                    backgroundScaleMode: document.backgroundScaleMode,
                    artboardSource: document.artboardSource,
                    artboardColorHex: document.artboardColorHex,
                    webBackgroundURL: document.webBackgroundURL,
                    previewAppearance: document.previewAppearance,
                    windowCornerRadius: document.windowChromePreset.cornerRadius,
                    iconProvider: { item in resolvedIcons[item.id] },
                    arrowGesture: arrowDragGesture(scale: scale),
                    arrowResizeGesture: { handle in arrowResizeGesture(handle: handle, scale: scale) },
                    itemGesture: { item in dragGesture(for: item, scale: scale) },
                    resizeGesture: { item, handle in resizeGesture(for: item, handle: handle, scale: scale) },
                    onSelectArrow: {
                        let extending = NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)
                        selectedArtwork = .arrow
                        if !extending { document.selectedItemIDs.removeAll() }
                    },
                    onVolumeNameChange: { document.volumeName = $0 },
                    onCancelEditing: clearSelection,
                    onSelect: { selectItem($0, extending: NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)) }
                )
                .scaleEffect(scale)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .overlay(alignment: .top) {
                canvasToolPalette
                    .padding(.top, 14)
            }
            .overlay(alignment: .bottom) {
                Button {
                    sidebarPanel = .finder
                } label: {
                    HStack(spacing: 10) {
                        Label("\(Int(document.canvasWidth)) × \(Int(document.canvasHeight)) pt", systemImage: "rectangle.dashed")
                        Divider().frame(height: 12)
                        Label("Retina 2×", systemImage: "sparkles")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Edit Finder window size")
                .padding(.bottom, 14)
            }
        }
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
            context.stroke(path, with: .color(.black.opacity(0.035)), lineWidth: 0.5)
        }
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.58))
    }

    @ViewBuilder
    private var inspector: some View {
        if selectedArtwork == nil && selectionCount == 0 && selectedIndex == nil {
            ContentUnavailableView(
                "No Selection",
                systemImage: "cursorarrow",
                description: Text("Select an item on the canvas or in Contents.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.bar)
        } else {
            Form {
                if selectedArtwork == .background {
                    backgroundInspector
                } else if selectionCount > 1 {
                    InspectorSection("\(selectionCount) Selected Items") {
                        alignmentInspector
                    }
                } else if selectedArtwork == .arrow {
                    arrowInspector
                } else if let selectedIndex = selectedIndex {
                    selectedItemInspector(index: selectedIndex)
                }
            }
            .formStyle(.grouped)
            .controlSize(.small)
            .background(.bar)
        }
    }

    private var backgroundInspector: some View {
        InspectorSection("Background") {
            Picker("Appearance", selection: $document.previewAppearance) {
                ForEach(PreviewAppearance.allCases) { appearance in
                    Text(appearance.displayName).tag(appearance)
                }
            }
            .pickerStyle(.segmented)

            Picker("Source", selection: $document.artboardSource) {
                ForEach(ArtboardSource.allCases) { source in
                    Text(source.displayName).tag(source)
                }
            }

            switch document.artboardSource {
            case .template:
                Picker("Template artwork", selection: $document.style) {
                    ForEach(BackgroundStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                StudioColorPicker("Accent color", hex: $document.accentHex)
            case .color:
                StudioColorPicker("Artboard color", hex: $document.artboardColorHex)
            case .image:
                backgroundImageControls
            case .desktop:
                LabeledContent("Desktop image") {
                    Button("Use Current", action: useDesktopImage)
                }
                if document.backgroundAssetPath != nil { backgroundSizingControl }
            case .web:
                LabeledInspectorControl("URL") {
                    DraftTextField(
                        title: "https://example.com",
                        value: $document.webBackgroundURL,
                        onCancel: clearSelection
                    )
                }
            }

            Toggle("Texture grain", isOn: $document.showGrain)
            Toggle("Install instruction", isOn: $document.showInstruction)
        }
    }

    @ViewBuilder
    private var backgroundImageControls: some View {
        LabeledContent("Image") {
            Button(document.backgroundAssetPath == nil ? "Choose…" : "Replace…", action: chooseBackgroundImage)
        }
        if document.backgroundAssetPath != nil { backgroundSizingControl }
    }

    private var backgroundSizingControl: some View {
        Picker("Image sizing", selection: $document.backgroundScaleMode) {
            ForEach(ImageScaleMode.allCases) { mode in
                Text(mode.displayName).tag(mode)
            }
        }
    }

    private var arrowInspector: some View {
        Group {
            InspectorSection("Install Arrow") {
                Picker("Style", selection: $document.arrowStyle) {
                    ForEach(ArrowStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                StudioColorPicker("Color", hex: $document.arrowColorHex)
                precisionField("Stroke", value: $document.arrowWidth, suffix: "pt")
            }

            InspectorSection("Position") {
                HStack(spacing: DesignerTokens.spacingM) {
                    precisionField("X", value: $document.arrowX, suffix: "pt")
                    precisionField("Y", value: $document.arrowY, suffix: "pt")
                }
            }

            InspectorSection("Dimensions") {
                HStack(spacing: DesignerTokens.spacingM) {
                    precisionField("W", value: $document.arrowCanvasWidth, suffix: "pt")
                    precisionField("H", value: $document.arrowCanvasHeight, suffix: "pt")
                }
                Text("The arrow remains directly draggable and is baked into the DMG background.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
    private func selectedItemInspector(index: Int) -> some View {
        let kind = document.items[index].kind

        InspectorSection("Position") {
            alignmentInspector
            HStack(spacing: DesignerTokens.spacingM) {
                precisionField("X", value: $document.items[index].x, suffix: "")
                precisionField("Y", value: $document.items[index].y, suffix: "")
            }
            precisionField("Rotation", value: $document.items[index].rotation, suffix: "°")
        }

        InspectorSection("Layout") {
            HStack(spacing: DesignerTokens.spacingM) {
                precisionField(
                    "W",
                    value: Binding(
                        get: { document.items[index].width > 0 ? document.items[index].width : document.iconSize },
                        set: { document.items[index].width = $0 }
                    ),
                    suffix: ""
                )
                precisionField(
                    "H",
                    value: Binding(
                        get: { document.items[index].height > 0 ? document.items[index].height : document.iconSize },
                        set: { document.items[index].height = $0 }
                    ),
                    suffix: ""
                )
            }
        }

        InspectorSection("Appearance") {
            HStack(spacing: DesignerTokens.spacingM) {
                precisionField(
                    "Opacity",
                    value: Binding(
                        get: { document.items[index].opacity * 100 },
                        set: { document.items[index].opacity = min(1, max(0, $0 / 100)) }
                    ),
                    suffix: "%"
                )
                precisionField("Radius", value: $document.items[index].cornerRadius, suffix: "pt")
            }
        }

        if kind == .text {
            InspectorSection("Content") {
                LabeledInspectorControl("Text") {
                    DraftTextField(
                        title: "Text",
                        value: $document.items[index].label,
                        axis: .vertical,
                        onCancel: clearSelection
                    )
                    .lineLimit(2...5)
                }
            }
            typographyInspector(index: index)
            InspectorSection("Fill") {
                colorPicker("Color", hex: $document.items[index].labelTextHex)
            }
        } else if kind == .symbol {
            InspectorSection("Symbol") {
                StudioSymbolPicker(
                    "SF Symbol",
                    symbolName: $document.items[index].symbolName
                )
            }
            InspectorSection("Fill") {
                colorPicker("Color", hex: $document.items[index].labelTextHex)
            }
        } else if kind == .shape {
            InspectorSection("Fill") {
                colorPicker("Color", hex: $document.items[index].labelBackdropHex)
            }
        } else if kind == .image {
            InspectorSection("Layer") {
                LabeledInspectorControl("Name") {
                    DraftTextField(
                        title: "Layer name",
                        value: $document.items[index].label,
                        onCancel: clearSelection
                    )
                }
                Picker("Image sizing", selection: $document.items[index].imageScaleMode) {
                    ForEach(ImageScaleMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }
            iconArtworkEditor(index: index)
        } else {
            InspectorSection("Label") {
                LabeledInspectorControl("Text") {
                    DraftTextField(
                        title: "Label",
                        value: itemLabelBinding(index: index),
                        onCancel: clearSelection
                    )
                }
                colorPicker("Text color", hex: $document.items[index].labelTextHex)
                Picker("Backdrop", selection: $document.items[index].labelBackdrop) {
                    ForEach(LabelBackdropStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                if document.items[index].labelBackdrop != .none {
                    colorPicker("Backdrop color", hex: $document.items[index].labelBackdropHex)
                }
            }
            if kind == .application {
                iconArtworkEditor(index: index)
            }
        }
    }

    private func itemLabelBinding(index: Int) -> Binding<String> {
        Binding(
            get: { document.items[index].label },
            set: { newValue in
                let previous = document.items[index].label
                document.items[index].label = newValue
                if document.items[index].kind == .application,
                   document.volumeName == previous || ["Your App", "Install", "Aurora App", "Studio App"].contains(document.volumeName) {
                    document.volumeName = newValue
                }
            }
        )
    }

    private func typographyInspector(index: Int) -> some View {
        InspectorSection("Typography") {
            Picker("Font family", selection: $document.items[index].fontFamily) {
                Text("System").tag("System")
                ForEach(NSFontManager.shared.availableFontFamilies, id: \.self) { family in
                    Text(family).tag(family)
                }
            }

            Picker("Weight", selection: $document.items[index].fontWeight) {
                ForEach(TextWeight.allCases) { weight in
                    Text(weight.displayName).tag(weight)
                }
            }
            precisionField("Size", value: $document.items[index].fontSize, suffix: "pt")

            HStack(spacing: DesignerTokens.spacingM) {
                precisionField("Line", value: $document.items[index].lineSpacing, suffix: "pt")
                precisionField("Tracking", value: $document.items[index].letterSpacing, suffix: "pt")
            }

            Picker("Alignment", selection: $document.items[index].textAlignment) {
                Image(systemName: "text.alignleft").tag(TextAlignmentOption.leading)
                Image(systemName: "text.aligncenter").tag(TextAlignmentOption.center)
                Image(systemName: "text.alignright").tag(TextAlignmentOption.trailing)
            }
            .pickerStyle(.segmented)
        }
    }

    private func colorPicker(_ label: String, hex: Binding<String>) -> some View {
        StudioColorPicker(label, hex: hex)
    }

    private func iconArtworkEditor(index: Int) -> some View {
        let item = document.items[index]
        return InspectorSection(item.kind == .image ? "Image" : "Icon") {
            HStack(spacing: DesignerTokens.spacingM) {
                Group {
                    if let image = resolvedIcons[item.id] {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                    } else {
                        Image(systemName: item.kind == .image ? "photo" : "app.fill")
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(.secondary)
                            .padding(8)
                    }
                }
                .frame(width: 48, height: 48)

                Text(item.customIconPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? (item.kind == .application ? "Application icon" : "No asset selected"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            LabeledContent("Asset") {
                HStack(spacing: DesignerTokens.spacingS) {
                    Button("Choose…") { chooseIconAsset(for: index) }
                    if item.kind == .application && item.customIconPath != nil {
                        Button("Use App Icon") { restoreApplicationIcon(for: index) }
                    }
                }
            }
        }
    }

    private var selectionCount: Int {
        document.selectedItemIDs.count + (selectedArtwork == .arrow ? 1 : 0)
    }

    private var selectedIndex: Int? {
        guard let id = document.selectedItemID else { return nil }
        return document.items.firstIndex { $0.id == id }
    }

    private func selectItem(_ id: UUID, extending: Bool) {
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
        NSApp.keyWindow?.makeFirstResponder(nil)
        document.selectedItemIDs.removeAll()
        selectedArtwork = nil
    }

    private func registerUndo(_ snapshot: DesignConfiguration, actionName: String) {
        guard let undoManager else { return }
        registerDocumentUndo(undoManager, document: document, snapshot: snapshot, actionName: actionName)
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
           let image = IconArtworkLoader.applicationIcon(at: URL(fileURLWithPath: sourcePath)) {
            resolvedIcons[item.id] = image
        } else {
            resolvedIcons[item.id] = nil
        }
    }

    private func useDesktopImage() {
        guard let screen = NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            statusMessage = "The current desktop image is unavailable."
            return
        }
        let snapshot = document.configuration
        Task { @MainActor in
            do {
                backgroundImage = try await IconArtworkLoader.assetIcon(at: url)
                document.backgroundAssetPath = url.path
                document.artboardSource = .desktop
                registerUndo(snapshot, actionName: "Use Desktop Image")
            } catch {
                statusMessage = "The desktop image could not be loaded: \(error.localizedDescription)"
            }
        }
    }

    private func chooseBackgroundImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["svg", "pdf", "png", "tiff", "tif", "jpg", "jpeg"]
            .compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose background artwork. It will be cropped to fill the Finder window."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let snapshot = document.configuration
        Task { @MainActor in
            do {
                backgroundImage = try await IconArtworkLoader.assetIcon(at: url)
                document.backgroundAssetPath = url.path
                document.artboardSource = .image
                registerUndo(snapshot, actionName: "Change Background")
            } catch {
                statusMessage = "The background could not be loaded: \(error.localizedDescription)"
            }
        }
    }

    private func chooseContentItem(_ kind: CanvasItemKind) {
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
            x: 150 + Double((document.items.count % 4) * 120),
            y: 280,
            sourcePath: url.path
        )
        if kind == .symlink { item.label = url.deletingPathExtension().lastPathComponent }
        document.items.append(item)
        document.selectedItemID = item.id
        selectedArtwork = nil
        resolvedIcons[item.id] = NSWorkspace.shared.icon(forFile: url.path)
        registerUndo(snapshot, actionName: "Add Item")
    }

    private func chooseArtworkImage() {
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
            x: 330,
            y: 120,
            customIconPath: url.path,
            width: 220,
            height: 120
        )
        document.items.append(item)
        document.selectedItemID = item.id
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
        if let path = document.backgroundAssetPath {
            Task { @MainActor in
                backgroundImage = try? await IconArtworkLoader.assetIcon(at: URL(fileURLWithPath: path))
            }
        }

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
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    selectedArtwork = .arrow
                    document.selectedItemIDs.removeAll()
                    if arrowDragOrigin == nil {
                        arrowDragOrigin = CGPoint(x: document.arrowX, y: document.arrowY)
                        dragSnapshot = document.configuration
                    }
                    guard let origin = arrowDragOrigin else { return }
                    let adjustedScale = max(scale, 0.01)
                    document.arrowX = min(640, max(20, origin.x + value.translation.width / adjustedScale))
                    document.arrowY = min(380, max(20, origin.y + value.translation.height / adjustedScale))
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
            DragGesture(minimumDistance: 1)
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
                        document.items[index].x = min(640, max(20, origin.x + value.translation.width / adjustedScale))
                        document.items[index].y = min(380, max(20, origin.y + value.translation.height / adjustedScale))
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

    private func addItem(_ kind: CanvasItemKind) {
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
        }

        var item = CanvasItem(
            kind: kind,
            label: label,
            x: kind.isArtwork ? 330 : 130 + Double((count % 4) * 130),
            y: kind.isArtwork ? 110 : 280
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
        document.items.append(item)
        selectedArtwork = nil
        document.selectedItemID = item.id
        registerUndo(snapshot, actionName: "Add Item")
    }

    private func duplicate(_ item: CanvasItem) {
        let snapshot = document.configuration
        var copy = item
        copy.id = UUID()
        copy.x += 24
        copy.y += 24
        copy.label += " Copy"
        document.items.append(copy)
        if let image = resolvedIcons[item.id] { resolvedIcons[copy.id] = image }
        selectedArtwork = nil
        document.selectedItemID = copy.id
        registerUndo(snapshot, actionName: "Duplicate Item")
    }

    private func delete(_ item: CanvasItem) {
        let snapshot = document.configuration
        document.items.removeAll { $0.id == item.id }
        resolvedIcons[item.id] = nil
        document.selectedItemIDs.remove(item.id)
        if document.selectedItemIDs.isEmpty, let first = document.items.first?.id { document.selectedItemIDs = [first] }
        registerUndo(snapshot, actionName: "Delete Item")
    }

    private func deleteSelected() {
        guard !document.selectedItemIDs.isEmpty else { return }
        let snapshot = document.configuration
        let ids = document.selectedItemIDs
        document.items.removeAll { ids.contains($0.id) }
        for id in ids { resolvedIcons[id] = nil }
        document.selectedItemIDs.removeAll()
        registerUndo(snapshot, actionName: ids.count == 1 ? "Delete Item" : "Delete Items")
    }

    private func saveDesign() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(document.name.replacingOccurrences(of: " ", with: "-" )).dmgdesign.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(document.configuration).write(to: url, options: .atomic)
            statusMessage = "Saved \(url.lastPathComponent)."
        } catch {
            statusMessage = "The design could not be saved: \(error.localizedDescription)"
        }
    }
}

@MainActor
private func registerDocumentUndo(
    _ undoManager: UndoManager,
    document: DesignDocument,
    snapshot: DesignConfiguration,
    actionName: String
) {
    undoManager.registerUndo(withTarget: document) { target in
        let inverse = target.configuration
        target.restore(snapshot)
        registerDocumentUndo(undoManager, document: target, snapshot: inverse, actionName: actionName)
    }
    undoManager.setActionName(actionName)
}

private struct BuildReadinessSheet: View {
    private enum SignatureState: Equatable {
        case notChecked
        case signed
        case unsigned
    }

    @Bindable var document: DesignDocument
    let onAppAttached: (UUID, NSImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedAppURL: URL?
    @State private var signatureState: SignatureState = .notChecked
    @State private var confirmUnsigned = false

    private var canUseApp: Bool {
        selectedAppURL != nil && (signatureState == .signed || (signatureState == .unsigned && confirmUnsigned))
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
                    Text("Choose the app bundle that will appear in \(document.volumeName).dmg.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                readinessRow("Design rendered", detail: "660 × 400 pt · Retina 2×", complete: true)
                Divider()
                readinessRow("Finder layout", detail: "\(document.items.count) items positioned", complete: true)
                Divider()
                applicationStatusRow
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
                selectedAppURL?.lastPathComponent ?? "Application",
                detail: "Signature verified",
                complete: true
            )
        case .unsigned:
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedAppURL?.lastPathComponent ?? "Application")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Unsigned — confirmation required")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(13)
        }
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
        signatureState = verifySignature(at: url) ? .signed : .unsigned
        confirmUnsigned = false
    }

    private func verifySignature(at url: URL) -> Bool {
        let verification = Process()
        verification.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        verification.arguments = ["--verify", "--deep", "--strict", url.path]
        verification.standardOutput = FileHandle.nullDevice
        verification.standardError = FileHandle.nullDevice

        do {
            try verification.run()
            verification.waitUntilExit()
            guard verification.terminationStatus == 0 else { return false }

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

            // An ad-hoc signature satisfies codesign verification but does not establish a
            // distributable identity, so treat it like an unsigned app for this confirmation.
            return details.terminationStatus == 0
                && !output.contains("Signature=adhoc")
                && output.contains("Authority=")
        } catch {
            return false
        }
    }

    private func attachSelectedApp() {
        guard let url = selectedAppURL else { return }
        document.sourceAppPath = url.path
        document.sourceAppIsSigned = signatureState == .signed
        document.allowUnsignedApp = signatureState == .unsigned && confirmUnsigned

        let appName = url.deletingPathExtension().lastPathComponent
        if let index = document.items.firstIndex(where: { $0.kind == .application }) {
            document.items[index].label = appName
            document.items[index].sourcePath = url.path
            document.items[index].customIconPath = nil
            if let icon = IconArtworkLoader.applicationIcon(at: url) {
                onAppAttached(document.items[index].id, icon)
            }
        }
        if ["Your App", "Install", "Aurora App", "Studio App"].contains(document.volumeName) {
            document.volumeName = appName
        }
    }

    private func restoreSelection() {
        guard let path = document.sourceAppPath else { return }
        selectedAppURL = URL(fileURLWithPath: path)
        signatureState = document.sourceAppIsSigned == true ? .signed : .unsigned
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
