import SwiftUI

/// Shared vector renderer for the live canvas, screenshots, template previews, and export. Geometry
/// defines the fill region; stroke settings produce one unioned outline that every stroke paint fills.
struct VectorLayerView: View {
    let geometry: VectorGeometry
    var fills: PaintStack = .empty
    var stroke: StrokeSettings? = nil
    var automaticBackdrop: PaintColor? = nil

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(origin: .zero, size: proxy.size)
            let outline = stroke.map {
                VectorStrokeOutline(
                    geometry: geometry,
                    style: $0.outlineStyle(for: geometry),
                    in: rect
                )
            }

            ZStack {
                if geometry.supportsFill, !fills.isVisuallyEmpty {
                    geometryShape(in: rect)
                        .paintStackFill(fills, automaticBackdrop: automaticBackdrop)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            // The stroke is painted over its OWN bounds, not the layer box: outside strokes, caps
            // and arrowheads reach past the box, and paint confined to it left them unpainted --
            // the end of an arrow was cut off exactly at the bounding box. An overlay, so the
            // larger frame does not change this view's layout.
            .overlay(alignment: .topLeading) {
                if let stroke, let outline, !stroke.paints.isVisuallyEmpty, !outline.outline.isEmpty {
                    let paintRect = outline.outline.boundingBoxOfPath.union(rect).integral
                    let bleed = EdgeInsets(
                        top: rect.minY - paintRect.minY,
                        leading: rect.minX - paintRect.minX,
                        bottom: paintRect.maxY - rect.maxY,
                        trailing: paintRect.maxX - rect.maxX
                    )
                    Path(outline.outline)
                        .offsetBy(dx: -paintRect.minX, dy: -paintRect.minY)
                        .paintStackFill(stroke.paints, automaticBackdrop: automaticBackdrop, bleed: bleed)
                        .frame(width: paintRect.width, height: paintRect.height)
                        .offset(x: paintRect.minX, y: paintRect.minY)
                }
            }
        }
        .compositingGroup()
    }

    private func geometryShape(in rect: CGRect) -> Path {
        switch geometry {
        case .rectangle(let cornerRadius):
            return Path(
                roundedRect: rect,
                cornerRadius: min(CGFloat(max(0, cornerRadius)), min(rect.width, rect.height) / 2)
            )
        case .ellipse:
            return Path(ellipseIn: rect)
        case .path:
            let outline = VectorStrokeOutline(
                geometry: geometry,
                style: StrokeOutlineStyle(weight: 0),
                in: rect
            )
            return outline.fillRegion.map(Path.init) ?? Path()
        }
    }
}
