import SwiftUI
import AppKit

@MainActor
final class HoverTooltipController {
    static let shared = HoverTooltipController()

    private var panel: NSPanel?
    private var hostingView: NSHostingView<TooltipPillView>?
    private var hoverTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var activeName: String?
    private var activeScreenRect: NSRect?
    fileprivate weak var activeAnchorView: HoverTrackingAnchor.TrackingNSView?

    private init() {}

    fileprivate func beginHover(
        name: String,
        anchorView: HoverTrackingAnchor.TrackingNSView? = nil,
        screenRect: NSRect? = nil
    ) {
        hideTask?.cancel()
        hideTask = nil

        if let anchorView {
            activeAnchorView = anchorView
        }
        if let screenRect, screenRect.width > 1, screenRect.height > 1 {
            activeScreenRect = screenRect.insetBy(dx: -4, dy: -4)
        }

        // Already hovering this exact button: keep timer or visible tooltip alive
        if activeName == name {
            return
        }

        activeName = name
        if anchorView == nil && screenRect == nil {
            activeAnchorView = nil
            activeScreenRect = nil
        }
        hoverTask?.cancel()
        hidePanelImmediately()

        hoverTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, self.activeName == name else { return }
            if let liveRect = self.activeAnchorView?.currentScreenRect, liveRect.width > 1, liveRect.height > 1 {
                self.activeScreenRect = liveRect.insetBy(dx: -4, dy: -4)
            }
            self.showPanel(with: name)
        }
    }

    func endHover(name: String) {
        guard activeName == name else { return }
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled, self.activeName == name else { return }

            let resolvedRect = self.activeAnchorView?.currentScreenRect.map { $0.insetBy(dx: -4, dy: -4) } ?? self.activeScreenRect
            if let rect = resolvedRect, rect.contains(NSEvent.mouseLocation) {
                return
            }

            self.activeName = nil
            self.activeAnchorView = nil
            self.activeScreenRect = nil
            self.hoverTask?.cancel()
            self.hoverTask = nil
            self.hidePanelImmediately()
        }
    }

    private func showPanel(with text: String) {
        let pillView = TooltipPillView(text: text)

        if panel == nil {
            let newPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 160, height: 32),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = true
            newPanel.level = .statusBar
            newPanel.ignoresMouseEvents = true
            newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

            let host = NSHostingView(rootView: pillView)
            newPanel.contentView = host
            self.panel = newPanel
            self.hostingView = host
        } else {
            hostingView?.rootView = pillView
        }

        guard let panel, let hostingView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let mouseLoc = NSEvent.mouseLocation

        var originX: CGFloat
        var originY: CGFloat

        if let buttonRect = activeScreenRect, buttonRect.width > 1 {
            originX = buttonRect.midX - fittingSize.width / 2
            originY = buttonRect.minY - fittingSize.height - 6
        } else {
            originX = mouseLoc.x - fittingSize.width / 2
            originY = mouseLoc.y - fittingSize.height - 18
        }

        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            originX = min(max(originX, visible.minX + 8), visible.maxX - fittingSize.width - 8)
            if originY < visible.minY + 8 {
                if let buttonRect = activeScreenRect, buttonRect.width > 1 {
                    originY = buttonRect.maxY + 6
                } else {
                    originY = mouseLoc.y + 20
                }
            }
        }

        panel.setFrame(NSRect(origin: CGPoint(x: originX, y: originY), size: fittingSize), display: true)
        panel.orderFrontRegardless()
    }

    private func hidePanelImmediately() {
        panel?.orderOut(nil)
    }
}

private struct TooltipPillView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(Color(red: 0.10, green: 0.12, blue: 0.16).opacity(0.96))
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
            )
            .padding(2)
    }
}

fileprivate struct HoverTrackingAnchor: NSViewRepresentable {
    let name: String

    func makeNSView(context: Context) -> TrackingNSView {
        let view = TrackingNSView()
        view.buttonName = name
        return view
    }

    func updateNSView(_ nsView: TrackingNSView, context: Context) {
        nsView.buttonName = name
    }

    final class TrackingNSView: NSView {
        var buttonName: String = ""
        private var trackingArea: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingArea {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
        }

        var currentScreenRect: NSRect? {
            guard let window, bounds.width > 1, bounds.height > 1 else { return nil }
            let rectInWindow = convert(bounds, to: nil)
            return window.convertToScreen(rectInWindow)
        }

        override func mouseEntered(with event: NSEvent) {
            super.mouseEntered(with: event)
            HoverTooltipController.shared.beginHover(name: buttonName, anchorView: self)
        }

        override func mouseExited(with event: NSEvent) {
            super.mouseExited(with: event)
            HoverTooltipController.shared.endHover(name: buttonName)
        }
    }
}

/// Modifier that displays a persistent button name badge after hovering continuously for over 3 seconds.
/// Does not mutate any SwiftUI `@State` or view dimensions, so the label never flashes or resets hover.
struct DelayedHoverNameModifier: ViewModifier {
    let name: String

    func body(content: Content) -> some View {
        content
            .background(HoverTrackingAnchor(name: name))
            .onHover { hovering in
                if hovering {
                    HoverTooltipController.shared.beginHover(name: name)
                } else {
                    HoverTooltipController.shared.endHover(name: name)
                }
            }
    }
}

/// Fixed-size icon label for buttons that shows the button's name after 3 seconds of hover
/// and keeps it visible until the cursor moves away.
struct DelayedInlineHoverLabel: View {
    let title: String
    let systemImage: String
    var tintColor: Color? = nil

    var body: some View {
        Image(systemName: systemImage)
            .foregroundStyle(tintColor ?? .primary)
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .delayedHoverName(title)
    }
}

extension View {
    /// Shows a button name badge after hovering continuously for over 3 seconds
    /// and keeps it visible until the user moves the cursor off the button.
    func delayedHoverName(_ name: String, alignment: Alignment = .top) -> some View {
        modifier(DelayedHoverNameModifier(name: name))
    }
}
