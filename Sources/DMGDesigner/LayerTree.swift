import Foundation

// MARK: - Roles

/// How a leaf layer participates in DMG composition.
///
/// Finder items are drawn by Finder above the flattened background PNG, so they must stay direct
/// children of Finder Contents and in front of every artwork layer. Artwork is flattened into the
/// background and may be grouped and reordered freely within its legal range.
enum LayerRole: String, Codable, Sendable {
    case finderItem
    case artwork
}

typealias LayerRoleMap = [UUID: LayerRole]

// MARK: - Nodes

/// A user-visible group. Children are stored front-to-back (index 0 is frontmost).
struct LayerGroup: Codable, Equatable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var isVisible: Bool
    var isLocked: Bool
    var children: [LayerTreeNode]

    init(
        id: UUID = UUID(),
        name: String,
        isVisible: Bool = true,
        isLocked: Bool = false,
        children: [LayerTreeNode] = []
    ) {
        self.id = id
        self.name = name
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.children = children
    }

    /// Finder Contents is the only pinned group: it cannot be deleted, moved, or ungrouped.
    var isPinned: Bool { id == LayerTree.finderContentsID }

    private enum CodingKeys: String, CodingKey {
        case id, name, isVisible, isLocked, children
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? "Group"
        isVisible = try values.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        isLocked = try values.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        children = try values.decodeIfPresent([LayerTreeNode].self, forKey: .children) ?? []
    }
}

/// An ID-only tree node. Layer content lives in `CanvasItem`; the tree owns hierarchy and order.
enum LayerTreeNode: Codable, Equatable, Sendable, Identifiable {
    case layer(UUID)
    case group(LayerGroup)
    case finderBackground

    var id: UUID {
        switch self {
        case .layer(let id): id
        case .group(let group): group.id
        case .finderBackground: LayerTree.finderBackgroundID
        }
    }

    var isPinned: Bool {
        switch self {
        case .layer: false
        case .group(let group): group.isPinned
        case .finderBackground: true
        }
    }

    var group: LayerGroup? {
        if case .group(let group) = self { return group }
        return nil
    }

    var isGroup: Bool { group != nil }

    /// Leaf layer IDs in this subtree, front-to-back. Excludes the Finder Background leaf.
    var layerIDs: [UUID] {
        switch self {
        case .layer(let id): [id]
        case .group(let group): group.children.flatMap(\.layerIDs)
        case .finderBackground: []
        }
    }

    /// Every node ID in this subtree in preorder, including group IDs.
    var nodeIDs: [UUID] {
        switch self {
        case .layer, .finderBackground: [id]
        case .group(let group): [group.id] + group.children.flatMap(\.nodeIDs)
        }
    }

    /// Returns a copy with every layer and group ID replaced, e.g. when pasting a copied subtree.
    /// Pinned IDs are never remapped.
    func remappingIDs(_ transform: (UUID) -> UUID) -> LayerTreeNode {
        switch self {
        case .layer(let id):
            return .layer(transform(id))
        case .group(var group):
            if !group.isPinned { group.id = transform(group.id) }
            group.children = group.children.map { $0.remappingIDs(transform) }
            return .group(group)
        case .finderBackground:
            return .finderBackground
        }
    }

    private enum NodeKind: String, Codable {
        case layer, group, finderBackground
    }

    private enum CodingKeys: String, CodingKey {
        case kind, id, name, isVisible, isLocked, children
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(NodeKind.self, forKey: .kind) {
        case .layer:
            self = .layer(try values.decode(UUID.self, forKey: .id))
        case .group:
            self = .group(try LayerGroup(from: decoder))
        case .finderBackground:
            self = .finderBackground
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .layer(let id):
            try values.encode(NodeKind.layer, forKey: .kind)
            try values.encode(id, forKey: .id)
        case .group(let group):
            try values.encode(NodeKind.group, forKey: .kind)
            try values.encode(group.id, forKey: .id)
            try values.encode(group.name, forKey: .name)
            try values.encode(group.isVisible, forKey: .isVisible)
            try values.encode(group.isLocked, forKey: .isLocked)
            try values.encode(group.children, forKey: .children)
        case .finderBackground:
            try values.encode(NodeKind.finderBackground, forKey: .kind)
        }
    }
}

/// A leaf in paint order. The Finder Background is a pinned leaf without a `CanvasItem`.
enum LayerLeaf: Hashable, Sendable {
    case layer(UUID)
    case finderBackground
}

/// Where to insert nodes. `parentID == nil` addresses the roots. `beforeSiblingID == nil` appends
/// at the back of the parent; otherwise nodes are placed directly in front of that sibling.
struct InsertionPoint: Codable, Hashable, Sendable {
    var parentID: UUID?
    var beforeSiblingID: UUID?

    init(parentID: UUID?, beforeSiblingID: UUID? = nil) {
        self.parentID = parentID
        self.beforeSiblingID = beforeSiblingID
    }
}

enum LayerArrangeCommand: String, CaseIterable, Sendable {
    case bringToFront, bringForward, sendBackward, sendToBack
}

enum LayerTreeError: Error, Equatable, Sendable {
    case unknownNode(UUID)
    case pinnedNode(UUID)
    case duplicateNode(UUID)
    case missingRole(UUID)
    case invalidParent(UUID?)
    case invalidSibling(UUID)
    case destinationInsideMovedNode(UUID)
    case mixedRoles
    case finderItemsCannotBeGrouped
    case emptySelection
    case invalidResult([LayerTreeIssue])
}

enum LayerTreeIssue: Equatable, Sendable {
    case rootsNotPinned
    case duplicateID(UUID)
    case unknownLayer(UUID)
    case missingLayer(UUID)
    case misplacedPinnedNode(UUID)
    case finderItemNotDirectChildOfFinderContents(UUID)
    case finderItemBehindArtwork(UUID)
    case emptyGroup(UUID)
}

// MARK: - Tree

/// The persisted layer hierarchy. Children are stored front-to-back; renderers reverse exactly once.
///
/// Invariants (see `validationIssues(roles:)`):
/// - `roots == [.group(Finder Contents), .finderBackground]`.
/// - Every layer ID in the role map appears exactly once; no other IDs appear.
/// - Finder items are direct children of Finder Contents and precede every artwork node there.
/// - Artwork may nest in non-pinned groups inside Finder Contents. Non-pinned groups are never empty.
struct LayerTree: Codable, Equatable, Sendable {
    static let finderContentsID = UUID(uuidString: "D35160F0-0000-4000-8000-000000000001")!
    static let finderBackgroundID = UUID(uuidString: "D35160F0-0000-4000-8000-000000000002")!
    static let finderContentsName = "Finder Contents"
    static let finderBackgroundName = "Finder Background"

    var roots: [LayerTreeNode]

    init(roots: [LayerTreeNode]) {
        self.roots = roots
    }

    /// Builds the canonical tree: Finder items first, then artwork, then the Finder Background.
    init(finderItemIDs: [UUID] = [], artworkIDs: [UUID] = []) {
        let contents = LayerGroup(
            id: Self.finderContentsID,
            name: Self.finderContentsName,
            children: (finderItemIDs + artworkIDs).map(LayerTreeNode.layer)
        )
        roots = [.group(contents), .finderBackground]
    }

    private enum CodingKeys: String, CodingKey { case roots }

    // MARK: Lookup

    var finderContents: LayerGroup {
        roots.lazy.compactMap(\.group).first(where: \.isPinned)
            ?? LayerGroup(id: Self.finderContentsID, name: Self.finderContentsName)
    }

    /// Leaf layer IDs front-to-back (Finder Background excluded).
    var layerIDsFrontToBack: [UUID] { roots.flatMap(\.layerIDs) }

    /// Every leaf including the Finder Background, front-to-back.
    var leavesFrontToBack: [LayerLeaf] {
        var leaves: [LayerLeaf] = []
        func visit(_ nodes: [LayerTreeNode]) {
            for node in nodes {
                switch node {
                case .layer(let id): leaves.append(.layer(id))
                case .group(let group): visit(group.children)
                case .finderBackground: leaves.append(.finderBackground)
                }
            }
        }
        visit(roots)
        return leaves
    }

    /// Paint order for renderers: the single place front-to-back storage is reversed.
    var leavesBackToFront: [LayerLeaf] { leavesFrontToBack.reversed() }

    /// All node IDs in preorder (front-to-back, parents before children).
    var nodeIDsInOrder: [UUID] { roots.flatMap(\.nodeIDs) }

    func contains(_ id: UUID) -> Bool { indexPath(of: id) != nil }

    func node(withID id: UUID) -> LayerTreeNode? {
        indexPath(of: id).map(node(at:))
    }

    /// Children of `parentID` (`nil` = roots), or `nil` when the parent is not a group.
    func children(of parentID: UUID?) -> [LayerTreeNode]? {
        guard let parentID else { return roots }
        return node(withID: parentID)?.group?.children
    }

    /// The containing group's ID. Root nodes return `nil`, as do unknown IDs.
    func parentID(of id: UUID) -> UUID? {
        ancestorIDs(of: id).first
    }

    /// Containing group IDs, nearest first.
    func ancestorIDs(of id: UUID) -> [UUID] {
        guard let path = indexPath(of: id) else { return [] }
        var ancestors: [UUID] = []
        var nodes = roots
        for index in path.dropLast() {
            let node = nodes[index]
            ancestors.append(node.id)
            nodes = node.group?.children ?? []
        }
        return ancestors.reversed()
    }

    func isDescendant(_ id: UUID, of ancestorID: UUID) -> Bool {
        ancestorIDs(of: id).contains(ancestorID)
    }

    /// The location an existing node occupies, expressed as an insertion point.
    func location(of id: UUID) -> InsertionPoint? {
        guard contains(id) else { return nil }
        let parent = parentID(of: id)
        let siblings = children(of: parent) ?? []
        guard let index = siblings.firstIndex(where: { $0.id == id }) else { return nil }
        let next = siblings.index(after: index)
        return InsertionPoint(parentID: parent, beforeSiblingID: next < siblings.count ? siblings[next].id : nil)
    }

    /// A node is visible only when it and every ancestor group are visible.
    func isEffectivelyVisible(_ id: UUID, isLayerVisible: (UUID) -> Bool) -> Bool {
        guard let target = node(withID: id) else { return false }
        let ownVisibility: Bool
        switch target {
        case .layer(let layerID): ownVisibility = isLayerVisible(layerID)
        case .group(let group): ownVisibility = group.isVisible
        case .finderBackground: ownVisibility = isLayerVisible(Self.finderBackgroundID)
        }
        return ownVisibility && ancestorIDs(of: id).allSatisfy { node(withID: $0)?.group?.isVisible ?? true }
    }

    /// A node is locked when it or any ancestor group is locked.
    func isEffectivelyLocked(_ id: UUID, isLayerLocked: (UUID) -> Bool) -> Bool {
        guard let target = node(withID: id) else { return false }
        let ownLock: Bool
        switch target {
        case .layer(let layerID): ownLock = isLayerLocked(layerID)
        case .group(let group): ownLock = group.isLocked
        case .finderBackground: ownLock = isLayerLocked(Self.finderBackgroundID)
        }
        return ownLock || ancestorIDs(of: id).contains { node(withID: $0)?.group?.isLocked ?? false }
    }

    /// Selected nodes reduced to their topmost selected ancestors, in tree order. Used for
    /// move, group, delete, and copy so a selected group carries its descendants exactly once.
    func topLevelSelection(_ ids: some Sequence<UUID>) -> [UUID] {
        let selected = Set(ids)
        return nodeIDsInOrder.filter { id in
            selected.contains(id) && !ancestorIDs(of: id).contains(where: selected.contains)
        }
    }

    /// Copyable subtrees for the selection, in tree order.
    func subtrees(for ids: some Sequence<UUID>) -> [LayerTreeNode] {
        topLevelSelection(ids).compactMap(node(withID:)).filter { !$0.isPinned }
    }

    // MARK: Validation

    func validationIssues(roles: LayerRoleMap) -> [LayerTreeIssue] {
        var issues: [LayerTreeIssue] = []
        if roots.count != 2 || roots.first?.group?.isPinned != true || roots.last != .finderBackground {
            issues.append(.rootsNotPinned)
        }

        var seen = Set<UUID>()
        func visit(_ nodes: [LayerTreeNode], parent: UUID?) {
            var sawArtwork = false
            for node in nodes {
                if !seen.insert(node.id).inserted { issues.append(.duplicateID(node.id)) }
                switch node {
                case .layer(let id):
                    guard let role = roles[id] else {
                        issues.append(.unknownLayer(id))
                        continue
                    }
                    switch role {
                    case .finderItem:
                        if parent != Self.finderContentsID {
                            issues.append(.finderItemNotDirectChildOfFinderContents(id))
                        } else if sawArtwork {
                            issues.append(.finderItemBehindArtwork(id))
                        }
                    case .artwork:
                        if parent == nil { issues.append(.misplacedPinnedNode(Self.finderContentsID)) }
                        sawArtwork = true
                    }
                case .group(let group):
                    if group.isPinned {
                        if parent != nil { issues.append(.misplacedPinnedNode(group.id)) }
                    } else {
                        if parent == nil { issues.append(.misplacedPinnedNode(Self.finderContentsID)) }
                        if group.children.isEmpty { issues.append(.emptyGroup(group.id)) }
                        sawArtwork = true
                    }
                    visit(group.children, parent: group.id)
                case .finderBackground:
                    if parent != nil { issues.append(.misplacedPinnedNode(node.id)) }
                }
            }
        }
        visit(roots, parent: nil)

        for id in roles.keys.sorted(by: { $0.uuidString < $1.uuidString }) where !seen.contains(id) {
            issues.append(.missingLayer(id))
        }
        return issues
    }

    func isValid(roles: LayerRoleMap) -> Bool { validationIssues(roles: roles).isEmpty }

    // MARK: Normalization

    /// Repairs any decoded or hand-edited tree so it satisfies every invariant.
    ///
    /// Deterministic: unknown and duplicate IDs are dropped (first occurrence wins), duplicate or
    /// pinned-colliding group IDs are dissolved into their parent, Finder items are hoisted into the
    /// Finder prefix in encounter order, stray root artwork joins the back of Finder Contents, empty
    /// groups are removed, and layers missing from the tree are appended in `layers` order.
    func normalized(layers: [(id: UUID, role: LayerRole)]) -> LayerTree {
        let roles = LayerRoleMap(layers.map { ($0.id, $0.role) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<UUID> = [Self.finderContentsID, Self.finderBackgroundID]
        var finderItems: [LayerTreeNode] = []

        func clean(_ nodes: [LayerTreeNode]) -> [LayerTreeNode] {
            var result: [LayerTreeNode] = []
            for node in nodes {
                switch node {
                case .layer(let id):
                    guard let role = roles[id], seen.insert(id).inserted else { continue }
                    if role == .finderItem {
                        finderItems.append(node)
                    } else {
                        result.append(node)
                    }
                case .group(var group):
                    if group.isPinned || !seen.insert(group.id).inserted || roles[group.id] != nil {
                        result.append(contentsOf: clean(group.children))
                        continue
                    }
                    group.children = clean(group.children)
                    if !group.children.isEmpty { result.append(.group(group)) }
                case .finderBackground:
                    continue
                }
            }
            return result
        }

        let existingContents = roots.lazy.compactMap(\.group).first(where: \.isPinned)
        var artwork: [LayerTreeNode] = []
        // Finder Contents is processed first so its order wins over stray copies elsewhere.
        if let existingContents { artwork += clean(existingContents.children) }
        for root in roots where root.group?.isPinned != true {
            artwork += clean([root])
        }

        for layer in layers where !seen.contains(layer.id) {
            seen.insert(layer.id)
            if layer.role == .finderItem {
                finderItems.append(.layer(layer.id))
            } else {
                artwork.append(.layer(layer.id))
            }
        }

        let contents = LayerGroup(
            id: Self.finderContentsID,
            name: Self.finderContentsName,
            isVisible: existingContents?.isVisible ?? true,
            isLocked: existingContents?.isLocked ?? false,
            children: finderItems + artwork
        )
        return LayerTree(roots: [.group(contents), .finderBackground])
    }

    // MARK: Drop and insertion resolution

    /// Redirects a proposed drop to the nearest legal destination, or returns `nil` when no legal
    /// destination exists (pinned or unknown nodes, mixed Finder/artwork drags, or a drop into a
    /// dragged node's own subtree).
    func resolveDrop(of ids: [UUID], proposed: InsertionPoint, roles: LayerRoleMap) -> InsertionPoint? {
        guard !ids.isEmpty, ids.allSatisfy(contains) else { return nil }
        let moving = topLevelSelection(ids)
        guard let role = try? commonRole(of: moving, roles: roles) else { return nil }
        let movingSet = Set(moving)
        if let parent = proposed.parentID,
           movingSet.contains(parent) || moving.contains(where: { isDescendant(parent, of: $0) }) {
            return nil
        }
        return resolve(proposed, role: role, excluding: movingSet, roles: roles)
    }

    /// Where a newly created layer should go given the current selection: inside a selected group,
    /// directly in front of a selected leaf, or at the front of its legal range in Finder Contents.
    func insertionPointForNewLayer(
        role: LayerRole,
        selection: some Sequence<UUID>,
        roles: LayerRoleMap
    ) -> InsertionPoint {
        let selected = Set(selection)
        let frontmost = nodeIDsInOrder.first(where: selected.contains).flatMap(node(withID:))
        var proposed = InsertionPoint(parentID: Self.finderContentsID, beforeSiblingID: finderContents.children.first?.id)

        if let frontmost {
            switch (role, frontmost) {
            case (.artwork, .group(let group)):
                proposed = InsertionPoint(parentID: group.id, beforeSiblingID: group.children.first?.id)
            case (_, .layer(let id)):
                proposed = InsertionPoint(parentID: parentID(of: id), beforeSiblingID: id)
            default:
                break
            }
        }
        return resolve(proposed, role: role, excluding: [], roles: roles)
            ?? InsertionPoint(parentID: Self.finderContentsID, beforeSiblingID: nil)
    }

    // MARK: Mutations

    /// Inserts new (not-yet-present) nodes at a point. `roles` must describe every layer after the insert.
    mutating func insert(_ nodes: [LayerTreeNode], at point: InsertionPoint, roles: LayerRoleMap) throws {
        guard !nodes.isEmpty else { throw LayerTreeError.emptySelection }
        var incoming = Set<UUID>()
        for id in nodes.flatMap(\.nodeIDs) {
            if id == Self.finderContentsID || id == Self.finderBackgroundID { throw LayerTreeError.pinnedNode(id) }
            if contains(id) || !incoming.insert(id).inserted { throw LayerTreeError.duplicateNode(id) }
        }
        var candidate = self
        try candidate.place(nodes, at: point)
        try candidate.requireValid(roles: roles)
        self = candidate
    }

    /// Removes nodes (and their subtrees). Pinned nodes are rejected. Groups left empty are pruned.
    @discardableResult
    mutating func remove(_ ids: some Sequence<UUID>) throws -> [LayerTreeNode] {
        let targets = topLevelSelection(ids)
        for id in Set(ids) where !contains(id) { throw LayerTreeError.unknownNode(id) }
        for id in targets where id == Self.finderContentsID || id == Self.finderBackgroundID {
            throw LayerTreeError.pinnedNode(id)
        }
        var candidate = self
        let removed = targets.compactMap { candidate.detach($0) }
        candidate.pruneEmptyGroups()
        self = candidate
        return removed
    }

    /// Moves existing nodes (multi-row, preserving their relative tree order) to an exact point.
    /// Use `resolveDrop` first for interactive drops; this method rejects illegal destinations.
    mutating func move(_ ids: [UUID], to point: InsertionPoint, roles: LayerRoleMap) throws {
        let moving = try movableSelection(ids)
        let movingSet = Set(moving)
        if let parent = point.parentID {
            if movingSet.contains(parent) { throw LayerTreeError.destinationInsideMovedNode(parent) }
            if let ancestor = moving.first(where: { isDescendant(parent, of: $0) }) {
                throw LayerTreeError.destinationInsideMovedNode(ancestor)
            }
        }
        guard let siblings = children(of: point.parentID) else { throw LayerTreeError.invalidParent(point.parentID) }
        let anchor = try Self.anchor(point.beforeSiblingID, in: siblings, skipping: movingSet)

        var candidate = self
        let nodes = moving.compactMap { candidate.detach($0) }
        try candidate.place(nodes, at: InsertionPoint(parentID: point.parentID, beforeSiblingID: anchor))
        candidate.pruneEmptyGroups()
        try candidate.requireValid(roles: roles)
        self = candidate
    }

    /// Wraps the selection in a new group placed where the frontmost selected node was.
    mutating func group(_ ids: [UUID], groupID: UUID = UUID(), name: String, roles: LayerRoleMap) throws {
        let moving = try movableSelection(ids)
        if moving.contains(where: { roles[$0] == .finderItem }) { throw LayerTreeError.finderItemsCannotBeGrouped }
        if contains(groupID) || roles[groupID] != nil { throw LayerTreeError.duplicateNode(groupID) }
        guard let frontmost = moving.first, let location = location(of: frontmost),
              let siblings = children(of: location.parentID) else { throw LayerTreeError.emptySelection }
        let anchor = try Self.anchor(frontmost, in: siblings, skipping: Set(moving))

        var candidate = self
        let nodes = moving.compactMap { candidate.detach($0) }
        try candidate.place(
            [.group(LayerGroup(id: groupID, name: name, children: nodes))],
            at: InsertionPoint(parentID: location.parentID, beforeSiblingID: anchor)
        )
        candidate.pruneEmptyGroups()
        try candidate.requireValid(roles: roles)
        self = candidate
    }

    /// Replaces a group with its children in place. Returns the promoted child IDs.
    @discardableResult
    mutating func ungroup(_ groupID: UUID) throws -> [UUID] {
        guard let target = node(withID: groupID) else { throw LayerTreeError.unknownNode(groupID) }
        guard case .group(let group) = target else { throw LayerTreeError.invalidParent(groupID) }
        if group.isPinned { throw LayerTreeError.pinnedNode(groupID) }
        guard let location = location(of: groupID) else { throw LayerTreeError.unknownNode(groupID) }

        var candidate = self
        _ = candidate.detach(groupID)
        if !group.children.isEmpty {
            try candidate.place(group.children, at: location)
        }
        self = candidate
        return group.children.map(\.id)
    }

    /// Reorders nodes among their siblings, clamped to each node's legal range.
    mutating func arrange(_ ids: [UUID], _ command: LayerArrangeCommand, roles: LayerRoleMap) throws {
        let moving = try movableSelection(ids)
        let movingSet = Set(moving)
        var parents: [UUID?] = []
        for id in moving {
            let parent = parentID(of: id)
            if !parents.contains(parent) { parents.append(parent) }
        }

        var candidate = self
        for parent in parents {
            try candidate.mutateChildren(of: parent) { children in
                Self.arrange(&children, selected: movingSet, command: command, parentID: parent, roles: roles)
            }
        }
        try candidate.requireValid(roles: roles)
        self = candidate
    }

    /// Updates a non-pinned group's name, visibility, or lock without touching its children.
    mutating func updateGroup(_ groupID: UUID, _ update: (inout LayerGroup) -> Void) throws {
        guard node(withID: groupID)?.isGroup == true else { throw LayerTreeError.unknownNode(groupID) }
        try mutateNode(groupID) { node in
            guard case .group(var group) = node else { return }
            let preserved = group
            update(&group)
            group.id = preserved.id
            group.children = preserved.children
            if preserved.isPinned { group.name = preserved.name }
            node = .group(group)
        }
    }

    // MARK: Private helpers

    private func movableSelection(_ ids: [UUID]) throws -> [UUID] {
        for id in ids {
            if id == Self.finderContentsID || id == Self.finderBackgroundID { throw LayerTreeError.pinnedNode(id) }
            if !contains(id) { throw LayerTreeError.unknownNode(id) }
        }
        let moving = topLevelSelection(ids)
        guard !moving.isEmpty else { throw LayerTreeError.emptySelection }
        return moving
    }

    private func commonRole(of ids: [UUID], roles: LayerRoleMap) throws -> LayerRole {
        var result: LayerRole?
        for id in ids {
            guard let target = node(withID: id), !target.isPinned else { throw LayerTreeError.pinnedNode(id) }
            let role: LayerRole
            switch target {
            case .layer(let layerID):
                guard let known = roles[layerID] else { throw LayerTreeError.missingRole(layerID) }
                role = known
            case .group:
                role = .artwork
            case .finderBackground:
                throw LayerTreeError.pinnedNode(id)
            }
            if let result, result != role { throw LayerTreeError.mixedRoles }
            result = role
        }
        guard let result else { throw LayerTreeError.emptySelection }
        return result
    }

    /// Clamps a proposed point into the legal range for `role`, ignoring `excluding` nodes
    /// (the nodes being moved) when computing sibling positions.
    private func resolve(
        _ proposed: InsertionPoint,
        role: LayerRole,
        excluding: Set<UUID>,
        roles: LayerRoleMap
    ) -> InsertionPoint? {
        let contents = finderContents.children.filter { !excluding.contains($0.id) }
        let finderPrefix = contents.prefix(while: { node in
            if case .layer(let id) = node { return roles[id] == .finderItem }
            return false
        }).count

        func contentsPoint(index: Int) -> InsertionPoint {
            InsertionPoint(
                parentID: Self.finderContentsID,
                beforeSiblingID: index < contents.count ? contents[index].id : nil
            )
        }

        func indexInContents(_ beforeSiblingID: UUID?) -> Int? {
            guard let beforeSiblingID else { return contents.count }
            guard let siblings = children(of: Self.finderContentsID) else { return nil }
            let anchor: UUID?
            do {
                anchor = try Self.anchor(beforeSiblingID, in: siblings, skipping: excluding)
            } catch {
                return nil
            }
            guard let anchor else { return contents.count }
            return contents.firstIndex(where: { $0.id == anchor })
        }

        switch proposed.parentID {
        case nil:
            let beforeContents = proposed.beforeSiblingID == Self.finderContentsID
            switch role {
            case .finderItem: return contentsPoint(index: beforeContents ? 0 : finderPrefix)
            case .artwork: return contentsPoint(index: beforeContents ? finderPrefix : contents.count)
            }
        case Self.finderContentsID?:
            guard let index = indexInContents(proposed.beforeSiblingID) else { return nil }
            switch role {
            case .finderItem: return contentsPoint(index: min(index, finderPrefix))
            case .artwork: return contentsPoint(index: max(index, finderPrefix))
            }
        case Self.finderBackgroundID?:
            return contentsPoint(index: role == .finderItem ? finderPrefix : contents.count)
        case let parent?:
            guard let group = node(withID: parent)?.group, !excluding.contains(parent) else { return nil }
            switch role {
            case .finderItem:
                return contentsPoint(index: finderPrefix)
            case .artwork:
                do {
                    let anchor = try Self.anchor(proposed.beforeSiblingID, in: group.children, skipping: excluding)
                    return InsertionPoint(parentID: parent, beforeSiblingID: anchor)
                } catch {
                    return InsertionPoint(parentID: parent, beforeSiblingID: nil)
                }
            }
        }
    }

    /// Advances an anchor past moved siblings. Throws when the anchor is not a sibling.
    private static func anchor(_ beforeSiblingID: UUID?, in siblings: [LayerTreeNode], skipping: Set<UUID>) throws -> UUID? {
        guard let beforeSiblingID else { return nil }
        guard let index = siblings.firstIndex(where: { $0.id == beforeSiblingID }) else {
            throw LayerTreeError.invalidSibling(beforeSiblingID)
        }
        return siblings[index...].first(where: { !skipping.contains($0.id) })?.id
    }

    private static func arrange(
        _ children: inout [LayerTreeNode],
        selected: Set<UUID>,
        command: LayerArrangeCommand,
        parentID: UUID?,
        roles: LayerRoleMap
    ) {
        // Finder Contents has two legal bands: the Finder prefix and the artwork suffix.
        func band(_ node: LayerTreeNode) -> Int {
            guard parentID == finderContentsID, case .layer(let id) = node, roles[id] == .finderItem else { return 1 }
            return 0
        }
        var bands: [Int] = []
        for node in children where !bands.contains(band(node)) { bands.append(band(node)) }

        var result: [LayerTreeNode] = []
        for currentBand in bands.sorted() {
            var slice = children.filter { band($0) == currentBand }
            switch command {
            case .bringToFront:
                slice = slice.filter { selected.contains($0.id) } + slice.filter { !selected.contains($0.id) }
            case .sendToBack:
                slice = slice.filter { !selected.contains($0.id) } + slice.filter { selected.contains($0.id) }
            case .bringForward:
                var index = 1
                while index < slice.count {
                    if selected.contains(slice[index].id), !selected.contains(slice[index - 1].id) {
                        slice.swapAt(index, index - 1)
                    }
                    index += 1
                }
            case .sendBackward:
                var index = slice.count - 2
                while index >= 0 {
                    if selected.contains(slice[index].id), !selected.contains(slice[index + 1].id) {
                        slice.swapAt(index, index + 1)
                    }
                    index -= 1
                }
            }
            result += slice
        }
        children = result
    }

    private func requireValid(roles: LayerRoleMap) throws {
        let issues = validationIssues(roles: roles)
        if !issues.isEmpty { throw LayerTreeError.invalidResult(issues) }
    }

    private func indexPath(of id: UUID) -> [Int]? {
        func search(_ nodes: [LayerTreeNode]) -> [Int]? {
            for (index, node) in nodes.enumerated() {
                if node.id == id { return [index] }
                if let group = node.group, let path = search(group.children) { return [index] + path }
            }
            return nil
        }
        return search(roots)
    }

    private func node(at path: [Int]) -> LayerTreeNode {
        var node = roots[path[0]]
        for index in path.dropFirst() {
            node = node.group!.children[index]
        }
        return node
    }

    private mutating func mutateChildren(of parentID: UUID?, _ body: (inout [LayerTreeNode]) throws -> Void) throws {
        guard let parentID else {
            try body(&roots)
            return
        }
        guard node(withID: parentID)?.isGroup == true else { throw LayerTreeError.invalidParent(parentID) }
        try mutateNode(parentID) { node in
            guard case .group(var group) = node else { return }
            try body(&group.children)
            node = .group(group)
        }
    }

    private mutating func mutateNode(_ id: UUID, _ body: (inout LayerTreeNode) throws -> Void) throws {
        guard let path = indexPath(of: id) else { throw LayerTreeError.unknownNode(id) }
        func apply(_ nodes: inout [LayerTreeNode], _ path: ArraySlice<Int>) throws {
            let index = path.first!
            if path.count == 1 {
                try body(&nodes[index])
                return
            }
            guard case .group(var group) = nodes[index] else { return }
            try apply(&group.children, path.dropFirst())
            nodes[index] = .group(group)
        }
        try apply(&roots, path[...])
    }

    private mutating func detach(_ id: UUID) -> LayerTreeNode? {
        guard let removed = node(withID: id) else { return nil }
        try? mutateChildren(of: parentID(of: id)) { children in children.removeAll { $0.id == id } }
        return removed
    }

    private mutating func place(_ nodes: [LayerTreeNode], at point: InsertionPoint) throws {
        try mutateChildren(of: point.parentID) { children in
            let index: Int
            if let before = point.beforeSiblingID {
                guard let found = children.firstIndex(where: { $0.id == before }) else {
                    throw LayerTreeError.invalidSibling(before)
                }
                index = found
            } else {
                index = children.count
            }
            children.insert(contentsOf: nodes, at: index)
        }
    }

    private mutating func pruneEmptyGroups() {
        func prune(_ nodes: [LayerTreeNode]) -> [LayerTreeNode] {
            nodes.compactMap { node in
                guard case .group(var group) = node else { return node }
                group.children = prune(group.children)
                return group.children.isEmpty && !group.isPinned ? nil : .group(group)
            }
        }
        roots = prune(roots)
    }
}
