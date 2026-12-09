// Paneless – the colour of an app's icon, used to tell the apps apart in the grouped Alt-Tab layouts.
// https://github.com/0xUP3K0/paneless · MIT License

import Cocoa
import SwiftUI

@MainActor
enum AppTint {
    /// Per app (by name); nil is cached too (grey icons).
    private static var cache: [String: NSColor?] = [:]

    /// The icon's dominant colour (its most common saturated hue), evened out to a calm tone that reads on
    /// light and dark panels. nil for grey or black-and-white icons (Terminal, System Settings), which keep
    /// the neutral frame.
    static func color(for icon: NSImage, key: String) -> NSColor? {
        if let cached = cache[key] { return cached }
        let color = dominantColor(of: icon)
        cache[key] = color
        return color
    }

    private static func dominantColor(of icon: NSImage) -> NSColor? {
        let side = 32
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        // Saturated pixels vote for one of 12 hue buckets; the winning bucket's average colour is the tint
        // (averaging all hues would turn multi-coloured icons like Chrome's into brown).
        let buckets = 12
        var weight = [CGFloat](repeating: 0, count: buckets)
        var red = weight, green = weight, blue = weight
        var opaque: CGFloat = 0, colourful: CGFloat = 0
        for y in 0..<side {
            for x in 0..<side {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let alpha = c.alphaComponent
                guard alpha > 0.4 else { continue }
                opaque += 1
                let saturation = c.saturationComponent, brightness = c.brightnessComponent
                guard saturation > 0.3, brightness > 0.3 else { continue }
                colourful += 1
                let k = min(buckets - 1, Int(c.hueComponent * CGFloat(buckets)))
                let w = saturation * brightness * alpha
                weight[k] += w
                red[k] += c.redComponent * w
                green[k] += c.greenComponent * w
                blue[k] += c.blueComponent * w
            }
        }
        // Mostly grey icons keep the neutral frame.
        guard opaque > 0, colourful / opaque > 0.12,
              let k = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[k] > 0 else { return nil }
        let mean = NSColor(deviceRed: red[k] / weight[k], green: green[k] / weight[k], blue: blue[k] / weight[k],
                           alpha: 1)
        return NSColor(deviceHue: mean.hueComponent, saturation: min(max(mean.saturationComponent, 0.45), 0.8),
                       brightness: 0.85, alpha: 1)
    }
}

extension View {
    /// The frame of an app's group (App groups) or row (App rows): a light tint of the app's icon colour,
    /// or the neutral frame for grey icons. The app with the selection gets a stronger tint and border.
    func appFrame(tint: NSColor?, isActive: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: SwitcherGeometry.cornerRadius, style: .continuous)
        let color = tint.map { Color(nsColor: $0) }
        let fill = color.map { $0.opacity(isActive ? 0.24 : 0.14) } ?? Color.primary.opacity(isActive ? 0.06 : 0.04)
        let border = color.map { $0.opacity(isActive ? 0.9 : 0.4) } ?? Color.primary.opacity(isActive ? 0.35 : 0.14)
        return self
            .background(shape.fill(fill))
            .overlay(shape.stroke(border, lineWidth: isActive ? 1.5 : 1))
    }
}
