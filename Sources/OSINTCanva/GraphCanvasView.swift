import SwiftUI

struct GraphCanvasView: View {
    @ObservedObject var viewModel: GraphViewModel
    @ObservedObject private var viewport: GraphViewportState
    var trailingHudInset: CGFloat = 0

    @State private var dragStartPan: CGSize? = nil
    @State private var nodeDragStartPositions: [UUID: CGPoint] = [:]
    @State private var lastMagnification: CGFloat = 1.0

    init(viewModel: GraphViewModel, trailingHudInset: CGFloat = 0) {
        self.viewModel = viewModel
        self.viewport = viewModel.viewport
        self.trailingHudInset = trailingHudInset
    }

    var body: some View {
        let currentTick = viewport.physicsTick
        let activeFocusId = viewport.hoveredNodeId ?? viewModel.selectedNodeId
        let activeNeighbors = activeFocusId.map { viewModel.neighbors(of: $0) } ?? []
        let currentZoom = viewport.zoomScale
        let currentPan = viewport.panOffset

        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let usableWidth = max(0, geo.size.width - trailingHudInset)

            ZStack {
                // Background Grid & Batched Edges Canvas
                Canvas { context, size in
                    drawGrid(context: &context, size: size, center: center, zoom: currentZoom, pan: currentPan)
                    drawEdges(
                        context: &context,
                        size: size,
                        center: center,
                        zoom: currentZoom,
                        pan: currentPan,
                        activeFocusId: activeFocusId,
                        tick: currentTick
                    )
                }
                .background(Color(red: 0.07, green: 0.08, blue: 0.11))
                .contentShape(Rectangle())
                .gesture(canvasPanGesture)
                .gesture(canvasZoomGesture)
                .onTapGesture {
                    if viewModel.connectingFromNodeId != nil {
                        viewModel.connectingFromNodeId = nil
                    } else {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            viewModel.selectedNodeId = nil
                        }
                    }
                }

                // Interactive Nodes Overlay
                ForEach(viewModel.graph.nodes) { node in
                    let screenPos = CGPoint(
                        x: center.x + currentPan.width + node.x * currentZoom,
                        y: center.y + currentPan.height + node.y * currentZoom
                    )
                    let isSelected = viewModel.selectedNodeId == node.id
                    let isHovered = viewport.hoveredNodeId == node.id
                    let isConnectingSource = viewModel.connectingFromNodeId == node.id
                    let isMatched = viewModel.matchesFilter(node)
                    let isNeighborOfActive = activeNeighbors.contains(node.id)

                    NodeBadgeView(
                        node: node,
                        isSelected: isSelected,
                        isHovered: isHovered,
                        isConnectingSource: isConnectingSource,
                        isHighlightedNeighbor: isNeighborOfActive,
                        isDimmed: !isMatched,
                        zoomScale: currentZoom
                    )
                    .equatable()
                    .position(screenPos)
                    .onHover { hovering in
                        if hovering {
                            if viewport.hoveredNodeId != node.id {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    viewport.hoveredNodeId = node.id
                                }
                            }
                        } else if viewport.hoveredNodeId == node.id {
                            withAnimation(.easeOut(duration: 0.15)) {
                                viewport.hoveredNodeId = nil
                            }
                        }
                    }
                    .onTapGesture {
                        withAnimation(.spring(duration: 0.25)) {
                            handleNodeTap(node)
                        }
                    }
                    .gesture(nodeDragGesture(for: node.id))
                    .contextMenu {
                        nodeContextMenu(for: node.id)
                    }
                }

                // Floating Banner when in "Connect Mode"
                if let sourceId = viewModel.connectingFromNodeId,
                   let sourceNode = viewModel.node(for: sourceId) {
                    VStack {
                        HStack(spacing: 10) {
                            Image(systemName: "link.circle.fill")
                                .foregroundStyle(.yellow)
                            Text("Connecting from **\(sourceNode.label)** — click a node to link")
                                .font(.callout)
                                .lineLimit(1)
                            Button("Cancel") {
                                viewModel.connectingFromNodeId = nil
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.gray.opacity(0.4))
                            .controlSize(.small)
                            .delayedHoverName("Cancel Connection Mode", alignment: .bottom)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.yellow.opacity(0.5), lineWidth: 1))
                        .padding(.top, 12)
                        .padding(.horizontal, 12)
                        .padding(.trailing, trailingHudInset)

                        Spacer()
                    }
                }

                // Adaptive Bottom HUD Controls & Filter Legend
                VStack {
                    Spacer()
                    WorkspaceBottomHudBar(
                        viewModel: viewModel,
                        availableWidth: usableWidth
                    )
                    .padding(12)
                    .padding(.trailing, trailingHudInset)
                }
                .animation(.spring(duration: 0.25), value: trailingHudInset)
            }
            .clipped()
        }
    }

    // MARK: - Context Menu

    @ViewBuilder
    private func nodeContextMenu(for nodeId: UUID) -> some View {
        if let node = viewModel.node(for: nodeId) {
            Button {
                viewModel.connectingFromNodeId = node.id
            } label: {
                Label("Connect to Another Node…", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
            }

            Button {
                withAnimation(.spring(duration: 0.25)) {
                    viewModel.viewMode = .globe
                }
                viewModel.focusOnNode(node.id, zoomToStreetLevel: true)
            } label: {
                Label("View on 3D Globe / Street Map", systemImage: "globe.europe.africa.fill")
            }

            Button {
                viewModel.pickAndAddPictures(to: node.id)
            } label: {
                Label(
                    node.type == .folder ? "Add Pictures to Folder…" : "Add Picture to Node Profile…",
                    systemImage: "photo.badge.plus"
                )
            }

            Menu("Attach New Node / Folder") {
                Button {
                    viewModel.addNode(type: .folder, attachTo: node.id, relationship: "pictures folder")
                } label: {
                    Label("Picture Folder", systemImage: "folder.fill")
                }

                Button {
                    viewModel.addNode(type: .group, attachTo: node.id, relationship: "group")
                } label: {
                    Label("Node Group", systemImage: "rectangle.3.group.fill")
                }

                Divider()

                ForEach(NodeType.pointTypes) { pointType in
                    Button {
                        viewModel.addNode(type: pointType, attachTo: node.id)
                    } label: {
                        Label(pointType.rawValue, systemImage: pointType.systemIcon)
                    }
                }
            }

            if node.type != .base {
                Menu("Combine into Group") {
                    Button {
                        viewModel.createGroup(combining: [node.id], title: "\(node.label) Group")
                    } label: {
                        Label("Create New Group with This Node", systemImage: "plus.rectangle.on.rectangle")
                    }

                    let existingGroups = viewModel.availableGroups.filter { $0.id != node.id }
                    if !existingGroups.isEmpty {
                        Divider()
                        ForEach(existingGroups) { grp in
                            Button {
                                viewModel.combineNode(node.id, intoGroup: grp.id)
                            } label: {
                                Label("Add to \"\(grp.label)\"", systemImage: "rectangle.3.group.fill")
                            }
                        }
                    }
                }
            }

            if node.type == .group && !node.groupedNodes.isEmpty {
                Button {
                    viewModel.ungroupAll(groupId: node.id)
                } label: {
                    Label("Ungroup All (\(node.groupedNodes.count) Nodes)", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            }

            Button {
                if let idx = viewModel.nodeIndex(for: node.id) {
                    viewModel.graph.nodes[idx].isPinned.toggle()
                }
            } label: {
                Label(node.isPinned ? "Unpin Position" : "Pin Position", systemImage: node.isPinned ? "pin.slash" : "pin.fill")
            }

            Divider()

            Button(role: .destructive) {
                viewModel.deleteNode(node.id)
            } label: {
                Label("Delete Node", systemImage: "trash")
            }
        }
    }

    // MARK: - Gestures

    private func handleNodeTap(_ node: OSINTNode) {
        if let sourceId = viewModel.connectingFromNodeId {
            if sourceId != node.id {
                viewModel.toggleConnection(from: sourceId, to: node.id, label: "linked")
            }
            viewModel.connectingFromNodeId = nil
            viewModel.selectedNodeId = node.id
        } else {
            viewModel.selectedNodeId = node.id
        }
    }

    private func nodeDragGesture(for nodeId: UUID) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if nodeDragStartPositions[nodeId] == nil {
                    nodeDragStartPositions[nodeId] = viewModel.node(for: nodeId)?.position ?? .zero
                    if viewModel.selectedNodeId != nodeId {
                        viewModel.selectedNodeId = nodeId
                    }
                }
                guard let start = nodeDragStartPositions[nodeId] else { return }
                let scale = viewport.zoomScale
                let newPos = CGPoint(
                    x: start.x + value.translation.width / scale,
                    y: start.y + value.translation.height / scale
                )
                viewModel.beginDraggingNode(nodeId, to: newPos)
            }
            .onEnded { _ in
                nodeDragStartPositions.removeValue(forKey: nodeId)
                viewModel.endDraggingNode(nodeId)
            }
    }

    private var canvasPanGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragStartPan == nil {
                    dragStartPan = viewport.panOffset
                }
                guard let start = dragStartPan else { return }
                viewport.panOffset = CGSize(
                    width: start.width + value.translation.width,
                    height: start.height + value.translation.height
                )
            }
            .onEnded { _ in
                dragStartPan = nil
            }
    }

    private var canvasZoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let delta = value / lastMagnification
                lastMagnification = value
                let nextScale = viewport.zoomScale * delta
                viewport.zoomScale = min(max(nextScale, 0.35), 2.75)
            }
            .onEnded { _ in
                lastMagnification = 1.0
            }
    }

    // MARK: - Canvas Drawing

    private func drawGrid(context: inout GraphicsContext, size: CGSize, center: CGPoint, zoom: CGFloat, pan: CGSize) {
        let baseStep: CGFloat = 44
        let step = baseStep * zoom
        guard step > 12 else { return }

        var offsetX = (center.x + pan.width).truncatingRemainder(dividingBy: step)
        var offsetY = (center.y + pan.height).truncatingRemainder(dividingBy: step)
        if offsetX < 0 { offsetX += step }
        if offsetY < 0 { offsetY += step }

        var path = Path()
        var x = offsetX
        while x < size.width {
            var y = offsetY
            while y < size.height {
                path.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                y += step
            }
            x += step
        }
        context.fill(path, with: .color(Color.white.opacity(0.08)))
    }

    private func drawEdges(
        context: inout GraphicsContext,
        size: CGSize,
        center: CGPoint,
        zoom: CGFloat,
        pan: CGSize,
        activeFocusId: UUID?,
        tick: UInt64
    ) {
        _ = tick
        let nodes = viewModel.graph.nodes
        let edges = viewModel.graph.edges
        let resolvedPairs = viewModel.resolvedEdgeIndices()
        guard !resolvedPairs.isEmpty else { return }

        let margin: CGFloat = 90
        let minX = -margin
        let minY = -margin
        let maxX = size.width + margin
        let maxY = size.height + margin
        let showLabels = viewModel.showEdgeLabels && zoom > 0.65
        let labelFont = Font.system(size: max(9, 10 * zoom), weight: .medium, design: .rounded)
        let transX = center.x + pan.width
        let transY = center.y + pan.height

        var matchedPath = Path()
        var hasMatched = false
        var dimmedPath = Path()
        var hasDimmed = false
        var focusedDraws: [(p1: CGPoint, p2: CGPoint, color: Color, label: String, showLabel: Bool)] = []
        var unfocusedLabels: [(mid: CGPoint, label: String)] = []

        for pair in resolvedPairs {
            guard pair.sourceIndex < nodes.count,
                  pair.targetIndex < nodes.count,
                  pair.edgeIndex < edges.count else { continue }
            let source = nodes[pair.sourceIndex]
            let target = nodes[pair.targetIndex]

            let p1 = CGPoint(x: transX + source.x * zoom, y: transY + source.y * zoom)
            let p2 = CGPoint(x: transX + target.x * zoom, y: transY + target.y * zoom)

            // Fast viewport bounding-box cull
            if (p1.x < minX && p2.x < minX) || (p1.x > maxX && p2.x > maxX) ||
               (p1.y < minY && p2.y < minY) || (p1.y > maxY && p2.y > maxY) {
                continue
            }

            let edge = edges[pair.edgeIndex]
            let isFocusedEdge = activeFocusId == source.id || activeFocusId == target.id
            let bothMatch = viewModel.matchesFilter(source) && viewModel.matchesFilter(target)

            if isFocusedEdge {
                focusedDraws.append((
                    p1: p1,
                    p2: p2,
                    color: source.type.color.opacity(0.90),
                    label: edge.label,
                    showLabel: showLabels && !edge.label.isEmpty && bothMatch
                ))
            } else if bothMatch {
                matchedPath.move(to: p1)
                matchedPath.addLine(to: p2)
                hasMatched = true
                if showLabels && !edge.label.isEmpty {
                    let mid = CGPoint(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)
                    if mid.x >= minX && mid.x <= maxX && mid.y >= minY && mid.y <= maxY {
                        unfocusedLabels.append((mid: mid, label: edge.label))
                    }
                }
            } else {
                dimmedPath.move(to: p1)
                dimmedPath.addLine(to: p2)
                hasDimmed = true
            }
        }

        if hasDimmed {
            context.stroke(dimmedPath, with: .color(Color.white.opacity(0.06)), lineWidth: max(1.0 * zoom, 0.8))
        }
        if hasMatched {
            context.stroke(matchedPath, with: .color(Color.white.opacity(0.24)), lineWidth: max(1.4 * zoom, 0.8))
        }

        let focusedWidth = max(2.5 * zoom, 0.8)
        for item in focusedDraws {
            var line = Path()
            line.move(to: item.p1)
            line.addLine(to: item.p2)
            context.stroke(line, with: .color(item.color), lineWidth: focusedWidth)
        }

        for item in unfocusedLabels {
            let text = Text(item.label)
                .font(labelFont)
                .foregroundColor(.white.opacity(0.55))
            context.draw(text, at: item.mid, anchor: .center)
        }

        for item in focusedDraws where item.showLabel {
            let mid = CGPoint(x: (item.p1.x + item.p2.x) * 0.5, y: (item.p1.y + item.p2.y) * 0.5)
            if mid.x >= minX && mid.x <= maxX && mid.y >= minY && mid.y <= maxY {
                let text = Text(item.label)
                    .font(labelFont)
                    .foregroundColor(.white.opacity(0.95))
                context.draw(text, at: mid, anchor: .center)
            }
        }
    }

    // MARK: - Adaptive Overlays

    @ViewBuilder
    private func adaptiveLegendOverlay(isCompact: Bool, availableWidth: CGFloat) -> some View {
        let maxLegendWidth = max(160, availableWidth - 185)

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: isCompact ? 6 : 10) {
                ForEach(NodeType.allCases) { type in
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if viewModel.activeTypeFilter == type {
                                viewModel.activeTypeFilter = nil
                            } else {
                                viewModel.activeTypeFilter = type
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: type.systemIcon)
                                .font(.system(size: 9))
                                .foregroundStyle(type.color)
                            Text(type.rawValue)
                                .font(.caption2.weight(viewModel.activeTypeFilter == type ? .bold : .regular))
                                .foregroundStyle(
                                    viewModel.activeTypeFilter == nil || viewModel.activeTypeFilter == type
                                    ? Color.white.opacity(0.9)
                                    : Color.white.opacity(0.4)
                                )
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            viewModel.activeTypeFilter == type
                            ? type.color.opacity(0.25)
                            : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName(
                        viewModel.activeTypeFilter == type
                        ? "Clear \(type.rawValue) Filter"
                        : "Filter by \(type.rawValue)"
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .frame(maxWidth: isCompact ? maxLegendWidth : nil)
        .fixedSize(horizontal: !isCompact, vertical: true)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var canvasControlsOverlay: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    viewModel.zoomScale = max(0.35, viewModel.zoomScale - 0.15)
                }
            } label: {
                DelayedInlineHoverLabel(title: "Zoom Out", systemImage: "minus.magnifyingglass")
            }

            Text("\(Int(viewModel.zoomScale * 100))%")
                .font(.caption.monospacedDigit())
                .frame(width: 40)

            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    viewModel.zoomScale = min(2.75, viewModel.zoomScale + 0.15)
                }
            } label: {
                DelayedInlineHoverLabel(title: "Zoom In", systemImage: "plus.magnifyingglass")
            }

            Divider()
                .frame(height: 14)

            Button {
                viewModel.resetView()
            } label: {
                DelayedInlineHoverLabel(title: "Center Canvas", systemImage: "scope")
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

struct NodeBadgeView: View, Equatable {
    let node: OSINTNode
    let isSelected: Bool
    let isHovered: Bool
    let isConnectingSource: Bool
    let isHighlightedNeighbor: Bool
    let isDimmed: Bool
    let zoomScale: CGFloat

    static func == (lhs: NodeBadgeView, rhs: NodeBadgeView) -> Bool {
        lhs.node.id == rhs.node.id &&
        lhs.isSelected == rhs.isSelected &&
        lhs.isHovered == rhs.isHovered &&
        lhs.isConnectingSource == rhs.isConnectingSource &&
        lhs.isHighlightedNeighbor == rhs.isHighlightedNeighbor &&
        lhs.isDimmed == rhs.isDimmed &&
        lhs.zoomScale == rhs.zoomScale &&
        lhs.node.type == rhs.node.type &&
        lhs.node.isPinned == rhs.node.isPinned &&
        lhs.node.label == rhs.node.label &&
        lhs.node.subtitle == rhs.node.subtitle &&
        lhs.node.groupedNodes.count == rhs.node.groupedNodes.count &&
        lhs.node.pictures.count == rhs.node.pictures.count &&
        lhs.node.pictures.first?.id == rhs.node.pictures.first?.id
    }

    var body: some View {
        let r = node.type.radius * zoomScale
        let interactiveScale: CGFloat = isHovered ? 1.09 : (isSelected ? 1.04 : 1.0)

        VStack(spacing: 4 * zoomScale) {
            ZStack {
                // Base node outer target halo
                if node.type.isBase {
                    Circle()
                        .strokeBorder(
                            node.type.color.opacity(isSelected || isHovered ? 0.90 : 0.45),
                            style: StrokeStyle(lineWidth: 2 * zoomScale, dash: [5 * zoomScale, 3 * zoomScale])
                        )
                        .frame(width: r * 2.55, height: r * 2.55)
                }

                // Group node double-ring indicator
                if node.type == .group {
                    Circle()
                        .strokeBorder(
                            node.type.color.opacity(isSelected || isHovered ? 0.85 : 0.4),
                            style: StrokeStyle(lineWidth: 1.6 * zoomScale, dash: [3 * zoomScale, 2 * zoomScale])
                        )
                        .frame(width: r * 2.4, height: r * 2.4)
                }

                // Selection / Hover / Connection glow ring
                if isSelected || isConnectingSource || isHovered {
                    Circle()
                        .stroke(
                            isConnectingSource ? Color.yellow : (isSelected ? Color.white : node.type.color.opacity(0.8)),
                            lineWidth: (isSelected || isConnectingSource ? 2.5 : 1.6) * zoomScale
                        )
                        .frame(width: r * 2.25, height: r * 2.25)
                        .shadow(color: node.type.color.opacity(isSelected ? 0.85 : 0.55), radius: isSelected ? 10 : 6)
                }

                if node.type == .folder {
                    // Folder node: specifically rendered as a prominent folder symbol
                    ZStack {
                        RoundedRectangle(cornerRadius: r * 0.45)
                            .fill(
                                RadialGradient(
                                    colors: [
                                        node.type.color.opacity(0.32),
                                        node.type.color.opacity(0.14)
                                    ],
                                    center: .center,
                                    startRadius: 2,
                                    endRadius: r * 1.5
                                )
                            )
                            .frame(width: r * 2.15, height: r * 1.9)
                            .overlay(
                                RoundedRectangle(cornerRadius: r * 0.45)
                                    .strokeBorder(
                                        node.type.color.opacity(isSelected || isHovered ? 0.95 : 0.55),
                                        lineWidth: 1.6 * zoomScale
                                    )
                            )

                        Image(systemName: "folder.fill")
                            .font(.system(size: r * 1.25, weight: .semibold))
                            .foregroundStyle(node.type.color)
                            .shadow(color: .black.opacity(0.45), radius: 3)
                    }
                } else if let primaryPic = node.pictures.first,
                          let nsImg = primaryPic.thumbnail(maxPixelSize: 160) ?? primaryPic.nsImage {
                    // Node with a profile picture: show circular profile avatar with colored border + corner type icon
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: r * 2, height: r * 2)
                        .clipShape(Circle())
                        .overlay(
                            Circle()
                                .strokeBorder(node.type.color, lineWidth: 2.4 * zoomScale)
                        )
                        .shadow(color: node.type.color.opacity(0.45), radius: 8)
                        .overlay(alignment: .bottomTrailing) {
                            ZStack {
                                Circle()
                                    .fill(node.type.color)
                                    .frame(width: max(12, r * 0.78), height: max(12, r * 0.78))
                                Image(systemName: node.type.systemIcon)
                                    .font(.system(size: max(7, r * 0.42), weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .offset(x: 2 * zoomScale, y: 2 * zoomScale)
                        }
                } else {
                    // Standard Core Node Circle
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    node.type.color.opacity(0.95),
                                    node.type.color.opacity(0.65)
                                ],
                                center: .topLeading,
                                startRadius: 2,
                                endRadius: r * 1.6
                            )
                        )
                        .frame(width: r * 2, height: r * 2)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    Color.white.opacity(isSelected || isHovered || isHighlightedNeighbor ? 0.92 : 0.35),
                                    lineWidth: (node.type.isBase ? 2.2 : 1.2) * zoomScale
                                )
                        )
                        .shadow(color: node.type.color.opacity(node.type.isBase ? 0.55 : 0.3), radius: node.type.isBase ? 12 : 6)

                    Image(systemName: node.type.systemIcon)
                        .font(.system(size: r * 0.88, weight: .semibold))
                        .foregroundStyle(.white)
                }

                // Count badge for Group nodes or Picture Folders
                if node.type == .group && !node.groupedNodes.isEmpty {
                    Text("\(node.groupedNodes.count)")
                        .font(.system(size: max(8, 9 * zoomScale), weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 4 * zoomScale)
                        .padding(.vertical, 1 * zoomScale)
                        .background(node.type.color, in: Capsule())
                        .offset(x: r * 0.85, y: -r * 0.85)
                } else if node.type == .folder && !node.pictures.isEmpty {
                    Text("\(node.pictures.count)")
                        .font(.system(size: max(8, 9 * zoomScale), weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 4 * zoomScale)
                        .padding(.vertical, 1 * zoomScale)
                        .background(node.type.color, in: Capsule())
                        .offset(x: r * 0.9, y: -r * 0.78)
                }

                if node.isPinned {
                    Circle()
                        .fill(Color.white)
                        .frame(width: max(5, 6 * zoomScale), height: max(5, 6 * zoomScale))
                        .offset(x: -r * 0.72, y: -r * 0.72)
                }
            }
            .scaleEffect(interactiveScale)

            if zoomScale > 0.5 {
                VStack(spacing: 1) {
                    Text(node.label)
                        .font(.system(size: max(10, (node.type.isBase ? 13 : 11) * zoomScale), weight: node.type.isBase ? .bold : .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if !node.subtitle.isEmpty && (zoomScale > 0.75 || isHovered || isSelected) {
                        Text(node.subtitle)
                            .font(.system(size: max(8, 9.5 * zoomScale), weight: .regular))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 6 * zoomScale)
                .padding(.vertical, 2 * zoomScale)
                .background(
                    Color.black.opacity(isSelected || isHovered ? 0.82 : 0.48),
                    in: RoundedRectangle(cornerRadius: 5 * zoomScale)
                )
            }
        }
        .opacity(isDimmed ? 0.2 : 1.0)
        .animation(.spring(duration: 0.2), value: isHovered)
        .animation(.easeOut(duration: 0.15), value: isSelected)
        .animation(.easeOut(duration: 0.15), value: isDimmed)
    }
}
