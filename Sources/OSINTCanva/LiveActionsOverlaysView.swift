import SwiftUI
import AppKit
import AVKit
import AVFoundation

// MARK: - 1. Live Actions Telemetry HUD Overlay (Lightweight Vector-Only, Non-Interactive)

struct LiveActionsHudOverlay: View {
    @ObservedObject var store: LiveActionsStore
    @ObservedObject private var telemetry: LiveCameraTelemetry
    let trailingHudInset: CGFloat

    init(store: LiveActionsStore, trailingHudInset: CGFloat) {
        self.store = store
        self.telemetry = store.telemetry
        self.trailingHudInset = trailingHudInset
    }

    var body: some View {
        let accent = LiveActionsStore.hudAccentColor

        GeometryReader { geo in
            let usableWidth = max(240, geo.size.width - trailingHudInset)
            let centerPoint = CGPoint(x: usableWidth / 2, y: geo.size.height / 2)

            ZStack {
                // Lightweight vector corner brackets & center reticle (zero blend modes, 60fps safe)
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

                    context.stroke(cross, with: .color(accent.opacity(0.48)), lineWidth: 1.0)

                    let ring = Path(ellipseIn: CGRect(x: cx - 3, y: cy - 3, width: 6, height: 6))
                    context.stroke(ring, with: .color(accent.opacity(0.58)), lineWidth: 1.0)
                }

                // Live Telemetry Readout Pill (top-left under control strip)
                VStack(alignment: .leading, spacing: 4) {
                    TimelineView(.periodic(from: .now, by: 1.0)) { context in
                        HStack(spacing: 10) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(store.isRefreshing ? Color.yellow : accent)
                                    .frame(width: 6, height: 6)
                                Text("LIVE ACTIONS")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(accent)
                            }

                            Text(Self.zuluString(from: context.date))
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.88))

                            if usableWidth >= 520 {
                                let snap = telemetry.current
                                Text("\(LiveActionsStore.formatDMS(snap.lat, isLat: true))  \(LiveActionsStore.formatDMS(snap.lon, isLat: false))")
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.75))

                                Text("ALT \(LiveActionsStore.formatAltitude(snap.altitudeMeters))")
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(accent.opacity(0.92))

                                Text(String(format: "HDG %03.0f°", snap.heading))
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

    fileprivate static func zuluString(from date: Date) -> String {
        let totalSeconds = Int(floor(date.timeIntervalSince1970))
        let daySec = ((totalSeconds % 86400) + 86400) % 86400
        let h = daySec / 3600
        let m = (daySec % 3600) / 60
        let s = daySec % 60
        return String(format: "%02d:%02d:%02dZ", h, m, s)
    }
}

// MARK: - 2. Live Actions Tracking Controls Strip (Layers, Public Cam Hubs, Radar & Camera)

struct LiveActionsControlStrip: View {
    @ObservedObject var store: LiveActionsStore
    @ObservedObject var viewModel: GraphViewModel
    let onNorthUp: () -> Void
    let onToggleObliqueTilt: () -> Void

    var body: some View {
        let accent = LiveActionsStore.hudAccentColor
        let camAccent = LiveActionSignalKind.camera.accentColor

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // 1. Live Keyless Signal Layer Toggles (Cameras, Flights, Satellites, Quakes, Events)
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
                        Task { await store.refreshAllEnabledLayers(forceReloadCameras: true) }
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

                // 2. Public Camera Hubs Quick-Jump Menu
                Menu {
                    Section("Jump to Public Live Camera Hubs") {
                        ForEach(PublicCameraHub.presets) { hub in
                            Button {
                                store.jumpToCameraHub(hub, in: viewModel)
                            } label: {
                                Label("\(hub.name) — \(hub.subtitle)", systemImage: "video.circle.fill")
                            }
                        }
                    }
                    if store.totalCachedCameraCount > 0 {
                        Divider()
                        Text("\(store.totalCachedCameraCount) active public cameras indexed globally")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "video.badge.waveform.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(camAccent)
                        Text("Cam Hubs")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(camAccent)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(camAccent.opacity(0.38), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .delayedHoverName("Jump to Live Public Camera Hubs (London, Finland, SF, Austin, Singapore)")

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

// MARK: - 3. Looping Native AVPlayerView for Live Public Video Clips (e.g. TfL JamCam MP4)

struct LoopingVideoPlayerView: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var currentURL: URL?
        var looper: AVPlayerLooper?
        var queuePlayer: AVQueuePlayer?

        func load(url: URL, into view: AVPlayerView) {
            guard currentURL != url else { return }
            tearDown()
            currentURL = url
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer(playerItem: item)
            player.isMuted = true
            player.actionAtItemEnd = .none
            let looper = AVPlayerLooper(player: player, templateItem: item)
            self.queuePlayer = player
            self.looper = looper
            view.player = player
            player.play()
        }

        func tearDown() {
            queuePlayer?.pause()
            looper?.disableLooping()
            looper = nil
            queuePlayer = nil
            currentURL = nil
        }

        deinit {
            tearDown()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.videoGravity = .resizeAspectFill
        view.showsFullScreenToggleButton = false
        context.coordinator.load(url: url, into: view)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        context.coordinator.load(url: url, into: nsView)
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        nsView.player = nil
        coordinator.tearDown()
    }
}

// MARK: - 4. Live Public Camera Viewer Card (Compact + Expandable Cinema Mode)

struct LivePublicCameraViewerCard: View {
    let signal: LiveActionSignal
    @ObservedObject var store: LiveActionsStore
    @ObservedObject var viewModel: GraphViewModel
    let isExpanded: Bool
    let onPromoted: (String) -> Void

    @State private var frameImage: NSImage? = nil
    @State private var frameData: Data? = nil
    @State private var isLoadingFrame: Bool = false
    @State private var frameError: String? = nil
    @State private var lastFrameDate: Date? = nil
    @State private var autoRefreshEnabled: Bool = true
    @State private var playVideoClip: Bool = false
    @State private var refreshNonce: Int = 0

    var body: some View {
        let accent = LiveActionSignalKind.camera.accentColor
        let hasVideo = (signal.videoURL?.isEmpty == false)
        let cardWidth: CGFloat = isExpanded ? 660 : 352
        let mediaHeight: CGFloat = isExpanded ? 370 : 196

        VStack(alignment: .leading, spacing: 8) {
            // Top Header
            HStack(alignment: .center, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(accent.opacity(0.22))
                        .frame(width: 28, height: 28)
                    Image(systemName: "video.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text(signal.title)
                            .font(.system(size: isExpanded ? 13.5 : 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        HStack(spacing: 3) {
                            Circle()
                                .fill(frameError == nil ? Color.red : Color.orange)
                                .frame(width: 5.5, height: 5.5)
                            Text(playVideoClip && hasVideo ? "CLIP" : "LIVE")
                                .font(.system(size: 8, weight: .heavy, design: .monospaced))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.black.opacity(0.65), in: Capsule())
                        .overlay(Capsule().strokeBorder(accent.opacity(0.55), lineWidth: 0.8))
                    }
                    Text("\(signal.sourceName) • \(signal.subtitle)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                // Cycle Prev / Next Nearby Camera
                HStack(spacing: 2) {
                    Button {
                        store.selectAdjacentCamera(offset: -1, in: viewModel)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Previous Public Camera")

                    Button {
                        store.selectAdjacentCamera(offset: 1, in: viewModel)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Next Public Camera")
                }

                // Expand / Collapse Cinema View
                Button {
                    withAnimation(.spring(duration: 0.24)) {
                        store.isCameraViewerExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(accent)
                        .frame(width: 24, height: 24)
                        .background(accent.opacity(0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .delayedHoverName(isExpanded ? "Minimize Camera Viewer" : "Expand Camera Viewer")

                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.isCameraViewerExpanded = false
                        store.selectedSignalId = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            // Live Media Viewport (Snapshot JPEG or Live MP4 Video Clip)
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color.black.opacity(0.85))

                if playVideoClip, let vidStr = signal.videoURL, let vidURL = URL(string: vidStr) {
                    LoopingVideoPlayerView(url: vidURL)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                } else if let nsImg = frameImage {
                    Image(nsImage: nsImg)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: mediaHeight)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                } else if isLoadingFrame {
                    VStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Connecting to public camera feed…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if let err = frameError {
                    VStack(spacing: 6) {
                        Image(systemName: "video.slash.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                        Button("Retry Feed") {
                            refreshNonce &+= 1
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accent.opacity(0.8))
                        .controlSize(.mini)
                    }
                }

                // Subtle Camera HUD Overlay (timestamp + coordinates)
                VStack {
                    HStack {
                        if let lastDate = lastFrameDate, !playVideoClip {
                            Text("FRAME \(Self.utcTime(lastDate))")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 4))
                        }
                        Spacer()
                        Text(String(format: "%.4f, %.4f", signal.latitude, signal.longitude))
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 4))
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        if hasVideo {
                            Button {
                                playVideoClip.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: playVideoClip ? "camera.fill" : "play.circle.fill")
                                        .font(.system(size: 10, weight: .bold))
                                    Text(playVideoClip ? "Snapshot" : "Play Video Clip")
                                        .font(.system(size: 9.5, weight: .bold))
                                }
                                .foregroundStyle(.black)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(accent, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if !playVideoClip {
                            Button {
                                autoRefreshEnabled.toggle()
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: autoRefreshEnabled ? "timer" : "pause.circle")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(autoRefreshEnabled ? "Auto 10s" : "Paused")
                                        .font(.system(size: 9.5, weight: .semibold))
                                }
                                .foregroundStyle(autoRefreshEnabled ? accent : .white.opacity(0.75))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(Color.black.opacity(0.70), in: Capsule())
                            }
                            .buttonStyle(.plain)

                            Button {
                                refreshNonce &+= 1
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(Color.black.opacity(0.70), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .delayedHoverName("Refresh Camera Frame Now")
                        }

                        Spacer()

                        if isLoadingFrame && frameImage != nil && !playVideoClip {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.7)
                                .padding(4)
                                .background(Color.black.opacity(0.65), in: Circle())
                        }
                    }
                }
                .padding(7)
            }
            .frame(height: mediaHeight)
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(accent.opacity(0.35), lineWidth: 1)
            )

            // Distance to Selected Investigation Node (if any)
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

            // Action Row: Street Level Focus, Save Live Snapshot to Graph, Open in Browser
            HStack(spacing: 6) {
                Button {
                    store.focusCamera(on: signal, closeUp: true, in: viewModel)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "location.magnifyingglass")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Street View")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    let created = store.promoteSignalToGraph(
                        signal,
                        in: viewModel,
                        capturedImageData: frameData
                    )
                    let suffix = frameData != nil ? " (with live snapshot)" : ""
                    onPromoted("Saved \"\(created.label)\" to Graph\(suffix)")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: frameData != nil ? "camera.badge.plus" : "plus.circle.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(frameData != nil ? "Save Snapshot to Graph" : "Add to Graph")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(accent, in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                if let urlStr = signal.externalURL, let url = URL(string: urlStr) {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 11))
                            if isExpanded {
                                Text("Open Raw Feed")
                                    .font(.caption2.weight(.medium))
                            }
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Open Public Camera Feed in Browser")
                }
            }
        }
        .padding(12)
        .frame(width: cardWidth)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13))
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(accent.opacity(0.50), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.52), radius: 16, y: 6)
        .task(id: "\(signal.id)-\(refreshNonce)-\(autoRefreshEnabled)-\(playVideoClip)") {
            await loadSnapshotLoop()
        }
        .onChange(of: signal.id) { _, _ in
            frameImage = nil
            frameData = nil
            frameError = nil
            lastFrameDate = nil
            playVideoClip = false
        }
    }

    @MainActor
    private func loadSnapshotLoop() async {
        guard !playVideoClip else { return }
        while !Task.isCancelled {
            await fetchLatestFrame()
            guard autoRefreshEnabled else { break }
            try? await Task.sleep(nanoseconds: 10_000_000_000)
        }
    }

    @MainActor
    private func fetchLatestFrame() async {
        guard let rawURL = signal.imageURL, !rawURL.isEmpty else {
            frameError = "No snapshot URL provided by feed."
            return
        }
        let cacheBustSep = rawURL.contains("?") ? "&" : "?"
        let busted = "\(rawURL)\(cacheBustSep)t=\(Int(Date().timeIntervalSince1970))"
        guard let url = URL(string: busted) ?? URL(string: rawURL) else {
            frameError = "Invalid camera image URL."
            return
        }

        isLoadingFrame = true
        defer { isLoadingFrame = false }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("retehic-osint/1.0", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await store.session.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                if frameImage == nil {
                    frameError = "Camera feed temporarily offline."
                }
                return
            }
            let cgImg = await Self.decodeFrameCGImageOffMain(data)
            guard let img = cgImg.map({ NSImage(cgImage: $0, size: NSSize(width: CGFloat($0.width), height: CGFloat($0.height))) }) ?? NSImage(data: data) else {
                if frameImage == nil {
                    frameError = "Camera feed temporarily offline."
                }
                return
            }
            frameImage = img
            frameData = data
            frameError = nil
            lastFrameDate = Date()
        } catch {
            if !Task.isCancelled && frameImage == nil {
                frameError = "Unable to reach camera feed."
            }
        }
    }

    nonisolated private static func decodeFrameCGImageOffMain(_ data: Data) async -> CGImage? {
        NodeImageCache.decodeCGImage(from: data, maxPixelSize: 1280)
    }

    private static func utcTime(_ date: Date) -> String {
        LiveActionsHudOverlay.zuluString(from: date)
    }
}

// MARK: - 5. Floating Selected Signal Telemetry & Graph Import Card (Flights / Satellites / Quakes / Events)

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

// MARK: - 6. Proximity Radar Sweep Results Drawer

struct LiveActionsProximitySweepCard: View {
    @ObservedObject var store: LiveActionsStore
    @ObservedObject var viewModel: GraphViewModel
    @ObservedObject private var telemetry: LiveCameraTelemetry

    init(store: LiveActionsStore, viewModel: GraphViewModel) {
        self.store = store
        self.viewModel = viewModel
        self.telemetry = store.telemetry
    }

    var body: some View {
        let camSnap = telemetry.current
        let anchor: (label: String, lat: Double, lon: Double) = viewModel.selectedNode == nil
            ? ("Camera Center", camSnap.lat, camSnap.lon)
            : store.proximityAnchor(in: viewModel)
        let nearby = store.nearbySignals(in: viewModel)
        let accent = LiveActionsStore.hudAccentColor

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
                        ForEach(nearby.prefix(10), id: \.signal.id) { item in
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
