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

    @State private var editedPaintID: UUID?
    @State private var dropTargetPaintID: UUID?

    @ViewBuilder
    var body: some View {
        if isEmbedded {
            content
        } else {
            content.inspectorCardChrome()
        }
    }

    private var content: some View {
        VStack(spacing: DesignerTokens.spacingS) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Button {
                    addPaint(.solid)
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Add solid \(title.lowercased())")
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
                        onRemove: { stack.remove(id: paint.id) },
                        onMoveUp: { stack.move(id: paint.id, by: 1) },
                        onMoveDown: { stack.move(id: paint.id, by: -1) }
                    )
                    .contentShape(Rectangle())
                    .draggable(paint.id.uuidString) {
                        HStack(spacing: 8) {
                            PaintSwatch(paint: paint)
                                .frame(width: 24, height: 24)
                            Text(paint.displayName)
                                .lineLimit(1)
                        }
                        .padding(8)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .dropDestination(for: String.self) { payloads, location in
                        guard let rawID = payloads.first,
                              let draggedID = UUID(uuidString: rawID),
                              draggedID != paint.id else { return false }
                        movePaint(
                            draggedID,
                            relativeTo: paint.id,
                            placeAfter: location.y > 17
                        )
                        dropTargetPaintID = nil
                        return true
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
                            onChooseImage: onChooseImage
                        )
                        .frame(width: 360)
                    }
                }
            }
        }
    }

    private func movePaint(_ draggedID: UUID, relativeTo targetID: UUID, placeAfter: Bool) {
        let ordered = stack.topFirst
        guard let source = ordered.firstIndex(where: { $0.id == draggedID }),
              let target = ordered.firstIndex(where: { $0.id == targetID }) else { return }
        let destination = target + (placeAfter ? 1 : 0)
        stack.move(
            fromTopFirstOffsets: IndexSet(integer: source),
            toTopFirstOffset: destination
        )
    }

    private func paintBinding(id: UUID) -> Binding<Paint> {
        Binding(
            get: { stack[id: id] ?? .solid(hex: "D9D9D9", id: id) },
            set: { replacement in
                guard let index = stack.index(of: id) else { return }
                stack.paints[index] = replacement
            }
        )
    }

    private func editPresentation(id: UUID) -> Binding<Bool> {
        Binding(
            get: { editedPaintID == id },
            set: { if !$0, editedPaintID == id { editedPaintID = nil } }
        )
    }

    private func addPaint(_ kind: PaintKind) {
        let paint: Paint?
        switch kind {
        case .solid:
            paint = .solid(hex: "D9D9D9")
        case .gradient:
            paint = .gradient(
                GradientPaint(
                    kind: .linear,
                    from: PaintColor(hex: "D9D9D9") ?? .white,
                    to: PaintColor(hex: "737373") ?? .black
                )
            )
        case .image:
            paint = onChooseImage?().map { .image(ImageAssetPaint(asset: $0)) }
        case .generated, .video, .pattern, .noise, .libraryStyle, .generatedImage:
            paint = nil
        }
        guard let paint else { return }
        appendPaint(paint)
    }

    private func appendPaint(_ paint: Paint) {
        stack.addOnTop(paint)
        editedPaintID = paint.id
    }
}

private struct PaintInspectorRow: View {
    @Binding var paint: Paint
    let onEdit: () -> Void
    let onRemove: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void

    @FocusState private var opacityFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            // One composed field, not three controls on a painted box: see InspectorField.
            InspectorField(isFocused: opacityFocused) {
                InspectorFieldSegment(action: onEdit) {
                    PaintSwatch(paint: paint)
                        .frame(width: 24, height: 24)
                    Text(paint.displayName)
                        .lineLimit(1)
                }
                .padding(.leading, 5)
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
                    .frame(width: 34)
                    .accessibilityLabel("Paint opacity")
                }
            }
            // A hidden paint dims its field. The eye stays at full strength: it is the control
            // that brings the paint back, and it already says which state it is in.
            .opacity(paint.isVisible ? 1 : 0.52)

            Button {
                paint.isVisible.toggle()
            } label: {
                Image(systemName: paint.isVisible ? "eye" : "eye.slash")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help(paint.isVisible ? "Hide paint" : "Show paint")

            Button(action: onRemove) {
                Image(systemName: "minus")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help("Remove paint")
        }
        .contextMenu {
            Button("Move Up", systemImage: "arrow.up", action: onMoveUp)
            Button("Move Down", systemImage: "arrow.down", action: onMoveDown)
            Divider()
            Button("Remove Fill", systemImage: "trash", role: .destructive, action: onRemove)
        }
    }
}

private struct PaintSwatch: View {
    let paint: Paint

    var body: some View {
        ZStack {
            Color(nsColor: .controlBackgroundColor)
            swatchContent
                .frame(width: 24, height: 24)
                .clipped()
        }
        .frame(width: 24, height: 24)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(.separator, lineWidth: 1)
        }
    }

    @ViewBuilder
    private var swatchContent: some View {
        switch paint.content {
        case .solid(let solid):
            solid.color.resolved(against: nil).swiftUIColor
        case .gradient(let gradient):
            LinearGradient(
                gradient: gradient.swiftUIGradient,
                startPoint: .leading,
                endPoint: .trailing
            )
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
    var onChooseImage: (() -> PaintAssetReference?)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(editableKinds) { kind in
                    Button {
                        selectPaintKind(kind)
                    } label: {
                        Image(systemName: kind.descriptor.systemImage)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(PaintTypeButtonStyle(isSelected: paint.content.kind == kind))
                    .help(kind.descriptor.displayName)
                    .accessibilityLabel(kind.descriptor.displayName)
                }
                Spacer()
            }
            .padding(DesignerTokens.inspectorPadding)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: DesignerTokens.spacingM) {
                    LabeledInspectorControl("Blend") {
                        Picker("", selection: $paint.blendMode) {
                            ForEach(PaintBlendMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                    }

                    editorContent
                }
                .padding(DesignerTokens.inspectorPadding)
            }
            .frame(maxHeight: 560)
        }
        .controlSize(.regular)
    }

    private var editableKinds: [PaintKind] {
        [PaintKind.solid, .gradient, .image].filter(capabilities.allowedKinds.contains)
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

    private func selectPaintKind(_ kind: PaintKind) {
        guard paint.content.kind != kind else { return }
        switch kind {
        case .solid:
            paint.content = .solid(SolidPaint(representativeColor))
        case .gradient:
            let start = representativeColor
            let end = start.interpolated(to: .black, amount: 0.45)
            paint.content = .gradient(GradientPaint(kind: .linear, from: start, to: end))
        case .image:
            guard let asset = onChooseImage?() else { return }
            paint.content = .image(ImageAssetPaint(asset: asset))
        case .generated, .video, .pattern, .noise, .libraryStyle, .generatedImage:
            break
        }
    }

    private var representativeColor: PaintColor {
        switch paint.content {
        case .solid(let solid):
            return solid.color.resolved(against: nil)
        case .gradient(let gradient):
            return gradient.stops.first?.color ?? PaintColor(hex: "D9D9D9") ?? .white
        case .generated(let generated):
            if let gradient = GeneratedPaintCatalog.convertedToGradient(generated) {
                return gradient.stops.first?.color ?? .white
            }
            return PaintColor(hex: "D9D9D9") ?? .white
        case .image, .unsupported:
            return PaintColor(hex: "D9D9D9") ?? .white
        }
    }

    private var solidEditor: some View {
        Group {
            StudioColorPicker("Color", hex: solidHex, opacity: solidAlpha, inline: true)
            if capabilities.allowsAutomaticColor {
                InspectorSwitch(title: "Automatic contrast", isOn: automaticColor)
            }
        }
    }

    private var gradientEditor: some View {
        Group {
            LabeledInspectorControl("Preset") {
                Menu("Choose…") {
                    ForEach(ArtboardGradient.presets) { preset in
                        Button(preset.name) {
                            let generated = GeneratedPaint.gradientPreset(id: preset.id)
                            if let gradient = GeneratedPaintCatalog.convertedToGradient(generated) {
                                paint.content = .gradient(gradient)
                            }
                        }
                    }
                }
                .menuStyle(.borderlessButton)
            }

            Picker("Type", selection: gradientKind) {
                ForEach(GradientPaintKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            HStack {
                Button("Reverse", systemImage: "arrow.left.arrow.right") {
                    updateGradient { $0.reverseStops() }
                }
                Button("Rotate 90°", systemImage: "rotate.right") {
                    updateGradient { $0.rotate90() }
                }
            }
            ForEach(gradientValue.stops) { stop in
                LabeledContent {
                    StudioColorPicker("", hex: stopHex(id: stop.id), opacity: stopAlpha(id: stop.id))
                        .labelsHidden()
                } label: {
                    Text("\(Int((stop.position * 100).rounded()))%")
                }
            }
            HStack {
                Button("Add Stop", systemImage: "plus") {
                    updateGradient { _ = $0.addStop(at: 0.5) }
                }
                Spacer()
                if gradientValue.stops.count > GradientPaint.minimumStopCount,
                   let stop = gradientValue.stops.dropFirst().dropLast().first {
                    Button("Remove Stop", systemImage: "minus", role: .destructive) {
                        updateGradient { _ = $0.removeStop(id: stop.id) }
                    }
                }
            }
        }
    }

    private var imageEditor: some View {
        Group {
            Button("Replace Image…", systemImage: "photo") {
                guard let asset = onChooseImage?() else { return }
                updateImage { $0.asset = asset }
            }
            Picker("Sizing", selection: imageScaleMode) {
                ForEach(ImageScaleMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            Button("Rotate 90°", systemImage: "rotate.right") {
                updateImage { $0.rotate90() }
            }
            if imageValue.scaleMode == .tile {
                LabeledContent("Tile scale") {
                    Slider(value: imageTileScale, in: ImageAssetPaint.tileScaleRange)
                }
            }
            ForEach(ImageAdjustments.Parameter.allCases) { parameter in
                LabeledContent(parameter.displayName) {
                    Slider(value: adjustment(parameter), in: ImageAdjustments.range)
                }
            }
            Button("Reset Adjustments") {
                updateImage { $0.resetAdjustments() }
            }
        }
    }

    @ViewBuilder
    private var generatedEditor: some View {
        switch generatedValue.generator {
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
                if let gradient = GeneratedPaintCatalog.convertedToGradient(generatedValue) {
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
            }
        default:
            LabeledContent("Source", value: GeneratedPaintCatalog.descriptor(for: generatedValue.generator).displayName)
        }
    }

    private var generatedValue: GeneratedPaint {
        if case .generated(let generated) = paint.content { return generated }
        return .gradientPreset(id: ArtboardGradient.defaultID)
    }

    private var generatedTemplateStyle: Binding<BackgroundStyle> {
        Binding(
            get: { generatedValue.templateStyle ?? .minimal },
            set: { style in
                updateGenerated { generated in
                    generated.parameters["style"] = .string(style.rawValue)
                }
            }
        )
    }

    private var generatedTemplateAccent: Binding<String> {
        Binding(
            get: { generatedValue.templateAccentHex ?? "4E7BFB" },
            set: { hex in
                updateGenerated { generated in
                    generated.parameters["accentHex"] = .string(hex)
                }
            }
        )
    }

    private var generatedPresetID: Binding<String> {
        Binding(
            get: { generatedValue.gradientPresetID ?? ArtboardGradient.defaultID },
            set: { presetID in
                updateGenerated { generated in
                    generated.parameters["presetID"] = .string(presetID)
                }
            }
        )
    }

    private var generatedGrainDensity: Binding<Double> {
        Binding(
            get: { generatedValue.grainDensity },
            set: { density in
                updateGenerated { generated in
                    generated.parameters["density"] = .number(density)
                }
            }
        )
    }

    private var generatedWebURL: Binding<String> {
        Binding(
            get: { generatedValue.webURL ?? "" },
            set: { url in
                updateGenerated { generated in
                    generated.parameters["url"] = .string(url)
                }
            }
        )
    }

    private func updateGenerated(_ body: (inout GeneratedPaint) -> Void) {
        var value = generatedValue
        body(&value)
        paint.content = .generated(value)
    }

    private var solidHex: Binding<String> {
        Binding(
            get: {
                guard case .solid(let solid) = paint.content,
                      case .literal(let color) = solid.color else { return "1F2024" }
                return color.hex
            },
            set: { hex in
                let alpha = literalColor?.alpha ?? 1
                paint.content = .solid(SolidPaint(PaintColor(hex: hex, alpha: alpha) ?? .black))
            }
        )
    }

    private var solidAlpha: Binding<Double> {
        Binding(
            get: { literalColor?.alpha ?? 1 },
            set: { alpha in
                let color = (literalColor ?? .black).withAlpha(alpha)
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
                paint.content = enabled
                    ? .solid(SolidPaint(color: .automaticContrast(.standard)))
                    : .solid(SolidPaint(literalColor ?? .black))
            }
        )
    }

    private var gradientValue: GradientPaint {
        if case .gradient(let gradient) = paint.content { return gradient }
        return GradientPaint(from: .white, to: .black)
    }

    private var gradientKind: Binding<GradientPaintKind> {
        Binding(
            get: { gradientValue.kind },
            set: { kind in updateGradient { $0.kind = kind } }
        )
    }

    private func stopHex(id: UUID) -> Binding<String> {
        Binding(
            get: { gradientValue.stop(id: id)?.color.hex ?? "000000" },
            set: { hex in
                let current = gradientValue.stop(id: id)?.color ?? .black
                updateGradient { $0.setStopColor(id: id, to: PaintColor(hex: hex, alpha: current.alpha) ?? .black) }
            }
        )
    }

    private func stopAlpha(id: UUID) -> Binding<Double> {
        Binding(
            get: { gradientValue.stop(id: id)?.color.alpha ?? 1 },
            set: { alpha in
                let current = gradientValue.stop(id: id)?.color ?? .black
                updateGradient { $0.setStopColor(id: id, to: current.withAlpha(alpha)) }
            }
        )
    }

    private func updateGradient(_ body: (inout GradientPaint) -> Void) {
        var value = gradientValue
        body(&value)
        paint.content = .gradient(value)
    }

    private var imageValue: ImageAssetPaint {
        if case .image(let image) = paint.content { return image }
        return ImageAssetPaint(asset: PaintAssetReference(path: ""))
    }

    private var imageScaleMode: Binding<ImageScaleMode> {
        Binding(
            get: { imageValue.scaleMode },
            set: { value in updateImage { $0.scaleMode = value } }
        )
    }

    private var imageTileScale: Binding<Double> {
        Binding(
            get: { imageValue.tileScale },
            set: { value in updateImage { $0.tileScale = value } }
        )
    }

    private func adjustment(_ parameter: ImageAdjustments.Parameter) -> Binding<Double> {
        Binding(
            get: { imageValue.adjustments[parameter] },
            set: { value in
                updateImage { image in
                    image.adjustments[parameter] = value
                }
            }
        )
    }

    private func updateImage(_ body: (inout ImageAssetPaint) -> Void) {
        var value = imageValue
        body(&value)
        paint.content = .image(value)
    }
}

private struct PaintTypeButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .opacity(configuration.isPressed ? 0.68 : 1)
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
