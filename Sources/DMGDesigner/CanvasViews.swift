import AppKit
import SwiftUI
import WebKit

enum ResizeHandle: CaseIterable, Hashable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    func point(in size: CGSize) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: 0, y: 0)
        case .top: CGPoint(x: size.width / 2, y: 0)
        case .topRight: CGPoint(x: size.width, y: 0)
        case .right: CGPoint(x: size.width, y: size.height / 2)
        case .bottomRight: CGPoint(x: size.width, y: size.height)
        case .bottom: CGPoint(x: size.width / 2, y: size.height)
        case .bottomLeft: CGPoint(x: 0, y: size.height)
        case .left: CGPoint(x: 0, y: size.height / 2)
        }
    }
}

struct FinderWindowPreview: View {
    let style: BackgroundStyle
    let accentHex: String
    let volumeName: String
    let canvasWidth: Double
    let canvasHeight: Double
    let items: [CanvasItem]
    var layerTree: LayerTree? = nil
    let iconSize: Double
    let textSize: Double
    let showGrain: Bool
    let showInstruction: Bool
    var finderBackgroundVisible: Bool = true
    var finderBackgroundOpacity: Double = 1
    var finderBackgroundFills: PaintStack? = nil
    var arrowVisible: Bool = true
    var arrowOpacity: Double = 1
    var arrowBlendMode: LayerBlendMode = .normal
    let arrowStyle: ArrowStyle
    let arrowColorHex: String
    let arrowWidth: Double
    let arrowX: Double
    let arrowY: Double
    let arrowCanvasWidth: Double
    let arrowCanvasHeight: Double
    let arrowSelected: Bool
    var arrowResizeHandlesVisible: Bool = false
    let selectedItemIDs: Set<UUID>
    var resizeHandleItemID: UUID? = nil
    var finderBackgroundImage: NSImage? = nil
    var finderBackgroundScaleMode: ImageScaleMode = .fill
    var finderBackgroundSource: FinderBackgroundSource = .template
    var finderBackgroundColorHex: String = "F2F1EE"
    var finderBackgroundGradientID: String = ArtboardGradient.defaultID
    var finderBackgroundWebURL: String = ""
    var finderPreviewAppearance: PreviewAppearance = .system
    var iconProvider: ((CanvasItem) -> NSImage?)? = nil
    var labelBackgroundProvider: ((CanvasItem) -> String)? = nil
    var arrowGesture: AnyGesture<DragGesture.Value>? = nil
    var arrowResizeGesture: ((ResizeHandle) -> AnyGesture<DragGesture.Value>)? = nil
    var itemGesture: ((CanvasItem) -> AnyGesture<DragGesture.Value>)?
    var resizeGesture: ((CanvasItem, ResizeHandle) -> AnyGesture<DragGesture.Value>)? = nil
    var onSelectArrow: (() -> Void)? = nil
    var onSelectBackground: (() -> Void)? = nil
    var onCanvasTap: ((CGPoint) -> Void)? = nil
    var onVolumeNameChange: ((String) -> Void)? = nil
    var onCancelEditing: (() -> Void)? = nil
    var onSelect: ((UUID) -> Void)?

    @State private var hoveredItemID: UUID?
    @State private var arrowHovered = false

    private var itemsBackToFront: [CanvasItem] {
        let lookup = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        if let layerTree {
            return layerTree.leavesBackToFront.compactMap { leaf in
                guard case .layer(let id) = leaf,
                      let item = lookup[id],
                      layerTree.isEffectivelyVisible(id, isLayerVisible: { lookup[$0]?.isVisible ?? true }) else {
                    return nil
                }
                return item
            }
        }
        return items.enumerated()
            .sorted { lhs, rhs in
                lhs.element.zIndex == rhs.element.zIndex
                    ? lhs.offset < rhs.offset
                    : lhs.element.zIndex < rhs.element.zIndex
            }
            .map(\.element)
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            ZStack(alignment: .topLeading) {
                Color.white

                if finderBackgroundVisible {
                    if let finderBackgroundFills {
                        FillStackView(stack: finderBackgroundFills)
                            .environment(\.paintRenderQuality, .interactive)
                            .environment(\.generatedPaintRenderer, finderGeneratedPaintRenderer.withFallback(.builtIn))
                            .frame(width: canvasWidth, height: canvasHeight)
                            .opacity(min(1, max(0, finderBackgroundOpacity)))
                    } else {
                        FinderBackgroundView(
                            style: style,
                            accentHex: accentHex,
                            volumeName: volumeName,
                            canvasWidth: canvasWidth,
                            canvasHeight: canvasHeight,
                            showGrain: showGrain,
                            showInstruction: showInstruction,
                            customImage: finderBackgroundImage,
                            imageScaleMode: finderBackgroundScaleMode,
                            source: finderBackgroundSource,
                            colorHex: finderBackgroundColorHex,
                            gradientID: finderBackgroundGradientID,
                            webURL: finderBackgroundWebURL
                        )
                        .opacity(min(1, max(0, finderBackgroundOpacity)))
                    }
                }

                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                if let onCanvasTap {
                                    onCanvasTap(value.location)
                                } else {
                                    onSelectBackground?()
                                }
                            }
                    )

                installArrow

                ForEach(itemsBackToFront) { item in
                    if item.isVisible && (!item.isInstallInstruction || showInstruction) {
                        let itemWidth = item.kind.isArtwork ? max(item.width, 24) + 12 : (item.width > 0 ? item.width : iconSize) + 48
                        let itemHeight = item.kind.isArtwork ? max(item.height, 24) + 12 : (item.height > 0 ? item.height : iconSize) + textSize + 34
                        ZStack {
                            InstallerItemView(
                                item: item,
                                size: iconSize,
                                textSize: textSize,
                                isSelected: selectedItemIDs.contains(item.id),
                                isHovered: hoveredItemID == item.id,
                                appIcon: iconProvider?(item),
                                backgroundHex: labelBackgroundProvider?(item) ?? backgroundHex(atX: item.x, y: item.y)
                            )
                            .frame(width: itemWidth, height: itemHeight)
                            .contentShape(Rectangle())
                            .onTapGesture { onSelect?(item.id) }
                            .onHover { hovering in
                                hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
                            }
                            .applyGesture(itemGesture?(item))

                            if resizeHandleItemID == item.id, let resizeGesture {
                                ResizeHandles(
                                    item: item,
                                    contrastHex: AccessibleContrast.foregroundHex(backgroundHex: labelBackgroundProvider?(item) ?? backgroundHex(atX: item.x, y: item.y)),
                                    gestureProvider: resizeGesture
                                )
                                    .frame(width: itemWidth, height: itemHeight)
                            }
                        }
                        .frame(width: itemWidth, height: itemHeight)
                        .compositingGroup()
                        .position(x: item.x, y: item.y)
                        .blendMode(item.blendMode.swiftUIValue)
                    }
                }
            }
            .frame(width: canvasWidth, height: canvasHeight)
            .clipped()
        }
        .frame(width: canvasWidth, height: canvasHeight + 34)
        // Preview chrome only. Finder owns the actual mounted window's shape and corner treatment.
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.black.opacity(0.13), lineWidth: 1)
        }
        .background {
            // A blurred silhouette provides elevation without placing a second solid rounded
            // rectangle behind the window, which otherwise peeks out at the corners and bottom.
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.black.opacity(0.20))
                .blur(radius: 10)
                .offset(y: 4)
        }
        .environment(\.colorScheme, previewColorScheme)
    }

    private func backgroundHex(atX x: Double, y: Double) -> String {
        FinderBackgroundContrast.approximateHex(
            source: finderBackgroundSource,
            style: style,
            colorHex: finderBackgroundColorHex,
            gradientID: finderBackgroundGradientID,
            x: x,
            y: y,
            width: canvasWidth,
            height: canvasHeight
        )
    }

    private var finderGeneratedPaintRenderer: GeneratedPaintRenderer {
        let fallbackStyle = style
        let fallbackAccent = accentHex
        let currentVolumeName = volumeName
        let instructionVisible = showInstruction
        return GeneratedPaintRenderer { paint, size in
            switch paint.generator {
            case .finderTemplate:
                return AnyView(
                    FinderBackgroundView(
                        style: paint.templateStyle ?? fallbackStyle,
                        accentHex: paint.templateAccentHex ?? fallbackAccent,
                        volumeName: currentVolumeName,
                        canvasWidth: size.width,
                        canvasHeight: size.height,
                        showGrain: false,
                        showInstruction: instructionVisible,
                        customImage: nil,
                        imageScaleMode: .fill,
                        source: .template,
                        colorHex: "FFFFFF",
                        gradientID: ArtboardGradient.defaultID,
                        webURL: ""
                    )
                )
            case .webPage:
                return AnyView(
                    FinderBackgroundView(
                        style: fallbackStyle,
                        accentHex: fallbackAccent,
                        volumeName: currentVolumeName,
                        canvasWidth: size.width,
                        canvasHeight: size.height,
                        showGrain: false,
                        showInstruction: instructionVisible,
                        customImage: nil,
                        imageScaleMode: .fill,
                        source: .web,
                        colorHex: "FFFFFF",
                        gradientID: ArtboardGradient.defaultID,
                        webURL: paint.webURL ?? ""
                    )
                )
            default:
                return nil
            }
        }
    }

    private var previewColorScheme: ColorScheme {
        switch finderPreviewAppearance {
        case .light: .light
        case .dark: .dark
        case .system: NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        }
    }

    private var titleBar: some View {
        ZStack {
            Rectangle()
                .fill(Color(hex: titleBarBackgroundHex))
            if let onVolumeNameChange {
                DraftTextField(
                    title: "Volume name",
                    value: Binding(get: { volumeName }, set: { newValue in onVolumeNameChange(newValue) }),
                    alignment: .center,
                    plainStyle: true,
                    onCancel: { onCancelEditing?() }
                )
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(hex: titleBarForegroundHex))
                .frame(maxWidth: 260)
            } else {
                Text(volumeName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: titleBarForegroundHex))
            }
            HStack(spacing: 8) {
                Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                Circle().fill(Color(red: 1, green: 0.75, blue: 0.18))
                Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.35))
                Spacer()
            }
            .frame(height: 12)
            .padding(.horizontal, 14)
        }
        .frame(height: 34)
    }

    private var titleBarBackgroundHex: String {
        previewColorScheme == .dark ? "292A2D" : "F1F1F2"
    }

    private var titleBarForegroundHex: String {
        AccessibleContrast.foregroundHex(backgroundHex: titleBarBackgroundHex)
    }

    @ViewBuilder
    private var installArrow: some View {
        if !items.contains(where: { $0.templateRole == .installArrow }),
           arrowVisible && arrowStyle != .none {
            ZStack {
                InstallArrowView(
                    style: arrowStyle,
                    color: Color(hex: arrowColorHex),
                    lineWidth: arrowWidth
                )
                    .padding(8)
                    .contentShape(Rectangle())
                    .onTapGesture { onSelectArrow?() }
                    .onHover { arrowHovered = $0 }
                    .applyGesture(arrowGesture)
                if arrowResizeHandlesVisible, let arrowResizeGesture {
                    HandleOverlay(
                        contrastHex: AccessibleContrast.foregroundHex(backgroundHex: backgroundHex(atX: arrowX, y: arrowY)),
                        gestureProvider: arrowResizeGesture
                    )
                }
            }
            .frame(width: arrowCanvasWidth + 16, height: arrowCanvasHeight + 16)
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .stroke(
                        arrowSelected || arrowHovered
                            ? Color(hex: AccessibleContrast.foregroundHex(backgroundHex: backgroundHex(atX: arrowX, y: arrowY)))
                            : .clear,
                        lineWidth: 1
                    )
            }
            .position(x: arrowX, y: arrowY)
            .opacity(arrowOpacity)
            .blendMode(arrowBlendMode.swiftUIValue)
        }
    }
}

private extension View {
    @ViewBuilder
    func applyGesture(_ gesture: AnyGesture<DragGesture.Value>?) -> some View {
        if let gesture {
            self.gesture(gesture)
        } else {
            self
        }
    }
}

private struct ResizeHandles: View {
    let item: CanvasItem
    let contrastHex: String
    let gestureProvider: (CanvasItem, ResizeHandle) -> AnyGesture<DragGesture.Value>

    var body: some View {
        HandleOverlay(contrastHex: contrastHex) { handle in gestureProvider(item, handle) }
    }
}

private struct HandleOverlay: View {
    let contrastHex: String
    let gestureProvider: (ResizeHandle) -> AnyGesture<DragGesture.Value>

    var body: some View {
        GeometryReader { proxy in
            ForEach(ResizeHandle.allCases, id: \.self) { handle in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(hex: contrastHex == AccessibleContrast.lightForegroundHex ? AccessibleContrast.darkForegroundHex : AccessibleContrast.lightForegroundHex))
                    .overlay { RoundedRectangle(cornerRadius: 2).stroke(Color(hex: contrastHex), lineWidth: 1) }
                    .frame(width: 7, height: 7)
                    .contentShape(Rectangle().inset(by: -6))
                    .position(handle.point(in: proxy.size))
                    .gesture(gestureProvider(handle))
            }
        }
    }
}

/// Draws the shaft and head separately so thick strokes remain clean and the head follows the
/// final tangent of every route. SwiftUI's built-in `Canvas` keeps the result vector-based in PNGs.
struct InstallArrowView: View {
    let style: ArrowStyle
    let color: Color
    let lineWidth: Double

    var body: some View {
        Canvas { context, size in
            let renderedWidth = min(12, min(max(1, lineWidth), max(1, min(size.width, size.height) * 0.28)))
            let geometry = InstallArrowGeometry(style: style, size: size, lineWidth: renderedWidth)
            context.stroke(
                geometry.shaft,
                with: .color(color),
                style: StrokeStyle(lineWidth: renderedWidth, lineCap: .round, lineJoin: .round)
            )
            context.fill(geometry.head, with: .color(color))
        }
    }
}

private struct InstallArrowGeometry {
    let shaft: Path
    let head: Path

    init(style: ArrowStyle, size: CGSize, lineWidth: CGFloat) {
        guard style != .none, size.width > 8, size.height > 8 else {
            shaft = Path()
            head = Path()
            return
        }

        let padding = max(2, lineWidth * 0.55)
        let headLength = min(size.width * 0.24, 14 + min(lineWidth, 14) * 0.9)
        let headWidth = min(size.height * 0.72, 12 + min(lineWidth, 14) * 1.15)

        let tip: CGPoint
        let finalDirection: CGVector
        switch style {
        case .straight:
            tip = CGPoint(x: size.width - padding, y: size.height * 0.50)
            finalDirection = CGVector(dx: 1, dy: 0)
        case .curved:
            tip = CGPoint(x: size.width - padding, y: size.height * 0.64)
            finalDirection = CGVector(dx: 1, dy: 0)
        case .elbow:
            tip = CGPoint(x: size.width - padding, y: size.height * 0.74)
            finalDirection = CGVector(dx: 1, dy: 0)
        case .handDrawn:
            tip = CGPoint(x: size.width - padding, y: size.height * 0.28)
            finalDirection = CGVector(dx: 1, dy: -0.34)
        case .none:
            shaft = Path()
            head = Path()
            return
        }

        let direction = Self.normalized(finalDirection)
        let base = Self.offset(tip, by: Self.scaled(direction, by: -headLength))

        var shaftPath = Path()
        switch style {
        case .straight:
            shaftPath.move(to: CGPoint(x: padding, y: tip.y))
            shaftPath.addLine(to: base)
        case .curved:
            let start = CGPoint(x: padding, y: size.height * 0.64)
            shaftPath.move(to: start)
            shaftPath.addCurve(
                to: base,
                control1: CGPoint(x: size.width * 0.28, y: size.height * 0.05),
                control2: CGPoint(x: base.x - size.width * 0.26, y: base.y)
            )
        case .elbow:
            let startY = size.height * 0.24
            let endY = base.y
            let bendX = size.width * 0.54
            let radius = min(size.width * 0.07, abs(endY - startY) * 0.30)
            shaftPath.move(to: CGPoint(x: padding, y: startY))
            shaftPath.addLine(to: CGPoint(x: bendX - radius, y: startY))
            shaftPath.addQuadCurve(
                to: CGPoint(x: bendX, y: startY + radius),
                control: CGPoint(x: bendX, y: startY)
            )
            shaftPath.addLine(to: CGPoint(x: bendX, y: endY - radius))
            shaftPath.addQuadCurve(
                to: CGPoint(x: bendX + radius, y: endY),
                control: CGPoint(x: bendX, y: endY)
            )
            shaftPath.addLine(to: base)
        case .handDrawn:
            let start = CGPoint(x: padding, y: size.height * 0.78)
            shaftPath.move(to: start)
            shaftPath.addCurve(
                to: base,
                control1: CGPoint(x: size.width * 0.30, y: size.height * 0.92),
                control2: Self.offset(base, by: Self.scaled(direction, by: -size.width * 0.28))
            )
        case .none:
            break
        }

        let normal = CGVector(dx: -direction.dy, dy: direction.dx)
        let upperBase = Self.offset(base, by: Self.scaled(normal, by: headWidth / 2))
        let lowerBase = Self.offset(base, by: Self.scaled(normal, by: -headWidth / 2))
        var headPath = Path()
        headPath.move(to: tip)
        headPath.addLine(to: upperBase)
        headPath.addLine(to: lowerBase)
        headPath.closeSubpath()

        shaft = shaftPath
        head = headPath
    }

    private static func normalized(_ vector: CGVector) -> CGVector {
        let length = max(0.0001, hypot(vector.dx, vector.dy))
        return CGVector(dx: vector.dx / length, dy: vector.dy / length)
    }

    private static func scaled(_ vector: CGVector, by scale: CGFloat) -> CGVector {
        CGVector(dx: vector.dx * scale, dy: vector.dy * scale)
    }

    private static func offset(_ point: CGPoint, by vector: CGVector) -> CGPoint {
        CGPoint(x: point.x + vector.dx, y: point.y + vector.dy)
    }
}

struct InstallerItemView: View {
    let item: CanvasItem
    let size: Double
    let textSize: Double
    let isSelected: Bool
    let isHovered: Bool
    let appIcon: NSImage?
    let backgroundHex: String

    var body: some View {
        Group {
            if item.kind.isArtwork {
                artworkContent
                    .frame(width: max(item.width, 24), height: max(item.height, 24))
                    .padding(6)
                    .overlay(selectionBorder)
            } else {
                VStack(spacing: 7) {
                    icon
                        .frame(width: item.width > 0 ? item.width : size, height: item.height > 0 ? item.height : size)
                        .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
                    itemLabel
                }
                .padding(8)
                .overlay(selectionBorder)
            }
        }
        .opacity(item.opacity)
        .rotationEffect(.degrees(item.rotation))
    }

    private var selectionBorder: some View {
        RoundedRectangle(cornerRadius: 10)
            .stroke(
                isSelected || isHovered ? Color(hex: boundaryHex) : .clear,
                lineWidth: 1
            )
    }

    @ViewBuilder
    private var itemLabel: some View {
        let label = Text(item.label)
            .font(.system(size: textSize, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(Color(hex: labelForegroundHex))

        switch item.labelBackdrop {
        case .none:
            label.padding(.horizontal, 3).padding(.vertical, 1)
        case .pill:
            label
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color(hex: item.labelBackdropHex).opacity(0.88), in: Capsule())
        case .plate:
            label
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(hex: item.labelBackdropHex).opacity(0.88), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    @ViewBuilder
    private var artworkContent: some View {
        switch item.kind {
        case .image:
            if let fills = item.fills {
                if fills.isVisuallyEmpty {
                    Color.clear
                } else {
                    FillStackView(stack: fills)
                        .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
                }
            } else if let legacyFills = item.legacyFills, !legacyFills.isVisuallyEmpty {
                FillStackView(stack: legacyFills)
                    .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
            } else if let appIcon {
                artworkImage(appIcon)
                    .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
            } else {
                ContentUnavailableView("Choose Image", systemImage: "photo", description: Text("Select this layer in the inspector"))
            }
        case .text:
            let text = Text(item.label)
                .font(item.fontFamily == "System" ? .system(size: item.fontSize) : .custom(item.fontFamily, size: item.fontSize))
                .fontWeight(item.fontWeight.fontWeight)
                .tracking(item.letterSpacing)
                .lineSpacing(item.lineSpacing)
                .multilineTextAlignment(item.textAlignment.textAlignment)
                .frame(maxWidth: .infinity, alignment: textFrameAlignment)
            if let fills = item.fills, !fills.isVisuallyEmpty {
                text.foregroundPaintStack(fills, automaticBackdrop: PaintColor(hex: backgroundHex))
            } else {
                text.foregroundStyle(Color(hex: labelForegroundHex))
            }
        case .symbol:
            let symbol = Image(systemName: item.symbolName)
                .resizable()
                .scaledToFit()
                .padding(10)
            if let fills = item.fills, !fills.isVisuallyEmpty {
                symbol.foregroundPaintStack(fills, automaticBackdrop: PaintColor(hex: backgroundHex))
            } else {
                symbol.foregroundStyle(Color(hex: labelForegroundHex))
            }
        case .shape:
            VectorLayerView(
                geometry: effectiveShapeGeometry,
                fills: item.fills ?? item.legacyFills ?? .empty,
                stroke: item.stroke,
                automaticBackdrop: PaintColor(hex: backgroundHex)
            )
        case .path:
            if let geometry = item.geometry {
                VectorLayerView(
                    geometry: geometry,
                    fills: item.fills ?? .empty,
                    stroke: item.stroke,
                    automaticBackdrop: PaintColor(hex: backgroundHex)
                )
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func artworkImage(_ image: NSImage) -> some View {
        switch item.imageScaleMode {
        case .fill, .crop:
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .clipped()
        case .fit:
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        case .tile:
            Image(nsImage: image)
                .resizable(resizingMode: .tile)
        }
    }

    private var effectiveShapeGeometry: VectorGeometry {
        if case .ellipse = item.geometry { return .ellipse }
        return .rectangle(cornerRadius: item.cornerRadius)
    }

    private var textFrameAlignment: Alignment {
        switch item.textAlignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private var effectiveLabelBackgroundHex: String {
        guard item.labelBackdrop != .none else { return backgroundHex }
        return AccessibleContrast.blendedHex(
            foregroundHex: item.labelBackdropHex,
            over: backgroundHex,
            alpha: 0.88
        )
    }

    private var labelForegroundHex: String {
        guard item.labelTextColorIsAutomatic else { return item.labelTextHex }
        return AccessibleContrast.foregroundHex(backgroundHex: effectiveLabelBackgroundHex)
    }

    private var boundaryHex: String {
        AccessibleContrast.foregroundHex(backgroundHex: backgroundHex)
    }

    @ViewBuilder
    private var icon: some View {
        switch item.kind {
        case .application:
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
            } else if item.sourcePath == nil {
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.21, green: 0.34, blue: 0.95), Color(red: 0.49, green: 0.29, blue: 0.96)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(Color(hex: AccessibleContrast.lightForegroundHex))
                    }
                    .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
                    .accessibilityLabel("Application not selected")
            } else {
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.21, green: 0.34, blue: 0.95), Color(red: 0.49, green: 0.29, blue: 0.96)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: size * 0.42, weight: .medium))
                            .foregroundStyle(.white.opacity(0.94))
                    }
                    .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
            }
        case .applicationsLink:
            Image(nsImage: NSWorkspace.shared.icon(forFile: "/Applications"))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
        case .file, .folder, .symlink:
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
            } else {
                Image(systemName: item.systemImage)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.blue)
                    .padding(8)
            }
        case .image, .text, .symbol, .shape, .path:
            EmptyView()
        }
    }
}

/// The editor-only visual workspace behind the Finder mockup. Nothing drawn here is part of the
/// Finder background or the generated disk image.
struct WorkspaceArtboardView: View {
    let source: WorkspaceArtboardSource
    let colorHex: String
    let gradientID: String
    let image: NSImage?
    let imageScaleMode: ImageScaleMode
    let webURL: URL?
    let appearance: PreviewAppearance
    var fills: PaintStack? = nil
    var onWebLoadingChange: (Bool) -> Void = { _ in }
    var onWebFailure: (Error) -> Void = { _ in }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let fills {
                    FillStackView(stack: fills)
                        .environment(\.paintRenderQuality, .interactive)
                        .environment(\.generatedPaintRenderer, workspaceGeneratedPaintRenderer.withFallback(.builtIn))
                } else {
                    Color(hex: colorHex)
                    content(size: proxy.size)
                }
                appearanceOverlay
            }
        }
        .environment(\.colorScheme, colorScheme)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var workspaceGeneratedPaintRenderer: GeneratedPaintRenderer {
        let currentAppearance = appearance
        let loadingChange = onWebLoadingChange
        let failure = onWebFailure
        return GeneratedPaintRenderer { paint, _ in
            guard paint.generator == .webPage,
                  let value = paint.webURL,
                  let url = URL(string: value) else { return nil }
            return AnyView(
                WebBackgroundView(
                    url: url,
                    appearance: currentAppearance,
                    onLoadingChange: loadingChange,
                    onFailure: failure
                )
            )
        }
    }

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        switch source {
        case .color:
            EmptyView()
        case .gradient:
            ArtboardGradientView(gradient: ArtboardGradient.preset(id: gradientID))
        case .image, .desktop:
            if let image {
                ScaledBackgroundImage(image: image, mode: imageScaleMode, size: size)
            }
        case .web:
            if let webURL {
                WebBackgroundView(
                    url: webURL,
                    appearance: appearance,
                    onLoadingChange: onWebLoadingChange,
                    onFailure: onWebFailure
                )
            }
        }
    }

    @ViewBuilder
    private var appearanceOverlay: some View {
        switch colorScheme {
        case .light:
            Color.white.opacity(0.10)
                .blendMode(.softLight)
        case .dark:
            Color.black.opacity(0.24)
                .blendMode(.multiply)
        @unknown default:
            EmptyView()
        }
    }

    private var colorScheme: ColorScheme {
        switch appearance {
        case .light: .light
        case .dark: .dark
        case .system: NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        }
    }
}

private struct ScaledBackgroundImage: View {
    let image: NSImage
    let mode: ImageScaleMode
    let size: CGSize

    @ViewBuilder
    var body: some View {
        switch mode {
        case .fill, .crop:
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        case .fit:
            Color.black.opacity(0.06)
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size.width, height: size.height)
        case .tile:
            Image(nsImage: image)
                .resizable(resizingMode: .tile)
                .frame(width: size.width, height: size.height)
                .clipped()
        }
    }
}

struct FinderBackgroundView: View {
    let style: BackgroundStyle
    let accentHex: String
    let volumeName: String
    let canvasWidth: Double
    let canvasHeight: Double
    let showGrain: Bool
    let showInstruction: Bool
    let customImage: NSImage?
    let imageScaleMode: ImageScaleMode
    let source: FinderBackgroundSource
    let colorHex: String
    var gradientID: String = ArtboardGradient.defaultID
    let webURL: String

    private var accent: Color { Color(hex: accentHex) }

    private func generatedForeground(atX x: Double, y: Double, preferredHex: String? = nil) -> Color {
        let background = FinderBackgroundContrast.approximateHex(
            source: source,
            style: style,
            colorHex: colorHex,
            gradientID: gradientID,
            x: x,
            y: y,
            width: canvasWidth,
            height: canvasHeight
        )
        return Color(hex: AccessibleContrast.foregroundHex(backgroundHex: background, preferredHex: preferredHex))
    }

    var body: some View {
        ZStack {
            finderBackground
            if showGrain { GrainOverlay().opacity(0.15) }
        }
        .frame(width: canvasWidth, height: canvasHeight)
    }

    @ViewBuilder
    private var finderBackground: some View {
        switch source {
        case .template:
            base
            artwork
        case .color:
            Color(hex: colorHex)
        case .gradient:
            ArtboardGradientView(gradient: ArtboardGradient.preset(id: gradientID))
        case .image, .desktop:
            if let customImage {
                customBackground(customImage)
            } else {
                Color(hex: colorHex)
            }
        case .web:
            if let url = URL(string: webURL), !webURL.isEmpty {
                WebBackgroundView(url: url)
            } else {
                Color(hex: colorHex)
            }
        }
    }

    @ViewBuilder
    private func customBackground(_ image: NSImage) -> some View {
        switch imageScaleMode {
        case .fill, .crop:
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: canvasWidth, height: canvasHeight)
                .clipped()
        case .fit:
            Color.black.opacity(0.06)
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: canvasWidth, height: canvasHeight)
        case .tile:
            Image(nsImage: image)
                .resizable(resizingMode: .tile)
                .frame(width: canvasWidth, height: canvasHeight)
                .clipped()
        }
    }

    @ViewBuilder
    private var base: some View {
        switch style {
        case .blueprint:
            Color(red: 0.95, green: 0.95, blue: 0.93)
        case .glass:
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.19, blue: 0.38), Color(red: 0.18, green: 0.54, blue: 0.74), Color(red: 0.53, green: 0.82, blue: 0.89)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .aurora:
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.03, blue: 0.22), Color(red: 0.18, green: 0.07, blue: 0.38), Color(red: 0.03, green: 0.25, blue: 0.34)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .editorial:
            Color(red: 0.95, green: 0.91, blue: 0.83)
        case .minimal:
            LinearGradient(colors: [.white, Color(red: 0.94, green: 0.95, blue: 0.97)], startPoint: .top, endPoint: .bottom)
        }
    }

    @ViewBuilder
    private var artwork: some View {
        switch style {
        case .blueprint:
            HStack(spacing: 0) {
                ZStack {
                    accent
                    EtchedBirdArtwork()
                        .frame(width: 300, height: 430)
                        .offset(x: -24, y: 28)
                }
                .frame(width: 232)
                Rectangle().fill(.black.opacity(0.75)).frame(width: 2)
                ZStack(alignment: .topLeading) {
                    Color.clear
                    VStack(alignment: .leading, spacing: 9) {
                        Text(volumeName)
                            .font(.system(size: 31, weight: .bold, design: .rounded))
                            .foregroundStyle(generatedForeground(atX: 380, y: 58))
                        Rectangle().fill(generatedForeground(atX: 380, y: 90)).frame(height: 1)
                            .overlay(alignment: .leading) {
                                Diamond().fill(accent).frame(width: 12, height: 12)
                            }
                        Text("OPEN  ·  DRAG  ·  DONE")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(generatedForeground(atX: 380, y: 112))
                    }
                    .padding(.top, 38)
                    .padding(.horizontal, 30)
                    if showInstruction {
                        VStack(spacing: 8) {
                            Rectangle().fill(generatedForeground(atX: 380, y: 345)).frame(height: 1)
                            Text("DRAG ONTO APPLICATIONS TO INSTALL")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .tracking(1.7)
                                .foregroundStyle(generatedForeground(atX: 430, y: 370))
                        }
                        .padding(.horizontal, 30)
                        .padding(.bottom, 25)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
        case .glass:
            ZStack {
                Circle().fill(.cyan.opacity(0.42)).frame(width: 280).blur(radius: 42).offset(x: 220, y: -130)
                Circle().fill(Color(hex: accentHex).opacity(0.38)).frame(width: 220).blur(radius: 50).offset(x: -250, y: 150)
            }
        case .aurora:
            ZStack {
                Ellipse().fill(.purple.opacity(0.72)).frame(width: 430, height: 190).blur(radius: 55).rotationEffect(.degrees(-20)).offset(x: -170, y: -110)
                Ellipse().fill(.cyan.opacity(0.55)).frame(width: 410, height: 160).blur(radius: 60).rotationEffect(.degrees(18)).offset(x: 210, y: 100)
                Ellipse().fill(.pink.opacity(0.42)).frame(width: 330, height: 120).blur(radius: 48).offset(x: 0, y: 170)
                if showInstruction {
                    Text("MOVE TO APPLICATIONS")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .tracking(2.2)
                        .foregroundStyle(generatedForeground(atX: canvasWidth / 2, y: canvasHeight / 2 + 160, preferredHex: "FFFFFF"))
                        .offset(y: 160)
                }
            }
        case .editorial:
            ZStack(alignment: .topLeading) {
                Rectangle().fill(accent).frame(width: 18).padding(.leading, 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("INSTALLATION")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(2)
                        .foregroundStyle(generatedForeground(atX: 150, y: 42))
                    Text(volumeName.uppercased())
                        .font(.system(size: 34, weight: .black, design: .serif))
                        .foregroundStyle(generatedForeground(atX: 180, y: 80))
                    Text("A simple move from here to there.")
                        .font(.system(size: 13, design: .serif))
                        .foregroundStyle(generatedForeground(atX: 180, y: 122))
                }
                .padding(.leading, 72)
                .padding(.top, 34)
                Rectangle().fill(.black.opacity(0.68)).frame(width: 2, height: 205).offset(x: 622, y: 32)
                if showInstruction {
                    Text("01  OPEN    02  DRAG    03  LAUNCH")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(generatedForeground(atX: 220, y: 372))
                        .offset(x: 72, y: 362)
                }
            }
        case .minimal:
            ZStack {
                RoundedRectangle(cornerRadius: 28)
                    .fill(.white.opacity(0.58))
                    .frame(width: 520, height: 250)
                    .overlay { RoundedRectangle(cornerRadius: 28).stroke(.black.opacity(0.06)) }
                if showInstruction {
                    Text("Drag your app to Applications")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(generatedForeground(atX: canvasWidth / 2, y: canvasHeight / 2 + 158))
                        .offset(y: 158)
                }
            }
        }
    }
}

struct EtchedBirdArtwork: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                RavenSilhouette()
                    .fill(Color.black.opacity(0.96))

                Canvas { context, size in
                    for index in 0..<58 {
                        let y = CGFloat(index) * 8 - 30
                        let offset = CGFloat((index * 19) % 42)
                        var hatch = Path()
                        hatch.move(to: CGPoint(x: -80 + offset, y: y + 48))
                        hatch.addCurve(
                            to: CGPoint(x: size.width + 70, y: y - 36),
                            control1: CGPoint(x: size.width * 0.28, y: y + 18),
                            control2: CGPoint(x: size.width * 0.72, y: y - 64)
                        )
                        context.stroke(
                            hatch,
                            with: .color(.white.opacity(index.isMultiple(of: 4) ? 0.95 : 0.7)),
                            lineWidth: index.isMultiple(of: 5) ? 2.8 : 1.25
                        )
                    }
                }
                .mask { RavenSilhouette().padding(2) }

                Canvas { context, size in
                    let contours: [(CGPoint, CGPoint, CGPoint, CGPoint)] = [
                        (CGPoint(x: size.width * 0.08, y: size.height * 0.78), CGPoint(x: size.width * 0.22, y: size.height * 0.58), CGPoint(x: size.width * 0.46, y: size.height * 0.52), CGPoint(x: size.width * 0.60, y: size.height * 0.68)),
                        (CGPoint(x: size.width * 0.04, y: size.height * 0.87), CGPoint(x: size.width * 0.25, y: size.height * 0.70), CGPoint(x: size.width * 0.50, y: size.height * 0.70), CGPoint(x: size.width * 0.69, y: size.height * 0.87)),
                        (CGPoint(x: size.width * 0.34, y: size.height * 0.43), CGPoint(x: size.width * 0.46, y: size.height * 0.32), CGPoint(x: size.width * 0.61, y: size.height * 0.31), CGPoint(x: size.width * 0.73, y: size.height * 0.38)),
                        (CGPoint(x: size.width * 0.27, y: size.height * 0.50), CGPoint(x: size.width * 0.43, y: size.height * 0.43), CGPoint(x: size.width * 0.58, y: size.height * 0.45), CGPoint(x: size.width * 0.72, y: size.height * 0.54))
                    ]
                    for contour in contours {
                        var feather = Path()
                        feather.move(to: contour.0)
                        feather.addCurve(to: contour.3, control1: contour.1, control2: contour.2)
                        context.stroke(feather, with: .color(.white.opacity(0.92)), lineWidth: 3)
                    }
                }
                .mask { RavenSilhouette().padding(2) }

                Circle()
                    .fill(.white)
                    .frame(width: 16, height: 16)
                    .overlay { Circle().fill(.black).frame(width: 6, height: 6) }
                    .position(x: proxy.size.width * 0.70, y: proxy.size.height * 0.30)
            }
        }
    }
}

struct RavenSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: -w * 0.06, y: h * 1.04))
        path.addCurve(
            to: CGPoint(x: w * 0.18, y: h * 0.48),
            control1: CGPoint(x: w * 0.00, y: h * 0.82),
            control2: CGPoint(x: w * 0.04, y: h * 0.58)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.49, y: h * 0.24),
            control1: CGPoint(x: w * 0.27, y: h * 0.34),
            control2: CGPoint(x: w * 0.37, y: h * 0.25)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.75, y: h * 0.24),
            control1: CGPoint(x: w * 0.59, y: h * 0.18),
            control2: CGPoint(x: w * 0.70, y: h * 0.19)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.84, y: h * 0.31),
            control1: CGPoint(x: w * 0.80, y: h * 0.26),
            control2: CGPoint(x: w * 0.82, y: h * 0.28)
        )
        path.addLine(to: CGPoint(x: w * 1.08, y: h * 0.35))
        path.addQuadCurve(
            to: CGPoint(x: w * 0.83, y: h * 0.41),
            control: CGPoint(x: w * 0.96, y: h * 0.42)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.76, y: h * 0.53),
            control1: CGPoint(x: w * 0.81, y: h * 0.45),
            control2: CGPoint(x: w * 0.78, y: h * 0.49)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.89, y: h * 1.04),
            control1: CGPoint(x: w * 0.90, y: h * 0.68),
            control2: CGPoint(x: w * 0.94, y: h * 0.86)
        )
        path.closeSubpath()
        return path
    }
}

struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

struct GrainOverlay: View {
    var body: some View {
        Canvas { context, size in
            for index in 0..<650 {
                let x = pseudoRandom(index * 17 + 3) * size.width
                let y = pseudoRandom(index * 29 + 11) * size.height
                let alpha = 0.08 + pseudoRandom(index * 7) * 0.16
                context.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: 1.1, height: 1.1)),
                    with: .color(.black.opacity(alpha))
                )
            }
        }
        .blendMode(.multiply)
        .allowsHitTesting(false)
    }

    private func pseudoRandom(_ seed: Int) -> Double {
        let value = sin(Double(seed) * 12.9898) * 43758.5453
        return value - floor(value)
    }
}

private final class BackgroundWebView: WKWebView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct WebBackgroundView: NSViewRepresentable {
    let url: URL
    var appearance: PreviewAppearance = .system
    var onLoadingChange: (Bool) -> Void = { _ in }
    var onFailure: (Error) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = BackgroundWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.setValue(false, forKey: "drawsBackground")
        updateAppearance(of: view)
        context.coordinator.load(url, in: view)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        updateAppearance(of: view)
        context.coordinator.load(url, in: view)
    }

    private func updateAppearance(of view: WKWebView) {
        switch appearance {
        case .light: view.appearance = NSAppearance(named: .aqua)
        case .dark: view.appearance = NSAppearance(named: .darkAqua)
        case .system: view.appearance = nil
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebBackgroundView
        private var requestedURL: URL?

        init(parent: WebBackgroundView) {
            self.parent = parent
        }

        func load(_ url: URL, in view: WKWebView) {
            guard requestedURL != url else { return }
            requestedURL = url
            view.load(URLRequest(url: url))
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.onLoadingChange(true)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.onLoadingChange(false)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            report(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            report(error)
        }

        private func report(_ error: Error) {
            parent.onLoadingChange(false)
            parent.onFailure(error)
        }
    }
}
