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

/// Installs a real AppKit cursor rect beneath the transparent placement target. Direct `NSCursor.set()`
/// calls are immediately overwritten when SwiftUI rebuilds cursor rects, while this stays authoritative
/// and can update the cursor even when the tool changes without pointer movement.
private struct PlacementCursorRegion: NSViewRepresentable {
    let usesIBeam: Bool
    let arrowRegions: [CGRect]

    func makeNSView(context: Context) -> PlacementCursorNSView {
        PlacementCursorNSView()
    }

    func updateNSView(_ nsView: PlacementCursorNSView, context: Context) {
        nsView.update(usesIBeam: usesIBeam, arrowRegions: arrowRegions)
    }

    static func dismantleNSView(_ nsView: PlacementCursorNSView, coordinator: ()) {
        nsView.restoreArrowIfNeeded()
    }
}

private struct TextControlClickRegion: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> TextControlClickNSView {
        let view = TextControlClickNSView()
        view.action = action
        return view
    }

    func updateNSView(_ nsView: TextControlClickNSView, context: Context) {
        nsView.action = action
    }
}

private final class TextControlClickNSView: NSView {
    var action: () -> Void = {}

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let event = NSApp.currentEvent,
              event.type == .leftMouseDown || event.type == .rightMouseDown,
              event.modifierFlags.contains(.control) else { return nil }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        action()
    }

    override func rightMouseDown(with event: NSEvent) {
        action()
    }
}

private final class PlacementCursorNSView: NSView {
    private var usesIBeam = false
    private var arrowRegions: [CGRect] = []

    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: usesIBeam ? .iBeam : .arrow)
        if usesIBeam {
            for region in arrowRegions {
                addCursorRect(region, cursor: .arrow)
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    func update(usesIBeam: Bool, arrowRegions: [CGRect]) {
        guard self.usesIBeam != usesIBeam || self.arrowRegions != arrowRegions else { return }
        self.usesIBeam = usesIBeam
        self.arrowRegions = arrowRegions
        window?.invalidateCursorRects(for: self)
        guard let mouseLocation else { return }
        let usesArrow = arrowRegions.contains { $0.contains(mouseLocation) }
        (usesIBeam && !usesArrow ? NSCursor.iBeam : NSCursor.arrow).set()
    }

    func restoreArrowIfNeeded() {
        if mouseLocation != nil { NSCursor.arrow.set() }
    }

    private var mouseLocation: CGPoint? {
        guard let window else { return nil }
        let location = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return bounds.contains(location) ? location : nil
    }
}

/// The Finder window mockup. Every visible layer, including the install Arrow, renders through the
/// layer tree and `InstallerItemView`; the Finder background renders from its paint stack.
struct FinderWindowPreview: View {
    let style: BackgroundStyle
    let accentHex: String
    let volumeName: String
    let canvasWidth: Double
    let canvasHeight: Double
    let items: [CanvasItem]
    let layerTree: LayerTree
    let iconSize: Double
    let textSize: Double
    let showInstruction: Bool
    var finderBackgroundVisible: Bool = true
    var finderBackgroundOpacity: Double = 1
    let finderBackgroundFills: PaintStack
    let selectedItemIDs: Set<UUID>
    var resizeHandleItemID: UUID? = nil
    var editingTextItemID: UUID? = nil
    var editingTextDraft = ""
    var onBeginTextEditing: ((UUID) -> Void)? = nil
    var onUpdateTextDraft: ((String) -> Void)? = nil
    var onFinishTextEditing: (() -> Void)? = nil
    var finderPreviewAppearance: PreviewAppearance = .system
    var iconProvider: ((CanvasItem) -> NSImage?)? = nil
    var labelBackgroundProvider: ((CanvasItem) -> String)? = nil
    var itemGesture: ((CanvasItem) -> AnyGesture<DragGesture.Value>)?
    var resizeGesture: ((CanvasItem, ResizeHandle) -> AnyGesture<DragGesture.Value>)? = nil
    var onSelectBackground: (() -> Void)? = nil
    var onCanvasTap: ((CGPoint) -> Void)? = nil
    var onVolumeNameChange: ((String) -> Void)? = nil
    var onCancelEditing: (() -> Void)? = nil
    var onSelect: ((UUID) -> Void)?
    var usesTextPlacementCursor = false

    @State private var hoveredItemID: UUID?
    @State private var placementHoverLocation: CGPoint?

    private var itemsBackToFront: [CanvasItem] {
        let lookup = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return layerTree.leavesBackToFront.compactMap { leaf in
            guard case .layer(let id) = leaf,
                  let item = lookup[id],
                  layerTree.isEffectivelyVisible(id, isLayerVisible: { lookup[$0]?.isVisible ?? true }) else {
                return nil
            }
            return item
        }
    }

    private var itemCursorArrowRegions: [CGRect] {
        itemsBackToFront.compactMap { item in
            guard item.isVisible && (!item.isInstallInstruction || showInstruction) else { return nil }
            let size = interactionSize(for: item)
            return CGRect(
                x: CGFloat(item.x) - size.width / 2,
                y: CGFloat(item.y) - size.height / 2,
                width: size.width,
                height: size.height
            )
        }
    }

    private func interactionSize(for item: CanvasItem) -> CGSize {
        if item.kind.isArtwork {
            return CGSize(width: max(item.width, 24) + 12, height: max(item.height, 24) + 12)
        }
        return FinderItemLayout.frameSize(for: item, iconSize: iconSize, textSize: textSize)
    }

    private func updatePlacementCursor(at location: CGPoint?) {
        guard usesTextPlacementCursor, let location else {
            NSCursor.arrow.set()
            return
        }
        let isOverItem = itemCursorArrowRegions.contains { $0.contains(location) }
        (isOverItem ? NSCursor.arrow : NSCursor.iBeam).set()
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            ZStack(alignment: .topLeading) {
                Color.white

                if finderBackgroundVisible {
                    FillStackView(stack: finderBackgroundFills)
                        .environment(\.paintRenderQuality, .interactive)
                        .environment(\.generatedPaintRenderer, finderGeneratedPaintRenderer.withFallback(.builtIn))
                        .frame(width: canvasWidth, height: canvasHeight)
                        .opacity(min(1, max(0, finderBackgroundOpacity)))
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
                    .background {
                        PlacementCursorRegion(
                            usesIBeam: usesTextPlacementCursor,
                            arrowRegions: itemCursorArrowRegions
                        )
                    }
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            placementHoverLocation = location
                            updatePlacementCursor(at: location)
                        case .ended:
                            placementHoverLocation = nil
                            NSCursor.arrow.set()
                        }
                    }
                    .onChange(of: usesTextPlacementCursor) { _, _ in
                        updatePlacementCursor(at: placementHoverLocation)
                    }
                    .onDisappear {
                        placementHoverLocation = nil
                        NSCursor.arrow.set()
                    }

                ForEach(itemsBackToFront) { item in
                    if item.isVisible && (!item.isInstallInstruction || showInstruction) {
                        let itemSize = interactionSize(for: item)
                        let itemWidth = itemSize.width
                        let itemHeight = itemSize.height
                        let isEditingText = editingTextItemID == item.id && item.kind == .text
                        let effectiveBackground = labelBackgroundProvider?(item) ?? backgroundHex(atX: item.x, y: item.y)
                        ZStack {
                            if isEditingText {
                                InstallerItemView(
                                    item: item,
                                    size: iconSize,
                                    textSize: textSize,
                                    isSelected: false,
                                    isHovered: false,
                                    appIcon: iconProvider?(item),
                                    backgroundHex: effectiveBackground,
                                    editingTextDraft: editingTextDraft,
                                    onUpdateTextDraft: onUpdateTextDraft,
                                    onFinishTextEditing: onFinishTextEditing
                                )
                                .frame(width: itemWidth, height: itemHeight)
                            } else {
                                InstallerItemView(
                                    item: item,
                                    size: iconSize,
                                    textSize: textSize,
                                    isSelected: selectedItemIDs.contains(item.id),
                                    isHovered: hoveredItemID == item.id,
                                    appIcon: iconProvider?(item),
                                    backgroundHex: effectiveBackground
                                )
                                .frame(width: itemWidth, height: itemHeight)
                                .contentShape(Rectangle())
                                .overlay {
                                    if item.kind == .text, let onBeginTextEditing {
                                        TextControlClickRegion {
                                            onBeginTextEditing(item.id)
                                        }
                                    }
                                }
                                .onTapGesture { onSelect?(item.id) }
                                .textDoubleClick(item: item, action: onBeginTextEditing)
                                .onHover { hovering in
                                    hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
                                }
                                .applyGesture(itemGesture?(item))

                                if resizeHandleItemID == item.id, let resizeGesture {
                                    ResizeHandles(
                                        item: item,
                                        contrastHex: AccessibleContrast.foregroundHex(backgroundHex: effectiveBackground),
                                        gestureProvider: resizeGesture
                                    )
                                    .frame(width: itemWidth, height: itemHeight)
                                }
                            }
                        }
                        .frame(width: itemWidth, height: itemHeight)
                        .onContinuousHover { phase in
                            if case .active = phase {
                                NSCursor.arrow.set()
                            }
                        }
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
            fills: finderBackgroundFills,
            style: style,
            x: x,
            y: y,
            width: canvasWidth,
            height: canvasHeight
        )
    }

    private var finderGeneratedPaintRenderer: GeneratedPaintRenderer {
        let fallbackStyle = style
        let fallbackAccent = accentHex
        let instructionVisible = showInstruction
        return GeneratedPaintRenderer { paint, size in
            switch paint.generator {
            case .finderTemplate:
                return AnyView(
                    FinderBackgroundView(
                        style: paint.templateStyle ?? fallbackStyle,
                        accentHex: paint.templateAccentHex ?? fallbackAccent,
                        canvasWidth: size.width,
                        canvasHeight: size.height,
                        showInstruction: instructionVisible
                    )
                )
            case .webPage:
                guard let value = paint.webURL, !value.isEmpty, let url = URL(string: value) else { return nil }
                return AnyView(WebBackgroundView(url: url))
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

    @ViewBuilder
    func textDoubleClick(item: CanvasItem, action: ((UUID) -> Void)?) -> some View {
        if item.kind == .text, let action {
            highPriorityGesture(
                TapGesture(count: 2)
                    .onEnded { action(item.id) }
            )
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

/// Layout of a Finder item (icon above its label) in the designer. Finder positions an item by its
/// icon's center, while the designer centers the icon-and-label stack on the item's position, so
/// exports shift by `iconCenterOffset` to land icons where the design shows them.
enum FinderItemLayout {
    static let iconLabelSpacing: CGFloat = 7
    /// Finder draws icon labels in dark text on every custom background, whatever its color.
    static let labelTextHex = "000000"
    static let labelHorizontalPadding: CGFloat = 3
    static let labelVerticalPadding: CGFloat = 1
    /// How far a label plate extends past the label's padded text. The plate is drawn outward, so
    /// adding one never moves the icon or label, just as it can't move Finder's.
    static let plateHorizontalOutset: CGFloat = 7
    static let plateVerticalOutset: CGFloat = 4
    static let plateCornerRadius: CGFloat = 6

    static func labelHeight(textSize: Double) -> CGFloat {
        let font = NSFont.systemFont(ofSize: textSize, weight: .medium)
        return NSLayoutManager().defaultLineHeight(for: font) + 2 * labelVerticalPadding
    }

    /// The frame the canvas gives a Finder item, centered on its position.
    static func frameSize(for item: CanvasItem, iconSize: Double, textSize: Double) -> CGSize {
        CGSize(
            width: (item.width > 0 ? item.width : iconSize) + 48,
            height: (item.height > 0 ? item.height : iconSize) + textSize + 34
        )
    }

    /// Distance from the item's position (the stack's center) up to the icon's center.
    static func iconCenterOffset(textSize: Double) -> Double {
        Double((iconLabelSpacing + labelHeight(textSize: textSize)) / 2)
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
    var editingTextDraft: String? = nil
    var onUpdateTextDraft: ((String) -> Void)? = nil
    var onFinishTextEditing: (() -> Void)? = nil
    /// Export mode for Finder items: lays the item out exactly as the canvas does but draws only its
    /// label plate, because Finder itself draws the icon and label over the exported background.
    var drawsOnlyLabelPlate = false

    var body: some View {
        Group {
            if item.kind.isArtwork {
                artworkContent
                    .frame(width: max(item.width, 24), height: max(item.height, 24))
                    .padding(6)
                    .overlay(selectionBorder)
            } else {
                VStack(spacing: FinderItemLayout.iconLabelSpacing) {
                    Group {
                        if drawsOnlyLabelPlate { Color.clear } else { icon }
                    }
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
            .foregroundStyle(drawsOnlyLabelPlate ? Color.clear : Color(hex: FinderItemLayout.labelTextHex))

        label
            .padding(.horizontal, FinderItemLayout.labelHorizontalPadding)
            .padding(.vertical, FinderItemLayout.labelVerticalPadding)
            .background {
                if item.hasLabelPlate, let fills = item.fills {
                    FillStackView(stack: fills)
                        .clipShape(RoundedRectangle(cornerRadius: FinderItemLayout.plateCornerRadius, style: .continuous))
                        .padding(.horizontal, -FinderItemLayout.plateHorizontalOutset)
                        .padding(.vertical, -FinderItemLayout.plateVerticalOutset)
                }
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
            } else if let defaultFills = item.defaultFills, !defaultFills.isVisuallyEmpty {
                FillStackView(stack: defaultFills)
                    .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
            } else if let appIcon {
                artworkImage(appIcon)
                    .clipShape(RoundedRectangle(cornerRadius: item.cornerRadius, style: .continuous))
            } else {
                ContentUnavailableView("Choose Image", systemImage: "photo", description: Text("Select this layer in the inspector"))
            }
        case .text:
            if let editingTextDraft, let onUpdateTextDraft, let onFinishTextEditing {
                InlineTextEditor(
                    item: item,
                    backgroundHex: backgroundHex,
                    draft: editingTextDraft,
                    onChange: onUpdateTextDraft,
                    onFinish: onFinishTextEditing
                )
            } else {
                let text = Text(item.label)
                    .font(item.fontFamily == "System" ? .system(size: item.fontSize) : .custom(item.fontFamily, size: item.fontSize))
                    .fontWeight(item.fontWeight.fontWeight)
                    .tracking(item.letterSpacing)
                    .lineSpacing(item.lineSpacing)
                    .multilineTextAlignment(item.textAlignment.textAlignment)
                    .frame(maxWidth: .infinity, alignment: textFrameAlignment)
                let fills = item.fills ?? item.defaultFills ?? .empty
                if !fills.isVisuallyEmpty {
                    text.foregroundPaintStack(fills, automaticBackdrop: PaintColor(hex: backgroundHex))
                } else {
                    text.foregroundStyle(.clear)
                }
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
                fills: item.fills ?? item.defaultFills ?? .empty,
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

    private var labelForegroundHex: String {
        guard item.labelTextColorIsAutomatic else { return item.labelTextHex }
        return AccessibleContrast.foregroundHex(backgroundHex: backgroundHex)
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
            } else if item.sourcePath == nil {
                PlaceholderApplicationIcon(
                    glyphWeight: .semibold,
                    glyphColor: Color(hex: AccessibleContrast.lightForegroundHex)
                )
                .accessibilityLabel("Application not selected")
            } else {
                PlaceholderApplicationIcon(glyphWeight: .medium, glyphColor: .white.opacity(0.94))
            }
        case .applicationsLink:
            Image(nsImage: NSWorkspace.shared.icon(forFile: "/Applications"))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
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

/// The canvas stand-in for an application icon, drawn on the macOS app icon grid exactly like
/// `Resources/AppIcon.svg`: an 824/1024 body centered in the icon frame, continuous corners of
/// 185.4/824, and the system icon drop shadow inside the transparent margin. Real icons (and the
/// Applications folder beside this one) leave the same margin, so the placeholder reads at the
/// same optical size and weight instead of filling its frame edge to edge.
private struct PlaceholderApplicationIcon: View {
    static let bodyFraction: CGFloat = 824.0 / 1024.0
    static let cornerFraction: CGFloat = 185.4 / 824.0

    let glyphWeight: Font.Weight
    let glyphColor: Color

    var body: some View {
        GeometryReader { proxy in
            let canvas = min(proxy.size.width, proxy.size.height)
            let side = canvas * Self.bodyFraction
            RoundedRectangle(cornerRadius: side * Self.cornerFraction, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color(hex: "405FF5"), location: 0),
                            .init(color: Color(hex: "5853F3"), location: 0.52),
                            .init(color: Color(hex: "7445EE"), location: 1),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: side * 0.42, weight: glyphWeight))
                        .foregroundStyle(glyphColor)
                }
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.25), radius: canvas * 16 / 1024, y: canvas * 7 / 1024)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

/// The editor-only visual workspace behind the Finder mockup. Nothing drawn here is part of the
/// Finder background or the generated disk image.
struct WorkspaceArtboardView: View {
    let fills: PaintStack
    let appearance: PreviewAppearance
    var onWebLoadingChange: (Bool) -> Void = { _ in }
    var onWebFailure: (Error) -> Void = { _ in }

    var body: some View {
        ZStack {
            FillStackView(stack: fills)
                .environment(\.paintRenderQuality, .interactive)
                .environment(\.generatedPaintRenderer, workspaceGeneratedPaintRenderer.withFallback(.builtIn))
            appearanceOverlay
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

/// Renders the generated Finder template artwork (`GeneratedPaint.finderTemplate`) for a style.
struct FinderBackgroundView: View {
    let style: BackgroundStyle
    let accentHex: String
    let canvasWidth: Double
    let canvasHeight: Double
    let showInstruction: Bool

    private var accent: Color { Color(hex: accentHex) }

    var body: some View {
        ZStack {
            base
            artwork
        }
        .frame(width: canvasWidth, height: canvasHeight)
    }

    @ViewBuilder
    private var base: some View {
        switch style {
        case .paper:
            LinearGradient(colors: [Color(hex: "E9E9EC"), Color(hex: "DFDFE3")], startPoint: .top, endPoint: .bottom)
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
            Color.white
        }
    }

    @ViewBuilder
    private var artwork: some View {
        switch style {
        case .paper:
            PaperSheetArtwork(canvasWidth: canvasWidth, canvasHeight: canvasHeight, showInstruction: showInstruction)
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
            }
        case .editorial:
            ZStack(alignment: .topLeading) {
                Color.clear
                Rectangle().fill(accent).frame(width: 18).padding(.leading, 32)
                Rectangle().fill(.black.opacity(0.68)).frame(width: 2, height: 205).offset(x: 622, y: 32)
            }
        case .minimal:
            // Nothing but white: Minimal adds no artwork.
            EmptyView()
        }
    }
}

/// Paper's artwork: a near-white sheet with a folded top-right corner on a soft gray desk, a rounded
/// gray glyph that heads the title column, and rounded rules flanking the install instruction. The
/// title, tagline, and instruction themselves are editable template text layers.
struct PaperSheetArtwork: View {
    let canvasWidth: Double
    let canvasHeight: Double
    let showInstruction: Bool

    static let glyphGray = Color(hex: "B3B3B3")
    static let ruleGray = Color(hex: "C8C8CC")
    static let glyphSize: CGFloat = 42
    static let contentInset: CGFloat = 34
    static let ruleLength: CGFloat = 140

    /// The sheet's frame, inset from the window edges so the gray desk frames it.
    static func sheetRect(width: Double, height: Double) -> CGRect {
        CGRect(x: 28, y: 22, width: max(0, width - 56), height: max(0, height - 44))
    }

    var body: some View {
        let sheet = Self.sheetRect(width: canvasWidth, height: canvasHeight)
        let fold = min(58, sheet.width / 3, sheet.height / 3)
        let inset = Self.contentInset
        ZStack(alignment: .topLeading) {
            Color.clear
            FoldedSheetShape(fold: fold, cornerRadius: 14)
                .fill(LinearGradient(
                    colors: [Color(hex: "F1F1F2"), Color(hex: "F8F8F9")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
                .shadow(color: .black.opacity(0.10), radius: 0.6, y: 0.5)
                .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
                .frame(width: sheet.width, height: sheet.height)
                .offset(x: sheet.minX, y: sheet.minY)
            FoldFlapShape()
                .fill(LinearGradient(
                    colors: [.white, Color(hex: "E4E4E7")],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                ))
                .shadow(color: .black.opacity(0.15), radius: 5, x: -1.5, y: 2.5)
                .frame(width: fold, height: fold)
                .offset(x: sheet.maxX - fold, y: sheet.minY)
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Self.glyphGray)
                .frame(width: Self.glyphSize, height: Self.glyphSize)
                .offset(x: sheet.minX + inset, y: sheet.minY + 32)
            if showInstruction {
                Capsule().fill(Self.ruleGray)
                    .frame(width: Self.ruleLength, height: 6)
                    .offset(x: sheet.minX + inset, y: sheet.maxY - inset - 3)
                Capsule().fill(Self.ruleGray)
                    .frame(width: Self.ruleLength, height: 6)
                    .offset(x: sheet.maxX - inset - Self.ruleLength, y: sheet.maxY - inset - 3)
            }
        }
        .frame(width: canvasWidth, height: canvasHeight, alignment: .topLeading)
    }
}

/// A rounded sheet whose top-right corner is cut along the fold diagonal.
struct FoldedSheetShape: Shape {
    let fold: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let crease: CGFloat = 3
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + cornerRadius, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX - fold, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + fold), radius: crease)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY + fold), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: crease)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: cornerRadius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: cornerRadius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX - fold, y: rect.minY), radius: cornerRadius)
        path.closeSubpath()
        return path
    }
}

/// The folded-over corner flap: a right triangle whose square corner, softly rounded, points down-left.
struct FoldFlapShape: Shape {
    func path(in rect: CGRect) -> Path {
        let top = CGPoint(x: rect.minX, y: rect.minY)
        let corner = CGPoint(x: rect.minX, y: rect.maxY)
        let end = CGPoint(x: rect.maxX, y: rect.maxY)
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.midY))
        path.addArc(tangent1End: top, tangent2End: corner, radius: 3)
        path.addArc(tangent1End: corner, tangent2End: end, radius: min(rect.width, rect.height) * 0.22)
        path.addArc(tangent1End: end, tangent2End: top, radius: 3)
        path.closeSubpath()
        return path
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
