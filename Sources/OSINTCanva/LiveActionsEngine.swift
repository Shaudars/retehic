import Foundation
import SwiftUI
import CoreLocation

// MARK: - Live Actions Tracking Signal & Public Camera Models

enum LiveActionSignalKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case camera = "Cameras"
    case aircraft = "Flights"
    case satellite = "Satellites"
    case earthquake = "Quakes"
    case naturalEvent = "Events"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .camera: return "video.fill"
        case .aircraft: return "airplane"
        case .satellite: return "dot.radiowaves.left.and.right"
        case .earthquake: return "waveform.path.ecg"
        case .naturalEvent: return "hurricane"
        }
    }

    var accentColor: Color {
        switch self {
        case .camera: return Color(red: 0.22, green: 0.92, blue: 0.62)
        case .aircraft: return Color(red: 0.35, green: 0.86, blue: 1.0)
        case .satellite: return Color(red: 0.72, green: 0.54, blue: 1.0)
        case .earthquake: return Color(red: 1.0, green: 0.42, blue: 0.34)
        case .naturalEvent: return Color(red: 1.0, green: 0.72, blue: 0.22)
        }
    }

    var suggestedNodeType: NodeType {
        switch self {
        case .camera: return .place
        case .aircraft: return .event
        case .satellite: return .custom
        case .earthquake, .naturalEvent: return .event
        }
    }
}

struct PublicCameraHub: Identifiable, Sendable {
    let id: String
    let name: String
    let subtitle: String
    let latitude: Double
    let longitude: Double
    let cameraDistance: Double

    static let presets: [PublicCameraHub] = [
        PublicCameraHub(id: "london", name: "London, UK", subtitle: "TfL JamCams (JPEG + MP4)", latitude: 51.5074, longitude: -0.1278, cameraDistance: 35_000),
        PublicCameraHub(id: "helsinki", name: "Helsinki, Finland", subtitle: "Fintraffic Road & Weather Cams", latitude: 60.1699, longitude: 24.9384, cameraDistance: 45_000),
        PublicCameraHub(id: "sf", name: "San Francisco Bay, US", subtitle: "Caltrans D04 Highway CCTV", latitude: 37.7749, longitude: -122.3400, cameraDistance: 48_000),
        PublicCameraHub(id: "austin", name: "Austin, Texas", subtitle: "Austin Mobility Roadway Cams", latitude: 30.2672, longitude: -97.7431, cameraDistance: 35_000),
        PublicCameraHub(id: "singapore", name: "Singapore", subtitle: "LTA Full-HD Expressway Cams", latitude: 1.3521, longitude: 103.8198, cameraDistance: 42_000)
    ]
}

enum FeedHealth: Equatable, Sendable {
    case idle
    case loading
    case live(Int)
    case stale(String)

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

struct LiveActionCoordinate: Equatable, Sendable {
    let latitude: Double
    let longitude: Double

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct LiveActionSignal: Identifiable, Equatable, Sendable {
    let id: String
    let kind: LiveActionSignalKind
    let title: String
    let subtitle: String
    let latitude: Double
    let longitude: Double
    let altitudeMeters: Double?
    let headingDegrees: Double?
    let speedKnots: Double?
    let magnitude: Double?
    let timestamp: Date
    let sourceName: String
    let isAlert: Bool
    let metadata: [MetadataEntry]
    let trail: [LiveActionCoordinate]
    let externalURL: String?
    let imageURL: String?
    let videoURL: String?
    let regionTag: String?

    init(
        id: String,
        kind: LiveActionSignalKind,
        title: String,
        subtitle: String,
        latitude: Double,
        longitude: Double,
        altitudeMeters: Double?,
        headingDegrees: Double?,
        speedKnots: Double?,
        magnitude: Double?,
        timestamp: Date,
        sourceName: String,
        isAlert: Bool,
        metadata: [MetadataEntry],
        trail: [LiveActionCoordinate],
        externalURL: String?,
        imageURL: String? = nil,
        videoURL: String? = nil,
        regionTag: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeMeters = altitudeMeters
        self.headingDegrees = headingDegrees
        self.speedKnots = speedKnots
        self.magnitude = magnitude
        self.timestamp = timestamp
        self.sourceName = sourceName
        self.isAlert = isAlert
        self.metadata = metadata
        self.trail = trail
        self.externalURL = externalURL
        self.imageURL = imageURL
        self.videoURL = videoURL
        self.regionTag = regionTag
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Live Actions Tracking Feed Engine & Store

@MainActor
final class LiveCameraTelemetry: ObservableObject {
    struct Snapshot: Equatable {
        var lat: Double = 56.9496
        var lon: Double = 20.0
        var altitudeMeters: Double = 6_200_000
        var heading: Double = 0
        var pitch: Double = 0
    }

    @Published var current = Snapshot()

    func update(lat: Double, lon: Double, altitudeMeters: Double, heading: Double, pitch: Double) {
        let clampedAlt = max(100, altitudeMeters)
        if abs(current.lat - lat) < 0.00005 &&
           abs(current.lon - lon) < 0.00005 &&
           abs(current.altitudeMeters - clampedAlt) < 0.5 &&
           abs(current.heading - heading) < 0.2 &&
           abs(current.pitch - pitch) < 0.2 {
            return
        }
        current = Snapshot(
            lat: lat,
            lon: lon,
            altitudeMeters: clampedAlt,
            heading: heading,
            pitch: pitch
        )
    }
}

@MainActor
final class LiveActionsStore: ObservableObject {
    static let shared = LiveActionsStore()
    static let hudAccentColor: Color = Color.cyan

    let telemetry = LiveCameraTelemetry()
    private(set) var signalsRevision: UInt64 = 0

    // Core Mode & Visuals
    @Published var isLiveTrackingEnabled: Bool = false {
        didSet {
            signalsRevision &+= 1
            if isLiveTrackingEnabled {
                startLiveFeedLoop()
            } else {
                stopLiveFeedLoop()
                trackedSignalId = nil
                selectedSignalId = nil
                isCameraViewerExpanded = false
            }
        }
    }
    @Published var showTacticalHud: Bool = true
    @Published var showTargetReticles: Bool = true {
        didSet { signalsRevision &+= 1 }
    }
    @Published var isObliqueTilt: Bool = false
    @Published var isCameraViewerExpanded: Bool = false

    // Live Signal Layers
    @Published var enabledLayers: Set<LiveActionSignalKind> = [.camera, .aircraft, .satellite, .earthquake, .naturalEvent] {
        didSet {
            rebuildDerivedSignalCaches()
            signalsRevision &+= 1
        }
    }
    @Published var signals: [LiveActionSignal] = [] {
        didSet {
            rebuildDerivedSignalCaches()
            signalsRevision &+= 1
        }
    }
    @Published var layerHealth: [LiveActionSignalKind: FeedHealth] = [:]
    @Published var lastRefreshDate: Date? = nil
    @Published var isRefreshing: Bool = false
    @Published var totalCachedCameraCount: Int = 0

    // Selection, Tracking & Proximity Radar
    @Published var selectedSignalId: String? = nil {
        didSet {
            signalsRevision &+= 1
            if selectedSignal?.kind != .camera {
                isCameraViewerExpanded = false
            }
        }
    }
    @Published var trackedSignalId: String? = nil {
        didSet { signalsRevision &+= 1 }
    }
    @Published var isProximityRadarEnabled: Bool = false {
        didSet { signalsRevision &+= 1 }
    }
    @Published var proximityRadiusKm: Double = 250 {
        didSet { signalsRevision &+= 1 }
    }

    // Live Camera Telemetry (forwarded to `telemetry` so panning never invalidates GlobeMapView or annotation sync)
    var cameraLat: Double {
        get { telemetry.current.lat }
        set { telemetry.current.lat = newValue }
    }
    var cameraLon: Double {
        get { telemetry.current.lon }
        set { telemetry.current.lon = newValue }
    }
    var cameraAltitudeMeters: Double {
        get { telemetry.current.altitudeMeters }
        set { telemetry.current.altitudeMeters = newValue }
    }
    var cameraHeading: Double {
        get { telemetry.current.heading }
        set { telemetry.current.heading = newValue }
    }
    var cameraPitch: Double {
        get { telemetry.current.pitch }
        set { telemetry.current.pitch = newValue }
    }

    // Internal state & derived O(1) caches
    private var refreshTask: Task<Void, Never>? = nil
    private var historyTrails: [String: [LiveActionCoordinate]] = [:]
    private var cachedCameraCatalog: [LiveActionSignal] = []
    private var cachedRegionalRepresentativeCameras: [LiveActionSignal] = []
    private var cameraCatalogFetchedAt: Date? = nil
    private var cachedVisibleSignals: [LiveActionSignal] = []
    private var cachedCountsByKind: [LiveActionSignalKind: Int] = [:]
    private var cachedSignalsById: [String: LiveActionSignal] = [:]
    let session: URLSession

    private static let sharedISO8601Formatter = ISO8601DateFormatter()
    private static let snapshotDateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd HH:mm'Z'"
        return fmt
    }()

    static let radiusPresetsKm: [Double] = [25, 50, 100, 250, 500, 1000]

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 16
        config.httpAdditionalHeaders = [
            "User-Agent": "retehic-osint-macos/1.0"
        ]
        self.session = URLSession(configuration: config)
    }

    private func rebuildDerivedSignalCaches() {
        var visible: [LiveActionSignal] = []
        visible.reserveCapacity(signals.count)
        var counts: [LiveActionSignalKind: Int] = [:]
        var byId = Dictionary<String, LiveActionSignal>(minimumCapacity: signals.count)

        let active = enabledLayers
        for sig in signals {
            byId[sig.id] = sig
            counts[sig.kind, default: 0] += 1
            if active.contains(sig.kind) {
                visible.append(sig)
            }
        }

        cachedVisibleSignals = visible
        cachedCountsByKind = counts
        cachedSignalsById = byId
    }

    var selectedSignal: LiveActionSignal? {
        guard let id = selectedSignalId else { return nil }
        return cachedSignalsById[id]
    }

    var trackedSignal: LiveActionSignal? {
        guard let id = trackedSignalId else { return nil }
        return cachedSignalsById[id]
    }

    var visibleSignals: [LiveActionSignal] {
        cachedVisibleSignals
    }

    func count(for kind: LiveActionSignalKind) -> Int {
        cachedCountsByKind[kind] ?? 0
    }

    func toggleLayer(_ kind: LiveActionSignalKind) {
        if enabledLayers.contains(kind) {
            enabledLayers.remove(kind)
            if let selected = selectedSignal, selected.kind == kind {
                selectedSignalId = nil
            }
            if let tracked = trackedSignal, tracked.kind == kind {
                trackedSignalId = nil
            }
        } else {
            enabledLayers.insert(kind)
            if isLiveTrackingEnabled {
                Task { await refreshSingleLayer(kind) }
            }
        }
    }

    func toggleTracking(_ signal: LiveActionSignal, in viewModel: GraphViewModel) {
        if trackedSignalId == signal.id {
            trackedSignalId = nil
        } else {
            trackedSignalId = signal.id
            selectedSignalId = signal.id
            focusCamera(on: signal, closeUp: true, in: viewModel)
        }
    }

    func focusCamera(on signal: LiveActionSignal, closeUp: Bool, in viewModel: GraphViewModel) {
        viewModel.globeFocusLat = signal.latitude
        viewModel.globeFocusLon = signal.longitude
        switch signal.kind {
        case .camera:
            viewModel.globeCameraDistance = closeUp ? 2_200 : 18_000
            viewModel.globePitch = isObliqueTilt ? 48 : 32
        case .aircraft:
            viewModel.globeCameraDistance = closeUp ? 95_000 : 380_000
            viewModel.globePitch = isObliqueTilt ? 48 : 30
        case .satellite:
            viewModel.globeCameraDistance = closeUp ? 2_400_000 : 5_500_000
            viewModel.globePitch = isObliqueTilt ? 35 : 0
        case .earthquake, .naturalEvent:
            viewModel.globeCameraDistance = closeUp ? 180_000 : 850_000
            viewModel.globePitch = isObliqueTilt ? 42 : 20
        }
        viewModel.globeCameraTrigger &+= 1
    }

    func jumpToCameraHub(_ hub: PublicCameraHub, in viewModel: GraphViewModel) {
        if !enabledLayers.contains(.camera) {
            enabledLayers.insert(.camera)
        }
        cameraLat = hub.latitude
        cameraLon = hub.longitude
        viewModel.globeFocusLat = hub.latitude
        viewModel.globeFocusLon = hub.longitude
        viewModel.globeCameraDistance = hub.cameraDistance
        viewModel.globePitch = isObliqueTilt ? 45 : 22
        viewModel.globeCameraTrigger &+= 1

        if !cachedCameraCatalog.isEmpty {
            updateVisibleCamerasForCurrentViewport()
            // Select the closest camera in the chosen hub so the viewer opens immediately
            if let closest = signals
                .filter({ $0.kind == .camera })
                .min(by: {
                    Self.haversineKm(lat1: hub.latitude, lon1: hub.longitude, lat2: $0.latitude, lon2: $0.longitude)
                    < Self.haversineKm(lat1: hub.latitude, lon1: hub.longitude, lat2: $1.latitude, lon2: $1.longitude)
                }) {
                selectedSignalId = closest.id
            }
        } else {
            Task {
                await refreshSingleLayer(.camera)
                if let closest = signals
                    .filter({ $0.kind == .camera })
                    .min(by: {
                        Self.haversineKm(lat1: hub.latitude, lon1: hub.longitude, lat2: $0.latitude, lon2: $0.longitude)
                        < Self.haversineKm(lat1: hub.latitude, lon1: hub.longitude, lat2: $1.latitude, lon2: $1.longitude)
                    }) {
                    selectedSignalId = closest.id
                }
            }
        }
    }

    func selectAdjacentCamera(offset: Int, in viewModel: GraphViewModel) {
        let cams = signals.filter { $0.kind == .camera }
        guard !cams.isEmpty else { return }
        if let currentId = selectedSignalId,
           let idx = cams.firstIndex(where: { $0.id == currentId }) {
            let nextIdx = (idx + offset + cams.count) % cams.count
            let nextCam = cams[nextIdx]
            selectedSignalId = nextCam.id
            focusCamera(on: nextCam, closeUp: false, in: viewModel)
        } else {
            selectedSignalId = cams[0].id
            focusCamera(on: cams[0], closeUp: false, in: viewModel)
        }
    }

    func updateCameraTelemetry(lat: Double, lon: Double, altitude: Double, heading: Double, pitch: Double) {
        guard CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: lat, longitude: lon)) else { return }
        telemetry.update(lat: lat, lon: lon, altitudeMeters: altitude, heading: heading, pitch: pitch)
    }

    /// Re-ranks visible public cameras instantaneously from the in-memory catalog whenever the user pans across regions.
    func updateVisibleCamerasForCurrentViewport() {
        guard enabledLayers.contains(.camera), !cachedCameraCatalog.isEmpty else { return }
        let selected = selectViewportCameras(from: cachedCameraCatalog, centerLat: cameraLat, centerLon: cameraLon)
        var nonCameras = signals.filter { $0.kind != .camera }
        nonCameras.insert(contentsOf: selected, at: 0)
        signals = nonCameras
        layerHealth[.camera] = .live(selected.count)
    }

    // MARK: - Proximity Radar Helpers

    func proximityAnchor(in viewModel: GraphViewModel) -> (label: String, lat: Double, lon: Double) {
        if let selected = viewModel.selectedNode {
            let loc = viewModel.resolvedLocation(for: selected)
            return (selected.label, loc.latitude, loc.longitude)
        }
        return ("Camera Center", cameraLat, cameraLon)
    }

    func nearbySignals(in viewModel: GraphViewModel) -> [(signal: LiveActionSignal, distanceKm: Double)] {
        let anchor = proximityAnchor(in: viewModel)
        return visibleSignals.compactMap { signal in
            let dist = Self.haversineKm(
                lat1: anchor.lat, lon1: anchor.lon,
                lat2: signal.latitude, lon2: signal.longitude
            )
            guard dist <= proximityRadiusKm else { return nil }
            return (signal, dist)
        }
        .sorted { $0.distanceKm < $1.distanceKm }
    }

    func distanceToSelectedNode(for signal: LiveActionSignal, in viewModel: GraphViewModel) -> (nodeLabel: String, km: Double)? {
        guard let selected = viewModel.selectedNode else { return nil }
        let loc = viewModel.resolvedLocation(for: selected)
        let km = Self.haversineKm(
            lat1: loc.latitude, lon1: loc.longitude,
            lat2: signal.latitude, lon2: signal.longitude
        )
        return (selected.label, km)
    }

    // MARK: - 1-Click Promote Live Signal (and Optional Camera Snapshot) into Investigation Graph

    @discardableResult
    func promoteSignalToGraph(
        _ signal: LiveActionSignal,
        in viewModel: GraphViewModel,
        capturedImageData: Data? = nil
    ) -> OSINTNode {
        var meta = signal.metadata
        meta.append(MetadataEntry(key: "Signal Feed", value: signal.sourceName))
        meta.append(MetadataEntry(key: "Coordinates", value: String(format: "%.4f, %.4f", signal.latitude, signal.longitude)))
        if let alt = signal.altitudeMeters {
            meta.append(MetadataEntry(key: "Altitude", value: Self.formatAltitude(alt)))
        }
        if let speed = signal.speedKnots {
            meta.append(MetadataEntry(key: "Speed", value: "\(Int(speed)) kt"))
        }
        if let img = signal.imageURL, !img.isEmpty {
            meta.append(MetadataEntry(key: "Live Snapshot URL", value: img))
        }
        if let vid = signal.videoURL, !vid.isEmpty {
            meta.append(MetadataEntry(key: "Live Video URL", value: vid))
        }
        if let url = signal.externalURL, !url.isEmpty {
            meta.append(MetadataEntry(key: "Reference URL", value: url))
        }

        let notes = "Captured via Live Actions Tracking (\(signal.sourceName)) at \(Self.sharedISO8601Formatter.string(from: Date())). \(signal.subtitle)."

        let created = viewModel.addNode(
            type: signal.kind.suggestedNodeType,
            label: signal.title,
            subtitle: "\(signal.kind.rawValue) • \(signal.subtitle)",
            attachTo: viewModel.selectedNodeId,
            relationship: signal.kind == .camera ? "monitored camera" : "detected signal"
        )

        if let idx = viewModel.nodeIndex(for: created.id) {
            viewModel.graph.nodes[idx].notes = notes
            viewModel.graph.nodes[idx].metadata = meta
            viewModel.graph.nodes[idx].latitude = signal.latitude
            viewModel.graph.nodes[idx].longitude = signal.longitude
            viewModel.graph.nodes[idx].locationName = signal.regionTag ?? signal.subtitle

            if let imgData = capturedImageData {
                let picTitle = "\(signal.title) (\(Self.snapshotDateFormatter.string(from: Date())))"
                viewModel.graph.nodes[idx].pictures.insert(
                    NodePicture(title: picTitle, imageData: imgData),
                    at: 0
                )
            }
            return viewModel.graph.nodes[idx]
        }
        return created
    }

    // MARK: - Live Feed Refresh Loop

    func startLiveFeedLoop() {
        stopLiveFeedLoop()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if self.isLiveTrackingEnabled && GraphViewModel.shared.viewMode == .globe {
                    await self.refreshAllEnabledLayers()
                }
                try? await Task.sleep(nanoseconds: 25_000_000_000)
            }
        }
    }

    func stopLiveFeedLoop() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    func refreshAllEnabledLayers(forceReloadCameras: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let active = enabledLayers
        let anchorLat = cameraLat
        let anchorLon = cameraLon

        for kind in active {
            layerHealth[kind] = .loading
        }

        async let cameraResult: (LiveActionSignalKind, [LiveActionSignal], String?)? = active.contains(.camera)
            ? fetchPublicCameras(centerLat: anchorLat, centerLon: anchorLon, forceReload: forceReloadCameras) : nil
        async let aircraftResult: (LiveActionSignalKind, [LiveActionSignal], String?)? = active.contains(.aircraft)
            ? fetchAircraft(centerLat: anchorLat, centerLon: anchorLon) : nil
        async let satelliteResult: (LiveActionSignalKind, [LiveActionSignal], String?)? = active.contains(.satellite)
            ? fetchSatellites() : nil
        async let quakeResult: (LiveActionSignalKind, [LiveActionSignal], String?)? = active.contains(.earthquake)
            ? fetchEarthquakes() : nil
        async let eventResult: (LiveActionSignalKind, [LiveActionSignal], String?)? = active.contains(.naturalEvent)
            ? fetchNaturalEvents() : nil

        let results = await [cameraResult, aircraftResult, satelliteResult, quakeResult, eventResult].compactMap { $0 }

        var nextByKind: [LiveActionSignalKind: [LiveActionSignal]] = [:]
        for existing in signals {
            nextByKind[existing.kind, default: []].append(existing)
        }

        for (kind, fetched, errorMessage) in results {
            if let errorMessage, fetched.isEmpty {
                layerHealth[kind] = .stale(errorMessage)
            } else {
                nextByKind[kind] = fetched
                layerHealth[kind] = .live(fetched.count)
            }
        }

        // Remove disabled layer signals
        var merged: [LiveActionSignal] = []
        for kind in LiveActionSignalKind.allCases where enabledLayers.contains(kind) {
            merged.append(contentsOf: nextByKind[kind] ?? [])
        }
        signals = merged
        lastRefreshDate = Date()

        // If tracking a live target, smoothly keep the camera locked on its updated position
        if let tracked = trackedSignal {
            let vm = GraphViewModel.shared
            vm.globeFocusLat = tracked.latitude
            vm.globeFocusLon = tracked.longitude
            vm.globeCameraTrigger &+= 1
        }
    }

    private func refreshSingleLayer(_ kind: LiveActionSignalKind) async {
        layerHealth[kind] = .loading
        let result: (LiveActionSignalKind, [LiveActionSignal], String?)
        switch kind {
        case .camera:
            result = await fetchPublicCameras(centerLat: cameraLat, centerLon: cameraLon, forceReload: false)
        case .aircraft:
            result = await fetchAircraft(centerLat: cameraLat, centerLon: cameraLon)
        case .satellite:
            result = await fetchSatellites()
        case .earthquake:
            result = await fetchEarthquakes()
        case .naturalEvent:
            result = await fetchNaturalEvents()
        }

        if let err = result.2, result.1.isEmpty {
            layerHealth[kind] = .stale(err)
            return
        }

        signals.removeAll { $0.kind == kind }
        signals.append(contentsOf: result.1)
        layerHealth[kind] = .live(result.1.count)
        lastRefreshDate = Date()
    }

    // MARK: - 0. Public Live Traffic & City Cameras (5 Keyless Government Open-Data Feeds)

    private func fetchPublicCameras(centerLat: Double, centerLon: Double, forceReload: Bool) async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
        let now = Date()
        let cacheIsFresh = !forceReload
            && !cachedCameraCatalog.isEmpty
            && (cameraCatalogFetchedAt.map { now.timeIntervalSince($0) < 600 } ?? false)

        if !cacheIsFresh {
            let httpSession = self.session
            async let fi = Self.fetchDigitrafficFinlandCameras(session: httpSession)
            async let tfl = Self.fetchTfLLondonCameras(session: httpSession)
            async let ca = Self.fetchCaltransBayAreaCameras(session: httpSession)
            async let au = Self.fetchAustinCameras(session: httpSession)
            async let sg = Self.fetchSingaporeCameras(session: httpSession)

            let combined = await fi + tfl + ca + au + sg
            if !combined.isEmpty {
                cachedCameraCatalog = combined
                cachedRegionalRepresentativeCameras = Self.buildRegionalRepresentatives(from: combined)
                cameraCatalogFetchedAt = now
                totalCachedCameraCount = combined.count
            }
        }

        guard !cachedCameraCatalog.isEmpty else {
            return (.camera, [], "Public camera feeds unavailable")
        }

        let selected = selectViewportCameras(from: cachedCameraCatalog, centerLat: centerLat, centerLon: centerLon)
        return (.camera, selected, nil)
    }

    nonisolated private static func buildRegionalRepresentatives(from catalog: [LiveActionSignal]) -> [LiveActionSignal] {
        var reps: [LiveActionSignal] = []
        let byRegion = Dictionary(grouping: catalog, by: { $0.regionTag ?? $0.sourceName })
        for (_, regionCams) in byRegion.sorted(by: { $0.key < $1.key }) {
            var addedForRegion = 0
            let step = max(1, regionCams.count / 6)
            var idx = 0
            while idx < regionCams.count && addedForRegion < 6 {
                reps.append(regionCams[idx])
                addedForRegion += 1
                idx += step
            }
        }
        return reps
    }

    /// Selects a balanced set of ~75 public cameras in O(N) time: closest 45 to the user's current map center
    /// PLUS up to 6 pre-indexed representative cameras from each global region.
    private func selectViewportCameras(from catalog: [LiveActionSignal], centerLat: Double, centerLon: Double) -> [LiveActionSignal] {
        var chosen: [LiveActionSignal] = []
        chosen.reserveCapacity(76)
        var chosenIds = Set<String>(minimumCapacity: 76)

        // Preserve currently selected camera if active
        if let selId = selectedSignalId,
           let selCam = catalog.first(where: { $0.id == selId }) {
            chosen.append(selCam)
            chosenIds.insert(selCam.id)
        }

        // 1. Single O(N) pass to select closest 45 cameras around current camera center (avoids O(N log N) redundant trig)
        let neededLocal = max(0, 45 - chosen.count)
        if neededLocal > 0 {
            var topNearest: [(dist: Double, cam: LiveActionSignal)] = []
            topNearest.reserveCapacity(neededLocal + 1)

            for cam in catalog where !chosenIds.contains(cam.id) {
                let d = Self.haversineKm(lat1: centerLat, lon1: centerLon, lat2: cam.latitude, lon2: cam.longitude)
                if topNearest.count < neededLocal || d < topNearest[topNearest.count - 1].dist {
                    // Binary insert into small <=45 buffer
                    var lo = 0
                    var hi = topNearest.count
                    while lo < hi {
                        let mid = (lo + hi) >> 1
                        if d < topNearest[mid].dist {
                            hi = mid
                        } else {
                            lo = mid + 1
                        }
                    }
                    topNearest.insert((d, cam), at: lo)
                    if topNearest.count > neededLocal {
                        topNearest.removeLast()
                    }
                }
            }

            for entry in topNearest {
                if chosenIds.insert(entry.cam.id).inserted {
                    chosen.append(entry.cam)
                }
            }
        }

        // 2. Append precomputed global hub representatives
        let reps = cachedRegionalRepresentativeCameras.isEmpty
            ? Self.buildRegionalRepresentatives(from: catalog)
            : cachedRegionalRepresentativeCameras
        for cam in reps {
            if chosenIds.insert(cam.id).inserted {
                chosen.append(cam)
            }
        }

        return chosen
    }

    // 0A. Fintraffic Digitraffic Finland Road & Weather Cameras (Northern Europe)
    nonisolated private static func fetchDigitrafficFinlandCameras(session: URLSession) async -> [LiveActionSignal] {
        guard let url = URL(string: "https://tie.digitraffic.fi/api/weathercam/v1/stations") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("retehic-osint/1.0", forHTTPHeaderField: "Digitraffic-User")
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode(DigitrafficResponse.self, from: data)
            let now = Date()
            var out: [LiveActionSignal] = []

            for f in decoded.features {
                guard f.properties.collectionStatus == "GATHERING",
                      f.geometry.coordinates.count >= 2,
                      let preset = f.properties.presets?.first(where: { $0.inCollection == true }) else { continue }
                let lon = f.geometry.coordinates[0]
                let lat = f.geometry.coordinates[1]
                let rawName = (f.properties.name ?? f.id).replacingOccurrences(of: "_", with: " ")
                let imgURL = "https://weathercam.digitraffic.fi/\(preset.id).jpg"

                out.append(LiveActionSignal(
                    id: "cam-fi-\(preset.id)",
                    kind: .camera,
                    title: rawName,
                    subtitle: "Finland • Road Weather Camera",
                    latitude: lat,
                    longitude: lon,
                    altitudeMeters: nil,
                    headingDegrees: nil,
                    speedKnots: nil,
                    magnitude: nil,
                    timestamp: now,
                    sourceName: "Fintraffic Digitraffic",
                    isAlert: false,
                    metadata: [
                        MetadataEntry(key: "Station ID", value: f.id),
                        MetadataEntry(key: "Preset ID", value: preset.id),
                        MetadataEntry(key: "Region", value: "Finland"),
                        MetadataEntry(key: "Stream Type", value: "Live JPEG Snapshot")
                    ],
                    trail: [],
                    externalURL: imgURL,
                    imageURL: imgURL,
                    videoURL: nil,
                    regionTag: "Finland"
                ))
            }
            return out
        } catch {
            return []
        }
    }

    // 0B. Transport for London (TfL) JamCams (JPEG + Live MP4 Loop)
    nonisolated private static func fetchTfLLondonCameras(session: URLSession) async -> [LiveActionSignal] {
        guard let url = URL(string: "https://api.tfl.gov.uk/Place/Type/JamCam") else { return [] }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode([TfLPlace].self, from: data)
            let now = Date()
            var out: [LiveActionSignal] = []

            for place in decoded {
                guard let lat = place.lat, let lon = place.lon else { continue }
                var props: [String: String] = [:]
                for p in place.additionalProperties ?? [] {
                    if let k = p.key, let v = p.value { props[k] = v }
                }
                guard props["available"]?.lowercased() == "true",
                      let imgURL = props["imageUrl"], !imgURL.isEmpty else { continue }
                let vidURL = props["videoUrl"]
                let viewDir = props["view"] ?? "Traffic"
                let name = place.commonName ?? place.id

                out.append(LiveActionSignal(
                    id: "cam-tfl-\(place.id)",
                    kind: .camera,
                    title: name,
                    subtitle: "London, UK • View: \(viewDir)",
                    latitude: lat,
                    longitude: lon,
                    altitudeMeters: nil,
                    headingDegrees: nil,
                    speedKnots: nil,
                    magnitude: nil,
                    timestamp: now,
                    sourceName: "TfL JamCams",
                    isAlert: false,
                    metadata: [
                        MetadataEntry(key: "Camera ID", value: place.id),
                        MetadataEntry(key: "Facing", value: viewDir),
                        MetadataEntry(key: "Region", value: "London, UK"),
                        MetadataEntry(key: "Stream Type", value: vidURL != nil ? "Live JPEG + MP4 Clip" : "Live JPEG Snapshot")
                    ],
                    trail: [],
                    externalURL: vidURL ?? imgURL,
                    imageURL: imgURL,
                    videoURL: vidURL,
                    regionTag: "London, UK"
                ))
            }
            return out
        } catch {
            return []
        }
    }

    // 0C. Caltrans District 4 (San Francisco Bay Area Highway CCTV)
    nonisolated private static func fetchCaltransBayAreaCameras(session: URLSession) async -> [LiveActionSignal] {
        guard let url = URL(string: "https://cwwp2.dot.ca.gov/data/d4/cctv/cctvStatusD04.json") else { return [] }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode(CaltransResponse.self, from: data)
            let now = Date()
            var out: [LiveActionSignal] = []

            for item in decoded.data {
                let c = item.cctv
                guard c.inService?.lowercased() == "true",
                      let latStr = c.location.latitude, let lat = Double(latStr),
                      let lonStr = c.location.longitude, let lon = Double(lonStr),
                      let imgURL = c.imageData.static?.currentImageURL, !imgURL.isEmpty else { continue }
                let idx = c.index ?? UUID().uuidString
                let name = c.location.locationName ?? "Caltrans D04 #\(idx)"
                let place = c.location.nearbyPlace ?? "Bay Area"
                let route = c.location.route ?? "Highway"
                let dir = c.location.direction ?? "—"

                out.append(LiveActionSignal(
                    id: "cam-ca4-\(idx)",
                    kind: .camera,
                    title: name,
                    subtitle: "\(place), CA • \(route) (\(dir))",
                    latitude: lat,
                    longitude: lon,
                    altitudeMeters: nil,
                    headingDegrees: nil,
                    speedKnots: nil,
                    magnitude: nil,
                    timestamp: now,
                    sourceName: "Caltrans D04 CCTV",
                    isAlert: false,
                    metadata: [
                        MetadataEntry(key: "Route", value: "\(route) \(dir)"),
                        MetadataEntry(key: "Area", value: "\(place), California"),
                        MetadataEntry(key: "Agency", value: "Caltrans District 4"),
                        MetadataEntry(key: "Stream Type", value: "Live JPEG Snapshot")
                    ],
                    trail: [],
                    externalURL: imgURL,
                    imageURL: imgURL,
                    videoURL: nil,
                    regionTag: "San Francisco Bay, US"
                ))
            }
            return out
        } catch {
            return []
        }
    }

    // 0D. City of Austin Mobility Roadway Cameras (Texas, US)
    nonisolated private static func fetchAustinCameras(session: URLSession) async -> [LiveActionSignal] {
        guard let url = URL(string: "https://data.austintexas.gov/resource/b4k4-adkb.json?$limit=160&camera_status=TURNED_ON") else { return [] }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode([AustinCamera].self, from: data)
            let now = Date()
            var out: [LiveActionSignal] = []

            for c in decoded {
                guard let camId = c.camera_id,
                      let coords = c.location?.coordinates, coords.count >= 2,
                      let imgURL = c.screenshot_address, !imgURL.isEmpty else { continue }
                let lon = coords[0]
                let lat = coords[1]
                let name = (c.location_name ?? "Austin Cam #\(camId)").trimmingCharacters(in: .whitespacesAndNewlines)

                out.append(LiveActionSignal(
                    id: "cam-atx-\(camId)",
                    kind: .camera,
                    title: name,
                    subtitle: "Austin, TX • Roadway Intersection",
                    latitude: lat,
                    longitude: lon,
                    altitudeMeters: nil,
                    headingDegrees: nil,
                    speedKnots: nil,
                    magnitude: nil,
                    timestamp: now,
                    sourceName: "Austin Mobility CCTV",
                    isAlert: false,
                    metadata: [
                        MetadataEntry(key: "Camera ID", value: camId),
                        MetadataEntry(key: "Hardware", value: c.camera_mfg ?? "Public CCTV"),
                        MetadataEntry(key: "Region", value: "Austin, TX"),
                        MetadataEntry(key: "Stream Type", value: "Live JPEG Snapshot")
                    ],
                    trail: [],
                    externalURL: imgURL,
                    imageURL: imgURL,
                    videoURL: nil,
                    regionTag: "Austin, US"
                ))
            }
            return out
        } catch {
            return []
        }
    }

    // 0E. Singapore LTA Full-HD Traffic Cameras (Southeast Asia)
    nonisolated private static func fetchSingaporeCameras(session: URLSession) async -> [LiveActionSignal] {
        guard let url = URL(string: "https://api.data.gov.sg/v1/transport/traffic-images") else { return [] }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return [] }
            let decoded = try JSONDecoder().decode(SingaporeResponse.self, from: data)
            let now = Date()
            var out: [LiveActionSignal] = []

            for c in decoded.items?.first?.cameras ?? [] {
                guard let camId = c.camera_id,
                      let lat = c.location?.latitude,
                      let lon = c.location?.longitude,
                      let imgURL = c.image, !imgURL.isEmpty else { continue }

                out.append(LiveActionSignal(
                    id: "cam-sg-\(camId)",
                    kind: .camera,
                    title: "Singapore LTA #\(camId)",
                    subtitle: "Singapore • Expressway & Checkpoint Cam",
                    latitude: lat,
                    longitude: lon,
                    altitudeMeters: nil,
                    headingDegrees: nil,
                    speedKnots: nil,
                    magnitude: nil,
                    timestamp: now,
                    sourceName: "Singapore LTA",
                    isAlert: false,
                    metadata: [
                        MetadataEntry(key: "Camera ID", value: camId),
                        MetadataEntry(key: "Region", value: "Singapore"),
                        MetadataEntry(key: "Agency", value: "Land Transport Authority"),
                        MetadataEntry(key: "Stream Type", value: "Live HD Snapshot")
                    ],
                    trail: [],
                    externalURL: imgURL,
                    imageURL: imgURL,
                    videoURL: nil,
                    regionTag: "Singapore"
                ))
            }
            return out
        } catch {
            return []
        }
    }

    // MARK: - 1. Live ADS-B Flights (ADSB.lol keyless public API)

    private func fetchAircraft(centerLat: Double, centerLon: Double) async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
        let existingTrails = self.historyTrails
        let result = await Self.fetchAircraftOffMain(
            session: self.session,
            centerLat: centerLat,
            centerLon: centerLon,
            existingTrails: existingTrails
        )
        if result.error == nil || !result.signals.isEmpty {
            // Retain satellite trails while replacing aircraft trails with active region aircraft (prevents unbounded growth)
            var mergedTrails: [String: [LiveActionCoordinate]] = [:]
            for (k, v) in self.historyTrails where !k.hasPrefix("ac-") {
                mergedTrails[k] = v
            }
            for (k, v) in result.updatedAircraftTrails {
                mergedTrails[k] = v
            }
            self.historyTrails = mergedTrails
        }
        return (.aircraft, result.signals, result.error)
    }

    nonisolated private static func fetchAircraftOffMain(
        session: URLSession,
        centerLat: Double,
        centerLon: Double,
        existingTrails: [String: [LiveActionCoordinate]]
    ) async -> (signals: [LiveActionSignal], updatedAircraftTrails: [String: [LiveActionCoordinate]], error: String?) {
        // Radius up to 250 NM around current camera center (ADSB.lol max keyless radius is 250nm)
        let clampedLat = min(85, max(-85, centerLat))
        let clampedLon = min(180, max(-180, centerLon))
        let urlStr = String(format: "https://api.adsb.lol/v2/lat/%.3f/lon/%.3f/dist/250", clampedLat, clampedLon)
        guard let url = URL(string: urlStr) else {
            return ([], [:], "Invalid URL")
        }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return ([], [:], "Feed unavailable")
            }
            let decoded = try JSONDecoder().decode(ADSBLolResponse.self, from: data)
            let now = Date()

            // Prioritize airborne & emergency aircraft, cap at 55 for buttery 60fps MapKit rendering
            let raw = (decoded.ac ?? []).filter { $0.lat != nil && $0.lon != nil }
            let sorted = raw.sorted { lhs, rhs in
                let lEmerg = (lhs.emergency != nil && lhs.emergency != "none")
                let rEmerg = (rhs.emergency != nil && rhs.emergency != "none")
                if lEmerg != rEmerg { return lEmerg }
                return (lhs.altBaro ?? 0) > (rhs.altBaro ?? 0)
            }

            var updatedTrails: [String: [LiveActionCoordinate]] = [:]
            updatedTrails.reserveCapacity(min(raw.count, 160))

            // Keep rolling trails for up to 160 top aircraft in range
            for ac in sorted.prefix(160) {
                guard let lat = ac.lat, let lon = ac.lon, let rawHex = ac.hex else { continue }
                let id = "ac-\(rawHex.uppercased())"
                var trail = existingTrails[id] ?? []
                let pt = LiveActionCoordinate(latitude: lat, longitude: lon)
                if trail.last != pt {
                    trail.append(pt)
                    if trail.count > 24 { trail.removeFirst(trail.count - 24) }
                }
                updatedTrails[id] = trail
            }

            var out: [LiveActionSignal] = []
            out.reserveCapacity(55)
            for ac in sorted.prefix(55) {
                guard let lat = ac.lat, let lon = ac.lon else { continue }
                let hex = (ac.hex ?? UUID().uuidString).uppercased()
                let id = "ac-\(hex)"
                let callsign = (ac.flight ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let title = callsign.isEmpty ? "ICAO \(hex)" : callsign
                let reg = ac.r ?? "—"
                let model = ac.t ?? "Aircraft"
                let altFeet = ac.altBaro ?? 0
                let altMeters = altFeet * 0.3048
                let speedKt = ac.gs
                let squawk = ac.squawk ?? "—"
                let isEmerg = (ac.emergency != nil && ac.emergency != "none") || squawk == "7700" || squawk == "7600" || squawk == "7500"

                let trail = updatedTrails[id] ?? [LiveActionCoordinate(latitude: lat, longitude: lon)]
                let subtitle = "\(model) • FL\(Int(altFeet / 100)) • \(reg)"
                let meta: [MetadataEntry] = [
                    MetadataEntry(key: "ICAO Hex", value: hex),
                    MetadataEntry(key: "Callsign", value: title),
                    MetadataEntry(key: "Aircraft Type", value: model),
                    MetadataEntry(key: "Registration", value: reg),
                    MetadataEntry(key: "Squawk", value: squawk),
                    MetadataEntry(key: "Heading", value: ac.track.map { "\(Int($0))°" } ?? "—")
                ]

                out.append(LiveActionSignal(
                    id: id,
                    kind: .aircraft,
                    title: title,
                    subtitle: subtitle,
                    latitude: lat,
                    longitude: lon,
                    altitudeMeters: altMeters,
                    headingDegrees: ac.track,
                    speedKnots: speedKt,
                    magnitude: nil,
                    timestamp: now,
                    sourceName: "ADSB.lol Live",
                    isAlert: isEmerg,
                    metadata: meta,
                    trail: trail,
                    externalURL: "https://globe.adsbexchange.com/?icao=\(hex.lowercased())"
                ))
            }

            return (out, updatedTrails, nil)
        } catch {
            return ([], [:], error.localizedDescription)
        }
    }

    // MARK: - 2. Live Satellites & Orbital Tracks (WhereTheISS.at + CelesTrak GP)

    private func fetchSatellites() async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
        let existingISSTrail = historyTrails["sat-25544"] ?? []
        let result = await Self.fetchSatellitesOffMain(session: self.session, existingISSTrail: existingISSTrail)
        if let updatedISS = result.updatedISSTrail {
            historyTrails["sat-25544"] = updatedISS
        }
        return (.satellite, result.signals, result.error)
    }

    nonisolated private static func fetchSatellitesOffMain(
        session: URLSession,
        existingISSTrail: [LiveActionCoordinate]
    ) async -> (signals: [LiveActionSignal], updatedISSTrail: [LiveActionCoordinate]?, error: String?) {
        var results: [LiveActionSignal] = []
        var updatedISSTrail: [LiveActionCoordinate]? = nil
        let now = Date()

        // A. Direct live ISS telemetry + ground-track
        if let issURL = URL(string: "https://api.wheretheiss.at/v1/satellites/25544"),
           let (data, resp) = try? await session.data(from: issURL),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
           let iss = try? JSONDecoder().decode(ISSResponse.self, from: data) {

            var trail = existingISSTrail
            let pt = LiveActionCoordinate(latitude: iss.latitude, longitude: iss.longitude)
            if trail.last != pt {
                trail.append(pt)
                if trail.count > 30 { trail.removeFirst(trail.count - 30) }
                updatedISSTrail = trail
            }

            results.append(LiveActionSignal(
                id: "sat-25544",
                kind: .satellite,
                title: "ISS (ZARYA)",
                subtitle: String(format: "LEO • %.0f km • %@ km/h", iss.altitude, Self.formatNumber(iss.velocity)),
                latitude: iss.latitude,
                longitude: iss.longitude,
                altitudeMeters: iss.altitude * 1000,
                headingDegrees: nil,
                speedKnots: iss.velocity * 0.539957,
                magnitude: nil,
                timestamp: now,
                sourceName: "WhereTheISS.at",
                isAlert: false,
                metadata: [
                    MetadataEntry(key: "NORAD ID", value: "25544"),
                    MetadataEntry(key: "Velocity", value: String(format: "%.0f km/h", iss.velocity)),
                    MetadataEntry(key: "Visibility", value: iss.visibility.capitalized)
                ],
                trail: trail,
                externalURL: "https://www.n2yo.com/satellite/?s=25544"
            ))
        }

        // B. Live CelesTrak Space Stations & Key LEO Satellites propagated via Keplerian + GMST
        if let gpURL = URL(string: "https://celestrak.org/NORAD/elements/gp.php?GROUP=stations&FORMAT=json"),
           let (data, resp) = try? await session.data(from: gpURL),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
           let elements = try? JSONDecoder().decode([CelesTrakGP].self, from: data) {

            let epochMicroFormatter = DateFormatter()
            epochMicroFormatter.locale = Locale(identifier: "en_US_POSIX")
            epochMicroFormatter.timeZone = TimeZone(secondsFromGMT: 0)
            epochMicroFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"

            let epochSecFormatter = DateFormatter()
            epochSecFormatter.locale = Locale(identifier: "en_US_POSIX")
            epochSecFormatter.timeZone = TimeZone(secondsFromGMT: 0)
            epochSecFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"

            let priorityNames = ["ISS (ZARYA)", "CSS (TIANHE)", "HST", "NOAA", "TIANGONG"]
            var seenNames = Set<String>()
            let curated = elements.filter { gp in
                let upper = gp.OBJECT_NAME.uppercased()
                if gp.NORAD_CAT_ID == 25544 { return true }
                if upper.contains("TIANHE") || upper.contains("TIANGONG") || upper.contains("CREW DRAGON") || upper.contains("SOYUZ") || upper.contains("CYGNUS") || upper.contains("SHENZHOU") {
                    if seenNames.contains(upper) { return false }
                    seenNames.insert(upper)
                    return true
                }
                return priorityNames.contains(where: { upper.contains($0) })
            }.prefix(10)

            for gp in curated {
                guard let epoch = epochMicroFormatter.date(from: gp.EPOCH) ?? epochSecFormatter.date(from: gp.EPOCH),
                      let pos = Self.propagateKeplerian(gp: gp, epoch: epoch, at: now) else { continue }
                let orbitTrack = Self.computeGroundTrack(gp: gp, epoch: epoch, around: now)

                if gp.NORAD_CAT_ID == 25544,
                   let idx = results.firstIndex(where: { $0.id == "sat-25544" }) {
                    let old = results[idx]
                    results[idx] = LiveActionSignal(
                        id: old.id,
                        kind: .satellite,
                        title: old.title,
                        subtitle: old.subtitle,
                        latitude: old.latitude,
                        longitude: old.longitude,
                        altitudeMeters: old.altitudeMeters,
                        headingDegrees: pos.headingDeg,
                        speedKnots: old.speedKnots,
                        magnitude: nil,
                        timestamp: now,
                        sourceName: "WhereTheISS + CelesTrak",
                        isAlert: false,
                        metadata: old.metadata + [
                            MetadataEntry(key: "Inclination", value: String(format: "%.2f°", gp.INCLINATION)),
                            MetadataEntry(key: "Orbits/Day", value: String(format: "%.2f", gp.MEAN_MOTION))
                        ],
                        trail: orbitTrack,
                        externalURL: old.externalURL
                    )
                    continue
                }

                results.append(LiveActionSignal(
                    id: "sat-\(gp.NORAD_CAT_ID)",
                    kind: .satellite,
                    title: gp.OBJECT_NAME,
                    subtitle: String(format: "NORAD %d • %.0f km • Inc %.1f°", gp.NORAD_CAT_ID, pos.altitudeKm, gp.INCLINATION),
                    latitude: pos.lat,
                    longitude: pos.lon,
                    altitudeMeters: pos.altitudeKm * 1000,
                    headingDegrees: pos.headingDeg,
                    speedKnots: nil,
                    magnitude: nil,
                    timestamp: now,
                    sourceName: "CelesTrak GP",
                    isAlert: false,
                    metadata: [
                        MetadataEntry(key: "NORAD ID", value: "\(gp.NORAD_CAT_ID)"),
                        MetadataEntry(key: "Object ID", value: gp.OBJECT_ID ?? "—"),
                        MetadataEntry(key: "Inclination", value: String(format: "%.2f°", gp.INCLINATION)),
                        MetadataEntry(key: "Mean Motion", value: String(format: "%.3f rev/day", gp.MEAN_MOTION))
                    ],
                    trail: orbitTrack,
                    externalURL: "https://www.n2yo.com/satellite/?s=\(gp.NORAD_CAT_ID)"
                ))
            }
        }

        if results.isEmpty {
            return ([], updatedISSTrail, "Orbital feed unavailable")
        }
        return (results, updatedISSTrail, nil)
    }

    // MARK: - 3. Live USGS Earthquakes (M2.5+ Past 24h)

    private func fetchEarthquakes() async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
        await Self.fetchEarthquakesOffMain(session: self.session)
    }

    nonisolated private static func fetchEarthquakesOffMain(session: URLSession) async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
        guard let url = URL(string: "https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/2.5_day.geojson") else {
            return (.earthquake, [], "Invalid URL")
        }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return (.earthquake, [], "USGS unavailable")
            }
            let decoded = try JSONDecoder().decode(USGSResponse.self, from: data)
            let sorted = decoded.features.sorted { ($0.properties.mag ?? 0) > ($1.properties.mag ?? 0) }

            var out: [LiveActionSignal] = []
            for f in sorted.prefix(40) {
                guard f.geometry.coordinates.count >= 2 else { continue }
                let lon = f.geometry.coordinates[0]
                let lat = f.geometry.coordinates[1]
                let depthKm = f.geometry.coordinates.count >= 3 ? f.geometry.coordinates[2] : 0
                let mag = f.properties.mag ?? 0
                let place = f.properties.place ?? "Seismic Event"
                let date = f.properties.time.map { Date(timeIntervalSince1970: $0 / 1000.0) } ?? Date()
                let tsunami = (f.properties.tsunami ?? 0) > 0

                out.append(LiveActionSignal(
                    id: "eq-\(f.id)",
                    kind: .earthquake,
                    title: String(format: "M%.1f Quake", mag),
                    subtitle: place,
                    latitude: lat,
                    longitude: lon,
                    altitudeMeters: -depthKm * 1000,
                    headingDegrees: nil,
                    speedKnots: nil,
                    magnitude: mag,
                    timestamp: date,
                    sourceName: "USGS Seismic",
                    isAlert: mag >= 5.0 || tsunami,
                    metadata: [
                        MetadataEntry(key: "Magnitude", value: String(format: "M%.1f", mag)),
                        MetadataEntry(key: "Depth", value: String(format: "%.1f km", depthKm)),
                        MetadataEntry(key: "Region", value: place),
                        MetadataEntry(key: "Tsunami Flag", value: tsunami ? "Active" : "None")
                    ],
                    trail: [],
                    externalURL: f.properties.url
                ))
            }
            return (.earthquake, out, nil)
        } catch {
            return (.earthquake, [], error.localizedDescription)
        }
    }

    // MARK: - 4. Live NASA EONET Natural Events (Wildfires, Cyclones, Volcanoes)

    private func fetchNaturalEvents() async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
        await Self.fetchNaturalEventsOffMain(session: self.session)
    }

    nonisolated private static func fetchNaturalEventsOffMain(session: URLSession) async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
        guard let url = URL(string: "https://eonet.gsfc.nasa.gov/api/v3/events?status=open&limit=35") else {
            return (.naturalEvent, [], "Invalid URL")
        }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return (.naturalEvent, [], "EONET unavailable")
            }
            let decoded = try JSONDecoder().decode(EONETResponse.self, from: data)
            let iso = ISO8601DateFormatter()

            var out: [LiveActionSignal] = []
            for ev in decoded.events {
                let track = ev.geometry.compactMap(\.pointCoordinate)
                guard let latestCoord = track.last else { continue }
                let latestGeo = ev.geometry.last
                let catTitle = ev.categories.first?.title ?? "Natural Event"
                let catId = ev.categories.first?.id ?? ""
                let date = latestGeo?.date.flatMap { iso.date(from: $0) } ?? Date()
                let isUrgent = catId == "wildfires" || catId == "severeStorms" || catId == "volcanoes"

                var meta: [MetadataEntry] = [
                    MetadataEntry(key: "Category", value: catTitle),
                    MetadataEntry(key: "EONET ID", value: ev.id)
                ]
                if let magVal = latestGeo?.magnitudeValue {
                    meta.append(MetadataEntry(
                        key: "Intensity",
                        value: "\(Int(magVal)) \(latestGeo?.magnitudeUnit ?? "")"
                    ))
                }
                if let src = ev.sources?.first?.id {
                    meta.append(MetadataEntry(key: "Agency", value: src))
                }

                out.append(LiveActionSignal(
                    id: "eonet-\(ev.id)",
                    kind: .naturalEvent,
                    title: ev.title,
                    subtitle: catTitle,
                    latitude: latestCoord.latitude,
                    longitude: latestCoord.longitude,
                    altitudeMeters: nil,
                    headingDegrees: nil,
                    speedKnots: latestGeo?.magnitudeUnit == "kts" ? latestGeo?.magnitudeValue : nil,
                    magnitude: latestGeo?.magnitudeValue,
                    timestamp: date,
                    sourceName: "NASA EONET",
                    isAlert: isUrgent,
                    metadata: meta,
                    trail: track.count > 1 ? Array(track.suffix(20)) : [],
                    externalURL: ev.sources?.first?.url
                ))
            }
            return (.naturalEvent, out, nil)
        } catch {
            return (.naturalEvent, [], error.localizedDescription)
        }
    }

    // MARK: - Orbital Propagation (Keplerian + GMST) & Geodesic Math

    nonisolated private static func propagateKeplerian(gp: CelesTrakGP, epoch: Date, at date: Date) -> (lat: Double, lon: Double, altitudeKm: Double, headingDeg: Double)? {
        let dtSeconds = date.timeIntervalSince(epoch)
        let deg2rad = Double.pi / 180.0
        let mu = 398600.4418 // Earth GM (km^3/s^2)
        let earthRadiusKm = 6371.0

        let nRadPerSec = gp.MEAN_MOTION * 2.0 * Double.pi / 86400.0
        guard nRadPerSec > 0 else { return nil }
        let a = pow(mu / (nRadPerSec * nRadPerSec), 1.0 / 3.0)
        let e = gp.ECCENTRICITY
        let inc = gp.INCLINATION * deg2rad
        let raan0 = gp.RA_OF_ASC_NODE * deg2rad
        let argp0 = gp.ARG_OF_PERICENTER * deg2rad
        let m0 = gp.MEAN_ANOMALY * deg2rad

        // First-order J2 nodal & apsidal precession for realistic LEO tracking
        let j2 = 1.08262668e-3
        let p = a * (1.0 - e * e)
        let raanDot = -1.5 * nRadPerSec * j2 * pow(earthRadiusKm / p, 2) * cos(inc)
        let argpDot = 0.75 * nRadPerSec * j2 * pow(earthRadiusKm / p, 2) * (5.0 * cos(inc) * cos(inc) - 1.0)

        let raan = raan0 + raanDot * dtSeconds
        let argp = argp0 + argpDot * dtSeconds
        let m = (m0 + nRadPerSec * dtSeconds).truncatingRemainder(dividingBy: 2.0 * Double.pi)

        // Solve Kepler's equation E - e*sin(E) = M
        var E = m
        for _ in 0..<5 {
            E = E - (E - e * sin(E) - m) / (1.0 - e * cos(E))
        }

        let cosE = cos(E)
        let sinE = sin(E)
        let sqrtOneMinusE2 = sqrt(max(0, 1.0 - e * e))
        let trueAnomaly = atan2(sqrtOneMinusE2 * sinE, cosE - e)
        let r = a * (1.0 - e * cosE)
        let u = argp + trueAnomaly

        // ECI position
        let xECI = r * (cos(raan) * cos(u) - sin(raan) * sin(u) * cos(inc))
        let yECI = r * (sin(raan) * cos(u) + cos(raan) * sin(u) * cos(inc))
        let zECI = r * (sin(u) * sin(inc))

        // Greenwich Mean Sidereal Time (GMST)
        let jd = date.timeIntervalSince1970 / 86400.0 + 2440587.5
        let dJ2000 = jd - 2451545.0
        let gmstDeg = (280.46061837 + 360.98564736629 * dJ2000).truncatingRemainder(dividingBy: 360.0)
        let gmst = gmstDeg * deg2rad

        // Rotate ECI -> ECEF
        let xECEF = xECI * cos(gmst) + yECI * sin(gmst)
        let yECEF = -xECI * sin(gmst) + yECI * cos(gmst)

        let lat = asin(max(-1, min(1, zECI / r))) / deg2rad
        var lon = atan2(yECEF, xECEF) / deg2rad
        if lon > 180 { lon -= 360 }
        if lon < -180 { lon += 360 }

        let altitudeKm = max(120, r - earthRadiusKm)
        let headingDeg = atan2(cos(inc), sin(inc) * cos(u)) / deg2rad
        return (lat, lon, altitudeKm, (headingDeg + 360).truncatingRemainder(dividingBy: 360))
    }

    nonisolated private static func computeGroundTrack(gp: CelesTrakGP, epoch: Date, around now: Date) -> [LiveActionCoordinate] {
        var pts: [LiveActionCoordinate] = []
        pts.reserveCapacity(17)
        for step in stride(from: -32, through: 32, by: 4) {
            let sampleDate = now.addingTimeInterval(Double(step) * 60.0)
            if let p = propagateKeplerian(gp: gp, epoch: epoch, at: sampleDate) {
                if let prev = pts.last, abs(prev.longitude - p.lon) > 170 {
                    if step < 0 {
                        pts.removeAll(keepingCapacity: true)
                    } else {
                        break
                    }
                }
                pts.append(LiveActionCoordinate(latitude: p.lat, longitude: p.lon))
            }
        }
        return pts
    }

    nonisolated static func haversineKm(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let r = 6371.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2) +
            cos(lat1 * .pi / 180.0) * cos(lat2 * .pi / 180.0) *
            sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
        return r * c
    }

    nonisolated static func formatAltitude(_ meters: Double) -> String {
        if abs(meters) >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        }
        return String(format: "%.0f m", meters)
    }

    nonisolated static func formatNumber(_ value: Double) -> String {
        let n = Int(value.rounded())
        let isNeg = n < 0
        let digits = Array(String(abs(n)))
        guard digits.count > 3 else { return "\(n)" }
        var out = isNeg ? "-" : ""
        out.reserveCapacity(digits.count + digits.count / 3 + 1)
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 {
                out.append(",")
            }
            out.append(ch)
        }
        return out
    }

    nonisolated static func formatDMS(_ value: Double, isLat: Bool) -> String {
        let hemi = isLat ? (value >= 0 ? "N" : "S") : (value >= 0 ? "E" : "W")
        let absVal = abs(value)
        let deg = Int(absVal)
        let minFloat = (absVal - Double(deg)) * 60
        let min = Int(minFloat)
        let sec = Int((minFloat - Double(min)) * 60)
        return String(format: "%02d°%02d'%02d\"%@", deg, min, sec, hemi)
    }
}

// MARK: - Nonisolated Feed Decodable DTOs (Decoded Off Main Thread)

private struct DigitrafficResponse: Decodable {
    let features: [DigitrafficFeature]
}
private struct DigitrafficFeature: Decodable {
    let id: String
    let geometry: DigitrafficGeometry
    let properties: DigitrafficProperties
}
private struct DigitrafficGeometry: Decodable {
    let coordinates: [Double] // [lon, lat, alt]
}
private struct DigitrafficProperties: Decodable {
    let name: String?
    let collectionStatus: String?
    let presets: [DigitrafficPreset]?
}
private struct DigitrafficPreset: Decodable {
    let id: String
    let inCollection: Bool?
}

private struct TfLPlace: Decodable {
    let id: String
    let commonName: String?
    let lat: Double?
    let lon: Double?
    let additionalProperties: [TfLProperty]?
}
private struct TfLProperty: Decodable {
    let key: String?
    let value: String?
}

private struct CaltransResponse: Decodable {
    let data: [CaltransEntry]
}
private struct CaltransEntry: Decodable {
    let cctv: CaltransCCTV
}
private struct CaltransCCTV: Decodable {
    let index: String?
    let inService: String?
    let location: CaltransLocation
    let imageData: CaltransImageData
}
private struct CaltransLocation: Decodable {
    let locationName: String?
    let nearbyPlace: String?
    let latitude: String?
    let longitude: String?
    let route: String?
    let direction: String?
}
private struct CaltransImageData: Decodable {
    let `static`: CaltransStaticImage?
}
private struct CaltransStaticImage: Decodable {
    let currentImageURL: String?
}

private struct AustinCamera: Decodable {
    let camera_id: String?
    let location_name: String?
    let camera_mfg: String?
    let screenshot_address: String?
    let location: AustinPoint?
}
private struct AustinPoint: Decodable {
    let coordinates: [Double]? // [lon, lat]
}

private struct SingaporeResponse: Decodable {
    let items: [SingaporeItem]?
}
private struct SingaporeItem: Decodable {
    let cameras: [SingaporeCamera]?
}
private struct SingaporeCamera: Decodable {
    let camera_id: String?
    let image: String?
    let location: SingaporeLocation?
}
private struct SingaporeLocation: Decodable {
    let latitude: Double?
    let longitude: Double?
}

private struct ADSBLolResponse: Decodable {
    let ac: [ADSBLolAircraft]?
}

private struct ADSBLolAircraft: Decodable {
    let hex: String?
    let flight: String?
    let r: String?
    let t: String?
    let altBaro: Double?
    let gs: Double?
    let track: Double?
    let squawk: String?
    let emergency: String?
    let lat: Double?
    let lon: Double?

    enum CodingKeys: String, CodingKey {
        case hex, flight, r, t, gs, track, squawk, emergency, lat, lon
        case altBaro = "alt_baro"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hex = try c.decodeIfPresent(String.self, forKey: .hex)
        flight = try c.decodeIfPresent(String.self, forKey: .flight)
        r = try c.decodeIfPresent(String.self, forKey: .r)
        t = try c.decodeIfPresent(String.self, forKey: .t)
        gs = try c.decodeIfPresent(Double.self, forKey: .gs)
        track = try c.decodeIfPresent(Double.self, forKey: .track)
        squawk = try c.decodeIfPresent(String.self, forKey: .squawk)
        emergency = try c.decodeIfPresent(String.self, forKey: .emergency)
        lat = try c.decodeIfPresent(Double.self, forKey: .lat)
        lon = try c.decodeIfPresent(Double.self, forKey: .lon)

        if let altDouble = try? c.decodeIfPresent(Double.self, forKey: .altBaro) {
            altBaro = altDouble
        } else if let altInt = try? c.decodeIfPresent(Int.self, forKey: .altBaro) {
            altBaro = Double(altInt)
        } else {
            altBaro = 0 // "ground"
        }
    }
}

private struct ISSResponse: Decodable {
    let name: String
    let id: Int
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let velocity: Double
    let visibility: String
}

private struct CelesTrakGP: Decodable {
    let OBJECT_NAME: String
    let OBJECT_ID: String?
    let NORAD_CAT_ID: Int
    let EPOCH: String
    let MEAN_MOTION: Double
    let ECCENTRICITY: Double
    let INCLINATION: Double
    let RA_OF_ASC_NODE: Double
    let ARG_OF_PERICENTER: Double
    let MEAN_ANOMALY: Double
}

private struct USGSResponse: Decodable {
    let features: [USGSFeature]
}

private struct USGSFeature: Decodable {
    let id: String
    let properties: USGSProperties
    let geometry: USGSGeometry
}

private struct USGSProperties: Decodable {
    let mag: Double?
    let place: String?
    let time: Double?
    let url: String?
    let tsunami: Int?
}

private struct USGSGeometry: Decodable {
    let coordinates: [Double] // [lon, lat, depthKm]
}

private struct EONETResponse: Decodable {
    let events: [EONETEvent]
}

private struct EONETEvent: Decodable {
    let id: String
    let title: String
    let categories: [EONETCategory]
    let sources: [EONETSource]?
    let geometry: [EONETGeometry]
}

private struct EONETCategory: Decodable {
    let id: String
    let title: String
}

private struct EONETSource: Decodable {
    let id: String
    let url: String?
}

private struct EONETGeometry: Decodable {
    let date: String?
    let type: String
    let magnitudeValue: Double?
    let magnitudeUnit: String?
    let pointCoordinate: LiveActionCoordinate?

    enum CodingKeys: String, CodingKey {
        case date, type, magnitudeValue, magnitudeUnit, coordinates
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        type = try c.decode(String.self, forKey: .type)
        magnitudeValue = try c.decodeIfPresent(Double.self, forKey: .magnitudeValue)
        magnitudeUnit = try c.decodeIfPresent(String.self, forKey: .magnitudeUnit)

        if let pair = try? c.decode([Double].self, forKey: .coordinates), pair.count >= 2 {
            pointCoordinate = LiveActionCoordinate(latitude: pair[1], longitude: pair[0])
        } else if let poly = try? c.decode([[[Double]]].self, forKey: .coordinates),
                  let first = poly.first?.first, first.count >= 2 {
            pointCoordinate = LiveActionCoordinate(latitude: first[1], longitude: first[0])
        } else {
            pointCoordinate = nil
        }
    }
}
