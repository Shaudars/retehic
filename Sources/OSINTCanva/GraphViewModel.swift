import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CoreLocation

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
final class GraphViewModel: ObservableObject {
    static let shared = GraphViewModel()

    @Published var graph: InvestigationGraph
    @Published var selectedNodeId: UUID?
    @Published var hoveredNodeId: UUID?
    @Published var connectingFromNodeId: UUID?

    // View mode: Graph vs 3D Globe / Map
    @Published var viewMode: CanvasViewMode = .graph
    @Published var globeProvider: GlobeMapProvider = .appleHybridGlobe
    @Published var isPlacingNodeLocationOnMap: Bool = false

    // Globe camera state (distance in meters: ~14,000,000m is full 3D globe; ~500m is street map)
    @Published var globeCameraDistance: Double = 6_200_000
    @Published var globeFocusLat: Double = 56.9496
    @Published var globeFocusLon: Double = 20.0
    @Published var globePitch: Double = 0
    @Published var globeHeading: Double? = nil
    @Published var globeCameraTrigger: Int = 0

    @Published var searchText: String = ""
    @Published var activeTypeFilter: NodeType? = nil
    @Published var onlyGeotaggedFilter: Bool = false
    @Published var sidebarSortOrder: SidebarSortOrder = .category
    @Published var isPhysicsEnabled: Bool = true
    @Published var showEdgeLabels: Bool = true

    // Canvas transform state
    @Published var zoomScale: CGFloat = 1.0
    @Published var panOffset: CGSize = .zero

    private var timer: Timer?
    private var draggedNodeId: UUID?

    init() {
        let initial = InvestigationGraph.sample()
        self.graph = initial
        self.selectedNodeId = initial.nodes.first(where: { $0.type == .base })?.id
        startPhysicsTimer()
    }

    var selectedNode: OSINTNode? {
        get {
            guard let id = selectedNodeId else { return nil }
            return graph.nodes.first(where: { $0.id == id })
        }
        set {
            guard let updated = newValue,
                  let idx = graph.nodes.firstIndex(where: { $0.id == updated.id }) else { return }
            graph.nodes[idx] = updated
        }
    }

    func node(for id: UUID) -> OSINTNode? {
        graph.nodes.first(where: { $0.id == id })
    }

    func matchesFilter(_ node: OSINTNode) -> Bool {
        if onlyGeotaggedFilter && !node.hasExplicitCoordinates {
            return false
        }
        if let filter = activeTypeFilter, node.type != filter {
            return false
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty { return true }
        if node.label.lowercased().contains(query) { return true }
        if node.subtitle.lowercased().contains(query) { return true }
        if node.locationName.lowercased().contains(query) { return true }
        if node.notes.lowercased().contains(query) { return true }
        if node.type.rawValue.lowercased().contains(query) { return true }
        if node.metadata.contains(where: {
            $0.key.lowercased().contains(query) || $0.value.lowercased().contains(query)
        }) {
            return true
        }
        if node.pictures.contains(where: { $0.title.lowercased().contains(query) }) {
            return true
        }
        if node.groupedNodes.contains(where: {
            $0.label.lowercased().contains(query) || $0.subtitle.lowercased().contains(query)
        }) {
            return true
        }
        return false
    }

    func sortedNodes(_ nodes: [OSINTNode]) -> [OSINTNode] {
        switch sidebarSortOrder {
        case .category:
            return nodes
        case .alphabetical:
            return nodes.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
        case .connections:
            return nodes.sorted { connectedEdges(for: $0.id).count > connectedEdges(for: $1.id).count }
        case .geotagged:
            return nodes.sorted {
                if $0.hasExplicitCoordinates != $1.hasExplicitCoordinates {
                    return $0.hasExplicitCoordinates && !$1.hasExplicitCoordinates
                }
                return $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
            }
        }
    }

    var geotaggedNodesCount: Int {
        graph.nodes.filter(\.hasExplicitCoordinates).count
    }

    func connectedEdges(for nodeId: UUID) -> [OSINTEdge] {
        graph.edges.filter { $0.sourceId == nodeId || $0.targetId == nodeId }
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
              let idx = graph.nodes.firstIndex(where: { $0.id == nodeId }) else { return }

        for url in panel.urls {
            if let image = NSImage(contentsOf: url),
               let compressed = compressedJPEGData(from: image) {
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

    private func compressedJPEGData(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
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
        guard let idx = graph.nodes.firstIndex(where: { $0.id == id }) else { return }
        graph.nodes[idx].x = position.x
        graph.nodes[idx].y = position.y
        graph.nodes[idx].vx = 0
        graph.nodes[idx].vy = 0
    }

    func endDraggingNode(_ id: UUID) {
        if draggedNodeId == id {
            draggedNodeId = nil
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

    /// Resolves a coordinate on the Globe/Map for EVERY node in the graph.
    /// Nodes with explicit coordinates or coordinate metadata use their exact lat/lon.
    /// Nodes without explicit coordinates are positioned around their connected anchor/base node
    /// so all nodes and links are visible on the globe at all times.
    func resolvedLocation(for node: OSINTNode) -> (latitude: Double, longitude: Double, isExact: Bool, locationLabel: String) {
        if let lat = node.latitude, let lon = node.longitude {
            let label = node.locationName.isEmpty
                ? String(format: "%.3f°, %.3f°", lat, lon)
                : node.locationName
            return (lat, lon, true, label)
        }

        if let parsed = node.parsedMetadataCoordinate {
            let label = node.locationName.isEmpty
                ? String(format: "%.3f°, %.3f°", parsed.lat, parsed.lon)
                : node.locationName
            return (parsed.lat, parsed.lon, true, label)
        }

        if let known = Self.lookupKnownPlace(in: "\(node.label) \(node.subtitle) \(node.locationName)") {
            return (known.lat, known.lon, true, known.name)
        }

        // Fallback: position relative to an explicit neighbor or base node so every node appears on the globe
        var anchorLat = 56.9496
        var anchorLon = 24.1052

        let neighborEdges = connectedEdges(for: node.id)
        for edge in neighborEdges {
            if let neighbor = otherNode(in: edge, from: node.id) {
                if let nLat = neighbor.latitude, let nLon = neighbor.longitude {
                    anchorLat = nLat
                    anchorLon = nLon
                    break
                } else if let nParsed = neighbor.parsedMetadataCoordinate {
                    anchorLat = nParsed.lat
                    anchorLon = nParsed.lon
                    break
                }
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
        graph = InvestigationGraph(title: "New Investigation", nodes: [baseNode], edges: [])
        selectedNodeId = baseNode.id
        connectingFromNodeId = nil
        resetView()
    }

    func loadSampleGraph() {
        graph = InvestigationGraph.sample()
        selectedNodeId = graph.nodes.first(where: { $0.type == .base })?.id
        connectingFromNodeId = nil
        resetView()
    }

    // MARK: - Force-Directed Simulation (Obsidian Style)

    private func startPhysicsTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.stepPhysics()
            }
        }
    }

    func stepPhysics() {
        guard isPhysicsEnabled, viewMode == .graph, graph.nodes.count > 1 else { return }

        let count = graph.nodes.count
        var fx = Array(repeating: 0.0, count: count)
        var fy = Array(repeating: 0.0, count: count)

        let repulsionStrength = 9500.0
        let springStrength = 0.038
        let idealLengthBase = 175.0
        let idealLengthPoint = 140.0
        let centerGravity = 0.004
        let damping = 0.80

        // 1. All-pairs Coulomb repulsion
        for i in 0..<count {
            for j in (i + 1)..<count {
                let dx = graph.nodes[j].x - graph.nodes[i].x
                let dy = graph.nodes[j].y - graph.nodes[i].y
                let distSq = max(dx * dx + dy * dy, 400.0)
                let dist = sqrt(distSq)
                let force = repulsionStrength / distSq
                let ux = dx / dist
                let uy = dy / dist

                fx[i] -= ux * force
                fy[i] -= uy * force
                fx[j] += ux * force
                fy[j] += uy * force
            }
        }

        // 2. Hooke spring attraction along edges
        let indexById = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) })
        for edge in graph.edges {
            guard let i = indexById[edge.sourceId], let j = indexById[edge.targetId] else { continue }
            let dx = graph.nodes[j].x - graph.nodes[i].x
            let dy = graph.nodes[j].y - graph.nodes[i].y
            let dist = max(sqrt(dx * dx + dy * dy), 1.0)
            let touchesBase = graph.nodes[i].type == .base || graph.nodes[j].type == .base
            let restLength = touchesBase ? idealLengthBase : idealLengthPoint
            let displacement = dist - restLength
            let force = springStrength * displacement
            let ux = dx / dist
            let uy = dy / dist

            fx[i] += ux * force
            fy[i] += uy * force
            fx[j] -= ux * force
            fy[j] -= uy * force
        }

        // 3. Gentle pull toward origin
        for i in 0..<count {
            fx[i] -= graph.nodes[i].x * centerGravity
            fy[i] -= graph.nodes[i].y * centerGravity
        }

        // 4. Integrate velocities and positions (only publish if a node actually moved)
        var updatedNodes = graph.nodes
        var didMove = false

        for i in 0..<count {
            let node = updatedNodes[i]
            if node.isPinned || node.id == draggedNodeId {
                if updatedNodes[i].vx != 0 || updatedNodes[i].vy != 0 {
                    updatedNodes[i].vx = 0
                    updatedNodes[i].vy = 0
                }
                continue
            }

            var vx = (node.vx + fx[i]) * damping
            var vy = (node.vy + fy[i]) * damping

            let speed = sqrt(vx * vx + vy * vy)
            let maxSpeed = 12.0
            if speed > maxSpeed {
                vx = (vx / speed) * maxSpeed
                vy = (vy / speed) * maxSpeed
            }

            if speed < 0.04 {
                updatedNodes[i].vx = 0
                updatedNodes[i].vy = 0
                continue
            }

            updatedNodes[i].vx = vx
            updatedNodes[i].vy = vy
            updatedNodes[i].x += vx
            updatedNodes[i].y += vy
            didMove = true
        }

        if didMove {
            graph.nodes = updatedNodes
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
                self.graph = decoded
                self.selectedNodeId = decoded.nodes.first?.id
                self.connectingFromNodeId = nil
                resetView()
            } catch {
                NSSound.beep()
            }
        }
    }
}
