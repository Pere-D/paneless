// Paneless – Debug render harness: `Paneless --render-switcher <output dir>` draws the Alt-Tab switcher
// with sample windows in every layout and size into PNG files (plus manifest.json), then quits.
// Nothing else starts: no event taps, status item, permission prompts or settings window.
// https://github.com/0xUP3K0/paneless · MIT License

import Cocoa
import QuartzCore
import SwiftUI

@MainActor
enum SwitcherRenderHarness {
    // MARK: Manifest

    struct Size2: Codable {
        var width: Double
        var height: Double
        init(_ s: CGSize) {
            width = Double(s.width)
            height = Double(s.height)
        }
    }

    struct ScreenEntry: Codable {
        var name: String
        var visible: Size2
        var panelLimit: Size2
        var contentLimit: Size2
    }

    struct Entry: Codable {
        var file: String
        var dataset: String
        var layout: String
        var preview: Int
        var icon: Int
        var appearance: String
        var screen: String
        /// Panel size in points, as the real panel would get it (fitting size, clamped to the screen limit).
        var renderedSize: Size2
        var pixelSize: Size2
        /// What the hosting view asked for, and what SwitcherGeometry computed (they should be equal).
        var fittingSize: Size2
        var predictedSize: Size2
        var panelLimit: Size2
        var contentLimit: Size2
        var requestedTileWidth: Double
        var tileWidth: Double
        /// The content wanted more width / height than the limit at the requested preview size.
        var overflowW: Bool
        var overflowH: Bool
        /// Previews were made smaller to fit.
        var shrunk: Bool
        /// Part of the content scrolls (vertically, or the tab bar sideways).
        var scrolled: Bool
        /// The panel had to be clamped to the screen limit (content cut off – should never happen).
        var clipped: Bool
        /// The laid-out size differs from the computed one by more than 1 pt.
        var sizeMismatch: Bool
        var renderer: String
    }

    struct PreviewEntry: Codable {
        var file: String
        var layout: String
        var appearance: String
        var renderedSize: Size2
        var panelSize: Size2
        var renderer: String
    }

    struct Manifest: Codable {
        var generated: String
        var seconds: Double
        var screens: [ScreenEntry]
        var renders: [Entry]
        var settingsPreviews: [PreviewEntry]
        var problems: [String]
    }

    private enum Look: String, CaseIterable {
        case light, dark

        /// Opaque stand-in for what is behind the panel (the HUD material can't be captured).
        var backdrop: NSColor {
            self == .dark
                ? NSColor(srgbRed: 0x1E / 255.0, green: 0x1E / 255.0, blue: 0x22 / 255.0, alpha: 1)
                : NSColor(srgbRed: 0xE8 / 255.0, green: 0xE8 / 255.0, blue: 0xEC / 255.0, alpha: 1)
        }
    }

    private struct Screen {
        let name: String
        let visible: CGSize
    }

    private enum Renderer: String {
        case cacheDisplay, orderedFront, imageRenderer
    }

    /// The first capture method that produced an image is tried first from then on.
    private static var preferred: Renderer = .cacheDisplay

    // MARK: Running

    /// Renders everything into `outputPath`; returns the process exit status.
    static func run(outputPath: String) -> Int32 {
        let started = Date()
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited) // no Dock icon, no menu bar
        app.finishLaunching()

        let dir = URL(fileURLWithPath: (outputPath as NSString).expandingTildeInPath, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("Cannot create \(dir.path): \(error.localizedDescription)\n".utf8))
            return 1
        }

        let main = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 875)
        let screens = [Screen(name: "main", visible: main), Screen(name: "small", visible: CGSize(width: 1280, height: 775))]
        let datasets: [AltTabMockData.Dataset] = [.typical, .manyApps, .bigApp, .longTitles, .single, .twoWindows]
        var renders: [Entry] = []
        var problems: [String] = []

        for dataset in datasets {
            // The full matrix for the typical case, the extremes for the others.
            let full = dataset == .typical
            let previews: [CGFloat] = full ? [140, 220, 300, 440] : [140, 440]
            let icons: [CGFloat] = full ? [16, 28, 64] : [28]
            let looks: [Look] = full ? [.light, .dark] : [.dark]
            for layout in AppSettings.AltTabLayout.allCases {
                for preview in previews {
                    for icon in icons {
                        for look in looks {
                            for screen in screens {
                                let (entry, notes) = autoreleasepool {
                                    renderSwitcher(dataset, layout: layout, preview: preview, icon: icon,
                                                   look: look, screen: screen, into: dir)
                                }
                                renders.append(entry)
                                problems.append(contentsOf: notes)
                                if renders.count % 50 == 0 { print("… \(renders.count) rendered") }
                            }
                        }
                    }
                }
            }
        }

        var previewEntries: [PreviewEntry] = []
        for layout in AppSettings.AltTabLayout.allCases {
            for look in Look.allCases {
                let (entry, notes) = autoreleasepool { renderSettingsPreview(layout, look: look, screen: main, into: dir) }
                previewEntries.append(entry)
                problems.append(contentsOf: notes)
            }
        }

        let seconds = Date().timeIntervalSince(started)
        let manifest = Manifest(
            generated: ISO8601DateFormatter().string(from: Date()),
            seconds: (seconds * 10).rounded() / 10,
            screens: screens.map { s in
                let limits = SwitcherLimits(visibleSize: s.visible)
                return ScreenEntry(name: s.name, visible: Size2(s.visible), panelLimit: Size2(limits.panel),
                                   contentLimit: Size2(limits.content))
            },
            renders: renders, settingsPreviews: previewEntries, problems: problems)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(manifest).write(to: dir.appendingPathComponent("manifest.json"))
        } catch {
            FileHandle.standardError.write(Data("Cannot write manifest.json: \(error.localizedDescription)\n".utf8))
            return 1
        }

        print("Rendered \(renders.count) switcher images and \(previewEntries.count) settings previews in "
              + "\(manifest.seconds) s (capture: \(preferred.rawValue)) → \(dir.path)")
        if problems.isEmpty {
            print("No problems found.")
        } else {
            print("\(problems.count) problem(s):")
            problems.forEach { print("  " + $0) }
        }
        return 0
    }

    private static func renderSwitcher(_ dataset: AltTabMockData.Dataset, layout: AppSettings.AltTabLayout,
                                       preview: CGFloat, icon: CGFloat, look: Look, screen: Screen,
                                       into dir: URL) -> (Entry, [String]) {
        // Same steps as the real switcher: sample windows, grouping, selection, sizing for the screen …
        let model = AltTabMockData.model(dataset, layout: layout, tileWidth: preview, iconSize: icon,
                                         visibleSize: screen.visible)
        let limits = SwitcherLimits(visibleSize: screen.visible)
        let g = model.geometry
        let pad = 2 * SwitcherLimits.panelPadding
        let predicted = CGSize(width: g.size.width + pad, height: g.size.height + pad)
        let file = "\(dataset.rawValue)_\(layout.rawValue)_p\(Int(preview))_i\(Int(icon))_\(look.rawValue)_\(screen.name).png"

        // … and the real view, sized like the panel (fitting size, clamped to the screen limit).
        let shot = snapshot(SwitcherView(model: model, chrome: .transparent, reportsHitFrames: false), look: look) {
            limits.clampPanel($0)
        }
        var notes: [String] = []
        write(shot.png, to: dir.appendingPathComponent(file), notes: &notes)
        let clipped = shot.fitting.width > limits.panel.width + 0.5 || shot.fitting.height > limits.panel.height + 0.5
        let mismatch = abs(shot.fitting.width - predicted.width) > 1 || abs(shot.fitting.height - predicted.height) > 1
        if clipped { notes.append("\(file): clipped – content \(text(shot.fitting)) > panel limit \(text(limits.panel))") }
        if mismatch { notes.append("\(file): size mismatch – laid out \(text(shot.fitting)), computed \(text(predicted))") }

        let entry = Entry(
            file: file, dataset: dataset.rawValue, layout: layout.rawValue, preview: Int(preview), icon: Int(icon),
            appearance: look.rawValue, screen: screen.name,
            renderedSize: Size2(shot.size), pixelSize: Size2(shot.pixels),
            fittingSize: Size2(shot.fitting), predictedSize: Size2(predicted),
            panelLimit: Size2(limits.panel), contentLimit: Size2(limits.content),
            requestedTileWidth: Double(g.requestedTileWidth), tileWidth: Double(g.tileWidth),
            overflowW: g.wantedSize.width > g.limit.width + 0.5 || g.tabBarScrolls,
            overflowH: g.wantedSize.height > g.limit.height + 0.5,
            shrunk: g.shrunk, scrolled: g.scrolls || g.tabBarScrolls,
            clipped: clipped, sizeMismatch: mismatch, renderer: shot.renderer)
        return (entry, notes)
    }

    private static func renderSettingsPreview(_ layout: AppSettings.AltTabLayout, look: Look, screen: CGSize,
                                              into dir: URL) -> (PreviewEntry, [String]) {
        let width: CGFloat = 600
        let tile: CGFloat = 240 // default preview size
        let icon: CGFloat = 28  // default icon size
        let model = AltTabMockData.model(.preview, layout: layout, tileWidth: tile, iconSize: icon, visibleSize: screen)
        let panel = AltTabLayoutPreview.panelSize(of: model)
        let height = AltTabLayoutPreview.displayHeight(panel: panel, width: width, maxHeight: 260)
        let file = "settings-preview_\(layout.rawValue)_\(look.rawValue).png"
        let view = AltTabLayoutPreview(layout: layout, tileWidth: tile, iconSize: icon, visibleSize: screen)
            .frame(width: width, height: height)
        let shot = snapshot(view, look: look) { _ in CGSize(width: width, height: height) }
        var notes: [String] = []
        write(shot.png, to: dir.appendingPathComponent(file), notes: &notes)
        let entry = PreviewEntry(file: file, layout: layout.rawValue, appearance: look.rawValue,
                                 renderedSize: Size2(shot.size), panelSize: Size2(panel), renderer: shot.renderer)
        return (entry, notes)
    }

    // MARK: Capturing

    private struct Shot {
        var png: Data?
        var fitting: CGSize
        var size: CGSize
        var pixels: CGSize
        var renderer: String
    }

    /// Hosts `view` in an NSHostingView (in an off-screen window, over an opaque backdrop), sizes it like
    /// the switcher panel does (`fittingSize`, then `size(fitting)`) and captures it with
    /// `cacheDisplay(in:to:)`. Falls back to ordering the window in (off-screen) and finally to
    /// ImageRenderer if a capture comes out empty.
    private static func snapshot<V: View>(_ view: V, look: Look, size sizeFor: (CGSize) -> CGSize) -> Shot {
        let appearance = NSAppearance(named: look == .dark ? .darkAqua : .aqua)
        let backdrop = look.backdrop
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = appearance
        let container = HarnessBackdropView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        container.color = backdrop
        container.appearance = appearance
        container.addSubview(hosting)
        hosting.frame = container.bounds

        let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 400, height: 300),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.backgroundColor = backdrop
        window.contentView = container
        defer {
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }

        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let size = sizeFor(fitting)
        window.setContentSize(size)
        container.frame = NSRect(origin: .zero, size: size)
        hosting.frame = container.bounds
        hosting.layoutSubtreeIfNeeded()

        var order: [Renderer] = [preferred]
        for r in [Renderer.cacheDisplay, .orderedFront, .imageRenderer] where r != preferred { order.append(r) }
        for renderer in order {
            let rep: NSBitmapImageRep?
            switch renderer {
            case .cacheDisplay:
                pump(0.01)
                rep = cache(container)
            case .orderedFront:
                window.orderFrontRegardless()
                pump(0.06)
                rep = cache(container)
                window.orderOut(nil)
            case .imageRenderer:
                rep = imageRenderer(view, size: size, appearance: appearance, backdrop: backdrop, dark: look == .dark)
            }
            if let rep, !isBlank(rep, backdrop: backdrop) {
                preferred = renderer
                return Shot(png: rep.representation(using: .png, properties: [:]), fitting: fitting, size: size,
                            pixels: CGSize(width: rep.pixelsWide, height: rep.pixelsHigh), renderer: renderer.rawValue)
            }
        }
        return Shot(png: nil, fitting: fitting, size: size, pixels: .zero, renderer: "failed")
    }

    private static func cache(_ view: NSView) -> NSBitmapImageRep? {
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    private static func imageRenderer<V: View>(_ view: V, size: CGSize, appearance: NSAppearance?,
                                               backdrop: NSColor, dark: Bool) -> NSBitmapImageRep? {
        let content = view
            .frame(width: size.width, height: size.height)
            .background(Color(nsColor: backdrop))
            .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        var image: CGImage?
        if let appearance {
            appearance.performAsCurrentDrawingAppearance { image = renderer.cgImage }
        } else {
            image = renderer.cgImage
        }
        return image.map { NSBitmapImageRep(cgImage: $0) }
    }

    /// Lets AppKit / SwiftUI finish pending layout and drawing.
    private static func pump(_ seconds: TimeInterval) {
        CATransaction.flush()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    /// True if the capture shows nothing but the backdrop (or nothing at all).
    private static func isBlank(_ rep: NSBitmapImageRep, backdrop: NSColor) -> Bool {
        guard let bg = backdrop.usingColorSpace(.sRGB) else { return false }
        let w = rep.pixelsWide
        let h = rep.pixelsHigh
        guard w > 0, h > 0 else { return true }
        for sy in 0..<24 {
            for sx in 0..<24 {
                guard let c = rep.colorAt(x: (2 * sx + 1) * w / 48, y: (2 * sy + 1) * h / 48)?.usingColorSpace(.sRGB),
                      c.alphaComponent > 0.5 else { continue }
                if abs(c.redComponent - bg.redComponent) > 0.03 || abs(c.greenComponent - bg.greenComponent) > 0.03
                    || abs(c.blueComponent - bg.blueComponent) > 0.03 {
                    return false
                }
            }
        }
        return true
    }

    private static func write(_ data: Data?, to url: URL, notes: inout [String]) {
        guard let data else {
            notes.append("\(url.lastPathComponent): could not be rendered")
            return
        }
        do {
            try data.write(to: url)
        } catch {
            notes.append("\(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private static func text(_ s: CGSize) -> String {
        "\(Int(s.width.rounded()))×\(Int(s.height.rounded()))"
    }
}

/// Opaque backdrop behind the captured panel (drawn, so `cacheDisplay` always includes it).
private final class HarnessBackdropView: NSView {
    var color: NSColor = .black

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        dirtyRect.fill()
    }
}
