import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CoreLocation
import ImageIO

enum SidebarSortOrder: String, CaseIterable, Identifiable {
    case category = "Category"
    case alphabetical = "Name (A–Z)"
    case connections = "Most Linked"
    case geotagged = "Geotagged First"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .category: return "square.grid.2x2"
        case .alphabetical: return "textformat.abc"
        case .connections: return "point.3.connected.trianglepath.dotted"
        case .geotagged: return "globe.europe.africa.fill"
        }
    }
}

enum ExternalMapService: String, CaseIterable, Identifiable {
    case appleMaps = "Apple Maps"
    case googleMaps = "Google Maps"
    case openStreetMap = "OpenStreetMap"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .appleMaps: return "map.fill"
        case .googleMaps: return "globe.americas.fill"
        case .openStreetMap: return "network"
        }
    }
}

@MainActor
final class GraphViewportState: ObservableObject {
    @Published var zoomScale: CGFloat = 1.0
    @Published var panOffset: CGSize = .zero
    @Published var hoveredNodeId: UUID? = nil
    @Published var physicsTick: UInt64 = 0
}

@MainActor
final class GraphViewModel: ObservableObject {
    static let shared = GraphViewModel()

    struct CategorizedSidebarNodes {
        let base: [OSINTNode]
        let groups: [OSINTNode]
        let folders: [OSINTNode]
        let points: [OSINTNode]
    }

    struct ResolvedEdgeIndex {
        let edgeIndex: Int
        let sourceIndex: Int
        let targetIndex: Int
        let restLength: Double
    }

    typealias ResolvedLocationTuple = (latitude: Double, longitude: Double, isExact: Bool, locationLabel: String)

    let viewport = GraphViewportState()
    private(set) var structuralRevision: UInt64 = 0
    private var isSuppressingGraphPublish: Bool = false

    var graph: InvestigationGraph {
        willSet {
            if !isSuppressingGraphPublish {
                objectWillChange.send()
            }
        }
        didSet {
            if !isSuppressingGraphPublish {
                invalidateGraphCaches()
                let pinnedCount = graph.nodes.reduce(0) { $0 + ($1.isPinned ? 1 : 0) }
                let baseCount = graph.nodes.reduce(0) { $0 + ($1.type == .base ? 1 : 0) }
                if graph.nodes.count != lastPhysicsNodeCount ||
                   graph.edges.count != lastPhysicsEdgeCount ||
                   pinnedCount != lastPinnedNodeCount ||
                   baseCount != lastBaseNodeCount {
                    syncPhysicsSignature()
                    wakePhysics()
                }
            }
        }
    }

    @Published var selectedNodeId: UUID? {
        didSet { structuralRevision &+= 1 }
    }
    @Published var connectingFromNodeId: UUID? {
        didSet { structuralRevision &+= 1 }
    }

    var hoveredNodeId: UUID? {
        get { viewport.hoveredNodeId }
        set {
            if viewport.hoveredNodeId != newValue {
                viewport.hoveredNodeId = newValue
            }
        }
    }

    // View mode: Graph vs 3D Globe / Map
    @Published var viewMode: CanvasViewMode = .graph {
        didSet {
            if viewMode == .graph {
                wakePhysics()
            } else {
                stopPhysicsTimer()
                flushUnpublishedPhysicsMovementIfNeeded()
            }
        }
    }
    @Published var globeProvider: GlobeMapProvider = .appleHybridGlobe
    @Published var isPlacingNodeLocationOnMap: Bool = false

    // Globe camera state (distance in meters: ~14,000,000m is full 3D globe; ~500m is street map)
    @Published var globeCameraDistance: Double = 6_200_000
    @Published var globeFocusLat: Double = 56.9496
    @Published var globeFocusLon: Double = 20.0
    @Published var globePitch: Double = 0
    @Published var globeHeading: Double? = nil
    @Published var globeCameraTrigger: Int = 0

    @Published var searchText: String = "" {
        didSet {
            if oldValue != searchText {
                invalidateFilterAndSortCaches()
            }
        }
    }
    @Published var activeTypeFilter: NodeType? = nil {
        didSet {
            if oldValue != activeTypeFilter {
                invalidateFilterAndSortCaches()
            }
        }
    }
    @Published var onlyGeotaggedFilter: Bool = false {
        didSet {
            if oldValue != onlyGeotaggedFilter {
                invalidateFilterAndSortCaches()
            }
        }
    }
    @Published var sidebarSortOrder: SidebarSortOrder = .category {
        didSet {
            if oldValue != sidebarSortOrder {
                cachedSortedFilteredNodes = nil
            }
        }
    }
    @Published var isPhysicsEnabled: Bool = true {
        didSet {
            if isPhysicsEnabled {
                wakePhysics()
            } else {
                stopPhysicsTimer()
                flushUnpublishedPhysicsMovementIfNeeded()
            }
        }
    }
    @Published var showEdgeLabels: Bool = true

    // Canvas transform state (forwarded to `viewport` so panning/zooming never invalidates Sidebars/Inspector)
    var zoomScale: CGFloat {
        get { viewport.zoomScale }
        set {
            if viewport.zoomScale != newValue {
                viewport.zoomScale = newValue
            }
        }
    }

    var panOffset: CGSize {
        get { viewport.panOffset }
        set {
            if viewport.panOffset != newValue {
                viewport.panOffset = newValue
            }
        }
    }

    private var timer: Timer?
    private var draggedNodeId: UUID?
    private var physicsIdleFrames: Int = 0
    private var hasUnpublishedPhysicsMovement: Bool = false
    private var physicsFx: [Double] = []
    private var physicsFy: [Double] = []
    private var lastPhysicsNodeCount: Int = 0
    private var lastPhysicsEdgeCount: Int = 0
    private var lastPinnedNodeCount: Int = 0
    private var lastBaseNodeCount: Int = 0

    // Lazy derived caches
    private var cachedNodeIndexById: [UUID: Int]?
    private var cachedEdgeIndicesByNodeId: [UUID: [Int]]?
    private var cachedAdjacencyByNodeId: [UUID: Set<UUID>]?
    private var cachedResolvedEdgePairs: [ResolvedEdgeIndex]?
    private var cachedExactLocationsById: [UUID: ResolvedLocationTuple]?
    private var cachedExplicitOrParsedCoordById: [UUID: (lat: Double, lon: Double)]?
    private var cachedGeotaggedCount: Int?
    private var cachedFilterState: (hasActiveFilter: Bool, matchedIds: Set<UUID>)?
    private var cachedCategorizedNodes: CategorizedSidebarNodes?
    private var cachedSortedFilteredNodes: [OSINTNode]?

    private static var pendingUpdateSessionURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("retehic-pending-update-session.osint.json")
    }

    init() {
        let resumeURL = Self.pendingUpdateSessionURL
        let initial: InvestigationGraph
        if FileManager.default.fileExists(atPath: resumeURL.path),
           let data = try? Data(contentsOf: resumeURL),
           let restored = try? JSONDecoder().decode(InvestigationGraph.self, from: data) {
            try? FileManager.default.removeItem(at: resumeURL)
            initial = restored
        } else {
            initial = InvestigationGraph.sample()
        }
        self.graph = initial
        self.selectedNodeId = initial.nodes.first(where: { $0.type == .base })?.id ?? initial.nodes.first?.id
        syncPhysicsSignature()
        wakePhysics()
    }

    func savePendingUpdateSession() {
        if let data = try? JSONEncoder().encode(graph) {
            try? data.write(to: Self.pendingUpdateSessionURL, options: .atomic)
        }
    }

    private func syncPhysicsSignature() {
        lastPhysicsNodeCount = graph.nodes.count
        lastPhysicsEdgeCount = graph.edges.count
        lastPinnedNodeCount = graph.nodes.reduce(0) { $0 + ($1.isPinned ? 1 : 0) }
        lastBaseNodeCount = graph.nodes.reduce(0) { $0 + ($1.type == .base ? 1 : 0) }
    }

    private func invalidateGraphCaches() {
        structuralRevision &+= 1
        cachedNodeIndexById = nil
        cachedEdgeIndicesByNodeId = nil
        cachedAdjacencyByNodeId = nil
        cachedResolvedEdgePairs = nil
        cachedExactLocationsById = nil
        cachedExplicitOrParsedCoordById = nil
        cachedGeotaggedCount = nil
        cachedFilterState = nil
        cachedCategorizedNodes = nil
        cachedSortedFilteredNodes = nil
    }

    private func invalidateFilterAndSortCaches() {
        structuralRevision &+= 1
        cachedFilterState = nil
        cachedCategorizedNodes = nil
        cachedSortedFilteredNodes = nil
    }

    private func ensureTopologyCache() {
        guard cachedNodeIndexById == nil else { return }
        let nodes = graph.nodes
        let edges = graph.edges

        var indexMap = Dictionary<UUID, Int>(minimumCapacity: nodes.count)
        for (idx, node) in nodes.enumerated() {
            indexMap[node.id] = idx
        }

        var edgeIndicesByNode = Dictionary<UUID, [Int]>(minimumCapacity: nodes.count)
        var adjacency = Dictionary<UUID, Set<UUID>>(minimumCapacity: nodes.count)
        var resolvedPairs: [ResolvedEdgeIndex] = []
        resolvedPairs.reserveCapacity(edges.count)

        let idealLengthBase = 175.0
        let idealLengthPoint = 140.0

        for (eIdx, edge) in edges.enumerated() {
            edgeIndicesByNode[edge.sourceId, default: []].append(eIdx)
            if edge.targetId != edge.sourceId {
                edgeIndicesByNode[edge.targetId, default: []].append(eIdx)
                adjacency[edge.sourceId, default: []].insert(edge.targetId)
                adjacency[edge.targetId, default: []].insert(edge.sourceId)
            }
            if let sIdx = indexMap[edge.sourceId], let tIdx = indexMap[edge.targetId] {
                let touchesBase = nodes[sIdx].type == .base || nodes[tIdx].type == .base
                resolvedPairs.append(
                    ResolvedEdgeIndex(
                        edgeIndex: eIdx,
                        sourceIndex: sIdx,
                        targetIndex: tIdx,
                        restLength: touchesBase ? idealLengthBase : idealLengthPoint
                    )
                )
            }
        }

        cachedNodeIndexById = indexMap
        cachedEdgeIndicesByNodeId = edgeIndicesByNode
        cachedAdjacencyByNodeId = adjacency
        cachedResolvedEdgePairs = resolvedPairs
    }

    private func ensureLocationCache() {
        guard cachedExactLocationsById == nil else { return }
        let nodes = graph.nodes
        var exactMap = Dictionary<UUID, ResolvedLocationTuple>(minimumCapacity: nodes.count)
        var explicitMap = Dictionary<UUID, (lat: Double, lon: Double)>(minimumCapacity: nodes.count)
        var geotaggedCount = 0

        for node in nodes {
            if let lat = node.latitude, let lon = node.longitude {
                geotaggedCount += 1
                explicitMap[node.id] = (lat, lon)
                let label = node.locationName.isEmpty
                    ? String(format: "%.3f°, %.3f°", lat, lon)
                    : node.locationName
                exactMap[node.id] = (lat, lon, true, label)
            } else if let parsed = node.parsedMetadataCoordinate {
                geotaggedCount += 1
                explicitMap[node.id] = parsed
                let label = node.locationName.isEmpty
                    ? String(format: "%.3f°, %.3f°", parsed.lat, parsed.lon)
                    : node.locationName
                exactMap[node.id] = (parsed.lat, parsed.lon, true, label)
            } else if let known = Self.lookupKnownPlace(in: "\(node.label) \(node.subtitle) \(node.locationName)") {
                exactMap[node.id] = (known.lat, known.lon, true, known.name)
            }
        }

        cachedExactLocationsById = exactMap
        cachedExplicitOrParsedCoordById = explicitMap
        cachedGeotaggedCount = geotaggedCount
    }

    private func ensureFilterCache() -> (hasActiveFilter: Bool, matchedIds: Set<UUID>) {
        if let existing = cachedFilterState {
            return existing
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasActive = onlyGeotaggedFilter || activeTypeFilter != nil || !query.isEmpty
        if !hasActive {
            let state = (hasActiveFilter: false, matchedIds: Set<UUID>())
            cachedFilterState = state
            return state
        }

        ensureLocationCache()
        let explicitMap = cachedExplicitOrParsedCoordById ?? [:]
        var matched = Set<UUID>(minimumCapacity: graph.nodes.count)

        for node in graph.nodes {
            if onlyGeotaggedFilter && explicitMap[node.id] == nil {
                continue
            }
            if let filter = activeTypeFilter, node.type != filter {
                continue
            }
            if !query.isEmpty && !Self.nodeMatchesSearchQuery(node, query: query) {
                continue
            }
            matched.insert(node.id)
        }

        let state = (hasActiveFilter: true, matchedIds: matched)
        cachedFilterState = state
        return state
    }

    private static func nodeMatchesSearchQuery(_ node: OSINTNode, query: String) -> Bool {
        if node.label.localizedCaseInsensitiveContains(query) { return true }
        if node.subtitle.localizedCaseInsensitiveContains(query) { return true }
        if node.locationName.localizedCaseInsensitiveContains(query) { return true }
        if node.notes.localizedCaseInsensitiveContains(query) { return true }
        if node.type.rawValue.localizedCaseInsensitiveContains(query) { return true }
        if node.metadata.contains(where: {
            $0.key.localizedCaseInsensitiveContains(query) || $0.value.localizedCaseInsensitiveContains(query)
        }) {
            return true
        }
        if node.pictures.contains(where: { $0.title.localizedCaseInsensitiveContains(query) }) {
            return true
        }
        if node.groupedNodes.contains(where: {
            $0.label.localizedCaseInsensitiveContains(query) || $0.subtitle.localizedCaseInsensitiveContains(query)
        }) {
            return true
        }
        return false
    }

    func nodeIndex(for id: UUID) -> Int? {
        ensureTopologyCache()
        return cachedNodeIndexById?[id]
    }

    var selectedNode: OSINTNode? {
        get {
            guard let id = selectedNodeId, let idx = nodeIndex(for: id) else { return nil }
            return graph.nodes[idx]
        }
        set {
            guard let updated = newValue,
                  let idx = nodeIndex(for: updated.id) else { return }
            graph.nodes[idx] = updated
        }
    }

    func node(for id: UUID) -> OSINTNode? {
        guard let idx = nodeIndex(for: id) else { return nil }
        return graph.nodes[idx]
    }

    func neighbors(of nodeId: UUID) -> Set<UUID> {
        ensureTopologyCache()
        return cachedAdjacencyByNodeId?[nodeId] ?? []
    }

    func resolvedEdgeIndices() -> [ResolvedEdgeIndex] {
        ensureTopologyCache()
        return cachedResolvedEdgePairs ?? []
    }

    func matchesFilter(_ node: OSINTNode) -> Bool {
        let state = ensureFilterCache()
        if !state.hasActiveFilter {
            return true
        }
        return state.matchedIds.contains(node.id)
    }

    func sortedNodes(_ nodes: [OSINTNode]) -> [OSINTNode] {
        switch sidebarSortOrder {
        case .category:
            return nodes
        case .alphabetical:
            return nodes.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
        case .connections:
            ensureTopologyCache()
            return nodes.sorted { connectionCount(for: $0.id) > connectionCount(for: $1.id) }
        case .geotagged:
            ensureLocationCache()
            let explicitMap = cachedExplicitOrParsedCoordById ?? [:]
            return nodes.sorted {
                let lhsGeo = explicitMap[$0.id] != nil
                let rhsGeo = explicitMap[$1.id] != nil
                if lhsGeo != rhsGeo {
                    return lhsGeo && !rhsGeo
                }
                return $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
            }
        }
    }

    func categorizedSidebarNodes() -> CategorizedSidebarNodes {
        if let cached = cachedCategorizedNodes {
            return cached
        }
        var base: [OSINTNode] = []
        var groups: [OSINTNode] = []
        var folders: [OSINTNode] = []
        var points: [OSINTNode] = []

        for node in graph.nodes where matchesFilter(node) {
            switch node.type {
            case .base: base.append(node)
            case .group: groups.append(node)
            case .folder: folders.append(node)
            default: points.append(node)
            }
        }

        let result = CategorizedSidebarNodes(base: base, groups: groups, folders: folders, points: points)
        cachedCategorizedNodes = result
        return result
    }

    func sortedFilteredSidebarNodes() -> [OSINTNode] {
        if let cached = cachedSortedFilteredNodes {
            return cached
        }
        let filtered = graph.nodes.filter { matchesFilter($0) }
        let sorted = sortedNodes(filtered)
        cachedSortedFilteredNodes = sorted
        return sorted
    }

    var geotaggedNodesCount: Int {
        ensureLocationCache()
        return cachedGeotaggedCount ?? 0
    }

    func connectionCount(for nodeId: UUID) -> Int {
        ensureTopologyCache()
        return cachedEdgeIndicesByNodeId?[nodeId]?.count ?? 0
    }

    func connectedEdges(for nodeId: UUID) -> [OSINTEdge] {
        ensureTopologyCache()
        guard let indices = cachedEdgeIndicesByNodeId?[nodeId], !indices.isEmpty else { return [] }
        let edges = graph.edges
        return indices.compactMap { $0 < edges.count ? edges[$0] : nil }
    }

    func otherNode(in edge: OSINTEdge, from nodeId: UUID) -> OSINTNode? {
        let otherId = edge.sourceId == nodeId ? edge.targetId : edge.sourceId
        return node(for: otherId)
    }

    // MARK: - Graph Mutation

    @discardableResult
    func addNode(
        type: NodeType,
        label: String? = nil,
        subtitle: String = "",
        notes: String = "",
        metadata: [MetadataEntry] = [],
        latitude: Double? = nil,
        longitude: Double? = nil,
        locationName: String = "",
        attachTo parentId: UUID? = nil,
        relationship: String = "connected to"
    ) -> OSINTNode {
        let anchorId = parentId ?? selectedNodeId ?? graph.nodes.first(where: { $0.type == .base })?.id
        let anchorPos = anchorId.flatMap { node(for: $0)?.position } ?? .zero

        let angle = Double.random(in: 0..<(2 * .pi))
        let distance: Double = type == .base ? 260 : 175
        let newX = anchorPos.x + cos(angle) * distance
        let newY = anchorPos.y + sin(angle) * distance

        let defaultLabel: String
        if let label, !label.isEmpty {
            defaultLabel = label
        } else {
            switch type {
            case .base: defaultLabel = "New Base Target"
            case .group: defaultLabel = "New Node Group"
            case .folder: defaultLabel = "New Picture Folder"
            default: defaultLabel = "New \(type.rawValue)"
            }
        }

        let defaultSubtitle: String
        if !subtitle.isEmpty {
            defaultSubtitle = subtitle
        } else {
            switch type {
            case .base: defaultSubtitle = "Primary Subject"
            case .group: defaultSubtitle = "Combined Node Collection"
            case .folder: defaultSubtitle = "Picture Folder"
            default: defaultSubtitle = ""
            }
        }

        let newNode = OSINTNode(
            label: defaultLabel,
            subtitle: defaultSubtitle,
            type: type,
            notes: notes,
            metadata: metadata,
            x: newX,
            y: newY,
            isPinned: type == .base,
            latitude: latitude,
            longitude: longitude,
            locationName: locationName
        )

        graph.nodes.append(newNode)

        if let anchorId, anchorId != newNode.id, type != .base || parentId != nil {
            let edge = OSINTEdge(
                sourceId: anchorId,
                targetId: newNode.id,
                label: relationship
            )
            graph.edges.append(edge)
        }

        selectedNodeId = newNode.id
        return newNode
    }

    // MARK: - Groups (Combining Nodes into One)

    var availableGroups: [OSINTNode] {
        graph.nodes.filter { $0.type == .group }
    }

    var availableFolders: [OSINTNode] {
        graph.nodes.filter { $0.type == .folder }
    }

    /// Combines an existing canvas node into an existing Group node, redirecting its connections to the Group.
    func combineNode(_ nodeId: UUID, intoGroup groupId: UUID) {
        guard nodeId != groupId,
              let nodeToMove = node(for: nodeId),
              let groupIdx = graph.nodes.firstIndex(where: { $0.id == groupId }) else { return }

        // If the node being merged is itself a group, absorb both it and its members
        var membersToAdd = [nodeToMove]
        if !nodeToMove.groupedNodes.isEmpty {
            membersToAdd.append(contentsOf: nodeToMove.groupedNodes)
            membersToAdd[0].groupedNodes = []
        }
        graph.nodes[groupIdx].groupedNodes.append(contentsOf: membersToAdd)

        // Redirect edges touching `nodeId` to `groupId`
        var updatedEdges: [OSINTEdge] = []
        for var edge in graph.edges {
            if edge.sourceId == nodeId {
                edge.sourceId = groupId
            }
            if edge.targetId == nodeId {
                edge.targetId = groupId
            }
            // Drop self-loops
            if edge.sourceId == edge.targetId {
                continue
            }
            // Avoid duplicate edges between the same pair
            let alreadyExists = updatedEdges.contains {
                ($0.sourceId == edge.sourceId && $0.targetId == edge.targetId) ||
                ($0.sourceId == edge.targetId && $0.targetId == edge.sourceId)
            }
            if !alreadyExists {
                updatedEdges.append(edge)
            }
        }
        graph.edges = updatedEdges

        // Remove the absorbed node from the canvas
        graph.nodes.removeAll { $0.id == nodeId }
        selectedNodeId = groupId
    }

    /// Creates a new Group node from one or more existing canvas nodes and combines them into it.
    func createGroup(combining nodeIds: [UUID], title: String = "Combined Group") {
        let validNodes = nodeIds.compactMap { node(for: $0) }
        guard !validNodes.isEmpty else {
            addNode(type: .group, label: title, subtitle: "Combined Node Group", relationship: "group")
            return
        }

        let avgX = validNodes.map(\.x).reduce(0, +) / Double(validNodes.count)
        let avgY = validNodes.map(\.y).reduce(0, +) / Double(validNodes.count)

        let groupNode = OSINTNode(
            label: title,
            subtitle: "Combined Node Group",
            type: .group,
            notes: "Combined group containing \(validNodes.count) node(s).",
            x: avgX,
            y: avgY
        )

        graph.nodes.append(groupNode)
        for id in nodeIds {
            combineNode(id, intoGroup: groupNode.id)
        }
        selectedNodeId = groupNode.id
    }

    /// Extracts a single member node back out of a Group node onto the canvas.
    func extractNodeFromGroup(_ memberId: UUID, fromGroup groupId: UUID) {
        guard let groupIdx = graph.nodes.firstIndex(where: { $0.id == groupId }),
              let memberIdx = graph.nodes[groupIdx].groupedNodes.firstIndex(where: { $0.id == memberId }) else { return }

        var extracted = graph.nodes[groupIdx].groupedNodes.remove(at: memberIdx)
        let groupPos = graph.nodes[groupIdx].position
        let angle = Double.random(in: 0..<(2 * .pi))
        extracted.x = groupPos.x + cos(angle) * 145
        extracted.y = groupPos.y + sin(angle) * 145
        extracted.vx = 0
        extracted.vy = 0

        graph.nodes.append(extracted)
        graph.edges.append(OSINTEdge(sourceId: groupId, targetId: extracted.id, label: "member"))
    }

    /// Ungroups all combined nodes back onto the canvas and removes the Group container.
    func ungroupAll(groupId: UUID) {
        guard let groupIdx = graph.nodes.firstIndex(where: { $0.id == groupId }) else { return }
        let groupNode = graph.nodes[groupIdx]
        let members = groupNode.groupedNodes
        guard !members.isEmpty else { return }

        let neighborEdges = connectedEdges(for: groupId)
        let neighborIds = neighborEdges.map { $0.sourceId == groupId ? $0.targetId : $0.sourceId }

        for (index, var member) in members.enumerated() {
            let angle = (2 * .pi / Double(max(members.count, 1))) * Double(index)
            member.x = groupNode.x + cos(angle) * 130
            member.y = groupNode.y + sin(angle) * 130
            member.vx = 0
            member.vy = 0
            graph.nodes.append(member)

            if let firstNeighbor = neighborIds.first {
                graph.edges.append(OSINTEdge(sourceId: firstNeighbor, targetId: member.id, label: "ungrouped"))
            }
        }

        deleteNode(groupId)
    }

    // MARK: - Pictures & Picture Folders

    func pickAndAddPictures(to nodeId: UUID) {
        let panel = NSOpenPanel()
        panel.title = "Add Pictures to Node Profile"
        panel.allowedContentTypes = [.image, .png, .jpeg, .heic, .tiff, .gif, .bmp]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK,
              let idx = nodeIndex(for: nodeId) else { return }

        for url in panel.urls {
            if let compressed = compressedJPEGData(from: url) {
                let title = url.deletingPathExtension().lastPathComponent
                let pic = NodePicture(title: title, imageData: compressed)
                graph.nodes[idx].pictures.append(pic)
            }
        }
    }

    func removePicture(_ pictureId: UUID, from nodeId: UUID) {
        guard let idx = graph.nodes.firstIndex(where: { $0.id == nodeId }) else { return }
        graph.nodes[idx].pictures.removeAll { $0.id == pictureId }
    }

    func updatePictureTitle(_ pictureId: UUID, in nodeId: UUID, newTitle: String) {
        guard let nIdx = graph.nodes.firstIndex(where: { $0.id == nodeId }),
              let pIdx = graph.nodes[nIdx].pictures.firstIndex(where: { $0.id == pictureId }) else { return }
        graph.nodes[nIdx].pictures[pIdx].title = newTitle
    }

    func setPrimaryPicture(_ pictureId: UUID, in nodeId: UUID) {
        guard let nIdx = graph.nodes.firstIndex(where: { $0.id == nodeId }),
              let pIdx = graph.nodes[nIdx].pictures.firstIndex(where: { $0.id == pictureId }) else { return }
        let pic = graph.nodes[nIdx].pictures.remove(at: pIdx)
        graph.nodes[nIdx].pictures.insert(pic, at: 0)
    }

    /// Moves or copies a picture from a node into a Picture Folder node (or creates a new Folder attached to the node).
    func sendPictureToFolder(_ picture: NodePicture, from sourceNodeId: UUID, targetFolderId: UUID?, move: Bool) {
        let destinationId: UUID
        if let targetFolderId, graph.nodes.contains(where: { $0.id == targetFolderId }) {
            destinationId = targetFolderId
        } else {
            let sourcePos = node(for: sourceNodeId)?.position ?? .zero
            let newFolder = OSINTNode(
                label: "Pictures Folder",
                subtitle: "Picture Folder",
                type: .folder,
                x: sourcePos.x + 150,
                y: sourcePos.y + 90
            )
            graph.nodes.append(newFolder)
            graph.edges.append(OSINTEdge(sourceId: sourceNodeId, targetId: newFolder.id, label: "pictures folder"))
            destinationId = newFolder.id
        }

        if let folderIdx = graph.nodes.firstIndex(where: { $0.id == destinationId }) {
            let copy = NodePicture(title: picture.title, imageData: picture.imageData)
            graph.nodes[folderIdx].pictures.append(copy)
        }

        if move {
            removePicture(picture.id, from: sourceNodeId)
        }
    }

    private func compressedJPEGData(from url: URL) -> Data? {
        let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let source = CGImageSourceCreateWithURL(url as CFURL, srcOpts as CFDictionary) {
            let maxAllowedPixelSize = 2048
            var maxDim = 0
            if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0
                let h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
                maxDim = max(w, h)
            }
            let cgImage: CGImage?
            if maxDim > 0 {
                let thumbOpts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: min(maxDim, maxAllowedPixelSize)
                ]
                cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary)
            } else {
                cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
            }
            if let cgImage {
                let bitmap = NSBitmapImageRep(cgImage: cgImage)
                if let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.82]) {
                    return jpeg
                }
            }
        }
        guard let image = NSImage(contentsOf: url),
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.82])
    }

    // MARK: - Connections & Deletion

    func toggleConnection(from sourceId: UUID, to targetId: UUID, label: String = "linked") {
        guard sourceId != targetId else { return }
        if let existingIdx = graph.edges.firstIndex(where: {
            ($0.sourceId == sourceId && $0.targetId == targetId) ||
            ($0.sourceId == targetId && $0.targetId == sourceId)
        }) {
            graph.edges.remove(at: existingIdx)
        } else {
            graph.edges.append(OSINTEdge(sourceId: sourceId, targetId: targetId, label: label))
        }
    }

    func updateEdgeLabel(edgeId: UUID, label: String) {
        guard let idx = graph.edges.firstIndex(where: { $0.id == edgeId }) else { return }
        graph.edges[idx].label = label
    }

    func removeEdge(edgeId: UUID) {
        graph.edges.removeAll { $0.id == edgeId }
    }

    func deleteNode(_ nodeId: UUID) {
        graph.nodes.removeAll { $0.id == nodeId }
        graph.edges.removeAll { $0.sourceId == nodeId || $0.targetId == nodeId }
        if selectedNodeId == nodeId {
            selectedNodeId = graph.nodes.first?.id
        }
        if connectingFromNodeId == nodeId {
            connectingFromNodeId = nil
        }
    }

    func beginDraggingNode(_ id: UUID, to position: CGPoint) {
        draggedNodeId = id
        guard let idx = nodeIndex(for: id) else { return }
        isSuppressingGraphPublish = true
        graph.nodes[idx].x = position.x
        graph.nodes[idx].y = position.y
        graph.nodes[idx].vx = 0
        graph.nodes[idx].vy = 0
        isSuppressingGraphPublish = false
        hasUnpublishedPhysicsMovement = true
        viewport.physicsTick &+= 1
        wakePhysics()
    }

    func endDraggingNode(_ id: UUID) {
        if draggedNodeId == id {
            draggedNodeId = nil
            flushUnpublishedPhysicsMovementIfNeeded()
            wakePhysics()
        }
    }

    func resetView() {
        withAnimation(.spring(duration: 0.35)) {
            zoomScale = 1.0
            panOffset = .zero
        }
        resetGlobeCamera()
    }

    // MARK: - Globe & Geolocation Resolution

    var globeZoomPercentage: Int {
        // Maps globeCameraDistance from 16,000,000m (25%) down to 800m (400%)
        let clamped = min(max(globeCameraDistance, 500.0), 16_000_000.0)
        let logMin = log10(500.0)
        let logMax = log10(16_000_000.0)
        let t = 1.0 - ((log10(clamped) - logMin) / (logMax - logMin))
        return max(15, Int((25.0 + t * 375.0).rounded()))
    }

    func zoomInActiveView() {
        if viewMode == .graph {
            withAnimation(.easeOut(duration: 0.15)) {
                zoomScale = min(2.75, zoomScale + 0.15)
            }
        } else {
            globeCameraDistance = max(350.0, globeCameraDistance * 0.52)
            globePitch = globeCameraDistance < 25_000 ? 35 : 0
            globeCameraTrigger &+= 1
        }
    }

    func zoomOutActiveView() {
        if viewMode == .graph {
            withAnimation(.easeOut(duration: 0.15)) {
                zoomScale = max(0.35, zoomScale - 0.15)
            }
        } else {
            globeCameraDistance = min(18_000_000.0, globeCameraDistance * 1.85)
            if globeCameraDistance > 50_000 { globePitch = 0 }
            globeCameraTrigger &+= 1
        }
    }

    func resetActiveView() {
        if viewMode == .graph {
            withAnimation(.spring(duration: 0.35)) {
                zoomScale = 1.0
                panOffset = .zero
            }
        } else {
            resetGlobeCamera()
        }
    }

    func resetGlobeCamera() {
        if let base = graph.nodes.first(where: { $0.type == .base }) ?? graph.nodes.first {
            let loc = resolvedLocation(for: base)
            globeFocusLat = loc.latitude
            globeFocusLon = loc.longitude
        } else {
            globeFocusLat = 56.9496
            globeFocusLon = 24.1052
        }
        globeCameraDistance = 6_200_000
        globePitch = 0
        globeHeading = 0
        globeCameraTrigger &+= 1
    }

    func focusOnNode(_ nodeId: UUID, zoomToStreetLevel: Bool = false) {
        guard let target = node(for: nodeId) else { return }
        selectedNodeId = nodeId

        if viewMode == .graph {
            withAnimation(.spring(duration: 0.35)) {
                if zoomToStreetLevel {
                    zoomScale = max(zoomScale, 1.35)
                }
                panOffset = CGSize(
                    width: -target.x * zoomScale,
                    height: -target.y * zoomScale
                )
            }
        } else {
            let loc = resolvedLocation(for: target)
            globeFocusLat = loc.latitude
            globeFocusLon = loc.longitude
            globeCameraDistance = zoomToStreetLevel ? 2_200 : min(globeCameraDistance, 650_000)
            globePitch = zoomToStreetLevel ? 42 : 0
            globeCameraTrigger &+= 1
        }
    }

    func setNodeLocation(_ nodeId: UUID, latitude: Double, longitude: Double, locationName: String? = nil) {
        guard let idx = graph.nodes.firstIndex(where: { $0.id == nodeId }) else { return }
        let clampedLat = min(max(latitude, -85.0), 85.0)
        let clampedLon = min(max(longitude, -180.0), 180.0)
        graph.nodes[idx].latitude = clampedLat
        graph.nodes[idx].longitude = clampedLon
        if let locationName, !locationName.isEmpty {
            graph.nodes[idx].locationName = locationName
        } else if graph.nodes[idx].locationName.isEmpty {
            graph.nodes[idx].locationName = String(format: "%.4f°, %.4f°", clampedLat, clampedLon)
        }
        let coordString = String(
            format: "%.4f° %@, %.4f° %@",
            abs(clampedLat), clampedLat >= 0 ? "N" : "S",
            abs(clampedLon), clampedLon >= 0 ? "E" : "W"
        )
        if let metaIdx = graph.nodes[idx].metadata.firstIndex(where: { $0.key.lowercased() == "coordinates" }) {
            graph.nodes[idx].metadata[metaIdx].value = coordString
        } else {
            graph.nodes[idx].metadata.append(MetadataEntry(key: "Coordinates", value: coordString))
        }
    }

    func clearNodeLocation(_ nodeId: UUID) {
        guard let idx = graph.nodes.firstIndex(where: { $0.id == nodeId }) else { return }
        graph.nodes[idx].latitude = nil
        graph.nodes[idx].longitude = nil
        graph.nodes[idx].locationName = ""
    }

    func isExactLocation(for node: OSINTNode) -> Bool {
        ensureLocationCache()
        return cachedExactLocationsById?[node.id] != nil
    }

    /// Resolves a coordinate on the Globe/Map for EVERY node in the graph.
    /// Nodes with explicit coordinates or coordinate metadata use their exact lat/lon.
    /// Nodes without explicit coordinates are positioned around their connected anchor/base node
    /// so all nodes and links are visible on the globe at all times.
    func resolvedLocation(for node: OSINTNode) -> (latitude: Double, longitude: Double, isExact: Bool, locationLabel: String) {
        ensureLocationCache()
        if let exact = cachedExactLocationsById?[node.id] {
            return exact
        }

        // Fallback: position relative to an explicit neighbor or base node so every node appears on the globe
        var anchorLat = 56.9496
        var anchorLon = 24.1052

        let explicitMap = cachedExplicitOrParsedCoordById ?? [:]
        let neighborEdges = connectedEdges(for: node.id)
        for edge in neighborEdges {
            let otherId = edge.sourceId == node.id ? edge.targetId : edge.sourceId
            if let anchor = explicitMap[otherId] {
                anchorLat = anchor.lat
                anchorLon = anchor.lon
                break
            }
        }

        // Convert graph (x, y) into a bounded geographic offset around the anchor
        let latOffset = max(min(-node.y * 0.012, 18.0), -18.0)
        let lonOffset = max(min(node.x * 0.022, 28.0), -28.0)
        let finalLat = max(min(anchorLat + latOffset, 78.0), -72.0)
        var finalLon = anchorLon + lonOffset
        if finalLon > 180 { finalLon -= 360 }
        if finalLon < -180 { finalLon += 360 }

        let label = node.locationName.isEmpty ? "Cluster Estimate (Unpinned)" : node.locationName
        return (finalLat, finalLon, false, label)
    }

    func openInExternalMap(_ service: ExternalMapService, for node: OSINTNode? = nil) {
        let lat: Double
        let lon: Double
        let queryLabel: String

        if let target = node ?? selectedNode {
            let loc = resolvedLocation(for: target)
            lat = loc.latitude
            lon = loc.longitude
            queryLabel = target.label
        } else {
            lat = globeFocusLat
            lon = globeFocusLon
            queryLabel = graph.title
        }

        let encodedLabel = queryLabel.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "OSINT"
        let urlString: String
        switch service {
        case .appleMaps:
            urlString = "http://maps.apple.com/?ll=\(lat),\(lon)&q=\(encodedLabel)&z=14"
        case .googleMaps:
            urlString = "https://www.google.com/maps/search/?api=1&query=\(lat),\(lon)"
        case .openStreetMap:
            urlString = "https://www.openstreetmap.org/?mlat=\(lat)&mlon=\(lon)#map=14/\(lat)/\(lon)"
        }

        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    static let builtInCities: [(name: String, keywords: [String], lat: Double, lon: Double)] = [
        ("Riga, Latvia", ["riga", "latvia"], 56.9496, 24.1052),
        ("Tallinn, Estonia", ["tallinn", "estonia"], 59.4370, 24.7536),
        ("Vilnius, Lithuania", ["vilnius", "lithuania"], 54.6872, 25.2797),
        ("Helsinki, Finland", ["helsinki", "finland"], 60.1699, 24.9384),
        ("Stockholm, Sweden", ["stockholm", "sweden"], 59.3293, 18.0686),
        ("Oslo, Norway", ["oslo", "norway"], 59.9139, 10.7522),
        ("Warsaw, Poland", ["warsaw", "poland"], 52.2297, 21.0122),
        ("Berlin, Germany", ["berlin", "germany"], 52.5200, 13.4050),
        ("Frankfurt, Germany", ["frankfurt"], 50.1109, 8.6821),
        ("Amsterdam, Netherlands", ["amsterdam", "netherlands"], 52.3676, 4.9041),
        ("London, United Kingdom", ["london", "uk", "united kingdom"], 51.5072, -0.1276),
        ("Paris, France", ["paris", "france"], 48.8566, 2.3522),
        ("Geneva, Switzerland", ["geneva", "switzerland", "zurich"], 46.2044, 6.1432),
        ("Kyiv, Ukraine", ["kyiv", "kiev", "ukraine"], 50.4501, 30.5234),
        ("New York, USA", ["new york", "nyc"], 40.7128, -74.0060),
        ("San Francisco, USA", ["san francisco", "silicon valley"], 37.7749, -122.4194),
        ("Washington, D.C., USA", ["washington"], 38.9072, -77.0369),
        ("Tokyo, Japan", ["tokyo", "japan"], 35.6762, 139.6503),
        ("Singapore", ["singapore"], 1.3521, 103.8198),
        ("Sydney, Australia", ["sydney", "australia"], -33.8688, 151.2093)
    ]

    static func lookupKnownPlace(in text: String) -> (name: String, lat: Double, lon: Double)? {
        let lower = text.lowercased()
        for entry in builtInCities {
            if entry.keywords.contains(where: { lower.contains($0) }) {
                return (entry.name, entry.lat, entry.lon)
            }
        }
        return nil
    }

    func clearGraph() {
        let baseNode = OSINTNode(
            label: "Primary Target",
            subtitle: "Base Node",
            type: .base,
            notes: "Central target of the investigation.",
            x: 0,
            y: 0,
            isPinned: true,
            latitude: 56.9496,
            longitude: 24.1052,
            locationName: "Riga, Latvia"
        )
        hasUnpublishedPhysicsMovement = false
        graph = InvestigationGraph(title: "New Investigation", nodes: [baseNode], edges: [])
        selectedNodeId = baseNode.id
        connectingFromNodeId = nil
        resetView()
        wakePhysics()
    }

    func loadSampleGraph() {
        hasUnpublishedPhysicsMovement = false
        graph = InvestigationGraph.sample()
        selectedNodeId = graph.nodes.first(where: { $0.type == .base })?.id
        connectingFromNodeId = nil
        resetView()
        wakePhysics()
    }

    // MARK: - Force-Directed Simulation (Obsidian Style, Auto-Sleeping)

    func wakePhysics() {
        physicsIdleFrames = 0
        guard isPhysicsEnabled, viewMode == .graph, graph.nodes.count > 1 else {
            stopPhysicsTimer()
            return
        }
        guard timer == nil else { return }
        let newTimer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stepPhysics()
            }
        }
        newTimer.tolerance = 0.002
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopPhysicsTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func flushUnpublishedPhysicsMovementIfNeeded() {
        if hasUnpublishedPhysicsMovement {
            hasUnpublishedPhysicsMovement = false
            structuralRevision &+= 1
            objectWillChange.send()
        }
    }

    func stepPhysics() {
        let count = graph.nodes.count
        guard isPhysicsEnabled, viewMode == .graph, count > 1 else {
            stopPhysicsTimer()
            flushUnpublishedPhysicsMovementIfNeeded()
            return
        }

        let edgePairs = resolvedEdgeIndices()

        var fx: [Double] = []
        var fy: [Double] = []
        swap(&fx, &physicsFx)
        swap(&fy, &physicsFy)
        if fx.count != count {
            fx = Array(repeating: 0.0, count: count)
            fy = Array(repeating: 0.0, count: count)
        } else {
            fx.withUnsafeMutableBufferPointer { buf in
                for i in 0..<count { buf[i] = 0.0 }
            }
            fy.withUnsafeMutableBufferPointer { buf in
                for i in 0..<count { buf[i] = 0.0 }
            }
        }

        let repulsionStrength = 9500.0
        let springStrength = 0.038
        let centerGravity = 0.004
        let damping = 0.80

        graph.nodes.withUnsafeBufferPointer { nodesBuf in
            fx.withUnsafeMutableBufferPointer { fxBuf in
                fy.withUnsafeMutableBufferPointer { fyBuf in
                    // 1. All-pairs Coulomb repulsion
                    for i in 0..<count {
                        let xi = nodesBuf[i].x
                        let yi = nodesBuf[i].y
                        var fxi = fxBuf[i]
                        var fyi = fyBuf[i]

                        if i + 1 < count {
                            for j in (i + 1)..<count {
                                let dx = nodesBuf[j].x - xi
                                let dy = nodesBuf[j].y - yi
                                let distSq = max(dx * dx + dy * dy, 400.0)
                                let scalar = repulsionStrength / (distSq * sqrt(distSq))
                                let dfx = dx * scalar
                                let dfy = dy * scalar

                                fxi -= dfx
                                fyi -= dfy
                                fxBuf[j] += dfx
                                fyBuf[j] += dfy
                            }
                        }

                        // 3. Gentle pull toward origin (folded into outer loop pass)
                        fxBuf[i] = fxi - xi * centerGravity
                        fyBuf[i] = fyi - yi * centerGravity
                    }

                    // 2. Hooke spring attraction along pre-indexed edges
                    for pair in edgePairs {
                        let i = pair.sourceIndex
                        let j = pair.targetIndex
                        let dx = nodesBuf[j].x - nodesBuf[i].x
                        let dy = nodesBuf[j].y - nodesBuf[i].y
                        let dist = max(sqrt(dx * dx + dy * dy), 1.0)
                        let scalar = (springStrength * (dist - pair.restLength)) / dist
                        let dfx = dx * scalar
                        let dfy = dy * scalar

                        fxBuf[i] += dfx
                        fyBuf[i] += dfy
                        fxBuf[j] -= dfx
                        fyBuf[j] -= dfy
                    }
                }
            }
        }

        // 4. Integrate velocities and positions in-place without triggering Sidebar/Inspector rebuilds
        isSuppressingGraphPublish = true
        var didMove = false
        let activeDraggedId = draggedNodeId

        for i in 0..<count {
            if graph.nodes[i].isPinned || graph.nodes[i].id == activeDraggedId {
                if graph.nodes[i].vx != 0 || graph.nodes[i].vy != 0 {
                    graph.nodes[i].vx = 0
                    graph.nodes[i].vy = 0
                }
                continue
            }

            var vx = (graph.nodes[i].vx + fx[i]) * damping
            var vy = (graph.nodes[i].vy + fy[i]) * damping

            let speedSq = vx * vx + vy * vy
            let maxSpeed = 12.0
            if speedSq > maxSpeed * maxSpeed {
                let scale = maxSpeed / sqrt(speedSq)
                vx *= scale
                vy *= scale
            } else if speedSq < 0.0016 { // 0.04^2
                if graph.nodes[i].vx != 0 || graph.nodes[i].vy != 0 {
                    graph.nodes[i].vx = 0
                    graph.nodes[i].vy = 0
                }
                continue
            }

            graph.nodes[i].vx = vx
            graph.nodes[i].vy = vy
            graph.nodes[i].x += vx
            graph.nodes[i].y += vy
            didMove = true
        }
        isSuppressingGraphPublish = false

        swap(&fx, &physicsFx)
        swap(&fy, &physicsFy)

        if didMove {
            physicsIdleFrames = 0
            hasUnpublishedPhysicsMovement = true
            viewport.physicsTick &+= 1
        } else if activeDraggedId == nil {
            physicsIdleFrames += 1
            if physicsIdleFrames >= 3 {
                stopPhysicsTimer()
                flushUnpublishedPhysicsMovementIfNeeded()
            }
        }
    }

    // MARK: - Persistence (Export / Import JSON)

    func saveToFile() {
        let panel = NSSavePanel()
        panel.title = "Save OSINT Investigation Graph"
        panel.nameFieldStringValue = "\(graph.title.replacingOccurrences(of: " ", with: "_")).osint.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(graph)
                try data.write(to: url)
            } catch {
                NSSound.beep()
            }
        }
    }

    func openFromFile() {
        let panel = NSOpenPanel()
        panel.title = "Open OSINT Investigation Graph"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                let decoded = try JSONDecoder().decode(InvestigationGraph.self, from: data)
                self.hasUnpublishedPhysicsMovement = false
                self.graph = decoded
                self.selectedNodeId = decoded.nodes.first?.id
                self.connectingFromNodeId = nil
                resetView()
                wakePhysics()
            } catch {
                NSSound.beep()
            }
        }
    }
}
