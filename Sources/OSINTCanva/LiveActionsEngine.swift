import Foundation
import SwiftUI
import CoreLocation

// MARK: - Live Actions Tracking Sensor & Signal Models

enum LiveActionsSensorMode: String, CaseIterable, Identifiable {
    case standard = "Optical"
    case nvg = "NVG"
    case flir = "FLIR"
    case crt = "CRT"
    case noir = "Noir"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .standard: return "eye.fill"
        case .nvg: return "moon.stars.fill"
        case .flir: return "flame.fill"
        case .crt: return "tv"
        case .noir: return "circle.lefthalf.filled"
        }
    }

    var hudAccentColor: Color {
        switch self {
        case .standard: return Color.cyan
        case .nvg: return Color(red: 0.28, green: 0.98, blue: 0.42)
        case .flir: return Color(red: 1.0, green: 0.56, blue: 0.14)
        case .crt: return Color(red: 0.30, green: 0.92, blue: 0.85)
        case .noir: return Color(white: 0.90)
        }
    }
}

enum LiveActionSignalKind: String, CaseIterable, Identifiable, Hashable {
    case aircraft = "Flights"
    case satellite = "Satellites"
    case earthquake = "Quakes"
    case naturalEvent = "Events"

    var id: String { rawValue }

    var systemIcon: String {
        switch self {
        case .aircraft: return "airplane"
        case .satellite: return "dot.radiowaves.left.and.right"
        case .earthquake: return "waveform.path.ecg"
        case .naturalEvent: return "hurricane"
        }
    }

    var accentColor: Color {
        switch self {
        case .aircraft: return Color(red: 0.35, green: 0.86, blue: 1.0)
        case .satellite: return Color(red: 0.72, green: 0.54, blue: 1.0)
        case .earthquake: return Color(red: 1.0, green: 0.42, blue: 0.34)
        case .naturalEvent: return Color(red: 1.0, green: 0.72, blue: 0.22)
        }
    }

    var suggestedNodeType: NodeType {
        switch self {
        case .aircraft: return .event
        case .satellite: return .custom
        case .earthquake, .naturalEvent: return .event
        }
    }
}

enum FeedHealth: Equatable {
    case idle
    case loading
    case live(Int)
    case stale(String)

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

struct LiveActionCoordinate: Equatable {
    let latitude: Double
    let longitude: Double

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct LiveActionSignal: Identifiable, Equatable {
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

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Live Actions Tracking Feed Engine & Store

@MainActor
final class LiveActionsStore: ObservableObject {
    static let shared = LiveActionsStore()

    // Core Mode & Visuals
    @Published var isLiveTrackingEnabled: Bool = false {
        didSet {
            if isLiveTrackingEnabled {
                startLiveFeedLoop()
            } else {
                stopLiveFeedLoop()
                isAutoOrbiting = false
                trackedSignalId = nil
                selectedSignalId = nil
            }
        }
    }
    @Published var sensorMode: LiveActionsSensorMode = .standard
    @Published var showTacticalHud: Bool = true
    @Published var showTargetReticles: Bool = true
    @Published var isObliqueTilt: Bool = false
    @Published var isAutoOrbiting: Bool = false

    // Live Signal Layers
    @Published var enabledLayers: Set<LiveActionSignalKind> = [.aircraft, .satellite, .earthquake, .naturalEvent]
    @Published var signals: [LiveActionSignal] = []
    @Published var layerHealth: [LiveActionSignalKind: FeedHealth] = [:]
    @Published var lastRefreshDate: Date? = nil
    @Published var isRefreshing: Bool = false

    // Selection, Tracking & Proximity Radar
    @Published var selectedSignalId: String? = nil
    @Published var trackedSignalId: String? = nil
    @Published var isProximityRadarEnabled: Bool = false
    @Published var proximityRadiusKm: Double = 250

    // Live Camera Telemetry (fed from MKMapViewDelegate)
    @Published var cameraLat: Double = 56.9496
    @Published var cameraLon: Double = 20.0
    @Published var cameraAltitudeMeters: Double = 6_200_000
    @Published var cameraHeading: Double = 0
    @Published var cameraPitch: Double = 0

    // Internal state
    private var refreshTask: Task<Void, Never>? = nil
    private var historyTrails: [String: [LiveActionCoordinate]] = [:]
    private let session: URLSession

    static let radiusPresetsKm: [Double] = [25, 50, 100, 250, 500, 1000]

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.httpAdditionalHeaders = [
            "User-Agent": "retehic-osint-macos/1.0"
        ]
        self.session = URLSession(configuration: config)
    }

    var selectedSignal: LiveActionSignal? {
        guard let id = selectedSignalId else { return nil }
        return signals.first(where: { $0.id == id })
    }

    var trackedSignal: LiveActionSignal? {
        guard let id = trackedSignalId else { return nil }
        return signals.first(where: { $0.id == id })
    }

    var visibleSignals: [LiveActionSignal] {
        signals.filter { enabledLayers.contains($0.kind) }
    }

    func count(for kind: LiveActionSignalKind) -> Int {
        signals.reduce(0) { $0 + ($1.kind == kind ? 1 : 0) }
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

    func updateCameraTelemetry(lat: Double, lon: Double, altitude: Double, heading: Double, pitch: Double) {
        guard CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: lat, longitude: lon)) else { return }
        cameraLat = lat
        cameraLon = lon
        cameraAltitudeMeters = max(100, altitude)
        cameraHeading = heading
        cameraPitch = pitch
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

    // MARK: - 1-Click Promote Live Signal into Investigation Graph

    @discardableResult
    func promoteSignalToGraph(_ signal: LiveActionSignal, in viewModel: GraphViewModel) -> OSINTNode {
        var meta = signal.metadata
        meta.append(MetadataEntry(key: "Signal Feed", value: signal.sourceName))
        meta.append(MetadataEntry(key: "Coordinates", value: String(format: "%.4f, %.4f", signal.latitude, signal.longitude)))
        if let alt = signal.altitudeMeters {
            meta.append(MetadataEntry(key: "Altitude", value: Self.formatAltitude(alt)))
        }
        if let speed = signal.speedKnots {
            meta.append(MetadataEntry(key: "Speed", value: "\(Int(speed)) kt"))
        }
        if let url = signal.externalURL, !url.isEmpty {
            meta.append(MetadataEntry(key: "Reference URL", value: url))
        }

        let df = ISO8601DateFormatter()
        let notes = "Captured via Live Actions Tracking (\(signal.sourceName)) at \(df.string(from: signal.timestamp)). \(signal.subtitle)."

        let created = viewModel.addNode(
            type: signal.kind.suggestedNodeType,
            label: signal.title,
            subtitle: "\(signal.kind.rawValue) • \(signal.subtitle)",
            attachTo: viewModel.selectedNodeId,
            relationship: "detected signal"
        )

        if let idx = viewModel.graph.nodes.firstIndex(where: { $0.id == created.id }) {
            viewModel.graph.nodes[idx].notes = notes
            viewModel.graph.nodes[idx].metadata = meta
            viewModel.graph.nodes[idx].latitude = signal.latitude
            viewModel.graph.nodes[idx].longitude = signal.longitude
            viewModel.graph.nodes[idx].locationName = signal.subtitle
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

    func refreshAllEnabledLayers() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let active = enabledLayers
        let anchorLat = cameraLat
        let anchorLon = cameraLon

        for kind in active {
            layerHealth[kind] = .loading
        }

        async let aircraftResult: (LiveActionSignalKind, [LiveActionSignal], String?)? = active.contains(.aircraft)
            ? fetchAircraft(centerLat: anchorLat, centerLon: anchorLon) : nil
        async let satelliteResult: (LiveActionSignalKind, [LiveActionSignal], String?)? = active.contains(.satellite)
            ? fetchSatellites() : nil
        async let quakeResult: (LiveActionSignalKind, [LiveActionSignal], String?)? = active.contains(.earthquake)
            ? fetchEarthquakes() : nil
        async let eventResult: (LiveActionSignalKind, [LiveActionSignal], String?)? = active.contains(.naturalEvent)
            ? fetchNaturalEvents() : nil

        let results = await [aircraftResult, satelliteResult, quakeResult, eventResult].compactMap { $0 }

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

    // MARK: - 1. Live ADS-B Flights (ADSB.lol keyless public API)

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

    private func fetchAircraft(centerLat: Double, centerLon: Double) async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
        // Radius up to 250 NM around current camera center (ADSB.lol max keyless radius is 250nm)
        let clampedLat = min(85, max(-85, centerLat))
        let clampedLon = min(180, max(-180, centerLon))
        let urlStr = String(format: "https://api.adsb.lol/v2/lat/%.3f/lon/%.3f/dist/250", clampedLat, clampedLon)
        guard let url = URL(string: urlStr) else {
            return (.aircraft, [], "Invalid URL")
        }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return (.aircraft, [], "Feed unavailable")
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

            var out: [LiveActionSignal] = []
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

                // Append live position to rolling motion trail
                var trail = historyTrails[id] ?? []
                let pt = LiveActionCoordinate(latitude: lat, longitude: lon)
                if trail.last != pt {
                    trail.append(pt)
                    if trail.count > 24 { trail.removeFirst(trail.count - 24) }
                    historyTrails[id] = trail
                }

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

            return (.aircraft, out, nil)
        } catch {
            return (.aircraft, [], error.localizedDescription)
        }
    }

    // MARK: - 2. Live Satellites & Orbital Tracks (WhereTheISS.at + CelesTrak GP)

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

    private func fetchSatellites() async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
        var results: [LiveActionSignal] = []
        let now = Date()

        // A. Direct live ISS telemetry + ground-track
        if let issURL = URL(string: "https://api.wheretheiss.at/v1/satellites/25544"),
           let (data, resp) = try? await session.data(from: issURL),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
           let iss = try? JSONDecoder().decode(ISSResponse.self, from: data) {

            var trail = historyTrails["sat-25544"] ?? []
            let pt = LiveActionCoordinate(latitude: iss.latitude, longitude: iss.longitude)
            if trail.last != pt {
                trail.append(pt)
                if trail.count > 30 { trail.removeFirst(trail.count - 30) }
                historyTrails["sat-25544"] = trail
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

            // Select distinct notable orbital stations (avoid duplicating docked modules right on top of ISS)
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
                guard let pos = Self.propagateKeplerian(gp: gp, at: now) else { continue }
                let orbitTrack = Self.computeGroundTrack(gp: gp, around: now)

                // If ISS was already fetched live from WhereTheISS.at, enrich it with the full orbital ground-track!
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
            return (.satellite, [], "Orbital feed unavailable")
        }
        return (.satellite, results, nil)
    }

    // MARK: - 3. Live USGS Earthquakes (M2.5+ Past 24h)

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

    private func fetchEarthquakes() async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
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

    private func fetchNaturalEvents() async -> (LiveActionSignalKind, [LiveActionSignal], String?) {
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

    private static func parseCelesTrakEpoch(_ raw: String) -> Date? {
        let f1 = DateFormatter()
        f1.locale = Locale(identifier: "en_US_POSIX")
        f1.timeZone = TimeZone(secondsFromGMT: 0)
        f1.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"
        if let d = f1.date(from: raw) { return d }

        f1.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f1.date(from: raw)
    }

    private static func propagateKeplerian(gp: CelesTrakGP, at date: Date) -> (lat: Double, lon: Double, altitudeKm: Double, headingDeg: Double)? {
        guard let epoch = parseCelesTrakEpoch(gp.EPOCH) else { return nil }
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

    private static func computeGroundTrack(gp: CelesTrakGP, around now: Date) -> [LiveActionCoordinate] {
        var pts: [LiveActionCoordinate] = []
        // Sample ±32 minutes in 4-minute intervals for a clean orbital arc
        for step in stride(from: -32, through: 32, by: 4) {
            let sampleDate = now.addingTimeInterval(Double(step) * 60.0)
            if let p = propagateKeplerian(gp: gp, at: sampleDate) {
                // Break cleanly on antimeridian wrap by clamping to current segment
                if let prev = pts.last, abs(prev.longitude - p.lon) > 170 {
                    if step < 0 {
                        pts.removeAll()
                    } else {
                        break
                    }
                }
                pts.append(LiveActionCoordinate(latitude: p.lat, longitude: p.lon))
            }
        }
        return pts
    }

    static func haversineKm(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let r = 6371.0
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let a = sin(dLat / 2) * sin(dLat / 2) +
            cos(lat1 * .pi / 180.0) * cos(lat2 * .pi / 180.0) *
            sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
        return r * c
    }

    static func formatAltitude(_ meters: Double) -> String {
        if abs(meters) >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        }
        return String(format: "%.0f m", meters)
    }

    static func formatNumber(_ value: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: value)) ?? "\(Int(value))"
    }

    static func formatDMS(_ value: Double, isLat: Bool) -> String {
        let hemi = isLat ? (value >= 0 ? "N" : "S") : (value >= 0 ? "E" : "W")
        let absVal = abs(value)
        let deg = Int(absVal)
        let minFloat = (absVal - Double(deg)) * 60
        let min = Int(minFloat)
        let sec = Int((minFloat - Double(min)) * 60)
        return String(format: "%02d°%02d'%02d\"%@", deg, min, sec, hemi)
    }
}
