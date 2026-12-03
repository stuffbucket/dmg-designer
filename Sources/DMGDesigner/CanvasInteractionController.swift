import CoreGraphics
import SwiftUI

struct CanvasItemFrame: Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

/// Owns drag/resize sessions and commits one undo snapshot when each gesture ends.
@MainActor
final class CanvasInteractionController {
    private let document: DesignDocument
    private let mutations: DocumentMutationCoordinator

    private var dragOrigins: [UUID: CGPoint] = [:]
    private var gestureSnapshot: DesignConfiguration?
    private var resizeOrigin: CanvasItemFrame?
    /// True after a nudge registered its undo step, so the held key's repeats can join it.
    private var nudgeUndoIsOpen = false

    init(document: DesignDocument, mutations: DocumentMutationCoordinator) {
        self.document = document
        self.mutations = mutations
    }

    func resizeGesture(
        for item: CanvasItem,
        handle: ResizeHandle,
        scale: CGFloat
    ) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { [self] value in
                    guard let index = document.items.firstIndex(where: { $0.id == item.id }) else { return }
                    if resizeOrigin == nil {
                        resizeOrigin = CanvasItemFrame(
                            x: item.x,
                            y: item.y,
                            width: item.width > 0 ? item.width : document.iconSize,
                            height: item.height > 0 ? item.height : document.iconSize
                        )
                        gestureSnapshot = document.configuration
                    }
                    guard let origin = resizeOrigin else { return }
                    let frame = Self.resizedFrame(
                        origin: origin,
                        handle: handle,
                        translation: value.translation,
                        scale: scale,
                        locksAspectRatio: item.isAspectRatioLocked
                    )
                    document.items[index].width = frame.width
                    document.items[index].height = frame.height
                    document.items[index].x = frame.x
                    document.items[index].y = frame.y
                }
                .onEnded { [self] _ in
                    resizeOrigin = nil
                    if let snapshot = gestureSnapshot {
                        mutations.register(snapshot: snapshot, actionName: "Resize Item")
                    }
                    gestureSnapshot = nil
                }
        )
    }

    func dragGesture(for item: CanvasItem, scale: CGFloat) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { [self] value in
                    if dragOrigins.isEmpty {
                        if !document.selectedItemIDs.contains(item.id) {
                            document.selectedItemIDs = [item.id]
                        }
                        gestureSnapshot = document.configuration
                        for selectedItem in document.items where document.selectedItemIDs.contains(selectedItem.id) {
                            dragOrigins[selectedItem.id] = CGPoint(x: selectedItem.x, y: selectedItem.y)
                        }
                    }

                    let adjustedScale = max(scale, 0.01)
                    let maximumX = max(20, document.canvasWidth - 20)
                    let maximumY = max(20, document.canvasHeight - 20)
                    for (id, origin) in dragOrigins {
                        guard let index = document.items.firstIndex(where: { $0.id == id }) else { continue }
                        document.items[index].x = Self.snap(
                            min(maximumX, max(20, Double(origin.x + value.translation.width / adjustedScale)))
                        )
                        document.items[index].y = Self.snap(
                            min(maximumY, max(20, Double(origin.y + value.translation.height / adjustedScale)))
                        )
                    }
                }
                .onEnded { [self] _ in
                    dragOrigins.removeAll()
                    if let snapshot = gestureSnapshot {
                        mutations.register(snapshot: snapshot, actionName: "Move Items")
                    }
                    gestureSnapshot = nil
                }
        )
    }

    static func snap(_ value: Double) -> Double {
        (value * 2).rounded() / 2
    }

    /// Moves the selected canvas items by `offset`, skipping items inside a locked group. A held key's
    /// repeats extend the first press's undo step, so one Undo returns the whole hold. Returns false
    /// when nothing movable is selected, so the key can go elsewhere.
    @discardableResult
    func nudgeSelection(by offset: CGVector, isRepeat: Bool = false) -> Bool {
        let layerTree = document.layerTree
        let indices = document.items.indices.filter { index in
            let id = document.items[index].id
            return document.selectedItemIDs.contains(id)
                && !layerTree.isEffectivelyLocked(id, isLayerLocked: { _ in false })
        }
        guard !indices.isEmpty else {
            nudgeUndoIsOpen = false
            return false
        }
        let apply = { [document] in
            for index in indices {
                document.items[index].x = Self.nudged(
                    document.items[index].x, by: offset.dx, within: 20...max(20, document.canvasWidth - 20)
                )
                document.items[index].y = Self.nudged(
                    document.items[index].y, by: offset.dy, within: 20...max(20, document.canvasHeight - 20)
                )
            }
        }
        if isRepeat && nudgeUndoIsOpen {
            apply()
        } else {
            mutations.perform("Move Items", apply)
        }
        nudgeUndoIsOpen = true
        return true
    }

    /// Moves `value` by `delta`, keeping it within the same bounds a drag uses. A value already outside
    /// them (set in the inspector) can still move back inward but not further out.
    static func nudged(_ value: Double, by delta: Double, within bounds: ClosedRange<Double>) -> Double {
        let moved = value + delta
        if delta < 0 { return max(moved, min(value, bounds.lowerBound)) }
        if delta > 0 { return min(moved, max(value, bounds.upperBound)) }
        return value
    }

    static func resizedFrame(
        origin: CanvasItemFrame,
        handle: ResizeHandle,
        translation: CGSize,
        scale: CGFloat,
        minimumSize: Double = 24,
        locksAspectRatio: Bool = false
    ) -> CanvasItemFrame {
        let adjustedScale = max(scale, 0.01)
        let dx = Double(translation.width / adjustedScale)
        let dy = Double(translation.height / adjustedScale)
        if locksAspectRatio, origin.width > 0, origin.height > 0 {
            return lockedResizedFrame(
                origin: origin,
                handle: handle,
                dx: dx,
                dy: dy,
                minimumSize: minimumSize
            )
        }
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

        if right - left < minimumSize {
            if [.topLeft, .left, .bottomLeft].contains(handle) {
                left = right - minimumSize
            } else {
                right = left + minimumSize
            }
        }
        if bottom - top < minimumSize {
            if [.topLeft, .top, .topRight].contains(handle) {
                top = bottom - minimumSize
            } else {
                bottom = top + minimumSize
            }
        }

        return CanvasItemFrame(
            x: snap((left + right) / 2),
            y: snap((top + bottom) / 2),
            width: snap(right - left),
            height: snap(bottom - top)
        )
    }

    private static func lockedResizedFrame(
        origin: CanvasItemFrame,
        handle: ResizeHandle,
        dx: Double,
        dy: Double,
        minimumSize: Double
    ) -> CanvasItemFrame {
        let ratio = origin.width / origin.height
        let minimumScale = max(minimumSize / origin.width, minimumSize / origin.height)
        let left = origin.x - origin.width / 2
        let right = origin.x + origin.width / 2
        let top = origin.y - origin.height / 2
        let bottom = origin.y + origin.height / 2

        let scale: Double
        switch handle {
        case .left:
            scale = max(minimumScale, (origin.width - dx) / origin.width)
        case .right:
            scale = max(minimumScale, (origin.width + dx) / origin.width)
        case .top:
            scale = max(minimumScale, (origin.height - dy) / origin.height)
        case .bottom:
            scale = max(minimumScale, (origin.height + dy) / origin.height)
        case .topLeft, .topRight, .bottomRight, .bottomLeft:
            let widthDelta = [.topLeft, .bottomLeft].contains(handle) ? -dx : dx
            let heightDelta = [.topLeft, .topRight].contains(handle) ? -dy : dy
            let widthScale = (origin.width + widthDelta) / origin.width
            let heightScale = (origin.height + heightDelta) / origin.height
            let dominant = abs(widthScale - 1) >= abs(heightScale - 1) ? widthScale : heightScale
            scale = max(minimumScale, dominant)
        }

        let rawWidth = origin.width * scale
        let rawHeight = origin.height * scale
        let newWidth: Double
        let newHeight: Double
        if handle == .top || handle == .bottom {
            newHeight = max(minimumSize, snap(rawHeight))
            newWidth = newHeight * ratio
        } else {
            newWidth = max(minimumSize, minimumSize * ratio, snap(rawWidth))
            newHeight = newWidth / ratio
        }

        let newX: Double
        let newY: Double
        switch handle {
        case .left:
            newX = right - newWidth / 2
            newY = origin.y
        case .right:
            newX = left + newWidth / 2
            newY = origin.y
        case .top:
            newX = origin.x
            newY = bottom - newHeight / 2
        case .bottom:
            newX = origin.x
            newY = top + newHeight / 2
        case .topLeft:
            newX = right - newWidth / 2
            newY = bottom - newHeight / 2
        case .topRight:
            newX = left + newWidth / 2
            newY = bottom - newHeight / 2
        case .bottomRight:
            newX = left + newWidth / 2
            newY = top + newHeight / 2
        case .bottomLeft:
            newX = right - newWidth / 2
            newY = top + newHeight / 2
        }

        return CanvasItemFrame(
            x: snap(newX),
            y: snap(newY),
            width: newWidth,
            height: newHeight
        )
    }
}
