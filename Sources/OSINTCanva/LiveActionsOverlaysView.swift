import SwiftUI
import AppKit

// MARK: - 1. Sensor Optics Visual Filter Overlay (Non-Interactive)

struct LiveActionsSensorFilterOverlay: View {
    let mode: LiveActionsSensorMode

    var body: some View {
        ZStack {
            switch mode {
            case .standard:
                EmptyView()

            case .nvg:
                // Night Vision Green phosphor wash + contrast lift + micro-scanlines + goggle vignette
                Color(red: 0.10, green: 0.78, blue: 0.24)
                    .opacity(0.32)
                    .blendMode(.color)
                Color(red: 0.04, green: 0.30, blue: 0.10)
                    .opacity(0.26)
                    .blendMode(.screen)
                ScanlinePatternView(lineColor: Color(red: 0.25, green: 1.0, blue: 0.40).opacity(0.08), spacing: 3)
                RadialVignetteView(edgeOpacity: 0.62, tint: Color(red: 0.0, green: 0.08, blue: 0.02))

            case .flir:
                // Thermal FLIR high-contrast ironbow palette tint + heat edge bloom
                Color(red: 0.12, green: 0.06, blue: 0.26)
                    .opacity(0.42)
                    .blendMode(.color)
                LinearGradient(
                    colors: [
                        Color(red: 1.0, green: 0.42, blue: 0.05).opacity(0.22),
                        Color(red: 0.92, green: 0.18, blue: 0.45).opacity(0.14),
                        Color(red: 0.10, green: 0.45, blue: 0.85).opacity(0.20)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .blendMode(.hardLight)
                ScanlinePatternView(lineColor: Color.white.opacity(0.05), spacing: 4)
                RadialVignetteView(edgeOpacity: 0.56, tint: Color(red: 0.05, green: 0.02, blue: 0.10))

            case .crt:
                // Tactical CRT phosphor cyan tint + scanlines + tube vignette
                Color(red: 0.12, green: 0.72, blue: 0.78)
                    .opacity(0.22)
                    .blendMode(.color)
                ScanlinePatternView(lineColor: Color.black.opacity(0.20), spacing: 3)
                ScanlinePatternView(lineColor: Color.cyan.opacity(0.05), spacing: 6)
                RadialVignetteView(edgeOpacity: 0.65, tint: .black)

            case .noir:
                // High-contrast monochrome satellite recon look
                Color(white: 0.5)
                    .blendMode(.saturation)
                Color.black.opacity(0.16)
                    .blendMode(.multiply)
                RadialVignetteView(edgeOpacity: 0.55, tint: .black)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct ScanlinePatternView: View {
    let lineColor: Color
    let spacing: CGFloat

    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            while y < size.height {
                let rect = CGRect(x: 0, y: y, width: size.width, height: 1)
                context.fill(Path(rect), with: .color(lineColor))
                y += spacing
            }
        }
        .allowsHitTesting(false)
    }
}

private struct RadialVignetteView: View {
    let edgeOpacity: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let maxDim = max(geo.size.width, geo.size.height)
            RadialGradient(
                gradient: Gradient(stops: [
                    .init(color: .clear, location: 0.48),
                    .init(color: tint.opacity(edgeOpacity * 0.45), location: 0.78),
                    .init(color: tint.opacity(edgeOpacity), location: 1.0)
                ]),
                center: .center,
                startRadius: maxDim * 0.18,
                endRadius: maxDim * 0.72
            )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 2. Live Actions Telemetry HUD Overlay (Non-Interactive)

struct LiveActionsHudOverlay: View {
    @ObservedObject var store: LiveActionsStore
    let trailingHudInset: CGFloat

    var body: some View {
        let accent = store.sensorMode.hudAccentColor

        GeometryReader { geo in
            let usableWidth = max(240, geo.size.width - trailingHudInset)
            let centerPoint = CGPoint(x: usableWidth / 2, y: geo.size.height / 2)

            ZStack {
                // Subtle Tactical Corner Brackets around unobstructed canvas
                Canvas { context, size in
                    let w = max(240, size.width - trailingHudInset)
                    let h = size.height
                    let insetX: CGFloat = 18
                    let topY: CGFloat = 96
                    let bottomY: CGFloat = max(topY + 60, h - 72)
                    let len: CGFloat = 18

                    var brackets = Path()
                    // Top-left
                    brackets.move(to: CGPoint(x: insetX, y: topY + len))
                    brackets.addLine(to: CGPoint(x: insetX, y: topY))
                    brackets.addLine(to: CGPoint(x: insetX + len, y: topY))
                    // Top-right
                    brackets.move(to: CGPoint(x: w - insetX - len, y: topY))
                    brackets.addLine(to: CGPoint(x: w - insetX, y: topY))
                    brackets.addLine(to: CGPoint(x: w - insetX, y: topY + len))
                    // Bottom-left
                    brackets.move(to: CGPoint(x: insetX, y: bottomY - len))
                    brackets.addLine(to: CGPoint(x: insetX, y: bottomY))
                    brackets.addLine(to: CGPoint(x: insetX + len, y: bottomY))
                    // Bottom-right
                    brackets.move(to: CGPoint(x: w - insetX - len, y: bottomY))
                    brackets.addLine(to: CGPoint(x: w - insetX, y: bottomY))
                    brackets.addLine(to: CGPoint(x: w - insetX, y: bottomY - len))

                    context.stroke(brackets, with: .color(accent.opacity(0.45)), lineWidth: 1.25)

                    // Center Crosshair Reticle
                    let cx = centerPoint.x
                    let cy = centerPoint.y
                    let gap: CGFloat = 10
                    let arm: CGFloat = 20

                    var cross = Path()
                    cross.move(to: CGPoint(x: cx - arm, y: cy))
                    cross.addLine(to: CGPoint(x: cx - gap, y: cy))
                    cross.move(to: CGPoint(x: cx + gap, y: cy))
                    cross.addLine(to: CGPoint(x: cx + arm, y: cy))
                    cross.move(to: CGPoint(x: cx, y: cy - arm))
                    cross.addLine(to: CGPoint(x: cx, y: cy - gap))
                    cross.move(to: CGPoint(x: cx, y: cy + gap))
                    cross.addLine(to: CGPoint(x: cx, y: cy + arm))

                    context.stroke(cross, with: .color(accent.opacity(0.50)), lineWidth: 1.0)

                    let ring = Path(ellipseIn: CGRect(x: cx - 3, y: cy - 3, width: 6, height: 6))
                    context.stroke(ring, with: .color(accent.opacity(0.60)), lineWidth: 1.0)
                }

                // Live Telemetry Readout Pill (top-left under control strip)
                VStack(alignment: .leading, spacing: 4) {
                    TimelineView(.periodic(from: .now, by: 1.0)) { context in
                        HStack(spacing: 10) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(store.isRefreshing ? Color.yellow : accent)
                                    .frame(width: 6, height: 6)
                                Text("LIVE ACTIONS // \(store.sensorMode.rawValue.uppercased())")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(accent)
                            }

                            Text(Self.zuluString(from: context.date))
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.88))

                            if usableWidth >= 520 {
                                Text("\(LiveActionsStore.formatDMS(store.cameraLat, isLat: true))  \(LiveActionsStore.formatDMS(store.cameraLon, isLat: false))")
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.75))

                                Text("ALT \(LiveActionsStore.formatAltitude(store.cameraAltitudeMeters))")
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(accent.opacity(0.92))

                                Text(String(format: "HDG %03.0f°", store.cameraHeading))
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.75))
                            }

                            Text("SIG \(store.visibleSignals.count)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(accent)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(accent.opacity(0.32), lineWidth: 1)
                        )
                    }

                    if let tracked = store.trackedSignal {
                        HStack(spacing: 6) {
                            Image(systemName: "scope")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.yellow)
                            Text("TRACK LOCK: \(tracked.title.uppercased())")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.yellow)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 5))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(Color.yellow.opacity(0.55), lineWidth: 1)
                        )
                    }

                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 98)
                .padding(.leading, 22)
                .padding(.trailing, trailingHudInset + 22)
            }
        }
        .allowsHitTesting(false)
    }

    private static func zuluString(from date: Date) -> String {
        let df = DateFormatter()
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "HH:mm:ss'Z'"
        return df.string(from: date)
    }
}

// MARK: - 3. Live Actions Tracking Controls Strip (Layers, Sensor Modes, Radar & Camera)

struct LiveActionsControlStrip: View {
    @ObservedObject var store: LiveActionsStore
    @ObservedObject var viewModel: GraphViewModel
    let onNorthUp: () -> Void
    let onToggleObliqueTilt: () -> Void

    var body: some View {
        let accent = store.sensorMode.hudAccentColor

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // 1. Live Keyless Signal Layer Toggles
                HStack(spacing: 3) {
                    ForEach(LiveActionSignalKind.allCases) { kind in
                        let isOn = store.enabledLayers.contains(kind)
                        let health = store.layerHealth[kind] ?? .idle
                        let count = store.count(for: kind)

                        Button {
                            store.toggleLayer(kind)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: kind.systemIcon)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(isOn ? kind.accentColor : .secondary)
                                Text(kind.rawValue)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                if health.isLoading {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .scaleEffect(0.6)
                                } else if isOn {
                                    Text("\(count)")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(kind.accentColor)
                                }
                            }
                            .foregroundStyle(isOn ? .white : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                isOn ? kind.accentColor.opacity(0.20) : Color.clear,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: true)
                        .delayedHoverName("Toggle Live \(kind.rawValue) Layer")
                    }

                    Divider()
                        .frame(height: 13)
                        .padding(.horizontal, 2)

                    Button {
                        Task { await store.refreshAllEnabledLayers() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(store.isRefreshing ? accent : .white.opacity(0.85))
                            .rotationEffect(.degrees(store.isRefreshing ? 360 : 0))
                            .animation(
                                store.isRefreshing
                                    ? .linear(duration: 0.9).repeatForever(autoreverses: false)
                                    : .default,
                                value: store.isRefreshing
                            )
                            .padding(.horizontal, 5)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Refresh All Live Global Feeds")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

                // 2. Sensor Optics Switcher (Optical / NVG / FLIR / CRT / Noir)
                HStack(spacing: 2) {
                    ForEach(LiveActionsSensorMode.allCases) { mode in
                        let isActive = store.sensorMode == mode
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                store.sensorMode = mode
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: mode.systemIcon)
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text(mode.rawValue)
                                    .font(.caption2.weight(isActive ? .bold : .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isActive ? Color.black : Color.white.opacity(0.75))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(
                                isActive ? mode.hudAccentColor : Color.clear,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: true)
                        .delayedHoverName("Sensor Mode: \(mode.rawValue)")
                    }
                }
                .padding(3)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(accent.opacity(0.28), lineWidth: 1))

                // 3. Camera, Proximity Radar & Telemetry HUD Controls
                HStack(spacing: 4) {
                    // Proximity Radar Ring Toggle + Radius Menu
                    Button {
                        withAnimation(.spring(duration: 0.22)) {
                            store.isProximityRadarEnabled.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "dot.scope")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(store.isProximityRadarEnabled ? "\(Int(store.proximityRadiusKm)) km" : "Radar")
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(store.isProximityRadarEnabled ? accent : .white.opacity(0.85))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(
                            store.isProximityRadarEnabled ? accent.opacity(0.22) : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: true)
                    .delayedHoverName("Toggle OSINT Proximity Radar Ring")

                    if store.isProximityRadarEnabled {
                        Menu {
                            Section("Proximity Radar Radius") {
                                ForEach(LiveActionsStore.radiusPresetsKm, id: \.self) { km in
                                    Button {
                                        store.proximityRadiusKm = km
                                    } label: {
                                        Label(
                                            "\(Int(km)) km",
                                            systemImage: store.proximityRadiusKm == km ? "checkmark.circle.fill" : "circle"
                                        )
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 3)
                                .padding(.vertical, 4)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    Divider()
                        .frame(height: 13)

                    // Oblique 3D Tilt Toggle
                    Button {
                        onToggleObliqueTilt()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "view.3d")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(store.isObliqueTilt ? "45°" : "Tilt")
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(store.isObliqueTilt ? accent : .white.opacity(0.85))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            store.isObliqueTilt ? accent.opacity(0.22) : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: true)
                    .delayedHoverName("Toggle 45° Oblique 3D Camera Tilt")

                    // North Up
                    Button {
                        onNorthUp()
                    } label: {
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Align Globe North-Up")

                    // HUD & Target Reticles Toggle
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            store.showTacticalHud.toggle()
                        }
                    } label: {
                        Text("HUD")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(store.showTacticalHud ? accent : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(
                                store.showTacticalHud ? accent.opacity(0.18) : Color.clear,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: true)
                    .delayedHoverName("Toggle Live Telemetry HUD")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            }
        }
    }
}

// MARK: - 4. Floating Selected Signal Telemetry & Graph Import Card

struct LiveActionTelemetryCard: View {
    let signal: LiveActionSignal
    @ObservedObject var store: LiveActionsStore
    @ObservedObject var viewModel: GraphViewModel
    let onPromoted: (String) -> Void

    var body: some View {
        let isTracked = store.trackedSignalId == signal.id
        let accent = signal.isAlert ? Color.red : signal.kind.accentColor

        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(alignment: .top, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(accent.opacity(0.22))
                        .frame(width: 28, height: 28)
                    Image(systemName: signal.kind.systemIcon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(signal.title)
                            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if signal.isAlert {
                            Text("ALERT")
                                .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.red, in: Capsule())
                        }
                    }
                    Text(signal.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 4)

                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.selectedSignalId = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Divider()

            // Core Live Telemetry Grid
            HStack(spacing: 10) {
                telemetryStat("COORDS", String(format: "%.3f, %.3f", signal.latitude, signal.longitude))
                if let alt = signal.altitudeMeters {
                    telemetryStat(alt < 0 ? "DEPTH" : "ALT", LiveActionsStore.formatAltitude(abs(alt)))
                }
                if let spd = signal.speedKnots {
                    telemetryStat("SPEED", "\(Int(spd)) kt")
                } else if let mag = signal.magnitude {
                    telemetryStat("MAG", String(format: "%.1f", mag))
                }
            }

            // Distance to Selected Investigation Node
            if let rel = store.distanceToSelectedNode(for: signal, in: viewModel) {
                HStack(spacing: 5) {
                    Image(systemName: "ruler.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.cyan)
                    Text(String(format: "%.1f km from %@", rel.km, rel.nodeLabel))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.cyan)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.cyan.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
            }

            // Key Metadata Tags
            if !signal.metadata.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(signal.metadata.prefix(4)) { entry in
                        HStack {
                            Text(entry.key)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(entry.value)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)
                        }
                    }
                }
            }

            // Action Row
            HStack(spacing: 6) {
                Button {
                    store.toggleTracking(signal, in: viewModel)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isTracked ? "scope" : "location.viewfinder")
                            .font(.system(size: 10, weight: .semibold))
                        Text(isTracked ? "Tracking" : "Track")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(isTracked ? .black : .white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(isTracked ? Color.yellow : Color.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    store.focusCamera(on: signal, closeUp: true, in: viewModel)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass.circle.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Focus")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    let created = store.promoteSignalToGraph(signal, in: viewModel)
                    onPromoted("Imported \"\(created.label)\" into Investigation Graph")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Add to Graph")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(accent, in: Capsule())
                }
                .buttonStyle(.plain)

                if let urlStr = signal.externalURL, let url = URL(string: urlStr) {
                    Spacer(minLength: 0)
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Open Source Feed in Browser")
                }
            }
        }
        .padding(12)
        .frame(width: 295)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(accent.opacity(0.45), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
    }

    private func telemetryStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
    }
}

// MARK: - 5. Proximity Radar Sweep Results Drawer

struct LiveActionsProximitySweepCard: View {
    @ObservedObject var store: LiveActionsStore
    @ObservedObject var viewModel: GraphViewModel

    var body: some View {
        let anchor = store.proximityAnchor(in: viewModel)
        let nearby = store.nearbySignals(in: viewModel)
        let accent = store.sensorMode.hudAccentColor

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "dot.scope")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent)
                Text("RADAR SWEEP • \(Int(store.proximityRadiusKm)) KM")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
                Spacer()
                Text("\(nearby.count) hits")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
            }

            Text("Anchored on \(anchor.label)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if nearby.isEmpty {
                Text("No live signals inside \(Int(store.proximityRadiusKm)) km radius.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(nearby.prefix(8), id: \.signal.id) { item in
                            Button {
                                store.selectedSignalId = item.signal.id
                                store.focusCamera(on: item.signal, closeUp: false, in: viewModel)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: item.signal.kind.systemIcon)
                                        .font(.system(size: 10))
                                        .foregroundStyle(item.signal.kind.accentColor)
                                        .frame(width: 14)
                                    Text(item.signal.title)
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(String(format: "%.0f km", item.distanceKm))
                                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(
                                    store.selectedSignalId == item.signal.id
                                        ? item.signal.kind.accentColor.opacity(0.24)
                                        : Color.white.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 150)
            }
        }
        .padding(10)
        .frame(width: 240)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(accent.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.38), radius: 10, y: 3)
    }
}
