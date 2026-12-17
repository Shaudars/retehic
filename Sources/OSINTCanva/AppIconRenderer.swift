import AppKit
import Foundation

enum AppIconRenderer {
    static func locateIconBundle() -> URL? {
        let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        // Prefer the source repo OSINTcanva.icon first so updates are picked up immediately
        let repoRootCandidate = execURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("OSINTcanva.icon")
        if FileManager.default.fileExists(atPath: repoRootCandidate.path) {
            return repoRootCandidate
        }

        let cwdCandidate = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("OSINTcanva.icon")
        if FileManager.default.fileExists(atPath: cwdCandidate.path) {
            return cwdCandidate
        }

        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("OSINTcanva.icon"),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }

        return nil
    }

    static func renderIcon(size: CGFloat = 1024) -> NSImage? {
        guard let iconBundle = locateIconBundle() else { return nil }
        let assetURL = iconBundle.appendingPathComponent("Assets/spider.png")
        guard let layerImage = NSImage(contentsOf: assetURL) else { return nil }

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size),
            pixelsHigh: Int(size),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep else { return nil }
        rep.size = NSSize(width: size, height: size)

        NSGraphicsContext.saveGraphicsState()
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext

        // macOS app icon squircle metrics (824pt inside 1024pt canvas)
        let pad = size * (100.0 / 1024.0)
        let bodyRect = NSRect(x: pad, y: pad, width: size - pad * 2, height: size - pad * 2)
        let cornerRadius = bodyRect.width * 0.225

        let squirclePath = NSBezierPath(roundedRect: bodyRect, xRadius: cornerRadius, yRadius: cornerRadius)

        // Outer icon shadow
        cg.saveGState()
        let outerShadow = NSShadow()
        outerShadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        outerShadow.shadowOffset = NSSize(width: 0, height: -size * 0.012)
        outerShadow.shadowBlurRadius = size * 0.030
        outerShadow.set()
        NSColor.black.setFill()
        squirclePath.fill()
        cg.restoreGState()

        // Clip to squircle and draw Dark Mode automatic gradient background
        cg.saveGState()
        squirclePath.addClip()

        let topDark = NSColor(srgbRed: 0.14, green: 0.17, blue: 0.22, alpha: 1.0)
        let midDark = NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 1.0)
        let bottomDark = NSColor(srgbRed: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)

        if let darkGradient = NSGradient(
            colors: [topDark, midDark, bottomDark],
            atLocations: [0.0, 0.52, 1.0],
            colorSpace: .sRGB
        ) {
            darkGradient.draw(in: bodyRect, angle: -90)
        }

        // Subtle dark-mode top glass sheen ("translucency": { "enabled": true, "value": 0.3 })
        let sheenRect = NSRect(
            x: bodyRect.minX,
            y: bodyRect.midY,
            width: bodyRect.width,
            height: bodyRect.height * 0.5
        )
        if let sheen = NSGradient(
            starting: NSColor.white.withAlphaComponent(0.08),
            ending: NSColor.white.withAlphaComponent(0.0)
        ) {
            sheen.draw(in: sheenRect, angle: -90)
        }

        // Draw "spider.png" layer with scale 1.7 and translation [0, -0.5]
        let symbolSize = bodyRect.width * 0.82
        let offsetY = -size * (0.5 / 1024.0)
        let symbolRect = NSRect(
            x: bodyRect.midX - symbolSize / 2,
            y: bodyRect.midY - symbolSize / 2 + offsetY,
            width: symbolSize,
            height: symbolSize
        )

        cg.saveGState()
        let layerShadow = NSShadow()
        layerShadow.shadowColor = NSColor.black.withAlphaComponent(0.65)
        layerShadow.shadowOffset = NSSize(width: 0, height: -size * 0.010)
        layerShadow.shadowBlurRadius = size * 0.026
        layerShadow.set()

        layerImage.draw(
            in: symbolRect,
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0
        )
        cg.restoreGState()

        // Dark-mode specular rim border
        NSColor.white.withAlphaComponent(0.16).setStroke()
        squirclePath.lineWidth = max(1, size * 0.004)
        squirclePath.stroke()

        cg.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        let finalImage = NSImage(size: NSSize(width: size, height: size))
        finalImage.addRepresentation(rep)
        return finalImage
    }

    static func writeIconset(to iconsetDir: URL) throws {
        try? FileManager.default.removeItem(at: iconsetDir)
        try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

        let specs: [(name: String, pixels: Int)] = [
            ("icon_16x16.png", 16),
            ("icon_16x16@2x.png", 32),
            ("icon_32x32.png", 32),
            ("icon_32x32@2x.png", 64),
            ("icon_128x128.png", 128),
            ("icon_128x128@2x.png", 256),
            ("icon_256x256.png", 256),
            ("icon_256x256@2x.png", 512),
            ("icon_512x512.png", 512),
            ("icon_512x512@2x.png", 1024)
        ]

        for spec in specs {
            guard let img = renderIcon(size: CGFloat(spec.pixels)),
                  let tiff = img.tiffRepresentation,
                  let bmp = NSBitmapImageRep(data: tiff),
                  let png = bmp.representation(using: .png, properties: [:]) else {
                continue
            }
            let outURL = iconsetDir.appendingPathComponent(spec.name)
            try png.write(to: outURL)
        }
    }
}
