import SwiftUI

struct ContentView: View {
    @ObservedObject private var viewModel = GraphViewModel.shared
    @ObservedObject private var updater = AppUpdater.shared
    @State private var showInspector: Bool = true
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @State private var expandedGroupIds: Set<UUID> = []

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            leftDirectorySidebar
                .navigationSplitViewColumnWidth(min: 225, ideal: 265, max: 330)
        } detail: {
            GeometryReader { detailGeo in
                let isCompactMode = detailGeo.size.width < 780
                let floatingInspectorWidth = min(305, max(255, detailGeo.size.width * 0.40))
                let isFloatingInspectorVisible = isCompactMode && showInspector && viewModel.selectedNode != nil
                let trailingHudInset: CGFloat = isFloatingInspectorVisible ? (floatingInspectorWidth + 12) : 0

                if isCompactMode {
                    // Windowed / Compact Adaptive Mode:
                    // Full-bleed interactive canvas or 3D globe with a floating glass Inspector drawer
                    ZStack(alignment: .trailing) {
                        activeWorkspaceCanvas(trailingHudInset: trailingHudInset)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if isFloatingInspectorVisible {
                            InspectorSidebarView(
                                viewModel: viewModel,
                                isFloating: true,
                                floatingWidth: floatingInspectorWidth,
                                onClose: {
                                    withAnimation(.spring(duration: 0.25)) {
                                        showInspector = false
                                    }
                                }
                            )
                            .padding(.vertical, 12)
                            .padding(.trailing, 12)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                            .zIndex(10)
                        }
                    }
                    .animation(.spring(duration: 0.26), value: viewModel.selectedNodeId)
                    .animation(.spring(duration: 0.26), value: showInspector)
                } else {
                    // Wide / Desktop Mode:
                    // Docked split view with canvas/globe and side-by-side inspector
                    HStack(spacing: 0) {
                        activeWorkspaceCanvas(trailingHudInset: 0)
                            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)

                        if showInspector {
                            Divider()
                            InspectorSidebarView(viewModel: viewModel, isFloating: false)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(duration: 0.24), value: showInspector)
                }
            }
        }
        .navigationTitle("retehic — \(viewModel.graph.title)")
        .task {
            updater.startAutomaticChecks()
        }
        .overlay(alignment: .topTrailing) {
            UpdateNotificationOverlay(updater: updater)
                .padding(.top, 12)
                .padding(.trailing, 16)
                .zIndex(50)
        }
        .onChange(of: viewModel.selectedNodeId) { _, newValue in
            if newValue != nil && !showInspector {
                withAnimation(.spring(duration: 0.25)) {
                    showInspector = true
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    viewModel.addNode(type: .base, label: "New Base Target", subtitle: "Primary Subject")
                } label: {
                    DelayedInlineHoverLabel(title: "Add Base Target", systemImage: "scope")
                }

                Button {
                    viewModel.addNode(
                        type: .group,
                        attachTo: viewModel.selectedNodeId,
                        relationship: "group"
                    )
                } label: {
                    DelayedInlineHoverLabel(
                        title: "Add Node Group",
                        systemImage: "rectangle.3.group.fill",
                        tintColor: NodeType.group.color
                    )
                }

                Button {
                    viewModel.addNode(
                        type: .folder,
                        attachTo: viewModel.selectedNodeId,
                        relationship: "pictures folder"
                    )
                } label: {
                    DelayedInlineHoverLabel(
                        title: "Add Picture Folder",
                        systemImage: "folder.fill",
                        tintColor: NodeType.folder.color
                    )
                }

                Menu {
                    ForEach(NodeType.pointTypes) { pointType in
                        Button {
                            viewModel.addNode(
                                type: pointType,
                                attachTo: viewModel.selectedNodeId,
                                relationship: "connected"
                            )
                        } label: {
                            Label("New \(pointType.rawValue)", systemImage: pointType.systemIcon)
                        }
                    }
                } label: {
                    DelayedInlineHoverLabel(title: "Add Point Node", systemImage: "plus.circle.fill")
                }

                if let selectedId = viewModel.selectedNodeId {
                    Button {
                        viewModel.pickAndAddPictures(to: selectedId)
                    } label: {
                        DelayedInlineHoverLabel(title: "Add Picture to Node", systemImage: "photo.badge.plus")
                    }

                    Button {
                        if viewModel.connectingFromNodeId == selectedId {
                            viewModel.connectingFromNodeId = nil
                        } else {
                            viewModel.connectingFromNodeId = selectedId
                        }
                    } label: {
                        DelayedInlineHoverLabel(
                            title: "Connect Node",
                            systemImage: "point.topleft.down.curvedto.point.bottomright.up",
                            tintColor: viewModel.connectingFromNodeId == selectedId ? .yellow : nil
                        )
                    }
                }
            }

            // Group 1: Force Graph & Edge Labels (connected pair)
            ToolbarItem(id: "graph-simulation-controls", placement: .primaryAction) {
                HStack(spacing: 2) {
                    Button {
                        viewModel.isPhysicsEnabled.toggle()
                    } label: {
                        DelayedInlineHoverLabel(
                            title: viewModel.isPhysicsEnabled ? "Force Graph: On" : "Force Graph: Paused",
                            systemImage: viewModel.isPhysicsEnabled ? "waveform.path.ecg" : "pause.circle",
                            tintColor: viewModel.isPhysicsEnabled ? .accentColor : .secondary
                        )
                    }
                    .buttonStyle(.borderless)

                    Divider()
                        .frame(height: 14)

                    Button {
                        viewModel.showEdgeLabels.toggle()
                    } label: {
                        DelayedInlineHoverLabel(
                            title: viewModel.showEdgeLabels ? "Hide Edge Labels" : "Show Edge Labels",
                            systemImage: "tag",
                            tintColor: viewModel.showEdgeLabels ? .accentColor : .secondary
                        )
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )
            }

            // Group 2 (Separate Button Group): OSINT Search Engine Window Launcher & Recon Menu
            ToolbarItem(id: "osint-search-engine-group", placement: .primaryAction) {
                HStack(spacing: 2) {
                    Button {
                        SearchEngineWindowController.shared.openSearchWindow(
                            initialQuery: viewModel.selectedNode?.label
                        )
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkle.magnifyingglass")
                                .foregroundStyle(.cyan)
                            Text("Search Engine")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                        .delayedHoverName("Open OSINT Search Engine Window")
                    }
                    .buttonStyle(.borderless)

                    Divider()
                        .frame(height: 14)

                    Menu {
                        Button {
                            SearchEngineWindowController.shared.openSearchWindow(
                                initialQuery: viewModel.selectedNode?.label,
                                tab: .reconMatrix
                            )
                        } label: {
                            Label("Open OSINT Recon & Dork Matrix…", systemImage: "magnifyingglass.circle.fill")
                        }

                        Button {
                            SearchEngineWindowController.shared.openSearchWindow(
                                initialQuery: viewModel.selectedNode?.label,
                                tab: .graphCorrelation
                            )
                        } label: {
                            Label("Correlate Across Investigation Graph…", systemImage: "point.3.connected.trianglepath.dotted")
                        }

                        Button {
                            SearchEngineWindowController.shared.openSearchWindow(
                                initialQuery: nil,
                                tab: .apiPipeline
                            )
                        } label: {
                            Label("Configure Search Engine Connectors…", systemImage: "slider.horizontal.below.square.and.square.filled")
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 5)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .delayedHoverName("OSINT Search Engine Options")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.cyan.opacity(0.13), in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.cyan.opacity(0.35), lineWidth: 1)
                )
            }

            // Group 3 (Separate): Update Pill, File Menu & Inspector Sidebar Toggle
            ToolbarItem(id: "workspace-file-and-inspector", placement: .primaryAction) {
                HStack(spacing: 6) {
                    if let update = updater.availableUpdate {
                        Button {
                            updater.showUpdateBanner()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.black)
                                Text("Update \(update.tag)")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.black)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Color.cyan, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .delayedHoverName("Install retehic \(update.tag)")
                    }

                    Menu {
                        Button {
                            viewModel.saveToFile()
                        } label: {
                            Label("Export Investigation (.json)…", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            viewModel.openFromFile()
                        } label: {
                            Label("Import Investigation (.json)…", systemImage: "square.and.arrow.down")
                        }

                        Divider()

                        Button {
                            Task { await updater.checkForUpdates(userInitiated: true) }
                        } label: {
                            Label(
                                updater.availableUpdate != nil
                                    ? "Update Available (\(updater.availableUpdate?.tag ?? ""))…"
                                    : "Check for Updates… (v\(updater.currentVersion))",
                                systemImage: "arrow.triangle.2.circlepath"
                            )
                        }

                        Divider()

                        Button {
                            viewModel.loadSampleGraph()
                        } label: {
                            Label("Load Sample Investigation", systemImage: "sparkles")
                        }

                        Button(role: .destructive) {
                            viewModel.clearGraph()
                        } label: {
                            Label("New Blank Investigation", systemImage: "doc.badge.plus")
                        }
                    } label: {
                        DelayedInlineHoverLabel(title: "File Menu", systemImage: "folder")
                    }

                    Button {
                        withAnimation(.spring(duration: 0.25)) {
                            showInspector.toggle()
                        }
                    } label: {
                        DelayedInlineHoverLabel(
                            title: showInspector ? "Hide Inspector" : "Show Inspector",
                            systemImage: "sidebar.right"
                        )
                    }
                }
            }
        }
    }

    // MARK: - Active Workspace View (Graph vs 3D Globe / Map)

    @ViewBuilder
    private func activeWorkspaceCanvas(trailingHudInset: CGFloat) -> some View {
        ZStack {
            switch viewModel.viewMode {
            case .graph:
                GraphCanvasView(viewModel: viewModel, trailingHudInset: trailingHudInset)
                    .transition(.opacity)
            case .globe:
                GlobeMapView(viewModel: viewModel, trailingHudInset: trailingHudInset)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: viewModel.viewMode)
    }

    // MARK: - Improved Left Directory Sidebar

    private var leftDirectorySidebar: some View {
        VStack(spacing: 0) {
            // 1. Investigation Header & Quick Metrics
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.cyan)
                        Text("RETEHIC • DIRECTORY")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }

                    Spacer(minLength: 4)

                    // Active View Mode Indicator Pill
                    Button {
                        withAnimation(.spring(duration: 0.25)) {
                            viewModel.viewMode = (viewModel.viewMode == .graph) ? .globe : .graph
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: viewModel.viewMode.systemIcon)
                                .font(.system(size: 9, weight: .bold))
                            Text(viewModel.viewMode.rawValue.uppercased())
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: true)
                        .foregroundStyle(viewModel.viewMode == .globe ? Color.cyan : Color.accentColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(
                            (viewModel.viewMode == .globe ? Color.cyan : Color.accentColor).opacity(0.16),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: true)
                    .layoutPriority(1)
                    .delayedHoverName("Toggle Graph / Globe View")
                }

                TextField("Investigation Name", text: $viewModel.graph.title)
                    .textFieldStyle(.roundedBorder)
                    .font(.headline)

                // Compact OSINT Metric Pills
                HStack(spacing: 6) {
                    sidebarMetricBadge(
                        icon: "circle.hexagongrid.fill",
                        value: "\(viewModel.graph.nodes.count)",
                        label: "Nodes",
                        tint: .accentColor
                    )
                    sidebarMetricBadge(
                        icon: "link",
                        value: "\(viewModel.graph.edges.count)",
                        label: "Links",
                        tint: .purple
                    )
                    sidebarMetricBadge(
                        icon: "globe.europe.africa.fill",
                        value: "\(viewModel.geotaggedNodesCount)",
                        label: "Located",
                        tint: .cyan
                    )
                }

                // Search Bar
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Filter nodes, handles, places…", text: $viewModel.searchText)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !viewModel.searchText.isEmpty {
                        Button {
                            viewModel.searchText = ""
                        } label: {
                            DelayedInlineHoverLabel(
                                title: "Clear Search",
                                systemImage: "xmark.circle.fill",
                                tintColor: .secondary
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))

                // Filter Chips & Sort Control Row
                HStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            sidebarFilterChip(
                                title: "All",
                                icon: "square.grid.2x2.fill",
                                color: .white,
                                isActive: viewModel.activeTypeFilter == nil && !viewModel.onlyGeotaggedFilter
                            ) {
                                viewModel.activeTypeFilter = nil
                                viewModel.onlyGeotaggedFilter = false
                            }

                            sidebarFilterChip(
                                title: "Located",
                                icon: "globe.europe.africa.fill",
                                color: .cyan,
                                isActive: viewModel.onlyGeotaggedFilter
                            ) {
                                viewModel.onlyGeotaggedFilter.toggle()
                            }

                            ForEach(NodeType.allCases) { type in
                                sidebarFilterChip(
                                    title: type == .base ? "Base" : (type == .custom ? "Note" : type.rawValue),
                                    icon: type.systemIcon,
                                    color: type.color,
                                    isActive: viewModel.activeTypeFilter == type
                                ) {
                                    if viewModel.activeTypeFilter == type {
                                        viewModel.activeTypeFilter = nil
                                    } else {
                                        viewModel.activeTypeFilter = type
                                    }
                                }
                            }
                        }
                    }

                    Menu {
                        Section("Sort Directory By") {
                            ForEach(SidebarSortOrder.allCases) { order in
                                Button {
                                    viewModel.sidebarSortOrder = order
                                } label: {
                                    Label(
                                        order.rawValue,
                                        systemImage: viewModel.sidebarSortOrder == order ? "checkmark" : order.systemIcon
                                    )
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle")
                            .font(.system(size: 13))
                            .foregroundStyle(viewModel.sidebarSortOrder == .category ? Color.secondary : Color.cyan)
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 20)
                    .delayedHoverName("Sort Sidebar Nodes")
                }
            }
            .padding(12)

            Divider()

            // 2. Categorized or Sorted Node List
            List(selection: $viewModel.selectedNodeId) {
                if viewModel.sidebarSortOrder == .category {
                    let categorized = viewModel.categorizedSidebarNodes()
                    let baseNodes = categorized.base
                    let groupNodes = categorized.groups
                    let folderNodes = categorized.folders
                    let pointNodes = categorized.points

                    Section {
                        ForEach(baseNodes) { node in
                            sidebarRow(for: node)
                                .tag(node.id)
                        }
                    } header: {
                        sidebarSectionHeader(
                            title: "Base Targets",
                            count: baseNodes.count,
                            icon: NodeType.base.systemIcon,
                            color: NodeType.base.color
                        ) {
                            viewModel.addNode(type: .base, label: "New Base Target", subtitle: "Primary Subject")
                        }
                    }

                    Section {
                        ForEach(groupNodes) { groupNode in
                            VStack(alignment: .leading, spacing: 4) {
                                sidebarRow(for: groupNode)
                                    .tag(groupNode.id)

                                if !groupNode.groupedNodes.isEmpty && expandedGroupIds.contains(groupNode.id) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ForEach(groupNode.groupedNodes) { member in
                                            HStack(spacing: 6) {
                                                Image(systemName: "arrow.turn.down.right")
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(.tertiary)
                                                Image(systemName: member.type.systemIcon)
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(member.type.color)
                                                Text(member.label)
                                                    .font(.caption2)
                                                    .lineLimit(1)
                                                Spacer()
                                                Button {
                                                    viewModel.extractNodeFromGroup(member.id, fromGroup: groupNode.id)
                                                } label: {
                                                    Image(systemName: "arrow.up.right.square")
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(.secondary)
                                                }
                                                .buttonStyle(.plain)
                                                .delayedHoverName("Extract \(member.label) to Canvas")
                                            }
                                            .padding(.leading, 22)
                                            .padding(.vertical, 1)
                                        }
                                    }
                                    .padding(.bottom, 3)
                                }
                            }
                        }
                    } header: {
                        sidebarSectionHeader(
                            title: "Groups",
                            count: groupNodes.count,
                            icon: NodeType.group.systemIcon,
                            color: NodeType.group.color
                        ) {
                            viewModel.addNode(type: .group, attachTo: viewModel.selectedNodeId, relationship: "group")
                        }
                    }

                    Section {
                        ForEach(folderNodes) { node in
                            sidebarRow(for: node)
                                .tag(node.id)
                        }
                    } header: {
                        sidebarSectionHeader(
                            title: "Picture Folders",
                            count: folderNodes.count,
                            icon: NodeType.folder.systemIcon,
                            color: NodeType.folder.color
                        ) {
                            viewModel.addNode(type: .folder, attachTo: viewModel.selectedNodeId, relationship: "pictures folder")
                        }
                    }

                    Section {
                        ForEach(pointNodes) { node in
                            sidebarRow(for: node)
                                .tag(node.id)
                        }
                    } header: {
                        sidebarSectionHeader(
                            title: "Point Nodes",
                            count: pointNodes.count,
                            icon: "circle.grid.cross.fill",
                            color: .accentColor
                        ) {
                            viewModel.addNode(type: .account, attachTo: viewModel.selectedNodeId, relationship: "connected")
                        }
                    }
                } else {
                    let filtered = viewModel.sortedFilteredSidebarNodes()
                    Section("Sorted by \(viewModel.sidebarSortOrder.rawValue) (\(filtered.count))") {
                        ForEach(filtered) { node in
                            sidebarRow(for: node)
                                .tag(node.id)
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            // 3. Sidebar Quick Actions & Filter Status Footer
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        if let id = viewModel.selectedNodeId {
                            viewModel.focusOnNode(id, zoomToStreetLevel: viewModel.viewMode == .globe)
                        } else {
                            viewModel.resetActiveView()
                        }
                    } label: {
                        Label(
                            viewModel.viewMode == .globe ? "Fly to Selected" : "Center Selected",
                            systemImage: viewModel.viewMode == .globe ? "location.magnifyingglass" : "scope"
                        )
                        .font(.caption2.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)

                    Button {
                        SearchEngineWindowController.shared.openSearchWindow(
                            initialQuery: viewModel.selectedNode?.label
                        )
                    } label: {
                        Label("OSINT Search", systemImage: "sparkle.magnifyingglass")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.cyan)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(Color.cyan.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }

                HStack {
                    Text("\(viewModel.graph.nodes.count) nodes • \(viewModel.graph.edges.count) links")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if viewModel.activeTypeFilter != nil || viewModel.onlyGeotaggedFilter || !viewModel.searchText.isEmpty {
                        Button("Reset Filters") {
                            viewModel.activeTypeFilter = nil
                            viewModel.onlyGeotaggedFilter = false
                            viewModel.searchText = ""
                        }
                        .font(.caption2)
                        .buttonStyle(.link)
                        .delayedHoverName("Show All Nodes")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Sidebar Helper Components

    @ViewBuilder
    private func sidebarMetricBadge(icon: String, value: String, label: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .rounded))
            Text(label)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private func sidebarFilterChip(
        title: String,
        icon: String,
        color: Color,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 8.5))
                    .foregroundStyle(isActive ? .white : color)
                Text(title)
                    .font(.system(size: 10, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? .white : .primary.opacity(0.8))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                isActive ? color.opacity(0.65) : Color.secondary.opacity(0.12),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func sidebarSectionHeader(
        title: String,
        count: Int,
        icon: String,
        color: Color,
        onQuickAdd: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(color)
            Text("\(title) (\(count))")
                .font(.caption.weight(.semibold))
            Spacer()
            Button(action: onQuickAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .delayedHoverName("Quick Add \(title)")
        }
    }

    @ViewBuilder
    private func sidebarRow(for node: OSINTNode) -> some View {
        let edgeCount = viewModel.connectionCount(for: node.id)
        let isExactLoc = viewModel.isExactLocation(for: node)
        let isGroupExpanded = node.type == .group && expandedGroupIds.contains(node.id)

        SidebarNodeRowContentView(
            node: node,
            edgeCount: edgeCount,
            isExactLocation: isExactLoc,
            isGroupExpanded: isGroupExpanded,
            onToggleGroupExpand: {
                if expandedGroupIds.contains(node.id) {
                    expandedGroupIds.remove(node.id)
                } else {
                    expandedGroupIds.insert(node.id)
                }
            }
        )
        .equatable()
        .contextMenu {
            Button {
                viewModel.viewMode = .graph
                viewModel.focusOnNode(node.id)
            } label: {
                Label("Center on Graph Canvas", systemImage: "scope")
            }

            Button {
                withAnimation(.spring(duration: 0.25)) {
                    viewModel.viewMode = .globe
                }
                viewModel.focusOnNode(node.id, zoomToStreetLevel: true)
            } label: {
                Label("Fly to Node on 3D Globe / Map", systemImage: "globe.europe.africa.fill")
            }

            Button {
                SearchEngineWindowController.shared.openSearchWindow(initialQuery: node.label)
            } label: {
                Label("Investigate in OSINT Search Engine…", systemImage: "sparkle.magnifyingglass")
            }

            Divider()

            Button {
                viewModel.connectingFromNodeId = node.id
            } label: {
                Label("Connect to Another Node…", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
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
}

private struct SidebarNodeRowContentView: View, Equatable {
    let node: OSINTNode
    let edgeCount: Int
    let isExactLocation: Bool
    let isGroupExpanded: Bool
    let onToggleGroupExpand: () -> Void

    static func == (lhs: SidebarNodeRowContentView, rhs: SidebarNodeRowContentView) -> Bool {
        lhs.node.id == rhs.node.id &&
        lhs.edgeCount == rhs.edgeCount &&
        lhs.isExactLocation == rhs.isExactLocation &&
        lhs.isGroupExpanded == rhs.isGroupExpanded &&
        lhs.node.type == rhs.node.type &&
        lhs.node.isPinned == rhs.node.isPinned &&
        lhs.node.label == rhs.node.label &&
        lhs.node.subtitle == rhs.node.subtitle &&
        lhs.node.locationName == rhs.node.locationName &&
        lhs.node.groupedNodes.count == rhs.node.groupedNodes.count &&
        lhs.node.pictures.count == rhs.node.pictures.count &&
        lhs.node.pictures.first?.id == rhs.node.pictures.first?.id
    }

    var body: some View {
        HStack(spacing: 8) {
            // Node Avatar or Colored Badge Icon
            ZStack {
                if node.type != .folder,
                   let firstPic = node.pictures.first,
                   let nsImg = firstPic.thumbnail(maxPixelSize: 64) ?? firstPic.nsImage {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 24, height: 24)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(node.type.color, lineWidth: 1.5))
                } else {
                    Circle()
                        .fill(node.type.color.opacity(0.18))
                        .frame(width: 24, height: 24)
                    Image(systemName: node.type.systemIcon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(node.type.color)
                }
            }

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    Text(node.label)
                        .font(.callout.weight(node.type.isBase ? .semibold : .medium))
                        .lineLimit(1)

                    if node.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(.orange)
                    }
                }

                HStack(spacing: 4) {
                    Text(node.type.rawValue)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(node.type.color)

                    if node.type == .group && !node.groupedNodes.isEmpty {
                        Text("• \(node.groupedNodes.count) nodes")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if node.type == .folder {
                        Text("• \(node.pictures.count) pics")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if !node.locationName.isEmpty {
                        Text("• \(node.locationName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if !node.subtitle.isEmpty {
                        Text("• \(node.subtitle)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 2)

            // Trailing Status Badges (Expand Group, Geolocation, Link Degree)
            HStack(spacing: 4) {
                if node.type == .group && !node.groupedNodes.isEmpty {
                    Button(action: onToggleGroupExpand) {
                        Image(systemName: isGroupExpanded ? "chevron.down.circle.fill" : "chevron.right.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(NodeType.group.color)
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Toggle Combined Group Members")
                }

                if isExactLocation {
                    Image(systemName: "globe.europe.africa.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.cyan)
                }

                if edgeCount > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "link")
                            .font(.system(size: 7.5, weight: .bold))
                        Text("\(edgeCount)")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1.5)
                    .background(Color.secondary.opacity(0.14), in: Capsule())
                }
            }
        }
        .padding(.vertical, 2.5)
    }
}
