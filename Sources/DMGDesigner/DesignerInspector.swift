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
    let backgroundResolver: FinderBackgroundResolver
    let onChooseImage: () -> PaintAssetReference?
    let onChooseIcon: (UUID) -> Void
    let onRestoreIcon: (UUID) -> Void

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
                VStack(spacing: DesignerTokens.spacingL) {
                    if selection.isFinderBackgroundSelected {
                        finderBackgroundInspector
                    } else if selectionCount > 1 {
                        InspectorSection("\(selectionCount) Selected Items") {
                            alignmentInspector
                        }
                    } else if let selectedID = document.selectedItemID {
                        selectedItemInspector(id: selectedID)
                    }
                }
                .frame(width: max(0, width - DesignerTokens.inspectorPadding * 2))
                .padding(DesignerTokens.inspectorPadding)
            }
            .environment(\.inspectorSectionPresentation, .card)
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
            InspectorSection("Window Content") {
                HStack(spacing: DesignerTokens.spacingM) {
                    precisionField(
                        "W",
                        value: mutations.binding(\.canvasWidth, actionName: "Change Finder Width"),
                        suffix: "px"
                    )
                    precisionField(
                        "H",
                        value: mutations.binding(\.canvasHeight, actionName: "Change Finder Height"),
                        suffix: "px"
                    )
                }
            }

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

            InspectorSection("Finder Background") {
                Picker(
                    "Appearance",
                    selection: mutations.binding(\.finderPreviewAppearance, actionName: "Change Finder Appearance")
                ) {
                    ForEach(PreviewAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
                Toggle(
                    "Install instruction",
                    isOn: mutations.binding(\.showInstruction, actionName: "Toggle Install Instruction")
                )
                .toggleStyle(.switch)
            }

            FillInspector(
                stack: mutations.binding(\.finderBackgroundFills, actionName: "Edit Finder Background Fill"),
                capabilities: PaintOwner.finderBackground.capabilities.fill,
                onChooseImage: onChooseImage
            )
        }
    }

    // MARK: - Alignment and distribution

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
                        onCancel: selection.clear
                    )
                    .lineLimit(2...5)
                    .accessibilityLabel("Text content")
                }
            }
            typographyInspector(item: item)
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
            InspectorSection("Label") {
                LabeledInspectorControl("Text") {
                    DraftTextField(
                        title: "",
                        value: itemLabelBinding(id: id),
                        onCancel: selection.clear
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
                    StudioColorPicker("Backdrop color", hex: item.labelBackdropHex)
                }
            }
            if kind == .application {
                iconArtworkEditor(item: item.wrappedValue)
            }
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
            StudioColorPicker(label, hex: labelColorBinding(for: id))
        }
    }

    private func iconArtworkEditor(item: CanvasItem) -> some View {
        let displayedIcon = resolvedIcons[item.id] ?? applicationIcon()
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
                    onChooseIcon(item.id)
                }
                .buttonStyle(.bordered)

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
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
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
                selection.activeTool = .select
                mutations.perform("Edit Fill") {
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
                mutations.perform("Edit Stroke") {
                    document.items[index].stroke = stroke
                }
            }
        )
    }

    private func itemLabelBinding(id: UUID) -> Binding<String> {
        Binding(
            get: { document.items.first(where: { $0.id == id })?.label ?? "" },
            set: { newValue in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].label != newValue else { return }
                mutations.perform("Rename Layer") {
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

    private func automaticLabelColorBinding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { document.items.first(where: { $0.id == id })?.labelTextColorIsAutomatic ?? true },
            set: { automatic in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].labelTextColorIsAutomatic != automatic else { return }
                mutations.perform("Change Label Contrast") {
                    if !automatic && document.items[index].labelTextColorIsAutomatic {
                        document.items[index].labelTextHex = backgroundResolver.automaticLabelHex(for: document.items[index])
                    }
                    document.items[index].labelTextColorIsAutomatic = automatic
                }
            }
        )
    }

    private func labelColorBinding(for id: UUID) -> Binding<String> {
        Binding(
            get: { document.items.first(where: { $0.id == id })?.labelTextHex ?? AccessibleContrast.darkForegroundHex },
            set: { newValue in
                guard let index = document.items.firstIndex(where: { $0.id == id }),
                      document.items[index].labelTextHex != newValue || document.items[index].labelTextColorIsAutomatic else { return }
                mutations.perform("Change Label Color") {
                    document.items[index].labelTextHex = newValue
                    document.items[index].labelTextColorIsAutomatic = false
                }
            }
        )
    }
}
