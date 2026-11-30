import AppKit

/// The app icon, drawn in code so the menu bar and Finder always match.
enum Icon {
    /// `margin` is the empty edge as a share of the size. Finder icons need one, the menu bar does not.
    static func image(_ side: CGFloat, margin: CGFloat = 0) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            let shift = NSAffineTransform()
            shift.translateX(by: side * margin, yBy: side * margin)
            shift.scale(by: side * (1 - 2 * margin) / 84)
            shift.concat()
            func shape(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
            }
            let green = NSColor(srgbRed: 0.29, green: 0.87, blue: 0.50, alpha: 1)
            let cyan = NSColor(srgbRed: 0.13, green: 0.83, blue: 0.93, alpha: 1)
            NSGradient(starting: green, ending: cyan)?.draw(in: shape(0, 0, 84, 84, 22), angle: 45)
            NSColor(srgbRed: 0.03, green: 0.04, blue: 0.10, alpha: 1).setFill()
            shape(16, 25, 52, 34, 9).fill()
            green.setFill()
            shape(25, 45, 21, 5, 2.5).fill()
            cyan.setFill()
            shape(53.4, 43.9, 7.2, 7.2, 3.6).fill()
            return true
        }
        image.accessibilityDescription = "CacheBar"
        return image
    }

    /// Writes the sizes that `iconutil` turns into an icns file.
    static func writeIconset(to dir: String) throws {
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = points * scale
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0),
                      let context = NSGraphicsContext(bitmapImageRep: rep) else { throw CocoaError(.fileWriteUnknown) }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                image(CGFloat(pixels), margin: 0.1).draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
                NSGraphicsContext.restoreGraphicsState()
                guard let png = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                try png.write(to: URL(fileURLWithPath: "\(dir)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}
