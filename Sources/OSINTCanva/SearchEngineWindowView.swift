import SwiftUI
import AppKit

// MARK: - Dedicated Window Controller for the OSINT Search Engine

@MainActor
final class SearchEngineWindowController: NSObject, ObservableObject {
    static let shared = SearchEngineWindowController()

    @Published var queryText: String = ""
    @Published var selectedEntityType: SearchEntityType = .handle
    @Published var selectedCategory: SearchProviderCategory = .all
    @Published var activeTab: SearchWindowTab = .reconMatrix
    @Published var recentQueries: [String] = [
        "zc-dev99",
        "zc99@proton.me",
        "Alex V. Mercer",
        "56.9496, 24.1052"
    ]

    private var window: NSWindow?

    func openSearchWindow(initialQuery: String? = nil, tab: SearchWindowTab? = nil) {
        if let initialQuery, !initialQuery.isEmpty {
            self.queryText = initialQuery
            recordQuery(initialQuery)
        } else if queryText.isEmpty, let selected = GraphViewModel.shared.selectedNode {
            self.queryText = selected.label
        }

        if let tab {
            self.activeTab = tab
        }

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }

        let contentView = SearchEngineWindowView(
            controller: self,
            graphViewModel: GraphViewModel.shared
        )
        .preferredColorScheme(.dark)

        let hostingController = NSHostingController(rootView: contentView)
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "retehic — OSINT Search Engine"
        newWindow.minSize = NSSize(width: 680, height: 460)
        newWindow.contentViewController = hostingController
        newWindow.isReleasedWhenClosed = false
        newWindow.center()
        newWindow.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        self.window = newWindow
    }

    func recordQuery(_ q: String) {
        let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentQueries.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        recentQueries.insert(trimmed, at: 0)
        if recentQueries.count > 10 {
            recentQueries = Array(recentQueries.prefix(10))
        }
    }
}

// MARK: - Search Engine Models

enum SearchWindowTab: String, CaseIterable, Identifiable {
    case reconMatrix = "OSINT Recon & Dorks"
    case graphCorrelation = "Graph Correlation"
    case apiPipeline = "Engine Connectors (Prep)"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .reconMatrix: return "magnifyingglass.circle.fill"
        case .graphCorrelation: return "point.3.connected.trianglepath.dotted"
        case .apiPipeline: return "slider.horizontal.below.square.and.square.filled"
        }
    }
}

enum SearchEntityType: String, CaseIterable, Identifiable {
    case handle = "Username / Handle"
    case email = "Email Address"
    case domain = "Domain / Host"
    case person = "Person / Real Name"
    case location = "Location / Coordinates"
    case general = "General Dork"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .handle: return "at"
        case .email: return "envelope.fill"
        case .domain: return "network"
        case .person: return "person.text.rectangle"
        case .location: return "globe.europe.africa.fill"
        case .general: return "terminal.fill"
        }
    }

    var correspondingNodeType: NodeType {
        switch self {
        case .handle, .email, .domain: return .account
        case .person: return .person
        case .location: return .place
        case .general: return .custom
        }
    }
}

enum SearchProviderCategory: String, CaseIterable, Identifiable {
    case all = "All Sources"
    case social = "Identity & Social"
    case infra = "Domains & Infra"
    case code = "Code & Leaks"
    case geo = "Geolocation & Maps"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .social: return "person.2.crop.square.stack.fill"
        case .infra: return "server.rack"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .geo: return "map.fill"
        }
    }
}

struct OSINTSearchProviderCard: Identifiable {
    var id: String { name }
    let name: String
    let subtitle: String
    let category: SearchProviderCategory
    let icon: String
    let accentColor: Color
    let generatedDorkOrEndpoint: String
    let launchURLString: String
    let suggestedNodeType: NodeType
}

struct PreparedConnectorSlot: Identifiable {
    let id = UUID()
    var name: String
    var category: String
    var endpointPreview: String
    var requiresKey: Bool
    var isEnabled: Bool
    var apiKeyPlaceholder: String
}

// MARK: - Search Engine Window Root View

struct SearchEngineWindowView: View {
    @ObservedObject var controller: SearchEngineWindowController
    @ObservedObject var graphViewModel: GraphViewModel

    @State private var statusBanner: String? = nil
    @State private var connectorSlots: [PreparedConnectorSlot] = [
        PreparedConnectorSlot(
            name: "GitHub Public Recon API",
            category: "Code & Commits",
            endpointPreview: "https://api.github.com/search/users?q={query}",
            requiresKey: false,
            isEnabled: true,
            apiKeyPlaceholder: "Optional PAT for higher rate limit"
        ),
        PreparedConnectorSlot(
            name: "CRT.sh Certificate Transparency",
            category: "Domains & Subdomains",
            endpointPreview: "https://crt.sh/?q={query}&output=json",
            requiresKey: false,
            isEnabled: true,
            apiKeyPlaceholder: "No API Key Required (Open)"
        ),
        PreparedConnectorSlot(
            name: "OpenStreetMap Nominatim Geocoder",
            category: "Geolocation",
            endpointPreview: "https://nominatim.openstreetmap.org/search?format=json&q={query}",
            requiresKey: false,
            isEnabled: true,
            apiKeyPlaceholder: "No API Key Required (Open-Source)"
        ),
        PreparedConnectorSlot(
            name: "PGP OpenPGP Keyserver",
            category: "Identity & Keys",
            endpointPreview: "https://keys.openpgp.org/vks/v1/by-email/{query}",
            requiresKey: false,
            isEnabled: true,
            apiKeyPlaceholder: "No API Key Required"
        ),
        PreparedConnectorSlot(
            name: "Shodan Host & Banner Index",
            category: "Infrastructure",
            endpointPreview: "https://api.shodan.io/shodan/host/search?query={query}",
            requiresKey: true,
            isEnabled: false,
            apiKeyPlaceholder: "SHODAN_API_KEY (Prepared Slot)"
        ),
        PreparedConnectorSlot(
            name: "Hunter / Breach Intelligence",
            category: "Email & Domain OSINT",
            endpointPreview: "https://api.hunter.io/v2/domain-search?domain={query}",
            requiresKey: true,
            isEnabled: false,
            apiKeyPlaceholder: "HUNTER_API_KEY (Prepared Slot)"
        )
    ]

    var body: some View {
        NavigationSplitView {
            searchEngineSidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 225, max: 260)
        } detail: {
            VStack(spacing: 0) {
                topOmniSearchHeader
                Divider()

                if let banner = statusBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(banner)
                            .font(.caption.weight(.medium))
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Color.green.opacity(0.14))
                    Divider()
                }

                Group {
                    switch controller.activeTab {
                    case .reconMatrix:
                        reconMatrixWorkspace
                    case .graphCorrelation:
                        graphCorrelationWorkspace
                    case .apiPipeline:
                        apiPipelineWorkspace
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(red: 0.08, green: 0.09, blue: 0.12))
        }
    }

    // MARK: - Left Sidebar of Search Engine Window

    private var searchEngineSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle.magnifyingglass")
                        .foregroundStyle(.cyan)
                    Text("RETEHIC • SEARCH ENGINE")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Text("OSINT Recon & Discovery")
                    .font(.headline)

                Text("Linked to: \(graphViewModel.graph.title)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(12)

            Divider()

            List {
                Section("Workspace Mode") {
                    ForEach(SearchWindowTab.allCases) { tab in
                        Button {
                            controller.activeTab = tab
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: tab.systemIcon)
                                    .foregroundStyle(controller.activeTab == tab ? .cyan : .secondary)
                                    .frame(width: 18)
                                Text(tab.rawValue)
                                    .font(.callout.weight(controller.activeTab == tab ? .semibold : .regular))
                                Spacer()
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            controller.activeTab == tab
                            ? Color.cyan.opacity(0.16)
                            : Color.clear
                        )
                    }
                }

                Section("Source Categories") {
                    ForEach(SearchProviderCategory.allCases) { cat in
                        Button {
                            controller.selectedCategory = cat
                            controller.activeTab = .reconMatrix
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: cat.systemIcon)
                                    .foregroundStyle(controller.selectedCategory == cat ? Color.accentColor : .secondary)
                                    .frame(width: 18)
                                Text(cat.rawValue)
                                    .font(.callout.weight(controller.selectedCategory == cat ? .semibold : .regular))
                                Spacer()
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            controller.selectedCategory == cat && controller.activeTab == .reconMatrix
                            ? Color.accentColor.opacity(0.15)
                            : Color.clear
                        )
                    }
                }

                if !controller.recentQueries.isEmpty {
                    Section("Recent Queries") {
                        ForEach(controller.recentQueries, id: \.self) { recent in
                            Button {
                                controller.queryText = recent
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(recent)
                                        .font(.caption)
                                        .lineLimit(1)
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            HStack {
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                Text("Engine Ready • \(connectorSlots.filter(\.isEnabled).count) Active Modules")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Top Omni-Search Bar

    private var topOmniSearchHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                // Entity Type Picker
                Picker("Target Type", selection: $controller.selectedEntityType) {
                    ForEach(SearchEntityType.allCases) { type in
                        Label(type.rawValue, systemImage: type.systemIcon)
                            .tag(type)
                    }
                }
                .labelsHidden()
                .frame(width: 185)

                // Search Input
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.cyan)
                    TextField("Enter handle, email, domain, name, or coordinates…", text: $controller.queryText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .onSubmit {
                            controller.recordQuery(controller.queryText)
                        }

                    if !controller.queryText.isEmpty {
                        Button {
                            controller.queryText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.cyan.opacity(0.35), lineWidth: 1)
                )

                Button {
                    controller.recordQuery(controller.queryText)
                } label: {
                    Label("Run Recon", systemImage: "bolt.fill")
                        .font(.callout.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)

                if let selectedNode = graphViewModel.selectedNode {
                    Button {
                        controller.queryText = selectedNode.label
                        controller.recordQuery(selectedNode.label)
                    } label: {
                        Label("Use Selected Node", systemImage: "scope")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .delayedHoverName("Populate Query from Selected Graph Node (\(selectedNode.label))")
                }
            }

            // Quick Action Bar to push current query straight to Graph or Globe
            let trimmedQuery = controller.queryText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedQuery.isEmpty {
                HStack(spacing: 8) {
                    Text("Target:")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)

                    Text(trimmedQuery)
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.cyan.opacity(0.14), in: Capsule())

                    Spacer()

                    Button {
                        let created = graphViewModel.addNode(
                            type: controller.selectedEntityType.correspondingNodeType,
                            label: trimmedQuery,
                            subtitle: "OSINT Search Target (\(controller.selectedEntityType.rawValue))",
                            notes: "Created from retehic OSINT Search Engine window.",
                            metadata: [
                                MetadataEntry(key: "Search Type", value: controller.selectedEntityType.rawValue)
                            ],
                            attachTo: graphViewModel.selectedNodeId,
                            relationship: "discovered via search"
                        )
                        if let known = GraphViewModel.lookupKnownPlace(in: trimmedQuery) {
                            graphViewModel.setNodeLocation(created.id, latitude: known.lat, longitude: known.lon, locationName: known.name)
                        } else if let parsed = OSINTNode.parseCoordinatePair(from: trimmedQuery) {
                            graphViewModel.setNodeLocation(created.id, latitude: parsed.lat, longitude: parsed.lon, locationName: trimmedQuery)
                        }
                        showBanner("Added \"\(trimmedQuery)\" to Investigation Graph")
                    } label: {
                        Label("+ Add Target to Graph", systemImage: "plus.circle.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .background(Color(red: 0.10, green: 0.12, blue: 0.16))
    }

    // MARK: - Tab 1: OSINT Recon & Dork Matrix

    private var reconMatrixWorkspace: some View {
        let query = controller.queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveQuery = query.isEmpty ? "zerocool" : query
        let cards = buildProviderCards(for: effectiveQuery).filter {
            controller.selectedCategory == .all || $0.category == controller.selectedCategory
        }

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Prepared OSINT Search Providers & Dorks (\(cards.count))")
                            .font(.headline)
                        Text("Launch targeted queries in your browser or ingest findings directly as nodes into the active investigation graph.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(cards) { card in
                        providerCardView(card, query: effectiveQuery)
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func providerCardView(_ card: OSINTSearchProviderCard, query: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(card.accentColor.opacity(0.2))
                        .frame(width: 34, height: 34)
                    Image(systemName: card.icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(card.accentColor)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(card.name)
                        .font(.callout.weight(.semibold))
                    Text(card.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(card.category.rawValue)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(card.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(card.accentColor.opacity(0.15), in: Capsule())
            }

            Text(card.generatedDorkOrEndpoint)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(2)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                .textSelection(.enabled)

            HStack(spacing: 8) {
                Button {
                    controller.recordQuery(query)
                    if let url = URL(string: card.launchURLString) {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("Launch Search", systemImage: "safari.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(card.accentColor.opacity(0.85))
                .controlSize(.small)

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(card.generatedDorkOrEndpoint, forType: .string)
                    showBanner("Copied query dork for \(card.name)")
                } label: {
                    Label("Copy Dork", systemImage: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button {
                    let created = graphViewModel.addNode(
                        type: card.suggestedNodeType,
                        label: "\(query) (\(card.name))",
                        subtitle: card.subtitle,
                        notes: "Generated via \(card.name)\nQuery: \(card.generatedDorkOrEndpoint)\nURL: \(card.launchURLString)",
                        metadata: [
                            MetadataEntry(key: "Source Engine", value: card.name),
                            MetadataEntry(key: "Query", value: query),
                            MetadataEntry(key: "URL", value: card.launchURLString)
                        ],
                        attachTo: graphViewModel.selectedNodeId,
                        relationship: card.name.lowercased()
                    )
                    if let known = GraphViewModel.lookupKnownPlace(in: query) {
                        graphViewModel.setNodeLocation(created.id, latitude: known.lat, longitude: known.lon, locationName: known.name)
                    }
                    showBanner("Added \"\(created.label)\" node to Graph")
                } label: {
                    Label("+ Graph Node", systemImage: "plus.circle")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    // MARK: - Tab 2: Local Graph Correlation

    private var graphCorrelationWorkspace: some View {
        let q = controller.queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = graphViewModel.graph.nodes.filter { node in
            guard !q.isEmpty else { return true }
            if node.label.localizedCaseInsensitiveContains(q) { return true }
            if node.subtitle.localizedCaseInsensitiveContains(q) { return true }
            if node.locationName.localizedCaseInsensitiveContains(q) { return true }
            if node.notes.localizedCaseInsensitiveContains(q) { return true }
            if node.metadata.contains(where: {
                $0.key.localizedCaseInsensitiveContains(q) || $0.value.localizedCaseInsensitiveContains(q)
            }) {
                return true
            }
            if node.groupedNodes.contains(where: {
                $0.label.localizedCaseInsensitiveContains(q) ||
                $0.subtitle.localizedCaseInsensitiveContains(q) ||
                $0.notes.localizedCaseInsensitiveContains(q)
            }) {
                return true
            }
            return false
        }

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Active Graph Correlation (\(matches.count) matching nodes)")
                    .font(.headline)
                Text("Cross-reference your search query against existing nodes, metadata attributes, notes, and geotagged locations in the open investigation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(matches) { node in
                    let loc = graphViewModel.resolvedLocation(for: node)
                    HStack(spacing: 12) {
                        Image(systemName: node.type.systemIcon)
                            .font(.title3)
                            .foregroundStyle(node.type.color)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(node.label)
                                    .font(.callout.weight(.semibold))
                                Text(node.type.rawValue)
                                    .font(.caption2)
                                    .foregroundStyle(node.type.color)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(node.type.color.opacity(0.15), in: Capsule())
                            }
                            Text(node.notes.isEmpty ? node.subtitle : node.notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            HStack(spacing: 8) {
                                Label(loc.locationLabel, systemImage: "globe.europe.africa.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.cyan)
                                Text("• \(graphViewModel.connectionCount(for: node.id)) connections")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        Button {
                            graphViewModel.viewMode = .graph
                            graphViewModel.focusOnNode(node.id)
                        } label: {
                            Label("Focus on Graph", systemImage: "point.3.connected.trianglepath.dotted")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            graphViewModel.viewMode = .globe
                            graphViewModel.focusOnNode(node.id, zoomToStreetLevel: true)
                        } label: {
                            Label("Fly on Globe", systemImage: "globe.europe.africa.fill")
                                .font(.caption)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan.opacity(0.8))
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(16)
        }
    }

    // MARK: - Tab 3: Prepared Engine Connectors & API Architecture

    private var apiPipelineWorkspace: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Search Engine Connector Pipeline (Prepared Architecture)")
                    .font(.headline)
                Text("Configure open-source OSINT endpoints and optional API keys for automated entity enrichment.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach($connectorSlots) { $slot in
                    HStack(spacing: 12) {
                        Toggle("", isOn: $slot.isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(slot.name)
                                    .font(.callout.weight(.semibold))
                                Text(slot.category)
                                    .font(.caption2)
                                    .foregroundStyle(.cyan)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.cyan.opacity(0.15), in: Capsule())
                            }
                            Text(slot.endpointPreview)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(slot.apiKeyPlaceholder)
                            .font(.caption2.monospaced())
                            .foregroundStyle(slot.requiresKey ? .orange : .green)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                (slot.requiresKey ? Color.orange : Color.green).opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                }
            }
            .padding(16)
        }
    }

    // MARK: - Provider Card Builder

    private func buildProviderCards(for rawQuery: String) -> [OSINTSearchProviderCard] {
        let encoded = rawQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? rawQuery
        return [
            OSINTSearchProviderCard(
                name: "GitHub User & Commit Recon",
                subtitle: "Repositories, commits, SSH/PGP keys",
                category: .code,
                icon: "chevron.left.forwardslash.chevron.right",
                accentColor: .blue,
                generatedDorkOrEndpoint: "site:github.com \"\(rawQuery)\" OR author:\(rawQuery)",
                launchURLString: "https://github.com/search?q=\(encoded)&type=users",
                suggestedNodeType: .account
            ),
            OSINTSearchProviderCard(
                name: "X / Social Handle Footprint",
                subtitle: "Public profile mentions & handle cross-check",
                category: .social,
                icon: "at.circle.fill",
                accentColor: .purple,
                generatedDorkOrEndpoint: "\"\(rawQuery)\" (site:x.com OR site:twitter.com OR site:reddit.com)",
                launchURLString: "https://duckduckgo.com/?q=%22\(encoded)%22+(site%3Ax.com+OR+site%3Areddit.com)",
                suggestedNodeType: .account
            ),
            OSINTSearchProviderCard(
                name: "CRT.sh Certificate Transparency",
                subtitle: "SSL/TLS certificates & subdomain discovery",
                category: .infra,
                icon: "lock.shield.fill",
                accentColor: .green,
                generatedDorkOrEndpoint: "https://crt.sh/?q=%25.\(rawQuery)",
                launchURLString: "https://crt.sh/?q=\(encoded)",
                suggestedNodeType: .account
            ),
            OSINTSearchProviderCard(
                name: "OpenPGP Keyserver Lookup",
                subtitle: "Cryptographic identity & email verification",
                category: .social,
                icon: "key.fill",
                accentColor: .orange,
                generatedDorkOrEndpoint: "keys.openpgp.org/search?q=\(rawQuery)",
                launchURLString: "https://keys.openpgp.org/search?q=\(encoded)",
                suggestedNodeType: .account
            ),
            OSINTSearchProviderCard(
                name: "Wayback Machine Historical Archive",
                subtitle: "Archived web captures & historical WHOIS pages",
                category: .infra,
                icon: "clock.arrow.2.circlepath",
                accentColor: .teal,
                generatedDorkOrEndpoint: "web.archive.org/web/*/\(rawQuery)",
                launchURLString: "https://web.archive.org/web/*/\(encoded)",
                suggestedNodeType: .event
            ),
            OSINTSearchProviderCard(
                name: "Google / DuckDuckGo OSINT Dork",
                subtitle: "Document metadata, pastes, & public directories",
                category: .code,
                icon: "doc.text.magnifyingglass",
                accentColor: .pink,
                generatedDorkOrEndpoint: "\"\(rawQuery)\" (ext:pdf OR ext:txt OR ext:json OR site:pastebin.com)",
                launchURLString: "https://duckduckgo.com/?q=%22\(encoded)%22+(filetype%3Apdf+OR+site%3Apastebin.com)",
                suggestedNodeType: .custom
            ),
            OSINTSearchProviderCard(
                name: "OpenStreetMap / Nominatim Geo Search",
                subtitle: "Open-source global street & landmark lookup",
                category: .geo,
                icon: "globe.europe.africa.fill",
                accentColor: .mint,
                generatedDorkOrEndpoint: "nominatim.openstreetmap.org/ui/search.html?q=\(rawQuery)",
                launchURLString: "https://www.openstreetmap.org/search?query=\(encoded)",
                suggestedNodeType: .place
            ),
            OSINTSearchProviderCard(
                name: "Google Maps Satellite & Street Recon",
                subtitle: "Satellite imagery & street-view verification",
                category: .geo,
                icon: "map.fill",
                accentColor: .yellow,
                generatedDorkOrEndpoint: "google.com/maps/search/?api=1&query=\(rawQuery)",
                launchURLString: "https://www.google.com/maps/search/?api=1&query=\(encoded)",
                suggestedNodeType: .place
            )
        ]
    }

    private func showBanner(_ text: String) {
        withAnimation {
            statusBanner = text
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if statusBanner == text {
                withAnimation {
                    statusBanner = nil
                }
            }
        }
    }
}
