import SwiftUI
import MapKit
import CoreLocation
import AppKit

// MARK: - Custom Annotation & Geodesic Edge Overlay Models

final class OSINTNodeMapAnnotation: NSObject, MKAnnotation {
    let nodeId: UUID
    dynamic var coordinate: CLLocationCoordinate2D
    var title: String?
    var subtitle: String?
    var node: OSINTNode
    var isExactLocation: Bool
    var locationLabel: String
    var isSelected: Bool
    var isHovered: Bool
    var isConnectingSource: Bool
    var isDimmed: Bool

    init(
        node: OSINTNode,
        coordinate: CLLocationCoordinate2D,
        isExactLocation: Bool,
        locationLabel: String,
        isSelected: Bool,
        isHovered: Bool,
        isConnectingSource: Bool,
        isDimmed: Bool
    ) {
        self.nodeId = node.id
        self.node = node
        self.coordinate = coordinate
        self.title = node.label
        self.subtitle = locationLabel
        self.isExactLocation = isExactLocation
        self.locationLabel = locationLabel
        self.isSelected = isSelected
        self.isHovered = isHovered
        self.isConnectingSource = isConnectingSource
        self.isDimmed = isDimmed
        super.init()
    }
}

struct EdgeOverlayStyle: Equatable {
    let edgeId: UUID
    let sourceLat: Double
    let sourceLon: Double
    let targetLat: Double
    let targetLon: Double
    let isFocused: Bool
    let isDimmed: Bool
    let strokeRed: CGFloat
    let strokeGreen: CGFloat
    let strokeBlue: CGFloat
}

final class LiveActionSignalAnnotation: NSObject, MKAnnotation {
    let signalId: String
    dynamic var coordinate: CLLocationCoordinate2D
    var title: String?
    var subtitle: String?
    var signal: LiveActionSignal
    var isSelected: Bool
    var isTracked: Bool
    var showReticle: Bool

    init(signal: LiveActionSignal, isSelected: Bool, isTracked: Bool, showReticle: Bool) {
        self.signalId = signal.id
        self.signal = signal
        self.coordinate = signal.coordinate
        self.title = signal.title
        self.subtitle = signal.subtitle
        self.isSelected = isSelected
        self.isTracked = isTracked
        self.showReticle = showReticle
        super.init()
    }
}

struct LiveActionSignalBadgeView: View {
    let signal: LiveActionSignal
    let isSelected: Bool
    let isTracked: Bool
    let showReticle: Bool
    let onSelect: () -> Void
    let onDoubleClick: () -> Void

    var body: some View {
        let color = signal.isAlert ? Color.red : signal.kind.accentColor
        let showTag = isSelected || isTracked || signal.isAlert || signal.kind == .satellite || signal.kind == .earthquake

        VStack(spacing: 2) {
            ZStack {
                if showReticle && (isSelected || isTracked || signal.isAlert) {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(
                            isTracked ? Color.yellow : color,
                            style: StrokeStyle(lineWidth: isTracked ? 1.8 : 1.3, dash: [4, 3])
                        )
                        .frame(width: 30, height: 30)
                }

                switch signal.kind {
                case .camera:
                    Circle()
                        .fill(Color.black.opacity(0.76))
                        .frame(width: isSelected ? 26 : 22, height: isSelected ? 26 : 22)
                        .overlay(
                            Circle()
                                .strokeBorder(isSelected ? Color.white : color, lineWidth: isSelected ? 2.0 : 1.5)
                        )
                        .shadow(color: color.opacity(0.65), radius: isSelected ? 6 : 3)
                    Image(systemName: signal.videoURL != nil ? "video.fill" : "camera.fill")
                        .font(.system(size: isSelected ? 11.5 : 9.5, weight: .bold))
                        .foregroundStyle(color)

                case .aircraft:
                    let angle = (signal.headingDegrees ?? 90) - 90
                    Image(systemName: "airplane")
                        .font(.system(size: isSelected || isTracked ? 14 : 11.5, weight: .bold))
                        .foregroundStyle(isTracked ? .yellow : color)
                        .rotationEffect(.degrees(angle))
                        .shadow(color: .black.opacity(0.85), radius: 2.5)

                case .satellite:
                    Circle()
                        .strokeBorder(color.opacity(0.65), lineWidth: 1.5)
                        .frame(width: 24, height: 24)
                    Circle()
                        .fill(color)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1.2))
                        .shadow(color: color.opacity(0.9), radius: 6)

                case .earthquake:
                    let mag = signal.magnitude ?? 3.0
                    let ringSize = CGFloat(min(30, max(14, mag * 4.2)))
                    Circle()
                        .fill(color.opacity(0.24))
                        .frame(width: ringSize, height: ringSize)
                        .overlay(
                            Circle()
                                .strokeBorder(color, lineWidth: mag >= 5.0 ? 2.0 : 1.4)
                        )
                    Circle()
                        .fill(color)
                        .frame(width: 6, height: 6)

                case .naturalEvent:
                    let iconName: String = {
                        let sub = signal.subtitle.lowercased()
                        if sub.contains("fire") { return "flame.fill" }
                        if sub.contains("storm") || sub.contains("cyclone") { return "hurricane" }
                        if sub.contains("volcan") { return "mountain.2.fill" }
                        return "exclamationmark.triangle.fill"
                    }()
                    Circle()
                        .fill(color.opacity(0.26))
                        .frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(color, lineWidth: 1.3))
                    Image(systemName: iconName)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(color)
                        .shadow(color: .black.opacity(0.8), radius: 2)
                }
            }
            .frame(width: 32, height: 32)

            if showTag {
                Text(compactLabel)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 4))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(isTracked ? Color.yellow : color.opacity(0.65), lineWidth: 0.9)
                    )
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { onDoubleClick() }
        .onTapGesture { onSelect() }
    }

    private var compactLabel: String {
        switch signal.kind {
        case .earthquake:
            if let mag = signal.magnitude { return String(format: "M%.1f", mag) }
            return signal.title
        default:
            return signal.title
        }
    }
}

final class HostingSignalAnnotationView: MKAnnotationView {
    private var hostingView: NSHostingView<LiveActionSignalBadgeView>?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = false
        collisionMode = .none
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @MainActor
    func configure(with sigAnn: LiveActionSignalAnnotation, store: LiveActionsStore, viewModel: GraphViewModel) {
        let badge = LiveActionSignalBadgeView(
            signal: sigAnn.signal,
            isSelected: sigAnn.isSelected,
            isTracked: sigAnn.isTracked,
            showReticle: sigAnn.showReticle,
            onSelect: { [weak store] in
                store?.selectedSignalId = sigAnn.signalId
            },
            onDoubleClick: { [weak store, weak viewModel] in
                guard let store, let viewModel else { return }
                store.selectedSignalId = sigAnn.signalId
                store.focusCamera(on: sigAnn.signal, closeUp: true, in: viewModel)
            }
        )

        if let hostingView {
            hostingView.rootView = badge
        } else {
            let host = NSHostingView(rootView: badge)
            addSubview(host)
            self.hostingView = host
        }

        if let hostingView {
            let intrinsic = hostingView.intrinsicContentSize
            let size = NSSize(width: max(intrinsic.width, 34), height: max(intrinsic.height, 34))
            if frame.size != size {
                frame = NSRect(origin: .zero, size: size)
            }
            hostingView.frame = bounds
            centerOffset = .zero
        }

        displayPriority = (sigAnn.isSelected || sigAnn.isTracked || sigAnn.signal.isAlert) ? .required : .defaultLow
        zPriority = sigAnn.isTracked ? .max : (sigAnn.isSelected ? .defaultSelected : .defaultUnselected)
    }
}

// MARK: - SwiftUI Badge Rendered Inside Each Globe / Map Annotation

struct GlobeNodeBadgeView: View {
    let node: OSINTNode
    let locationLabel: String
    let isExactLocation: Bool
    let isSelected: Bool
    let isHovered: Bool
    let isConnectingSource: Bool
    let isDimmed: Bool
    let onSelect: () -> Void
    let onDoubleClick: () -> Void

    var body: some View {
        let r: CGFloat = node.type.isBase ? 22 : (node.type.isGroupContainer ? 19 : 16)

        VStack(spacing: 3) {
            ZStack {
                if node.type.isBase {
                    Circle()
                        .strokeBorder(
                            node.type.color.opacity(isSelected || isHovered ? 0.95 : 0.55),
                            style: StrokeStyle(lineWidth: 2, dash: [4, 2.5])
                        )
                        .frame(width: r * 2.5, height: r * 2.5)
                }

                if isSelected || isConnectingSource || isHovered {
                    Circle()
                        .stroke(
                            isConnectingSource ? Color.yellow : (isSelected ? Color.white : node.type.color),
                            lineWidth: isSelected || isConnectingSource ? 2.5 : 1.6
                        )
                        .frame(width: r * 2.25, height: r * 2.25)
                        .shadow(color: node.type.color.opacity(0.85), radius: isSelected ? 9 : 5)
                }

                if let firstPic = node.pictures.first,
                   node.type != .folder,
                   let nsImg = firstPic.thumbnail(maxPixelSize: 128) ?? firstPic.nsImage {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: r * 2, height: r * 2)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(node.type.color, lineWidth: 2.2))
                } else {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [node.type.color, node.type.color.opacity(0.68)],
                                center: .topLeading,
                                startRadius: 2,
                                endRadius: r * 1.5
                            )
                        )
                        .frame(width: r * 2, height: r * 2)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(isSelected ? 0.95 : 0.45), lineWidth: 1.4)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 5)

                    Image(systemName: node.type.systemIcon)
                        .font(.system(size: r * 0.88, weight: .semibold))
                        .foregroundStyle(.white)
                }

                // Exact GPS vs cluster badge
                Circle()
                    .fill(isExactLocation ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(Color.black.opacity(0.7), lineWidth: 1))
                    .offset(x: r * 0.75, y: r * 0.75)
            }

            VStack(spacing: 1) {
                Text(node.label)
                    .font(.system(size: 10.5, weight: node.type.isBase ? .bold : .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 3) {
                    Image(systemName: isExactLocation ? "mappin.circle.fill" : "location.dotted")
                        .font(.system(size: 8))
                        .foregroundStyle(isExactLocation ? Color.green : Color.orange)
                    Text(locationLabel)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(
                Color.black.opacity(isSelected || isHovered ? 0.86 : 0.68),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        isSelected ? node.type.color.opacity(0.9) : Color.white.opacity(0.16),
                        lineWidth: 1
                    )
            )

            // Pointer triangle to exact coordinate on globe/map
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 7))
                .foregroundStyle(isSelected ? node.type.color : Color.black.opacity(0.75))
                .offset(y: -2)
        }
        .opacity(isDimmed ? 0.28 : 1.0)
        .scaleEffect(isHovered ? 1.08 : (isSelected ? 1.04 : 1.0))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onDoubleClick()
        }
        .onTapGesture {
            onSelect()
        }
    }
}

// MARK: - Interactive 3D Globe & Street Map NSViewRepresentable

struct GlobeMapRepresentable: NSViewRepresentable {
    @ObservedObject var viewModel: GraphViewModel
    @ObservedObject var viewport: GraphViewportState
    @ObservedObject var liveActions: LiveActionsStore
    let onMapCoordinateClick: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> ClickableMKMapView {
        let mapView = ClickableMKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsCompass = true
        mapView.showsPitchControl = true
        mapView.showsZoomControls = false
        mapView.showsScale = true
        mapView.isRotateEnabled = true
        mapView.isPitchEnabled = true
        mapView.isZoomEnabled = true
        mapView.isScrollEnabled = true

        mapView.onCoordinateClick = { coordinate in
            context.coordinator.parent.onMapCoordinateClick(coordinate)
        }

        context.coordinator.applyProvider(viewModel.globeProvider, to: mapView)

        let initialCenter = CLLocationCoordinate2D(
            latitude: viewModel.globeFocusLat,
            longitude: viewModel.globeFocusLon
        )
        let camera = MKMapCamera(
            lookingAtCenter: initialCenter,
            fromDistance: viewModel.globeCameraDistance,
            pitch: viewModel.globePitch,
            heading: 0
        )
        mapView.setCamera(camera, animated: false)
        context.coordinator.lastCameraTrigger = viewModel.globeCameraTrigger

        context.coordinator.syncAnnotationsAndOverlays(on: mapView)
        return mapView
    }

    func updateNSView(_ mapView: ClickableMKMapView, context: Context) {
        context.coordinator.parent = self
        mapView.isPlacingLocationCursor = viewModel.isPlacingNodeLocationOnMap

        if context.coordinator.currentProvider != viewModel.globeProvider {
            context.coordinator.applyProvider(viewModel.globeProvider, to: mapView)
        }

        if context.coordinator.lastCameraTrigger != viewModel.globeCameraTrigger {
            context.coordinator.lastCameraTrigger = viewModel.globeCameraTrigger
            let center = CLLocationCoordinate2D(
                latitude: viewModel.globeFocusLat,
                longitude: viewModel.globeFocusLon
            )
            let targetHeading = viewModel.globeHeading ?? mapView.camera.heading
            if viewModel.globeHeading != nil {
                DispatchQueue.main.async {
                    viewModel.globeHeading = nil
                }
            }
            let camera = MKMapCamera(
                lookingAtCenter: center,
                fromDistance: viewModel.globeCameraDistance,
                pitch: viewModel.globePitch,
                heading: targetHeading
            )
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.55
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                mapView.setCamera(camera, animated: true)
            }
        }

        context.coordinator.syncAnnotationsAndOverlays(on: mapView)
        context.coordinator.syncLiveActionSignalsAndOverlays(on: mapView)
    }

    // MARK: - Custom MKMapView Subclass for Click-to-Place Location

    final class ClickableMKMapView: MKMapView {
        var onCoordinateClick: ((CLLocationCoordinate2D) -> Void)?
        var isPlacingLocationCursor: Bool = false {
            didSet {
                if oldValue != isPlacingLocationCursor {
                    window?.invalidateCursorRects(for: self)
                }
            }
        }

        override func resetCursorRects() {
            super.resetCursorRects()
            if isPlacingLocationCursor {
                addCursorRect(bounds, cursor: .crosshair)
            }
        }

        override func mouseDown(with event: NSEvent) {
            if isPlacingLocationCursor {
                let point = convert(event.locationInWindow, from: nil)
                let coord = convert(point, toCoordinateFrom: self)
                if CLLocationCoordinate2DIsValid(coord) {
                    onCoordinateClick?(coord)
                    return
                }
            }
            super.mouseDown(with: event)
        }
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: GlobeMapRepresentable
        var currentProvider: GlobeMapProvider?
        var lastCameraTrigger: Int = -1
        private var osmTileOverlay: MKTileOverlay?
        private var edgeStylesByTitle: [String: EdgeOverlayStyle] = [:]
        private var lastEdgeStylesSnapshot: [EdgeOverlayStyle] = []
        private var lastLiveActionOverlaySignature: String = ""
        private var lastRadarSignature: String = ""
        private var lastTelemetryUpdate: Date = .distantPast
        private var lastAircraftFetchCenter: CLLocationCoordinate2D? = nil
        private var lastCameraRankCenter: CLLocationCoordinate2D? = nil
        private var hasSyncedNodesOnce: Bool = false
        private var lastSyncedGraphRevision: UInt64 = .max
        private var lastSyncedHoverId: UUID? = nil
        private var hasSyncedSignalsOnce: Bool = false
        private var lastSyncedSignalsRevision: UInt64 = .max
        private var lastSyncedRadarGraphRevision: UInt64 = .max

        init(parent: GlobeMapRepresentable) {
            self.parent = parent
        }

        func applyProvider(_ provider: GlobeMapProvider, to mapView: MKMapView) {
            currentProvider = provider

            if let existingOSM = osmTileOverlay {
                mapView.removeOverlay(existingOSM)
                osmTileOverlay = nil
            }

            switch provider {
            case .appleHybridGlobe:
                let config = MKHybridMapConfiguration(elevationStyle: .realistic)
                config.pointOfInterestFilter = .includingAll
                mapView.preferredConfiguration = config

            case .appleStandardGlobe:
                let config = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
                config.pointOfInterestFilter = .includingAll
                mapView.preferredConfiguration = config

            case .appleSatelliteGlobe:
                let config = MKImageryMapConfiguration(elevationStyle: .realistic)
                mapView.preferredConfiguration = config

            case .openStreetMap:
                let config = MKStandardMapConfiguration(elevationStyle: .flat)
                mapView.preferredConfiguration = config
                let tile = MKTileOverlay(urlTemplate: "https://tile.openstreetmap.org/{z}/{x}/{y}.png")
                tile.canReplaceMapContent = true
                osmTileOverlay = tile
                mapView.insertOverlay(tile, at: 0, level: .aboveLabels)
            }
        }

        func syncAnnotationsAndOverlays(on mapView: MKMapView) {
            let vm = parent.viewModel
            let rev = vm.structuralRevision
            let activeHoverId = vm.hoveredNodeId
            if hasSyncedNodesOnce && rev == lastSyncedGraphRevision && activeHoverId == lastSyncedHoverId {
                return
            }
            hasSyncedNodesOnce = true
            lastSyncedGraphRevision = rev
            lastSyncedHoverId = activeHoverId

            let nodes = vm.graph.nodes
            let activeFocusId = activeHoverId ?? vm.selectedNodeId

            // 1. Sync Node Annotations
            let existingAnnotations = mapView.annotations.compactMap { $0 as? OSINTNodeMapAnnotation }
            let existingById = Dictionary(uniqueKeysWithValues: existingAnnotations.map { ($0.nodeId, $0) })
            let currentIds = Set(nodes.map(\.id))

            // Remove deleted nodes
            let toRemove = existingAnnotations.filter { !currentIds.contains($0.nodeId) }
            if !toRemove.isEmpty {
                mapView.removeAnnotations(toRemove)
            }

            var resolvedCoordsById: [UUID: CLLocationCoordinate2D] = [:]

            for node in nodes {
                let loc = vm.resolvedLocation(for: node)
                let coord = CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
                resolvedCoordsById[node.id] = coord

                let isSelected = vm.selectedNodeId == node.id
                let isHovered = vm.hoveredNodeId == node.id
                let isConnectingSource = vm.connectingFromNodeId == node.id
                let isDimmed = !vm.matchesFilter(node)

                if let existing = existingById[node.id] {
                    if abs(existing.coordinate.latitude - coord.latitude) > 0.00001 ||
                       abs(existing.coordinate.longitude - coord.longitude) > 0.00001 {
                        existing.coordinate = coord
                    }
                    let needsViewRefresh =
                        existing.node.label != node.label ||
                        existing.node.subtitle != node.subtitle ||
                        existing.node.type != node.type ||
                        existing.node.pictures != node.pictures ||
                        existing.isExactLocation != loc.isExact ||
                        existing.locationLabel != loc.locationLabel ||
                        existing.isSelected != isSelected ||
                        existing.isHovered != isHovered ||
                        existing.isConnectingSource != isConnectingSource ||
                        existing.isDimmed != isDimmed

                    existing.node = node
                    existing.isExactLocation = loc.isExact
                    existing.locationLabel = loc.locationLabel
                    existing.isSelected = isSelected
                    existing.isHovered = isHovered
                    existing.isConnectingSource = isConnectingSource
                    existing.isDimmed = isDimmed

                    if needsViewRefresh,
                       let annView = mapView.view(for: existing) as? HostingNodeAnnotationView {
                        annView.configure(with: existing, viewModel: vm)
                    }
                } else {
                    let ann = OSINTNodeMapAnnotation(
                        node: node,
                        coordinate: coord,
                        isExactLocation: loc.isExact,
                        locationLabel: loc.locationLabel,
                        isSelected: isSelected,
                        isHovered: isHovered,
                        isConnectingSource: isConnectingSource,
                        isDimmed: isDimmed
                    )
                    mapView.addAnnotation(ann)
                }
            }

            // 2. Sync Geodesic Edge Polylines (only when edge styles or coordinates change)
            let nodesById = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
            var newEdgeSnapshot: [EdgeOverlayStyle] = []
            var newStylesByTitle: [String: EdgeOverlayStyle] = [:]

            for edge in vm.graph.edges {
                guard let source = nodesById[edge.sourceId],
                      let target = nodesById[edge.targetId],
                      let c1 = resolvedCoordsById[source.id],
                      let c2 = resolvedCoordsById[target.id],
                      CLLocationCoordinate2DIsValid(c1),
                      CLLocationCoordinate2DIsValid(c2) else { continue }

                let rgb = source.type.rgbComponents
                let style = EdgeOverlayStyle(
                    edgeId: edge.id,
                    sourceLat: c1.latitude,
                    sourceLon: c1.longitude,
                    targetLat: c2.latitude,
                    targetLon: c2.longitude,
                    isFocused: (activeFocusId == source.id || activeFocusId == target.id),
                    isDimmed: !(vm.matchesFilter(source) && vm.matchesFilter(target)),
                    strokeRed: rgb.red,
                    strokeGreen: rgb.green,
                    strokeBlue: rgb.blue
                )
                newEdgeSnapshot.append(style)
                newStylesByTitle[edge.id.uuidString] = style
            }

            guard newEdgeSnapshot != lastEdgeStylesSnapshot else { return }
            lastEdgeStylesSnapshot = newEdgeSnapshot
            edgeStylesByTitle = newStylesByTitle

            let oldPolylines = mapView.overlays.compactMap { $0 as? MKGeodesicPolyline }
            if !oldPolylines.isEmpty {
                mapView.removeOverlays(oldPolylines)
            }

            for style in newEdgeSnapshot {
                let c1 = CLLocationCoordinate2D(latitude: style.sourceLat, longitude: style.sourceLon)
                var c2 = CLLocationCoordinate2D(latitude: style.targetLat, longitude: style.targetLon)
                if abs(c1.latitude - c2.latitude) < 0.00001 && abs(c1.longitude - c2.longitude) < 0.00001 {
                    c2.longitude += 0.002
                }
                var coords = [c1, c2]
                let geodesic = MKGeodesicPolyline(coordinates: &coords, count: 2)
                geodesic.title = style.edgeId.uuidString
                mapView.addOverlay(geodesic, level: .aboveRoads)
            }
        }

        func syncLiveActionSignalsAndOverlays(on mapView: MKMapView) {
            let store = parent.liveActions
            let vm = parent.viewModel
            let sigRev = store.signalsRevision
            let graphRev = vm.structuralRevision
            if hasSyncedSignalsOnce &&
               sigRev == lastSyncedSignalsRevision &&
               (!store.isProximityRadarEnabled || graphRev == lastSyncedRadarGraphRevision) {
                return
            }
            hasSyncedSignalsOnce = true
            lastSyncedSignalsRevision = sigRev
            lastSyncedRadarGraphRevision = graphRev

            let existingSignals = mapView.annotations.compactMap { $0 as? LiveActionSignalAnnotation }

            if !store.isLiveTrackingEnabled {
                if !existingSignals.isEmpty {
                    mapView.removeAnnotations(existingSignals)
                }
                let staleTrails = mapView.overlays.filter { ($0.title ?? nil)?.hasPrefix("la-") == true }
                if !staleTrails.isEmpty {
                    mapView.removeOverlays(staleTrails)
                }
                lastLiveActionOverlaySignature = ""
                lastRadarSignature = ""
                return
            }

            let visible = store.visibleSignals
            let existingById = Dictionary(uniqueKeysWithValues: existingSignals.map { ($0.signalId, $0) })
            let visibleIds = Set(visible.map(\.id))

            let removed = existingSignals.filter { !visibleIds.contains($0.signalId) }
            if !removed.isEmpty {
                mapView.removeAnnotations(removed)
            }

            for sig in visible {
                let isSelected = store.selectedSignalId == sig.id
                let isTracked = store.trackedSignalId == sig.id
                let showReticle = store.showTargetReticles

                if let existing = existingById[sig.id] {
                    if abs(existing.coordinate.latitude - sig.latitude) > 0.0001 ||
                       abs(existing.coordinate.longitude - sig.longitude) > 0.0001 {
                        existing.coordinate = sig.coordinate
                    }
                    let needsRefresh =
                        existing.signal != sig ||
                        existing.isSelected != isSelected ||
                        existing.isTracked != isTracked ||
                        existing.showReticle != showReticle

                    existing.signal = sig
                    existing.isSelected = isSelected
                    existing.isTracked = isTracked
                    existing.showReticle = showReticle

                    if needsRefresh,
                       let annView = mapView.view(for: existing) as? HostingSignalAnnotationView {
                        annView.configure(with: existing, store: store, viewModel: vm)
                    }
                } else {
                    let ann = LiveActionSignalAnnotation(
                        signal: sig,
                        isSelected: isSelected,
                        isTracked: isTracked,
                        showReticle: showReticle
                    )
                    mapView.addAnnotation(ann)
                }
            }

            // 2. Sync Orbital Ground Tracks & Active Signal Trails
            let trailCandidates = visible.filter { sig in
                sig.trail.count >= 2 && (
                    sig.kind == .satellite ||
                    sig.kind == .naturalEvent ||
                    store.selectedSignalId == sig.id ||
                    store.trackedSignalId == sig.id
                )
            }
            let trailSignature = trailCandidates.map {
                "\($0.id):\($0.trail.count):\(Int($0.latitude * 100)):\(Int($0.longitude * 100)):\(store.trackedSignalId == $0.id)"
            }.joined(separator: "|")

            if trailSignature != lastLiveActionOverlaySignature {
                lastLiveActionOverlaySignature = trailSignature
                let oldTrails = mapView.overlays.filter { ($0.title ?? nil)?.hasPrefix("la-trail-") == true }
                if !oldTrails.isEmpty {
                    mapView.removeOverlays(oldTrails)
                }
                for sig in trailCandidates {
                    var coords = sig.trail.map(\.clCoordinate)
                    let poly = MKPolyline(coordinates: &coords, count: coords.count)
                    let prefix: String
                    if store.trackedSignalId == sig.id {
                        prefix = "la-trail-track-"
                    } else if sig.kind == .satellite {
                        prefix = "la-trail-sat-"
                    } else {
                        prefix = "la-trail-ev-"
                    }
                    poly.title = "\(prefix)\(sig.id)"
                    mapView.addOverlay(poly, level: .aboveRoads)
                }
            }

            // 3. Sync Proximity Radar Rings (outer + 50% inner ring)
            syncProximityRadarOverlay(on: mapView)
        }

        private func syncProximityRadarOverlay(on mapView: MKMapView) {
            let store = parent.liveActions
            let vm = parent.viewModel
            let radarSig: String
            if store.isProximityRadarEnabled {
                let anchor = store.proximityAnchor(in: vm)
                radarSig = String(format: "on:%.3f:%.3f:%.0f", anchor.lat, anchor.lon, store.proximityRadiusKm)
            } else {
                radarSig = "off"
            }

            if radarSig != lastRadarSignature {
                lastRadarSignature = radarSig
                let oldCircles = mapView.overlays.filter { ($0.title ?? nil)?.hasPrefix("la-radar-") == true }
                if !oldCircles.isEmpty {
                    mapView.removeOverlays(oldCircles)
                }
                if store.isProximityRadarEnabled {
                    let anchor = store.proximityAnchor(in: vm)
                    let center = CLLocationCoordinate2D(latitude: anchor.lat, longitude: anchor.lon)
                    let outer = MKCircle(center: center, radius: store.proximityRadiusKm * 1000.0)
                    outer.title = "la-radar-outer"
                    let inner = MKCircle(center: center, radius: store.proximityRadiusKm * 500.0)
                    inner.title = "la-radar-inner"
                    mapView.addOverlay(outer, level: .aboveRoads)
                    mapView.addOverlay(inner, level: .aboveRoads)
                }
            }
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            let now = Date()
            guard now.timeIntervalSince(lastTelemetryUpdate) >= 0.12 else { return }
            lastTelemetryUpdate = now

            let cam = mapView.camera
            let center = mapView.centerCoordinate
            let store = parent.liveActions
            store.updateCameraTelemetry(
                lat: center.latitude,
                lon: center.longitude,
                altitude: cam.centerCoordinateDistance,
                heading: cam.heading,
                pitch: cam.pitch
            )

            if store.isLiveTrackingEnabled && store.isProximityRadarEnabled && parent.viewModel.selectedNodeId == nil {
                syncProximityRadarOverlay(on: mapView)
            }

            // Re-rank cached global public cameras instantaneously when panning across cities/regions
            if store.isLiveTrackingEnabled && store.enabledLayers.contains(.camera) {
                if let prev = lastCameraRankCenter {
                    let movedKm = LiveActionsStore.haversineKm(
                        lat1: prev.latitude, lon1: prev.longitude,
                        lat2: center.latitude, lon2: center.longitude
                    )
                    if movedKm > 120 {
                        lastCameraRankCenter = center
                        store.updateVisibleCamerasForCurrentViewport()
                    }
                } else {
                    lastCameraRankCenter = center
                }
            }

            // If live flight tracking is enabled and the user panned > 220 km away, refresh local ADS-B air traffic
            if store.isLiveTrackingEnabled && store.enabledLayers.contains(.aircraft) && !store.isRefreshing {
                if let prev = lastAircraftFetchCenter {
                    let movedKm = LiveActionsStore.haversineKm(
                        lat1: prev.latitude, lon1: prev.longitude,
                        lat2: center.latitude, lon2: center.longitude
                    )
                    if movedKm > 220 {
                        lastAircraftFetchCenter = center
                        Task { await store.refreshAllEnabledLayers() }
                    }
                } else {
                    lastAircraftFetchCenter = center
                }
            }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let sigAnn = annotation as? LiveActionSignalAnnotation {
                let identifier = "LiveActionSignalAnnotation"
                let view: HostingSignalAnnotationView
                if let dequeued = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? HostingSignalAnnotationView {
                    view = dequeued
                    view.annotation = sigAnn
                } else {
                    view = HostingSignalAnnotationView(annotation: sigAnn, reuseIdentifier: identifier)
                }
                view.configure(with: sigAnn, store: parent.liveActions, viewModel: parent.viewModel)
                return view
            }

            guard let nodeAnn = annotation as? OSINTNodeMapAnnotation else { return nil }
            let identifier = "OSINTNodeMapAnnotation"
            let view: HostingNodeAnnotationView
            if let dequeued = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? HostingNodeAnnotationView {
                view = dequeued
                view.annotation = nodeAnn
            } else {
                view = HostingNodeAnnotationView(annotation: nodeAnn, reuseIdentifier: identifier)
            }
            view.configure(with: nodeAnn, viewModel: parent.viewModel)
            return view
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tileOverlay = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tileOverlay)
            }
            if let circle = overlay as? MKCircle, let title = circle.title, title.hasPrefix("la-radar-") {
                let renderer = MKCircleRenderer(circle: circle)
                let accentNS = NSColor(LiveActionsStore.hudAccentColor).usingColorSpace(.sRGB) ?? .cyan
                if title == "la-radar-outer" {
                    renderer.fillColor = accentNS.withAlphaComponent(0.08)
                    renderer.strokeColor = accentNS.withAlphaComponent(0.75)
                    renderer.lineWidth = 2.0
                    renderer.lineDashPattern = [8, 5]
                } else {
                    renderer.fillColor = .clear
                    renderer.strokeColor = accentNS.withAlphaComponent(0.35)
                    renderer.lineWidth = 1.0
                    renderer.lineDashPattern = [4, 6]
                }
                return renderer
            }
            if let polyline = overlay as? MKPolyline, !(overlay is MKGeodesicPolyline),
               let title = polyline.title, title.hasPrefix("la-trail-") {
                let renderer = MKPolylineRenderer(polyline: polyline)
                if title.hasPrefix("la-trail-track-") {
                    renderer.strokeColor = NSColor.systemYellow.withAlphaComponent(0.92)
                    renderer.lineWidth = 2.6
                } else if title.hasPrefix("la-trail-sat-") {
                    renderer.strokeColor = NSColor(srgbRed: 0.72, green: 0.54, blue: 1.0, alpha: 0.62)
                    renderer.lineWidth = 1.7
                    renderer.lineDashPattern = [5, 4]
                } else {
                    renderer.strokeColor = NSColor.systemOrange.withAlphaComponent(0.75)
                    renderer.lineWidth = 2.0
                }
                return renderer
            }
            if let geodesic = overlay as? MKGeodesicPolyline {
                let renderer = MKPolylineRenderer(polyline: geodesic)
                if let key = geodesic.title, let style = edgeStylesByTitle[key] {
                    if style.isFocused {
                        let baseColor = NSColor(
                            srgbRed: style.strokeRed,
                            green: style.strokeGreen,
                            blue: style.strokeBlue,
                            alpha: 0.92
                        )
                        renderer.strokeColor = baseColor
                        renderer.lineWidth = 2.8
                    } else if style.isDimmed {
                        renderer.strokeColor = NSColor.white.withAlphaComponent(0.10)
                        renderer.lineWidth = 1.2
                    } else {
                        renderer.strokeColor = NSColor.cyan.withAlphaComponent(0.58)
                        renderer.lineWidth = 1.8
                        renderer.lineDashPattern = [6, 4]
                    }
                } else {
                    renderer.strokeColor = NSColor.cyan.withAlphaComponent(0.58)
                    renderer.lineWidth = 1.8
                }
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}

// MARK: - MKAnnotationView Hosting SwiftUI GlobeNodeBadgeView

final class HostingNodeAnnotationView: MKAnnotationView {
    private var hostingView: NSHostingView<GlobeNodeBadgeView>?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = false
        collisionMode = .none
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @MainActor
    func configure(with nodeAnn: OSINTNodeMapAnnotation, viewModel: GraphViewModel) {
        let badge = GlobeNodeBadgeView(
            node: nodeAnn.node,
            locationLabel: nodeAnn.locationLabel,
            isExactLocation: nodeAnn.isExactLocation,
            isSelected: nodeAnn.isSelected,
            isHovered: nodeAnn.isHovered,
            isConnectingSource: nodeAnn.isConnectingSource,
            isDimmed: nodeAnn.isDimmed,
            onSelect: { [weak viewModel] in
                guard let viewModel else { return }
                if let sourceId = viewModel.connectingFromNodeId {
                    if sourceId != nodeAnn.nodeId {
                        viewModel.toggleConnection(from: sourceId, to: nodeAnn.nodeId, label: "linked")
                    }
                    viewModel.connectingFromNodeId = nil
                    viewModel.selectedNodeId = nodeAnn.nodeId
                } else {
                    viewModel.selectedNodeId = nodeAnn.nodeId
                }
            },
            onDoubleClick: { [weak viewModel] in
                viewModel?.focusOnNode(nodeAnn.nodeId, zoomToStreetLevel: true)
            }
        )

        if let hostingView {
            hostingView.rootView = badge
        } else {
            let host = NSHostingView(rootView: badge)
            addSubview(host)
            self.hostingView = host
        }

        if let hostingView {
            let intrinsic = hostingView.intrinsicContentSize
            let width = max(intrinsic.width, 110)
            let height = max(intrinsic.height, 68)
            let size = NSSize(width: width, height: height)
            if frame.size != size {
                frame = NSRect(origin: .zero, size: size)
            }
            hostingView.frame = bounds
            // Anchor bottom pointer tip to the exact map coordinate
            centerOffset = CGPoint(x: 0, y: -size.height / 2 + 6)
        }

        displayPriority = nodeAnn.node.type.isBase ? .required : .defaultHigh
        zPriority = nodeAnn.isSelected ? .max : (nodeAnn.node.type.isBase ? .defaultSelected : .defaultUnselected)
    }
}

// MARK: - Complete Globe & Map Tab View with HUD Overlays

struct GlobeMapView: View {
    @ObservedObject var viewModel: GraphViewModel
    @ObservedObject private var liveActions = LiveActionsStore.shared
    var trailingHudInset: CGFloat = 0

    @State private var placeSearchQuery: String = ""
    @State private var isSearchingPlace: Bool = false
    @State private var searchStatusMessage: String? = nil

    var body: some View {
        GeometryReader { geo in
            let usableWidth = max(0, geo.size.width - trailingHudInset)
            let isCompactCanvas = usableWidth < 760

            ZStack {
                GlobeMapRepresentable(
                    viewModel: viewModel,
                    viewport: viewModel.viewport,
                    liveActions: liveActions,
                    onMapCoordinateClick: { coordinate in
                        handleMapCoordinatePlacement(coordinate)
                    }
                )
                .ignoresSafeArea(edges: .bottom)

                // Live Actions Telemetry HUD & Crosshair — non-interactive, lightweight vector overlay
                if liveActions.isLiveTrackingEnabled && liveActions.showTacticalHud {
                    LiveActionsHudOverlay(
                        store: liveActions,
                        trailingHudInset: trailingHudInset
                    )
                    .transition(.opacity)
                }

                // Top HUD: Globe / Map Provider Switcher, Live Actions Toggle, Place Search & Tools
                VStack(spacing: 8) {
                    topGlobeHudBar(isCompact: isCompactCanvas)

                    if liveActions.isLiveTrackingEnabled {
                        LiveActionsControlStrip(
                            store: liveActions,
                            viewModel: viewModel,
                            onNorthUp: {
                                viewModel.globeHeading = 0
                                viewModel.globeCameraTrigger &+= 1
                            },
                            onToggleObliqueTilt: {
                                liveActions.isObliqueTilt.toggle()
                                viewModel.globePitch = liveActions.isObliqueTilt ? 45 : 0
                                viewModel.globeCameraTrigger &+= 1
                            }
                        )
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if viewModel.isPlacingNodeLocationOnMap, let selected = viewModel.selectedNode {
                        HStack(spacing: 10) {
                            Image(systemName: "scope")
                                .foregroundStyle(.green)
                            Text("Click anywhere on the Globe or Map to set coordinates for **\(selected.label)**")
                                .font(.callout)
                                .lineLimit(1)
                            Button("Done") {
                                viewModel.isPlacingNodeLocationOnMap = false
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green.opacity(0.6))
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.green.opacity(0.6), lineWidth: 1))
                    } else if let sourceId = viewModel.connectingFromNodeId,
                              let sourceNode = viewModel.node(for: sourceId) {
                        HStack(spacing: 10) {
                            Image(systemName: "link.circle.fill")
                                .foregroundStyle(.yellow)
                            Text("Connecting from **\(sourceNode.label)** — click a node on the globe to link")
                                .font(.callout)
                                .lineLimit(1)
                            Button("Cancel") {
                                viewModel.connectingFromNodeId = nil
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.gray.opacity(0.4))
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.yellow.opacity(0.5), lineWidth: 1))
                    }

                    if let status = searchStatusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.78), in: Capsule())
                            .transition(.opacity)
                    }

                    Spacer()
                }
                .padding(.top, 10)
                .padding(.horizontal, 12)
                .padding(.trailing, trailingHudInset)
                .animation(.spring(duration: 0.25), value: trailingHudInset)

                // Bottom HUD: Floating Live Actions Telemetry Cards + Filter Legend + View Mode Switcher & Zoom Controls
                VStack(alignment: .leading, spacing: 10) {
                    Spacer()

                    if liveActions.isLiveTrackingEnabled && (liveActions.selectedSignal != nil || liveActions.isProximityRadarEnabled) {
                        HStack(alignment: .bottom, spacing: 10) {
                            if let selectedSig = liveActions.selectedSignal {
                                if selectedSig.kind == .camera {
                                    if !liveActions.isCameraViewerExpanded {
                                        LivePublicCameraViewerCard(
                                            signal: selectedSig,
                                            store: liveActions,
                                            viewModel: viewModel,
                                            isExpanded: false,
                                            onPromoted: { msg in
                                                showTransientStatus(msg)
                                            }
                                        )
                                        .transition(.move(edge: .bottom).combined(with: .opacity))
                                    }
                                } else {
                                    LiveActionTelemetryCard(
                                        signal: selectedSig,
                                        store: liveActions,
                                        viewModel: viewModel,
                                        onPromoted: { msg in
                                            showTransientStatus(msg)
                                        }
                                    )
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                                }
                            }

                            if liveActions.isProximityRadarEnabled && (liveActions.selectedSignal == nil || usableWidth >= 660) {
                                LiveActionsProximitySweepCard(
                                    store: liveActions,
                                    viewModel: viewModel
                                )
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            }

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.trailing, trailingHudInset)
                    }

                    WorkspaceBottomHudBar(
                        viewModel: viewModel,
                        availableWidth: usableWidth
                    )
                    .padding(12)
                    .padding(.trailing, trailingHudInset)
                }
                .animation(.spring(duration: 0.25), value: trailingHudInset)
                .animation(.spring(duration: 0.25), value: liveActions.selectedSignalId)
                .animation(.spring(duration: 0.25), value: liveActions.isProximityRadarEnabled)
                .animation(.spring(duration: 0.25), value: liveActions.isCameraViewerExpanded)

                // Expanded Cinema Public Camera Viewer Modal Overlay
                if liveActions.isLiveTrackingEnabled,
                   liveActions.isCameraViewerExpanded,
                   let selectedCam = liveActions.selectedSignal,
                   selectedCam.kind == .camera {
                    ZStack {
                        Color.black.opacity(0.55)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.spring(duration: 0.22)) {
                                    liveActions.isCameraViewerExpanded = false
                                }
                            }

                        LivePublicCameraViewerCard(
                            signal: selectedCam,
                            store: liveActions,
                            viewModel: viewModel,
                            isExpanded: true,
                            onPromoted: { msg in
                                showTransientStatus(msg)
                            }
                        )
                        .padding(.trailing, trailingHudInset)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .clipped()
        }
    }

    @ViewBuilder
    private func topGlobeHudBar(isCompact: Bool) -> some View {
        HStack(spacing: 8) {
            // 1. Map / Globe Provider Selector (Apple 3D Globe Hybrid/Standard/Satellite + OpenStreetMap)
            Menu {
                Section("Map & 3D Globe Engine") {
                    ForEach(GlobeMapProvider.allCases) { provider in
                        Button {
                            viewModel.globeProvider = provider
                        } label: {
                            Label(
                                provider.rawValue,
                                systemImage: viewModel.globeProvider == provider ? "checkmark.circle.fill" : provider.systemIcon
                            )
                        }
                    }
                }

                Divider()

                Section("Camera Altitude Presets") {
                    Button {
                        viewModel.globeCameraDistance = 12_500_000
                        viewModel.globePitch = 0
                        viewModel.globeCameraTrigger &+= 1
                    } label: {
                        Label("Orbital 3D Globe View", systemImage: "globe.europe.africa.fill")
                    }

                    Button {
                        viewModel.resetGlobeCamera()
                    } label: {
                        Label("Continental Network View", systemImage: "map")
                    }

                    if let selected = viewModel.selectedNode {
                        Button {
                            viewModel.focusOnNode(selected.id, zoomToStreetLevel: true)
                        } label: {
                            Label("Zoom to Street Map on \"\(selected.label)\"", systemImage: "building.2.crop.circle")
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: viewModel.globeProvider.systemIcon)
                        .foregroundStyle(Color.cyan)
                    Text(viewModel.globeProvider.shortName)
                        .font(.caption.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .delayedHoverName("Switch Globe / Map Engine")

            // 1b. Live Actions Tracking Toggle Button (Real-Time Global Feeds, Public Cameras & Telemetry HUD)
            Button {
                withAnimation(.spring(duration: 0.26)) {
                    liveActions.isLiveTrackingEnabled.toggle()
                }
            } label: {
                let activeAccent = LiveActionsStore.hudAccentColor
                HStack(spacing: 5) {
                    Image(systemName: liveActions.isLiveTrackingEnabled ? "antenna.radiowaves.left.and.right.circle.fill" : "antenna.radiowaves.left.and.right")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(liveActions.isLiveTrackingEnabled ? .black : Color.cyan)
                    Text("Live Actions")
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .foregroundStyle(liveActions.isLiveTrackingEnabled ? .black : .white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    liveActions.isLiveTrackingEnabled
                        ? AnyShapeStyle(activeAccent)
                        : AnyShapeStyle(.ultraThinMaterial),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            liveActions.isLiveTrackingEnabled ? activeAccent : Color.cyan.opacity(0.45),
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: true)
            .delayedHoverName("Toggle Live Actions Tracking Mode")

            // 2. Place / Coordinate Search & Pin Bar
            HStack(spacing: 6) {
                Image(systemName: isSearchingPlace ? "hourglass" : "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField("Find city, street, or lat, lon…", text: $placeSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .frame(minWidth: isCompact ? 120 : 185, maxWidth: 230)
                    .onSubmit {
                        performLocationSearch(assignToSelectedNode: false)
                    }

                if !placeSearchQuery.isEmpty {
                    Button {
                        performLocationSearch(assignToSelectedNode: false)
                    } label: {
                        Text("Fly")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.28), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Fly Globe to Searched Location")

                    if viewModel.selectedNode != nil {
                        Button {
                            performLocationSearch(assignToSelectedNode: true)
                        } label: {
                            Text("Pin Node")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.22), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .delayedHoverName("Set Selected Node to Searched Location")
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())

            Spacer(minLength: 4)

            // 3. Click-on-Map to Set Selected Node Location + Zoom to Street Level
            if let selected = viewModel.selectedNode {
                Button {
                    viewModel.isPlacingNodeLocationOnMap.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: viewModel.isPlacingNodeLocationOnMap ? "mappin.slash.circle.fill" : "mappin.and.ellipse")
                            .foregroundStyle(viewModel.isPlacingNodeLocationOnMap ? .green : .primary)
                        if !isCompact {
                            Text(viewModel.isPlacingNodeLocationOnMap ? "Placing Pin…" : "Pin on Globe")
                                .font(.caption.weight(.medium))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        viewModel.isPlacingNodeLocationOnMap
                        ? Color.green.opacity(0.28)
                        : Color.clear,
                        in: Capsule()
                    )
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .delayedHoverName("Click Globe or Map to Set Node Location")

                Button {
                    viewModel.focusOnNode(selected.id, zoomToStreetLevel: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "location.magnifyingglass")
                            .foregroundStyle(.cyan)
                        if !isCompact {
                            Text("Street Level")
                                .font(.caption.weight(.medium))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .delayedHoverName("Zoom In from Globe to Street Map at Selected Node")
            }

            // 4. External Maps Connector Menu (Google Maps, Apple Maps, OpenStreetMap)
            Menu {
                Section(viewModel.selectedNode != nil ? "Open Selected Node Location In…" : "Open Current Map Center In…") {
                    ForEach(ExternalMapService.allCases) { service in
                        Button {
                            viewModel.openInExternalMap(service)
                        } label: {
                            Label("Open in \(service.rawValue)", systemImage: service.systemIcon)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.forward.app.fill")
                        .foregroundStyle(.orange)
                    if !isCompact {
                        Text("External Maps")
                            .font(.caption.weight(.medium))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .delayedHoverName("Open in Google Maps, Apple Maps, or OpenStreetMap")
        }
    }

    private func handleMapCoordinatePlacement(_ coordinate: CLLocationCoordinate2D) {
        guard let selectedId = viewModel.selectedNodeId else {
            viewModel.isPlacingNodeLocationOnMap = false
            return
        }
        let coordText = String(format: "%.4f°, %.4f°", coordinate.latitude, coordinate.longitude)
        viewModel.setNodeLocation(
            selectedId,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            locationName: coordText
        )
        viewModel.isPlacingNodeLocationOnMap = false
        showTransientStatus("Pinned node at \(coordText)")

        // Attempt reverse geocoding to enrich the location name
        let clLocation = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        CLGeocoder().reverseGeocodeLocation(clLocation) { placemarks, _ in
            guard let place = placemarks?.first else { return }
            let parts = [place.name, place.locality, place.country].compactMap { $0 }
            let unique = Array(NSOrderedSet(array: parts)) as? [String] ?? parts
            let resolvedName = unique.prefix(2).joined(separator: ", ")
            if !resolvedName.isEmpty {
                Task { @MainActor in
                    viewModel.setNodeLocation(
                        selectedId,
                        latitude: coordinate.latitude,
                        longitude: coordinate.longitude,
                        locationName: resolvedName
                    )
                }
            }
        }
    }

    private func performLocationSearch(assignToSelectedNode: Bool) {
        let query = placeSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        // 1. Check if raw coordinate pair ("56.9496, 24.1052")
        if let parsed = OSINTNode.parseCoordinatePair(from: query) {
            applyResolvedSearchLocation(
                name: String(format: "%.4f°, %.4f°", parsed.lat, parsed.lon),
                lat: parsed.lat,
                lon: parsed.lon,
                assignToSelectedNode: assignToSelectedNode
            )
            return
        }

        // 2. Check built-in city directory first for instant response
        if let known = GraphViewModel.lookupKnownPlace(in: query) {
            applyResolvedSearchLocation(
                name: known.name,
                lat: known.lat,
                lon: known.lon,
                assignToSelectedNode: assignToSelectedNode
            )
            return
        }

        // 3. Fallback to MapKit MKLocalSearch
        isSearchingPlace = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let search = MKLocalSearch(request: request)
        search.start { response, _ in
            Task { @MainActor in
                isSearchingPlace = false
                if let item = response?.mapItems.first {
                    let coord = item.placemark.coordinate
                    let label = [item.name, item.placemark.country].compactMap { $0 }.joined(separator: ", ")
                    applyResolvedSearchLocation(
                        name: label.isEmpty ? query : label,
                        lat: coord.latitude,
                        lon: coord.longitude,
                        assignToSelectedNode: assignToSelectedNode
                    )
                } else {
                    showTransientStatus("No location match found for \"\(query)\"")
                }
            }
        }
    }

    private func applyResolvedSearchLocation(name: String, lat: Double, lon: Double, assignToSelectedNode: Bool) {
        if assignToSelectedNode, let selectedId = viewModel.selectedNodeId {
            viewModel.setNodeLocation(selectedId, latitude: lat, longitude: lon, locationName: name)
            showTransientStatus("Pinned node to \(name)")
        }
        viewModel.globeFocusLat = lat
        viewModel.globeFocusLon = lon
        viewModel.globeCameraDistance = 12_000
        viewModel.globePitch = 35
        viewModel.globeCameraTrigger &+= 1
    }

    private func showTransientStatus(_ message: String) {
        withAnimation {
            searchStatusMessage = message
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if searchStatusMessage == message {
                withAnimation {
                    searchStatusMessage = nil
                }
            }
        }
    }
}

// MARK: - Shared Bottom-Left Legend & Bottom-Right View Mode + Zoom Controls

/// Adaptive bottom HUD bar shared by Graph and 3D Globe views.
/// Keeps the Graph/Globe switcher and Zoom controls crisp and uncovered at every window & sidebar width.
struct WorkspaceBottomHudBar: View {
    @ObservedObject var viewModel: GraphViewModel
    let availableWidth: CGFloat

    var body: some View {
        let innerWidth = max(0, availableWidth - 24)
        let compactControls = innerWidth < 365
        let stackedControls = innerWidth < 255
        let estimatedControlsWidth: CGFloat = stackedControls ? 175 : (compactControls ? 255 : 345)
        let legendBudget = innerWidth - estimatedControlsWidth - 10

        if legendBudget >= 150 {
            HStack(alignment: .bottom, spacing: 10) {
                SharedTypeFilterLegend(
                    viewModel: viewModel,
                    isCompact: innerWidth < 780,
                    maxWidth: legendBudget
                )
                Spacer(minLength: 4)
                BottomRightCanvasAndGlobeControls(
                    viewModel: viewModel,
                    isCompact: compactControls,
                    isStacked: stackedControls
                )
            }
        } else {
            VStack(alignment: .trailing, spacing: 8) {
                if innerWidth >= 210 {
                    HStack {
                        SharedTypeFilterLegend(
                            viewModel: viewModel,
                            isCompact: true,
                            maxWidth: innerWidth
                        )
                        Spacer(minLength: 0)
                    }
                }

                HStack {
                    Spacer(minLength: 0)
                    BottomRightCanvasAndGlobeControls(
                        viewModel: viewModel,
                        isCompact: compactControls,
                        isStacked: stackedControls
                    )
                }
            }
        }
    }
}

struct SharedTypeFilterLegend: View {
    @ObservedObject var viewModel: GraphViewModel
    let isCompact: Bool
    let maxWidth: CGFloat

    var body: some View {
        let clampedMaxWidth = max(120, maxWidth)

        ViewThatFits(in: .horizontal) {
            legendChipsRow
                .fixedSize(horizontal: true, vertical: true)

            ScrollView(.horizontal, showsIndicators: false) {
                legendChipsRow
            }
            .frame(maxWidth: clampedMaxWidth)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: clampedMaxWidth, alignment: .leading)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private var legendChipsRow: some View {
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
}

/// Bottom-Right HUD: Graph-View / Globe-View switcher button right next to the Zoom buttons.
struct BottomRightCanvasAndGlobeControls: View {
    @ObservedObject var viewModel: GraphViewModel
    @ObservedObject private var viewport: GraphViewportState
    var isCompact: Bool = false
    var isStacked: Bool = false

    init(viewModel: GraphViewModel, isCompact: Bool = false, isStacked: Bool = false) {
        self.viewModel = viewModel
        self.viewport = viewModel.viewport
        self.isCompact = isCompact
        self.isStacked = isStacked
    }

    var body: some View {
        Group {
            if isStacked {
                VStack(alignment: .trailing, spacing: 6) {
                    viewModeSwitcherPill
                    zoomControlPill
                }
            } else {
                HStack(spacing: 8) {
                    viewModeSwitcherPill
                    zoomControlPill
                }
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .layoutPriority(2)
    }

    private var viewModeSwitcherPill: some View {
        HStack(spacing: 2) {
            ForEach(CanvasViewMode.allCases) { mode in
                let isActive = viewModel.viewMode == mode
                Button {
                    withAnimation(.spring(duration: 0.28)) {
                        viewModel.viewMode = mode
                    }
                } label: {
                    HStack(spacing: isCompact ? 0 : 5) {
                        Image(systemName: mode.systemIcon)
                            .font(.system(size: 11, weight: .semibold))
                        if !isCompact {
                            Text(mode.rawValue)
                                .font(.caption.weight(isActive ? .semibold : .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: true)
                        }
                    }
                    .foregroundStyle(isActive ? Color.white : Color.primary.opacity(0.68))
                    .padding(.horizontal, isCompact ? 10 : 10)
                    .padding(.vertical, 5)
                    .frame(minHeight: 24)
                    .background(
                        isActive
                        ? (mode == .globe ? Color.cyan.opacity(0.75) : Color.accentColor.opacity(0.85))
                        : Color.clear,
                        in: Capsule()
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: true)
                .delayedHoverName("Switch to \(mode.rawValue) View")
            }
        }
        .padding(3)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
        .fixedSize(horizontal: true, vertical: true)
    }

    private var zoomControlPill: some View {
        HStack(spacing: 6) {
            Button {
                viewModel.zoomOutActiveView()
            } label: {
                DelayedInlineHoverLabel(title: "Zoom Out", systemImage: "minus.magnifyingglass")
            }

            Text(
                viewModel.viewMode == .graph
                ? "\(Int(viewport.zoomScale * 100))%"
                : "\(viewModel.globeZoomPercentage)%"
            )
            .font(.caption.monospacedDigit())
            .lineLimit(1)
            .frame(width: 42)

            Button {
                viewModel.zoomInActiveView()
            } label: {
                DelayedInlineHoverLabel(title: "Zoom In", systemImage: "plus.magnifyingglass")
            }

            Divider()
                .frame(height: 14)

            Button {
                viewModel.resetActiveView()
            } label: {
                DelayedInlineHoverLabel(
                    title: viewModel.viewMode == .graph ? "Center Canvas" : "Reset Globe Camera",
                    systemImage: viewModel.viewMode == .graph ? "scope" : "globe"
                )
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minHeight: 30)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .fixedSize(horizontal: true, vertical: true)
    }
}
