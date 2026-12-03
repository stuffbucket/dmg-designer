import AppKit
import SwiftUI

/// Figma-style ordered paint rows. The model stores back-to-front; this view presents the top paint
/// first and edits the same stack used by preview, screenshots, and export.
struct FillInspector: View {
    var title = "Fill"
    @Binding var stack: PaintStack
    let capabilities: PaintRoleCapabilities
    var onChooseImage: (() -> PaintAssetReference?)? = nil
    var isEmbedded = false
    var rowBackground: Color = .clear

    @State private var editedPaintID: UUID?
    @State private var dropTargetPaintID: UUID?
    @State private var rowHeights: [UUID: CGFloat] = [:]
    @State private var dragScope = UUID()

    @ViewBuilder
    var body: some View {
        if isEmbedded {
            content
        } else {
            content.inspectorSectionSurface()
        }
    }

    private var sources: [PaintSourceDescriptor] {
        PaintSourceCatalog.sources(for: capabilities)
    }

    private var content: some View {
        VStack(spacing: DesignerTokens.spacingS) {
            HStack {
                InspectorSectionTitle(title)
                Spacer()
                Menu {
                    PaintSourceMenuItems(sources: sources, selected: nil, onSelect: addPaint)
                } label: {
                    Image(systemName: "plus")
                        .frame(width: DesignerTokens.controlHeight, height: DesignerTokens.controlHeight)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Add \(title.lowercased())")
            }

            if !capabilities.hasRequiredBase(in: stack), let required = capabilities.requiredBaseKind {
                HStack(alignment: .firstTextBaseline, spacing: DesignerTokens.spacingS) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("A \(required.descriptor.displayName.lowercased()) must be the bottom fill.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Repair", action: repairRequiredBase)
                        .buttonStyle(.borderless)
                }
            }

            if stack.paints.isEmpty {
                Text("No fills")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(stack.topFirst) { paint in
                    PaintInspectorRow(
                        paint: paintBinding(id: paint.id),
                        onEdit: { editedPaintID = paint.id },
                        onRemove: { removePaint(id: paint.id) },
                        onMoveUp: { movePaint(id: paint.id, by: 1) },
                        onMoveDown: { movePaint(id: paint.id, by: -1) },
                        canRemove: canRemove(id: paint.id),
                        canMoveUp: canMove(id: paint.id, by: 1),
                        canMoveDown: canMove(id: paint.id, by: -1),
                        rowBackground: rowBackground
                    )
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: PaintRowHeightPreferenceKey.self,
                                value: [paint.id: proxy.size.height]
                            )
                        }
                    }
                    .contentShape(Rectangle())
                    .draggable(dragPayload(for: paint.id)) {
                        HStack(spacing: 8) {
                            PaintSwatch(paint: paint, size: DesignerTokens.controlHeight)
                            Text(paint.displayName)
                                .lineLimit(1)
                        }
                        .padding(8)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .dropDestination(for: String.self) { payloads, location in
                        guard let payload = payloads.first,
                              let draggedID = draggedPaintID(from: payload),
                              draggedID != paint.id else { return false }
                        let midpoint = (rowHeights[paint.id] ?? DesignerTokens.controlHeight) / 2
                        let moved = movePaint(
                            draggedID,
                            relativeTo: paint.id,
                            placeAfter: location.y > midpoint
                        )
                        dropTargetPaintID = nil
                        return moved
                    } isTargeted: { targeted in
                        dropTargetPaintID = targeted ? paint.id : (dropTargetPaintID == paint.id ? nil : dropTargetPaintID)
                    }
                    .overlay {
                        if dropTargetPaintID == paint.id {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Color.accentColor, lineWidth: 2)
                                .allowsHitTesting(false)
                        }
                    }
                    .popover(isPresented: editPresentation(id: paint.id), arrowEdge: .trailing) {
                        PaintEditor(
                            paint: paintBinding(id: paint.id),
                            capabilities: capabilities,
                            canChangeSource: !capabilities.isRequiredBasePaint(paint.id, in: stack),
                            onChooseImage: onChooseImage
                        )
                        .frame(width: 360)
                    }
                }
                .onPreferenceChange(PaintRowHeightPreferenceKey.self, perform: updateRowHeights)
            }
        }
        .onChange(of: stack.paints.map(\.id)) { _, ids in
            if let editedPaintID, !ids.contains(editedPaintID) {
                self.editedPaintID = nil
            }
        }
    }

    private func updateRowHeights(_ heights: [UUID: CGFloat]) {
        let changed = heights.count != rowHeights.count || heights.contains { entry in
            guard let existing = rowHeights[entry.key] else { return true }
            return abs(existing - entry.value) > 0.5
        }
        guard changed else { return }
        rowHeights = heights
    }

    private func dragPayload(for id: UUID) -> String {
        "dmgstudio-paint:\(dragScope.uuidString):\(id.uuidString)"
    }

    private func draggedPaintID(from payload: String) -> UUID? {
        let components = payload.split(separator: ":", omittingEmptySubsequences: false)
        guard components.count == 3,
              components[0] == "dmgstudio-paint",
              components[1] == dragScope.uuidString else { return nil }
        return UUID(uuidString: String(components[2]))
    }

    @discardableResult
    private func movePaint(_ draggedID: UUID, relativeTo targetID: UUID, placeAfter: Bool) -> Bool {
        let ordered = stack.topFirst
        guard let source = ordered.firstIndex(where: { $0.id == draggedID }),
              let target = ordered.firstIndex(where: { $0.id == targetID }) else { return false }
        let destination = target + (placeAfter ? 1 : 0)
        var candidate = stack
        guard capabilities.mutateStack(&candidate, {
            $0.move(fromTopFirstOffsets: IndexSet(integer: source), toTopFirstOffset: destination)
        }), candidate != stack else { return false }
        stack = candidate
        return true
    }

    private func movePaint(id: UUID, by steps: Int) {
        _ = capabilities.mutateStack(&stack) { $0.move(id: id, by: steps) }
    }

    private func canMove(id: UUID, by steps: Int) -> Bool {
        var candidate = stack
        guard capabilities.mutateStack(&candidate, { $0.move(id: id, by: steps) }) else { return false }
        return candidate != stack
    }

    private func canRemove(id: UUID) -> Bool {
        var candidate = stack
        return capabilities.mutateStack(&candidate) { _ = $0.remove(id: id) }
    }

    private func removePaint(id: UUID) {
        if editedPaintID == id { editedPaintID = nil }
        _ = capabilities.mutateStack(&stack) { _ = $0.remove(id: id) }
    }

    private func paintBinding(id: UUID) -> Binding<Paint> {
        Binding(
            get: { stack[id: id] ?? .solid(hex: "D9D9D9", id: id) },
            set: { replacement in
                _ = capabilities.mutateStack(&stack) { candidate in
                    guard let index = candidate.index(of: id) else { return }
                    candidate.paints[index] = replacement
                }
            }
        )
    }

    private func editPresentation(id: UUID) -> Binding<Bool> {
        Binding(
            get: { editedPaintID == id && stack[id: id] != nil },
            set: { if !$0, editedPaintID == id { editedPaintID = nil } }
        )
    }

    private func addPaint(_ source: PaintSource) {
        let asset = source == .image ? onChooseImage?() : nil
        guard let paint = PaintSourceCatalog.makePaint(
            source: source,
            for: capabilities,
            imageAsset: asset
        ) else { return }
        appendPaint(paint)
    }

    private func appendPaint(_ paint: Paint) {
        if !capabilities.hasRequiredBase(in: stack), paint.content.kind == capabilities.requiredBaseKind {
            stack.paints.insert(paint, at: 0)
        } else {
            guard capabilities.mutateStack(&stack, { $0.addOnTop(paint) }) else { return }
        }
        editedPaintID = paint.id
    }

    private func repairRequiredBase() {
        guard let required = capabilities.requiredBaseKind else { return }
        if let index = stack.paints.firstIndex(where: { $0.content.kind == required }) {
            let paint = stack.paints.remove(at: index)
            stack.paints.insert(paint, at: 0)
            return
        }
        guard required == .image,
              let asset = onChooseImage?(),
              let paint = PaintSourceCatalog.makePaint(
                source: .image,
                for: capabilities,
                imageAsset: asset
              ) else { return }
        stack.paints.insert(paint, at: 0)
        editedPaintID = paint.id
    }
}

private struct PaintRowHeightPreferenceKey: PreferenceKey {
    static let defaultValue: [UUID: CGFloat] = [:]

    static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct PaintSourceMenuItems: View {
    let sources: [PaintSourceDescriptor]
    let selected: PaintSource?
    let onSelect: (PaintSource) -> Void

    var body: some View {
        ForEach(PaintSourceGroup.allCases, id: \.self) { group in
            let grouped = sources.filter { $0.group == group }
            if !grouped.isEmpty {
                Section(group.displayName) {
                    ForEach(grouped) { descriptor in
                        Button {
                            onSelect(descriptor.source)
                        } label: {
                            Label(descriptor.displayName, systemImage: selected == descriptor.source ? "checkmark" : descriptor.systemImage)
                        }
                    }
                }
            }
        }
    }
}

private struct PaintInspectorRow: View {
    @Binding var paint: Paint
    let onEdit: () -> Void
    let onRemove: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let canRemove: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let rowBackground: Color

    @FocusState private var opacityFocused: Bool

    var body: some View {
        HStack(spacing: DesignerTokens.spacingXS) {
            InspectorField(isFocused: opacityFocused) {
                InspectorFieldSegment(action: onEdit) {
                    PaintSwatch(paint: paint)
                    Text(paint.displayName)
                        .lineLimit(1)
                }
                .padding(.leading, DesignerTokens.spacingXS)
                .help("Edit \(paint.displayName)")
                .accessibilityLabel("Edit \(paint.displayName)")

                InspectorFieldSeparator()

                InspectorFieldValueSegment(focus: $opacityFocused, unit: "%") {
                    TextField(
                        "",
                        value: Binding(
                            get: { paint.opacity * 100 },
                            set: { paint.opacity = min(1, max(0, $0 / 100)) }
                        ),
                        format: .number.precision(.fractionLength(0...1))
                    )
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .frame(width: DesignerTokens.numericFieldWidth)
                    .accessibilityLabel("Paint opacity")
                }
            }
            .opacity(paint.isVisible ? 1 : 0.52)

            InspectorActionButton(
                systemImage: paint.isVisible ? "eye" : "eye.slash",
                help: paint.isVisible ? "Hide paint" : "Show paint",
                isSelected: !paint.isVisible
            ) {
                paint.isVisible.toggle()
            }

            InspectorActionButton(
                systemImage: "minus",
                help: canRemove ? "Remove paint" : "The bottom image fill is required",
                isDisabled: !canRemove,
                action: onRemove
            )
        }
        .background(rowBackground)
        .contextMenu {
            Button("Move Up", systemImage: "arrow.up", action: onMoveUp)
                .disabled(!canMoveUp)
            Button("Move Down", systemImage: "arrow.down", action: onMoveDown)
                .disabled(!canMoveDown)
            Divider()
            Button("Remove Fill", systemImage: "trash", role: .destructive, action: onRemove)
                .disabled(!canRemove)
        }
    }
}

private struct PaintSwatch: View {
    let paint: Paint
    var size: CGFloat = DesignerTokens.fieldAccessorySize

    private var radius: CGFloat { DesignerTokens.fieldCornerRadius - 1 }

    var body: some View {
        ZStack {
            Color(nsColor: .controlBackgroundColor)
            swatchContent
                .frame(width: size, height: size)
                .clipped()
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(.separator, lineWidth: 1)
        }
    }

    @ViewBuilder
    private var swatchContent: some View {
        switch paint.content {
        case .solid(let solid):
            solid.color.resolved(against: nil).swiftUIColor
        case .gradient(let gradient):
            GradientPaintView(gradient: gradient)
        case .image(let imagePaint):
            if let image = NSImage(contentsOfFile: imagePaint.asset.path) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        case .generated(let generated):
            if generated.generator == .gradientPreset {
                ArtboardGradientView(
                    gradient: ArtboardGradient.preset(id: generated.gradientPresetID ?? ArtboardGradient.defaultID)
                )
            } else {
                Color.purple.opacity(0.24)
            }
        case .unsupported:
            Image(systemName: "questionmark")
                .foregroundStyle(.secondary)
        }
    }
}

private struct PaintEditor: View {
    @Binding var paint: Paint
    let capabilities: PaintRoleCapabilities
    let canChangeSource: Bool
    var onChooseImage: (() -> PaintAssetReference?)?

    @State private var lastLiteralColor: PaintColor
    @FocusState private var webURLFocused: Bool

    init(
        paint: Binding<Paint>,
        capabilities: PaintRoleCapabilities,
        canChangeSource: Bool,
        onChooseImage: (() -> PaintAssetReference?)?
    ) {
        self._paint = paint
        self.capabilities = capabilities
        self.canChangeSource = canChangeSource
        self.onChooseImage = onChooseImage
        if case .solid(let solid) = paint.wrappedValue.content {
            switch solid.color {
            case .literal(let color):
                self._lastLiteralColor = State(initialValue: color)
            case .automaticContrast(let automatic):
                self._lastLiteralColor = State(initialValue: automatic.restoredLiteralColor ?? automatic.darkColor)
            }
        } else {
            self._lastLiteralColor = State(initialValue: PaintColor(hex: "1F2024") ?? .black)
        }
    }

    private var sources: [PaintSourceDescriptor] {
        PaintSourceCatalog.sources(for: capabilities)
    }

    private var selectedSource: PaintSource? {
        PaintSourceCatalog.source(for: paint.content)
    }

    private var selectedSourceName: String {
        if let selectedSource,
           let descriptor = sources.first(where: { $0.source == selectedSource }) {
            return descriptor.displayName
        }
        return paint.displayName
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignerTokens.spacingS) {
                InspectorFieldLabel("Source")
                Spacer()
                Menu {
                    PaintSourceMenuItems(sources: sources, selected: selectedSource, onSelect: selectPaintSource)
                } label: {
                    HStack(spacing: DesignerTokens.spacingXS) {
                        Text(selectedSourceName)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .menuStyle(.borderlessButton)
                .disabled(!canChangeSource)
                .help(canChangeSource ? "Change fill source" : "The bottom image fill is required")

                InspectorBlendModeButton(selection: $paint.blendMode)
            }
            .padding(DesignerTokens.inspectorPadding)

            Divider()

            PaintEditorBodyScrollView(maxHeight: 560) {
                VStack(alignment: .leading, spacing: DesignerTokens.spacingM) {
                    editorContent
                }
                .padding(DesignerTokens.inspectorPadding)
            }
        }
        .controlSize(.regular)
    }

    @ViewBuilder
    private var editorContent: some View {
        switch paint.content {
        case .solid:
            solidEditor
        case .gradient:
            gradientEditor
        case .image:
            imageEditor
        case .generated:
            generatedEditor
        case .unsupported(let unsupported):
            ContentUnavailableView(
                "Unsupported Fill",
                systemImage: "questionmark.square.dashed",
                description: Text("This version cannot edit ‘\(unsupported.type)’, but its data will be preserved.")
            )
        }
    }

    private func selectPaintSource(_ source: PaintSource) {
        guard canChangeSource, source != selectedSource else { return }
        let asset = source == .image ? onChooseImage?() : nil
        guard let replacement = PaintSourceCatalog.makePaint(
            source: source,
            for: capabilities,
            imageAsset: asset
        ) else { return }
        paint.content = replacement.content
    }

    private var solidEditor: some View {
        Group {
            if !capabilities.allowsAutomaticColor || !automaticColor.wrappedValue {
                StudioColorPicker("Color", hex: solidHex, opacity: solidAlpha, inline: true)
            }
            if capabilities.allowsAutomaticColor {
                InspectorSwitch(title: "Automatic contrast", isOn: automaticColor)
            }
        }
    }

    private var gradientEditor: some View {
        Group {
            Picker("Type", selection: gradientKind) {
                ForEach(GradientPaintKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            HStack {
                Button("Reverse", systemImage: "arrow.left.arrow.right") {
                    gradientBinding.wrappedValue.reverseStops()
                }
                Button("Rotate 90°", systemImage: "rotate.right") {
                    gradientBinding.wrappedValue.rotate90()
                }
            }
            ForEach(gradientBinding.wrappedValue.stops) { stop in
                LabeledContent {
                    StudioColorPicker("", hex: stopHex(id: stop.id), opacity: stopAlpha(id: stop.id))
                        .labelsHidden()
                } label: {
                    Text("\(Int((stop.position * 100).rounded()))%")
                }
            }
            HStack {
                Button("Add Stop", systemImage: "plus") {
                    _ = gradientBinding.wrappedValue.addStop(at: 0.5)
                }
                Spacer()
                if gradientBinding.wrappedValue.stops.count > GradientPaint.minimumStopCount,
                   let stop = gradientBinding.wrappedValue.stops.dropFirst().dropLast().first {
                    Button("Remove Stop", systemImage: "minus", role: .destructive) {
                        _ = gradientBinding.wrappedValue.removeStop(id: stop.id)
                    }
                }
            }
        }
    }

    private var imageEditor: some View {
        Group {
            Button("Replace Image…", systemImage: "photo") {
                guard let asset = onChooseImage?() else { return }
                imageBinding.wrappedValue.asset = asset
            }
            Button("Rotate 90°", systemImage: "rotate.right") {
                imageBinding.wrappedValue.rotate90()
            }
            ForEach(ImageAdjustments.Parameter.allCases) { parameter in
                LabeledContent(parameter.displayName) {
                    Slider(value: adjustment(parameter), in: ImageAdjustments.range)
                }
            }
            Button("Reset Adjustments") {
                imageBinding.wrappedValue.resetAdjustments()
            }
        }
    }

    @ViewBuilder
    private var generatedEditor: some View {
        switch generatedBinding.wrappedValue.generator {
        case .finderTemplate:
            Picker("Template", selection: generatedTemplateStyle) {
                ForEach(BackgroundStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }
            StudioColorPicker("Accent", hex: generatedTemplateAccent)
        case .gradientPreset:
            Picker("Gradient", selection: generatedPresetID) {
                ForEach(ArtboardGradient.presets) { preset in
                    Text(preset.name).tag(preset.id)
                }
            }
            Button("Convert to Editable Gradient") {
                if let gradient = GeneratedPaintCatalog.convertedToGradient(generatedBinding.wrappedValue) {
                    paint.content = .gradient(gradient)
                }
            }
        case .grain:
            LabeledContent("Density") {
                Slider(value: generatedGrainDensity, in: 0...2)
            }
        case .webPage:
            LabeledContent("URL") {
                TextField("https://", text: generatedWebURL)
                    .textFieldStyle(.roundedBorder)
                    .focused($webURLFocused)
                    .onSubmit(normalizeGeneratedWebURL)
                    .onChange(of: webURLFocused) { wasFocused, isFocused in
                        if wasFocused && !isFocused { normalizeGeneratedWebURL() }
                    }
            }
        default:
            LabeledContent("Source", value: GeneratedPaintCatalog.descriptor(for: generatedBinding.wrappedValue.generator).displayName)
        }
    }

    private var generatedBinding: Binding<GeneratedPaint> {
        Binding(
            get: {
                if case .generated(let generated) = paint.content { return generated }
                return .gradientPreset(id: ArtboardGradient.defaultID)
            },
            set: { paint.content = .generated($0) }
        )
    }

    private var generatedTemplateStyle: Binding<BackgroundStyle> {
        Binding(
            get: { generatedBinding.wrappedValue.templateStyle ?? .minimal },
            set: { generatedBinding.wrappedValue.parameters["style"] = .string($0.rawValue) }
        )
    }

    private var generatedTemplateAccent: Binding<String> {
        Binding(
            get: { generatedBinding.wrappedValue.templateAccentHex ?? "4E7BFB" },
            set: { generatedBinding.wrappedValue.parameters["accentHex"] = .string($0) }
        )
    }

    private var generatedPresetID: Binding<String> {
        Binding(
            get: { generatedBinding.wrappedValue.gradientPresetID ?? ArtboardGradient.defaultID },
            set: { generatedBinding.wrappedValue.parameters["presetID"] = .string($0) }
        )
    }

    private var generatedGrainDensity: Binding<Double> {
        Binding(
            get: { generatedBinding.wrappedValue.grainDensity },
            set: { generatedBinding.wrappedValue.parameters["density"] = .number($0) }
        )
    }

    private var generatedWebURL: Binding<String> {
        Binding(
            get: { generatedBinding.wrappedValue.webURL ?? "" },
            set: { generatedBinding.wrappedValue.parameters["url"] = .string($0) }
        )
    }

    private func normalizeGeneratedWebURL() {
        var generated = generatedBinding.wrappedValue
        generated.setWebURL(generated.webURL ?? "")
        generatedBinding.wrappedValue = generated
    }

    private var solidHex: Binding<String> {
        Binding(
            get: {
                guard case .solid(let solid) = paint.content,
                      case .literal(let color) = solid.color else { return lastLiteralColor.hex }
                return color.hex
            },
            set: { hex in
                let alpha = literalColor?.alpha ?? lastLiteralColor.alpha
                let color = PaintColor(hex: hex, alpha: alpha) ?? .black
                lastLiteralColor = color
                paint.content = .solid(SolidPaint(color))
            }
        )
    }

    private var solidAlpha: Binding<Double> {
        Binding(
            get: { literalColor?.alpha ?? lastLiteralColor.alpha },
            set: { alpha in
                let color = (literalColor ?? lastLiteralColor).withAlpha(alpha)
                lastLiteralColor = color
                paint.content = .solid(SolidPaint(color))
            }
        )
    }

    private var literalColor: PaintColor? {
        guard case .solid(let solid) = paint.content,
              case .literal(let color) = solid.color else { return nil }
        return color
    }

    private var automaticColor: Binding<Bool> {
        Binding(
            get: {
                guard case .solid(let solid) = paint.content else { return false }
                return solid.color.isAutomatic
            },
            set: { enabled in
                guard case .solid(let solid) = paint.content else { return }
                if let literalColor { lastLiteralColor = literalColor }
                let binding = solid.color.settingAutomatic(enabled)
                if case .literal(let restored) = binding { lastLiteralColor = restored }
                paint.content = .solid(SolidPaint(color: binding))
            }
        )
    }

    private var gradientBinding: Binding<GradientPaint> {
        Binding(
            get: {
                if case .gradient(let gradient) = paint.content { return gradient }
                return GradientPaint(from: .white, to: .black)
            },
            set: { paint.content = .gradient($0) }
        )
    }

    private var gradientKind: Binding<GradientPaintKind> {
        Binding(
            get: { gradientBinding.wrappedValue.kind },
            set: { gradientBinding.wrappedValue.changeKind(to: $0) }
        )
    }

    private func stopHex(id: UUID) -> Binding<String> {
        Binding(
            get: { gradientBinding.wrappedValue.stop(id: id)?.color.hex ?? "000000" },
            set: { hex in
                var gradient = gradientBinding.wrappedValue
                let current = gradient.stop(id: id)?.color ?? .black
                gradient.setStopColor(id: id, to: PaintColor(hex: hex, alpha: current.alpha) ?? .black)
                gradientBinding.wrappedValue = gradient
            }
        )
    }

    private func stopAlpha(id: UUID) -> Binding<Double> {
        Binding(
            get: { gradientBinding.wrappedValue.stop(id: id)?.color.alpha ?? 1 },
            set: { alpha in
                var gradient = gradientBinding.wrappedValue
                let current = gradient.stop(id: id)?.color ?? .black
                gradient.setStopColor(id: id, to: current.withAlpha(alpha))
                gradientBinding.wrappedValue = gradient
            }
        )
    }

    private var imageBinding: Binding<ImageAssetPaint> {
        Binding(
            get: {
                if case .image(let image) = paint.content { return image }
                return ImageAssetPaint(asset: PaintAssetReference(path: ""))
            },
            set: { paint.content = .image($0) }
        )
    }

    private func adjustment(_ parameter: ImageAdjustments.Parameter) -> Binding<Double> {
        Binding(
            get: { imageBinding.wrappedValue.adjustments[parameter] },
            set: { value in imageBinding.wrappedValue.adjustments[parameter] = value }
        )
    }
}

private struct PaintEditorBodyHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Gives the macOS popover an explicit, changing content height while retaining scrolling for an
/// arbitrarily long gradient stop list. The first pass remains intrinsic to avoid a zero-height flash.
private struct PaintEditorBodyScrollView<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @State private var measuredHeight: CGFloat?

    init(maxHeight: CGFloat, @ViewBuilder content: () -> Content) {
        self.maxHeight = maxHeight
        self.content = content()
    }

    var body: some View {
        ScrollView {
            content
                .fixedSize(horizontal: false, vertical: true)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: PaintEditorBodyHeightPreferenceKey.self,
                            value: proxy.size.height
                        )
                    }
                }
        }
        .frame(height: measuredHeight.map { min($0, maxHeight) })
        .onPreferenceChange(PaintEditorBodyHeightPreferenceKey.self) { height in
            guard height > 0,
                  measuredHeight.map({ abs($0 - height) > 0.5 }) ?? true else { return }
            withAnimation(.easeInOut(duration: 0.16)) {
                measuredHeight = height
            }
        }
    }
}

private extension Paint {
    var displayName: String {
        switch content {
        case .solid(let solid):
            switch solid.color {
            case .literal(let color): color.hex
            case .automaticContrast: "Automatic"
            }
        case .gradient(let gradient): gradient.kind.displayName
        case .image: "Image"
        case .generated(let generated): GeneratedPaintCatalog.descriptor(for: generated.generator).displayName
        case .unsupported(let unsupported): unsupported.type
        }
    }
}
