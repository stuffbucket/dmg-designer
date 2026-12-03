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
        return CGSize(
            width: (item.width > 0 ? item.width : iconSize) + 48,
            height: (item.height > 0 ? item.height : iconSize) + textSize + 34
        )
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

    static func labelVerticalPadding(_ backdrop: LabelBackdropStyle) -> CGFloat {
        switch backdrop {
        case .none: 1
        case .pill: 4
        case .plate: 5
        }
    }

    static func labelHeight(textSize: Double, backdrop: LabelBackdropStyle) -> CGFloat {
        let font = NSFont.systemFont(ofSize: textSize, weight: .medium)
        return NSLayoutManager().defaultLineHeight(for: font) + 2 * labelVerticalPadding(backdrop)
    }

    /// Distance from the item's position (the stack's center) up to the icon's center.
    static func iconCenterOffset(textSize: Double, backdrop: LabelBackdropStyle) -> Double {
        Double((iconLabelSpacing + labelHeight(textSize: textSize, backdrop: backdrop)) / 2)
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

    var body: some View {
        Group {
            if item.kind.isArtwork {
                artworkContent
                    .frame(width: max(item.width, 24), height: max(item.height, 24))
                    .padding(6)
                    .overlay(selectionBorder)
            } else {
                VStack(spacing: FinderItemLayout.iconLabelSpacing) {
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
            label.padding(.horizontal, 3).padding(.vertical, FinderItemLayout.labelVerticalPadding(.none))
        case .pill:
            label
                .padding(.horizontal, 10)
                .padding(.vertical, FinderItemLayout.labelVerticalPadding(.pill))
                .background(Color(hex: item.labelBackdropHex).opacity(0.88), in: Capsule())
        case .plate:
            label
                .padding(.horizontal, 10)
                .padding(.vertical, FinderItemLayout.labelVerticalPadding(.plate))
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

    private func generatedForeground(atX x: Double, y: Double, preferredHex: String? = nil) -> Color {
        let background = FinderBackgroundContrast.approximateHex(
            source: .template,
            style: style,
            colorHex: "FFFFFF",
            gradientID: ArtboardGradient.defaultID,
            x: x,
            y: y,
            width: canvasWidth,
            height: canvasHeight
        )
        return Color(hex: AccessibleContrast.foregroundHex(backgroundHex: background, preferredHex: preferredHex))
    }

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
                // Title and instruction rules; their text is editable template text layers.
                ZStack(alignment: .topLeading) {
                    Color.clear
                    Rectangle().fill(generatedForeground(atX: 380, y: 69)).frame(height: 1)
                        .overlay(alignment: .leading) {
                            Diamond().fill(accent).frame(width: 12, height: 12)
                        }
                        .padding(.horizontal, 30)
                        .offset(y: 69)
                    if showInstruction {
                        Rectangle().fill(generatedForeground(atX: 380, y: 368)).frame(height: 1)
                            .padding(.horizontal, 30)
                            .offset(y: 368)
                    }
                }
                .frame(height: canvasHeight)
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
            }
        case .editorial:
            ZStack(alignment: .topLeading) {
                Color.clear
                Rectangle().fill(accent).frame(width: 18).padding(.leading, 32)
                Rectangle().fill(.black.opacity(0.68)).frame(width: 2, height: 205).offset(x: 622, y: 32)
            }
        case .minimal:
            ZStack {
                RoundedRectangle(cornerRadius: 28)
                    .fill(.white.opacity(0.58))
                    .frame(width: 520, height: 250)
                    .overlay { RoundedRectangle(cornerRadius: 28).stroke(.black.opacity(0.06)) }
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
