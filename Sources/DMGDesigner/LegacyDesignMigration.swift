import CoreGraphics
import Foundation

/// Design schema versions and the newer-version guard.
enum DesignSchema {
    /// Last schema with the document-wide install arrow, item `zIndex`, and flat item order.
    static let legacyFlatVersion = 5
    /// Hierarchical layer tree, vector path layers, and paint stacks.
    static let currentVersion = 6

    enum CompatibilityError: Error, Equatable, LocalizedError {
        case newerSchema(found: Int, supported: Int)
        case invalidSchema(Int)

        var errorDescription: String? {
            switch self {
            case .newerSchema(let found, let supported):
                "This design was saved by a newer version of DMG Studio (schema \(found)); this version supports schema \(supported) and earlier."
            case .invalidSchema(let version):
                "This design has an invalid schema version (\(version))."
            }
        }
    }

    /// Rejects designs this build cannot represent faithfully rather than silently dropping data.
    static func checkCompatibility(_ version: Int) throws {
        guard version >= 1 else { throw CompatibilityError.invalidSchema(version) }
        guard version <= currentVersion else {
            throw CompatibilityError.newerSchema(found: version, supported: currentVersion)
        }
    }

    static func needsMigration(_ version: Int) -> Bool { version < currentVersion }
}

/// Pure, deterministic helpers that convert schema-5 designs to the schema-6 layer model.
/// Loading the same legacy file always yields the same IDs, tree, and stroke settings.
enum LegacyDesignMigration {
    /// Pinned ID of the layer that replaces the legacy document-wide install arrow.
    static let installArrowLayerID = UUID(uuidString: "D35160F0-0000-4000-8000-000000000003")!
    /// Pinned ID of the migrated arrow's single stroke paint.
    static let installArrowStrokePaintID = UUID(uuidString: "D35160F0-0000-4000-8000-000000000004")!
    static let installArrowLabel = "Arrow"

    // MARK: Arrow

    /// The schema-5 install arrow fields, read from `DesignConfiguration` without interpretation.
    struct LegacyArrow: Equatable, Sendable {
        var style: ArrowStyle
        var colorHex: String
        var width: Double
        /// Center of the arrow's drawing area in canvas points.
        var centerX: Double
        var centerY: Double
        /// Size of the drawing area (the legacy view added 8 pt padding on each side around it).
        var canvasWidth: Double
        var canvasHeight: Double
        var opacity: Double
        var blendMode: LayerBlendMode
        var isVisible: Bool

        init(
            style: ArrowStyle,
            colorHex: String,
            width: Double,
            centerX: Double,
            centerY: Double,
            canvasWidth: Double,
            canvasHeight: Double,
            opacity: Double = 1,
            blendMode: LayerBlendMode = .normal,
            isVisible: Bool = true
        ) {
            self.style = style
            self.colorHex = colorHex
            self.width = width
            self.centerX = centerX
            self.centerY = centerY
            self.canvasWidth = canvasWidth
            self.canvasHeight = canvasHeight
            self.opacity = opacity
            self.blendMode = blendMode
            self.isVisible = isVisible
        }

        init(configuration: DesignConfiguration) {
            self.init(
                style: configuration.arrowStyle,
                colorHex: configuration.arrowColorHex,
                width: configuration.arrowWidth,
                centerX: configuration.arrowX,
                centerY: configuration.arrowY,
                canvasWidth: configuration.arrowCanvasWidth,
                canvasHeight: configuration.arrowCanvasHeight,
                opacity: configuration.arrowOpacity ?? 1,
                blendMode: configuration.arrowBlendMode ?? .normal,
                isVisible: configuration.arrowVisible ?? true
            )
        }
    }

    /// A schema-6 open path layer, independent of `CanvasItem` so integration can map it onto
    /// whatever fields the item model exposes. `x`/`y` are the frame center, matching `CanvasItem`.
    struct MigratedPathLayer: Equatable, Sendable {
        var id: UUID
        var label: String
        var x: Double
        var y: Double
        var width: Double
        var height: Double
        var geometry: VectorGeometry
        var stroke: StrokeSettings
        var opacity: Double
        var blendMode: LayerBlendMode
        var isVisible: Bool
        var templateRole: LayerTemplateRole?

        var frame: CGRect {
            CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
        }
    }

    static func pathPreset(for style: ArrowStyle) -> VectorPathPreset {
        switch style {
        case .straight: .arrow
        case .curved, .none: .arc
        case .elbow: .elbow
        case .handDrawn: .swoosh
        }
    }

    /// The legacy renderer clamped stroke width to 1...12 and to 28% of the shorter side.
    static func renderedStrokeWeight(legacyWidth: Double, canvasWidth: Double, canvasHeight: Double) -> Double {
        let shortSide = min(canvasWidth, canvasHeight)
        let value = min(12, min(max(1, legacyWidth), max(1, shortSide * 0.28)))
        return value.isFinite ? value : 1
    }

    /// Converts the document-wide arrow into a normal open path layer with a round start cap and a
    /// triangle end marker. Style `.none` and frames the legacy renderer skipped (≤ 8 pt) migrate
    /// as hidden layers so nothing new appears and the user can still reveal them.
    static func migrateArrow(_ legacy: LegacyArrow) -> MigratedPathLayer {
        let width = sanitized(legacy.canvasWidth, fallback: 42)
        let height = sanitized(legacy.canvasHeight, fallback: 44)
        let weight = renderedStrokeWeight(legacyWidth: legacy.width, canvasWidth: width, canvasHeight: height)
        let preset = pathPreset(for: legacy.style)
        let wasDrawn = legacy.isVisible && legacy.style != .none && width > 8 && height > 8
        return MigratedPathLayer(
            id: installArrowLayerID,
            label: installArrowLabel,
            x: sanitized(legacy.centerX, fallback: 330),
            y: sanitized(legacy.centerY, fallback: 214),
            width: width,
            height: height,
            geometry: .path(preset.path(size: CGSize(width: width, height: height), weight: weight)),
            stroke: StrokeSettings.solid(
                hex: legacy.colorHex,
                weight: weight,
                join: .round,
                startTerminal: .round,
                endTerminal: .triangle,
                paintID: installArrowStrokePaintID
            ),
            opacity: min(1, max(0, sanitized(legacy.opacity, fallback: 1))),
            blendMode: legacy.blendMode,
            isVisible: wasDrawn,
            templateRole: .installArrow
        )
    }

    static func migrateArrow(from configuration: DesignConfiguration) -> MigratedPathLayer {
        migrateArrow(LegacyArrow(configuration: configuration))
    }

    // MARK: Item roles

    static func templateRole(isInstallInstruction: Bool) -> LayerTemplateRole? {
        isInstallInstruction ? .installInstruction : nil
    }

    static func layerRole(for kind: CanvasItemKind) -> LayerRole {
        kind.isArtwork ? .artwork : .finderItem
    }

    // MARK: Layer order

    /// What layer ordering needs from a legacy item.
    struct LegacyLayer: Equatable, Sendable {
        var id: UUID
        var role: LayerRole
        var zIndex: Double

        init(id: UUID, role: LayerRole, zIndex: Double) {
            self.id = id
            self.role = role
            self.zIndex = zIndex
        }

        init(item: CanvasItem) {
            self.init(id: item.id, role: LegacyDesignMigration.layerRole(for: item.kind), zIndex: item.zIndex)
        }
    }

    /// Builds the schema-6 tree from legacy array order and `zIndex`.
    ///
    /// Legacy paint order was a stable sort by `zIndex`, ties broken by array position, with the
    /// install arrow drawn first at `zIndex` 0. Finder items are hoisted into the Finder prefix
    /// (Finder always draws them above the flattened background); artwork keeps its relative order.
    /// Duplicate IDs keep their first occurrence.
    static func layerTree(items: [LegacyLayer], installArrowID: UUID?) -> LayerTree {
        var seen = Set<UUID>()
        var entries: [(layer: LegacyLayer, sequence: Int)] = []
        if let installArrowID, seen.insert(installArrowID).inserted {
            entries.append((LegacyLayer(id: installArrowID, role: .artwork, zIndex: 0), -1))
        }
        for (index, item) in items.enumerated() where seen.insert(item.id).inserted {
            entries.append((item, index))
        }

        let backToFront = entries.sorted { lhs, rhs in
            let left = lhs.layer.zIndex.isFinite ? lhs.layer.zIndex : 0
            let right = rhs.layer.zIndex.isFinite ? rhs.layer.zIndex : 0
            return left != right ? left < right : lhs.sequence < rhs.sequence
        }
        let frontToBack = backToFront.reversed().map(\.layer)
        return LayerTree(
            finderItemIDs: frontToBack.filter { $0.role == .finderItem }.map(\.id),
            artworkIDs: frontToBack.filter { $0.role == .artwork }.map(\.id)
        )
    }

    static func layerTree(items: [CanvasItem], installArrowID: UUID? = installArrowLayerID) -> LayerTree {
        layerTree(items: items.map(LegacyLayer.init(item:)), installArrowID: installArrowID)
    }

    /// Role map for validating a migrated tree.
    static func layerRoles(items: [CanvasItem], installArrowID: UUID? = installArrowLayerID) -> LayerRoleMap {
        var roles = LayerRoleMap(items.map { ($0.id, layerRole(for: $0.kind)) }, uniquingKeysWith: { first, _ in first })
        if let installArrowID { roles[installArrowID] = .artwork }
        return roles
    }

    private static func sanitized(_ value: Double, fallback: Double) -> Double {
        value.isFinite ? value : fallback
    }
}
