import AppKit
import SwiftUI

/// The right-hand selection inspector. It routes between the Finder Background, multi-selection and
/// single-item inspectors and owns every inspector-specific binding. All document changes go through
/// the shared `DocumentMutationCoordinator`, so undo action names stay consistent with the rest of
/// the editor.
struct DesignerInspector: View {
    private enum AlignmentAction {
        case left, horizontalCenter, right
        case top, verticalCenter, bottom
        case distributeHorizontally, distributeVertically
    }

    @Bindable var document: DesignDocument
    let width: CGFloat
    let selection: EditorSelectionState
    let mutations: DocumentMutationCoordinator
    /// Icons already resolved for canvas items, keyed by item ID.
    let resolvedIcons: [UUID: NSImage]
    /// Evaluated lazily so the bundle is only read when the Icon card is visible.
    let applicationIcon: () -> NSImage?
    let applicationHasReadableIcon: () -> Bool
    let onChooseImage: () -> PaintAssetReference?
    let onChooseIcon: (UUID) -> Void
    let onRestoreIcon: (UUID) -> Void
    /// Applies a file dropped on the Application Icon well.
    let onDropIcon: (UUID, URL) -> Void
    let reportStatus: (String) -> Void

    @ViewBuilder
    var body: some View {
        if document.selectedLayerIDs.isEmpty {
            ContentUnavailableView(
                "No Selection",
                systemImage: "cursorarrow",
                description: Text("Select an item on the canvas or in Layers.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.bar)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    if selection.isFinderBackgroundSelected {
                        finderBackgroundInspector
                    } else if selectionCount > 1 {
                        multipleSelectionInspector
                    } else if let selectedID = document.selectedItemID {
                        selectedItemInspector(id: selectedID)
                    }
                }
                .frame(width: max(0, width - DesignerTokens.inspectorPadding * 2))
                .padding(DesignerTokens.inspectorPadding)
            }
            .environment(\.inspectorSectionPresentation, .rightSidebar)
            .controlSize(.regular)
            .background(.bar)
        }
    }

    private var selectionCount: Int {
        selection.selectionCount
    }

    // MARK: - Finder Background

    private var finderBackgroundInspector: some View {
        Group {
            InspectorSection("Layout") {
                InspectorCaptionedField("Dimensions") {
                    InspectorPairedFieldRow {
                        InspectorCompactNumericField(
                            accessibilityLabel: "Finder width",
                            value: mutations.binding(\.canvasWidth, actionName: "Change Finder Width"),
                            accessory: .marker("W", tone: .muted),
                            suffix: "px",
                            onCancel: selection.clear
                        )
                    } second: {
                        InspectorCompactNumericField(
                            accessibilityLabel: "Finder height",
                            value: mutations.binding(\.canvasHeight, actionName: "Change Finder Height"),
                            accessory: .marker("H", tone: .muted),
                            suffix: "px",
                            onCancel: selection.clear
                        )
                    }
                }
            }

            InspectorSectionSeparator()

            AppearanceInspector(
                isVisible: mutations.binding(\.finderBackgroundVisible, actionName: "Toggle Finder Background")
            ) {
                precisionField(
                    "Opacity",
                    value: Binding(
                        get: { document.finderBackgroundOpacity * 100 },
                        set: { value in
                            let normalized = min(1, max(0, value / 100))
                            guard document.finderBackgroundOpacity != normalized else { return }
                            mutations.perform("Change Finder Background Opacity") {
                                document.finderBackgroundOpacity = normalized
                            }
                        }
                    ),
                    suffix: "%"
                )
            }

            InspectorSectionSeparator()

            InspectorSection("Finder Background") {
                LabeledInspectorControl("Appearance") {
                    Picker(
                        "",
                        selection: mutations.binding(\.finderPreviewAppearance, actionName: "Change Finder Appearance")
                    ) {
                        ForEach(PreviewAppearance.allCases) { appearance in
                            Text(appearance.displayName).tag(appearance)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
                InspectorSwitch(
                    title: "Install instruction",
                    isOn: mutations.binding(\.showInstruction, actionName: "Toggle Install Instruction")
                )
            }

            InspectorSectionSeparator()

            FillInspector(
                stack: mutations.binding(\.finderBackgroundFills, actionName: "Edit Finder Background Fill"),
                capabilities: PaintOwner.finderBackground.capabilities.fill,
                onChooseImage: onChooseImage
            )
        }
    }

    // MARK: - Alignment and distribution

    /// Alignment as two three-button clusters under one caption, the way Figma lays it out. With a
    /// single selection the buttons align to the artboard, and there is nothing to distribute, so
    /// the distribution control is not shown at all; with several it sits behind one trailing
    /// button instead of taking a labelled row of its own.
    private var alignmentInspector: some View {
        VStack(alignment: .leading, spacing: DesignerTokens.fieldCaptionSpacing) {
            InspectorFieldCaption("Alignment")
            alignmentControls
        }
    }

    private var alignmentControls: some View {
        let toArtboard = selectionCount == 1
        func help(_ edge: String) -> String { toArtboard ? "Align \(edge) to artboard" : "Align \(edge)" }
        return HStack(spacing: DesignerTokens.spacingS) {
            InspectorButtonCluster {
                alignmentButton("align.horizontal.left", help: help("left"), action: .left)
                alignmentButton("align.horizontal.center", help: help("horizontal centers"), action: .horizontalCenter)
                alignmentButton("align.horizontal.right", help: help("right"), action: .right)
            }
            InspectorButtonCluster {
                alignmentButton("align.vertical.top", help: help("top"), action: .top)
                alignmentButton("align.vertical.center", help: help("vertical centers"), action: .verticalCenter)
                alignmentButton("align.vertical.bottom", help: help("bottom"), action: .bottom)
            }
            Spacer(minLength: 0)
            if selectionCount > 1 {
                distributionMenu
            }
        }
    }

    private var distributionMenu: some View {
        Menu {
            Button("Distribute Horizontal Spacing", systemImage: "distribute.horizontal.center") {
                alignSelection(.distributeHorizontally)
            }
            Button("Distribute Vertical Spacing", systemImage: "distribute.vertical.center") {
                alignSelection(.distributeVertically)
            }
        } label: {
            Image(systemName: "distribute.vertical.center")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: DesignerTokens.controlHeight, height: DesignerTokens.controlHeight)
        .disabled(selectionCount < 3)
        .help(selectionCount < 3 ? "Select three or more items to distribute" : "Distribute")
        .accessibilityLabel("Distribute")
    }

    private func alignmentButton(_ systemImage: String, help: String, action: AlignmentAction) -> some View {
        InspectorClusterButton(systemImage: systemImage, help: help) { alignSelection(action) }
    }

    // MARK: - Multiple selection

    private var selectedItemIndices: [Int] {
        document.items.indices.filter { document.selectedItemIDs.contains(document.items[$0].id) }
    }

    private func selectedValues(_ value: (CanvasItem) -> Double) -> [Double] {
        selectedItemIndices.map { value(document.items[$0]) }
    }

    /// Sets one property on every selected item as a single undoable change.
    private func setOnSelection(_ actionName: String, _ apply: @escaping (inout CanvasItem) -> Void) {
        let indices = selectedItemIndices
        mutations.perform(actionName) {
            for index in indices { apply(&document.items[index]) }
        }
    }

    private var multipleSelectionInspector: some View {
        InspectorSection("\(selectionCount) Selected") {
            alignmentInspector
            VStack(alignment: .leading, spacing: DesignerTokens.fieldCaptionSpacing) {
                InspectorFieldCaption("Position")
                HStack(spacing: DesignerTokens.spacingM) {
                    MixedPrecisionField(label: "X", values: selectedValues(\.x)) { value in
                        setOnSelection("Move Items") { $0.x = value }
                    }
                    MixedPrecisionField(label: "Y", values: selectedValues(\.y)) { value in
                        setOnSelection("Move Items") { $0.y = value }
                    }
                }
            }
            InspectorCaptionedField("Dimensions") {
                HStack(spacing: DesignerTokens.inspectorPairSpacing) {
                    let iconSize = document.iconSize
                    MixedPrecisionField(label: "W", values: selectedValues { $0.width > 0 ? $0.width : iconSize }) { value in
                        setOnSelection("Resize Items") { $0.width = value }
                    }
                    MixedPrecisionField(label: "H", values: selectedValues { $0.height > 0 ? $0.height : iconSize }) { value in
                        setOnSelection("Resize Items") { $0.height = value }
                    }
                }
            }
        }
    }

    private func alignSelection(_ action: AlignmentAction) {
        struct Element {
            let index: Int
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
        guard !elements.isEmpty else { return }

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

        mutations.perform("Align Items") {
            for element in elements {
                document.items[element.index].x = element.x
                document.items[element.index].y = element.y
            }
        }
    }

    // MARK: - Selected item

    @ViewBuilder
    private func selectedItemInspector(id: UUID) -> some View {
        let item = mutations.itemBinding(id: id)
        let kind = item.wrappedValue.kind

        InspectorSection("Position") {
            alignmentControls
            InspectorCaptionedField("Position") {
                InspectorPairedFieldRow {
                    InspectorCompactNumericField(
                        accessibilityLabel: "X position",
                        value: item.x,
                        accessory: .marker("X", tone: .primary),
                        onCancel: selection.clear
                    )
                } second: {
                    InspectorCompactNumericField(
                        accessibilityLabel: "Y position",
                        value: item.y,
                        accessory: .marker("Y", tone: .primary),
                        onCancel: selection.clear
                    )
                }
            }
            InspectorCaptionedField("Rotation") {
                InspectorCompactNumericField(
                    accessibilityLabel: "Rotation",
                    value: item.rotation,
                    accessory: .systemImage("angle"),
                    suffix: "°",
                    valueAlignment: .trailing,
                    onCancel: selection.clear
                )
            }
            .frame(width: DesignerTokens.inspectorCompactFieldWidth)
        }

        InspectorSectionSeparator()

        InspectorSection("Layout") {
            InspectorCaptionedField("Dimensions") {
                InspectorPairedFieldRow {
                    InspectorCompactNumericField(
                        accessibilityLabel: "Width",
                        value: itemDimensionBinding(id: id, dimension: .width),
                        accessory: .marker("W", tone: .muted),
                        onCancel: selection.clear
                    )
                } second: {
                    InspectorCompactNumericField(
                        accessibilityLabel: "Height",
                        value: itemDimensionBinding(id: id, dimension: .height),
                        accessory: .marker("H", tone: .muted),
                        onCancel: selection.clear
                    )
                } action: {
                    InspectorActionButton(
                        systemImage: "aspectratio",
                        help: item.wrappedValue.isAspectRatioLocked ? "Unlock aspect ratio" : "Lock aspect ratio",
                        isSelected: item.wrappedValue.isAspectRatioLocked
                    ) {
                        toggleAspectRatioLock(id: id)
                    }
                }
            }
        }

        InspectorSectionSeparator()

        AppearanceInspector(isVisible: item.isVisible, blendMode: item.blendMode) {
            InspectorPairedFieldRow {
                InspectorCaptionedField("Opacity") {
                    InspectorCompactNumericField(
                        accessibilityLabel: "Opacity",
                        value: Binding(
                            get: { item.wrappedValue.opacity * 100 },
                            set: { item.opacity.wrappedValue = min(1, max(0, $0 / 100)) }
                        ),
                        accessory: .systemImage("checkerboard.rectangle"),
                        suffix: "%",
                        onCancel: selection.clear
                    )
                }
            } second: {
                if kind != .text {
                    InspectorCaptionedField("Corner radius") {
                        InspectorCompactNumericField(
                            accessibilityLabel: "Corner radius",
                            value: item.cornerRadius,
                            accessory: .systemImage("square.dashed"),
                            suffix: "px",
                            onCancel: selection.clear
                        )
                    }
                } else {
                    Color.clear.frame(height: DesignerTokens.controlHeight)
                }
            }
        }

        InspectorSectionSeparator()

        if kind == .text {
            typographyInspector(item: item)
            InspectorSectionSeparator()
            FillInspector(
                stack: itemFillsBinding(id: id),
                capabilities: PaintOwner.text.capabilities.fill,
                onChooseImage: onChooseImage
            )
        } else if kind == .symbol {
            InspectorSection("Symbol") {
                StudioSymbolPicker(
                    "SF Symbol",
                    symbolName: item.symbolName
                )
            }
            InspectorSectionSeparator()
            FillInspector(
                stack: itemFillsBinding(id: id),
                capabilities: PaintOwner.symbol.capabilities.fill,
                onChooseImage: onChooseImage
            )
        } else if kind == .shape {
            FillInspector(
                stack: itemFillsBinding(id: id),
                capabilities: PaintOwner.closedShape.capabilities.fill,
                onChooseImage: onChooseImage
            )
            if let geometry = item.wrappedValue.geometry {
                InspectorSectionSeparator()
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
                onChooseImage: onChooseImage
            )
        } else {
            // Finder draws these items' icons and dark labels; the fill paints a plate behind the label.
            if kind == .application {
                iconArtworkEditor(item: item.wrappedValue)
                InspectorSectionSeparator()
            }
            FillInspector(
                title: "Label Plate",
                stack: itemFillsBinding(id: id),
                capabilities: PaintOwner.finderManagedItem.capabilities.fill,
                onChooseImage: onChooseImage
            )
        }
    }

    private enum ItemDimension { case width, height }

    private func effectiveDimensions(for item: CanvasItem) -> (width: Double, height: Double) {
        (
            item.width > 0 ? item.width : document.iconSize,
            item.height > 0 ? item.height : document.iconSize
        )
    }

    private func itemDimensionBinding(id: UUID, dimension: ItemDimension) -> Binding<Double> {
        Binding(
            get: {
                guard let item = document.items.first(where: { $0.id == id }) else { return 0 }
                let size = effectiveDimensions(for: item)
                return dimension == .width ? size.width : size.height
            },
            set: { newValue in
                guard newValue.isFinite, newValue > 0,
                      let index = document.items.firstIndex(where: { $0.id == id }) else { return }
                let current = effectiveDimensions(for: document.items[index])
                let locked = document.items[index].isAspectRatioLocked
                let ratio = current.height > 0 ? current.width / current.height : 1
                mutations.perform("Resize Item") {
                    switch dimension {
                    case .width:
                        document.items[index].width = newValue
                        if locked { document.items[index].height = newValue / ratio }
                    case .height:
                        document.items[index].height = newValue
                        if locked { document.items[index].width = newValue * ratio }
                    }
                }
            }
        )
    }

    private func toggleAspectRatioLock(id: UUID) {
        guard let index = document.items.firstIndex(where: { $0.id == id }) else { return }
        mutations.perform(document.items[index].isAspectRatioLocked ? "Unlock Aspect Ratio" : "Lock Aspect Ratio") {
            if !document.items[index].isAspectRatioLocked {
                let size = effectiveDimensions(for: document.items[index])
                document.items[index].width = size.width
                document.items[index].height = size.height
            }
            document.items[index].isAspectRatioLocked.toggle()
        }
    }

    private func precisionField(_ label: String, value: Binding<Double>, suffix: String) -> some View {
        PrecisionField(label: label, value: value, suffix: suffix, onCancel: selection.clear)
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

    private func iconArtworkEditor(item: CanvasItem) -> some View {
        let displayedIcon = resolvedIcons[item.id] ?? applicationIcon()
        let customFilename = item.customIconPath.map { URL(fileURLWithPath: $0).lastPathComponent }

        return InspectorSection("Application Icon") {
            IconDropZone(
                icon: displayedIcon,
                customFilename: customFilename,
                hasApplication: document.sourceAppPath != nil,
                onChoose: { onChooseIcon(item.id) },
                onDrop: { url in onDropIcon(item.id, url) },
                reportStatus: reportStatus
            )

            // Choosing and replacing are the drop zone itself; the only separate action left is
            // undoing a custom icon.
            if customFilename != nil {
                let canRestore = applicationHasReadableIcon()
                Button("Use App Icon") {
                    onRestoreIcon(item.id)
                }
                .buttonStyle(.borderless)
                .disabled(!canRestore)
                .help(
                    document.sourceAppPath == nil
                        ? "Choose an application bundle first."
                        : (!canRestore
                            ? "The selected application has no readable icon."
                            : "Restore the selected application bundle’s icon.")
                )
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    // MARK: - Undo-aware item bindings

    private func itemFillsBinding(id: UUID) -> Binding<PaintStack> {
        Binding(
            get: {
                guard let item = document.items.first(where: { $0.id == id }) else { return .empty }
                return item.fills ?? item.defaultFills ?? .empty
            },
            set: { fills in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].fills != fills else { return }
                selection.activate(.select)
                mutations.perform("Edit Fill") {
                    document.items[index].fills = fills
                }
            }
        )
    }

    private func itemStrokeBinding(id: UUID) -> Binding<StrokeSettings> {
        Binding(
            get: {
                guard let item = document.items.first(where: { $0.id == id }) else {
                    return CanvasItem.defaultStroke(for: id)
                }
                return item.stroke ?? item.defaultStroke
            },
            set: { stroke in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].stroke != stroke else { return }
                mutations.perform("Edit Stroke") {
                    document.items[index].stroke = stroke
                }
            }
        )
    }
}
