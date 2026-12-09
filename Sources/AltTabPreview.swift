// Paneless – Sample windows for the Alt-Tab layout preview in the settings and for the render harness
// (no window enumeration, no Accessibility, no screen capture), and the preview itself.
// https://github.com/0xUP3K0/paneless · MIT License

import Cocoa
import SwiftUI

// MARK: - Sample data

@MainActor
enum AltTabMockData {
    enum Dataset: String, CaseIterable {
        case typical
        case manyApps = "many-apps"
        case bigApp = "big-app"
        case longTitles = "long-titles"
        case single
        case twoWindows = "two-windows"
        /// Settings preview: 5 apps, 8 windows of `typical`.
        case preview
    }

    struct Sample {
        let windows: [WindowInfo]
        let thumbnails: [CGWindowID: NSImage]
        /// Second window of the second app (like the real first selection), else the second window.
        let selectedID: CGWindowID?
    }

    private struct App {
        let name: String
        /// Installed app whose icon is shown (system apps, so the samples look real).
        let iconApp: String
        var dark = false
        var hue: CGFloat = 0.6
    }

    /// One window, in most-recently-used order.
    private struct Win {
        let app: Int
        let title: String
        /// Width / height of the window (its preview keeps that aspect ratio).
        let aspect: CGFloat
        var minimized = false
        var elsewhere = false
        var noPreview = false
    }

    private static var samples: [Dataset: Sample] = [:]
    private static var icons: [String: NSImage] = [:]

    static func sample(_ dataset: Dataset) -> Sample {
        if let s = samples[dataset] { return s }
        let (apps, windows) = spec(dataset)
        let s = build(apps: apps, windows: windows)
        samples[dataset] = s
        return s
    }

    /// A switcher model filled with a sample, sized for a screen with this visible frame – the same steps
    /// the real switcher takes when it opens (grouping, first selection, sizing).
    static func model(_ dataset: Dataset, layout: AppSettings.AltTabLayout, tileWidth: CGFloat, iconSize: CGFloat,
                      visibleSize: CGSize) -> SwitcherModel {
        let s = sample(dataset)
        let m = SwitcherModel()
        m.layout = layout
        m.tileWidth = tileWidth
        m.iconSize = iconSize
        m.items = s.windows
        m.thumbnails = s.thumbnails
        m.selected = s.windows.firstIndex { $0.id == s.selectedID } ?? 0
        m.regroup()
        m.applyLimits(visibleSize: visibleSize)
        return m
    }

    // MARK: Datasets

    private static let wide: CGFloat = 16.0 / 10.0
    private static let ultraWide: CGFloat = 21.0 / 9.0
    private static let tall: CGFloat = 9.0 / 16.0
    private static let classic: CGFloat = 4.0 / 3.0

    private static func spec(_ dataset: Dataset) -> ([App], [Win]) {
        switch dataset {
        case .typical:
            let apps = [App(name: "Safari", iconApp: "Safari", hue: 0.58),
                        App(name: "Finder", iconApp: "Finder", hue: 0.60),
                        App(name: "Terminal", iconApp: "Terminal", dark: true, hue: 0.33),
                        App(name: "Notes", iconApp: "Notes", hue: 0.13),
                        App(name: "Preview", iconApp: "Preview", hue: 0.03),
                        App(name: "Calendar", iconApp: "Calendar", hue: 0.99),
                        App(name: "Music", iconApp: "Music", dark: true, hue: 0.95),
                        App(name: "Mail", iconApp: "Mail", hue: 0.57)]
            let windows = [Win(app: 0, title: "Apple (Switzerland) – Official Site", aspect: wide),
                           Win(app: 1, title: "Downloads", aspect: classic),
                           Win(app: 2, title: "paneless — zsh — 160×40", aspect: ultraWide),
                           Win(app: 0, title: "GitHub – 0xUP3K0/paneless", aspect: wide),
                           Win(app: 3, title: "Shopping list", aspect: tall),
                           Win(app: 1, title: "Documents", aspect: classic),
                           Win(app: 4, title: "Invoice-2026-11.pdf", aspect: 3.0 / 4.0),
                           Win(app: 5, title: "December 2026", aspect: wide),
                           Win(app: 6, title: "Recently Played", aspect: 16.0 / 9.0),
                           Win(app: 7, title: "Inbox – 3 unread", aspect: wide, elsewhere: true),
                           Win(app: 1, title: "Applications", aspect: classic, minimized: true, noPreview: true)]
            return (apps, windows)
        case .preview:
            let (apps, all) = spec(.typical)
            let keep: Set<Int> = [0, 1, 2, 3, 7] // Safari, Finder, Terminal, Notes, Mail: 5 apps, 8 windows
            return (apps, all.filter { keep.contains($0.app) })
        case .manyApps:
            let names = ["Safari", "Finder", "Notes", "Mail", "Terminal", "Preview", "Calendar", "Music",
                         "Photos", "Messages", "System Settings", "Maps", "Reminders", "Contacts", "TextEdit", "Calculator"]
            let counts = [1, 2, 1, 1, 2, 1, 1, 1, 2, 1, 1, 2, 1, 1, 1, 2]
            let apps = names.enumerated().map { i, name in
                App(name: name, iconApp: name, dark: name == "Terminal" || name == "Music", hue: CGFloat(i) / 16)
            }
            var windows: [Win] = []
            for round in 0..<2 {
                for (i, name) in names.enumerated() where counts[i] > round {
                    windows.append(Win(app: i, title: title(name, round), aspect: round == 0 ? wide : classic))
                }
            }
            return (apps, windows)
        case .bigApp:
            let apps = [App(name: "Safari", iconApp: "Safari", hue: 0.58),
                        App(name: "Terminal", iconApp: "Terminal", dark: true, hue: 0.33),
                        App(name: "Notes", iconApp: "Notes", hue: 0.13)]
            let aspects = [wide, ultraWide, tall, classic, 16.0 / 9.0]
            var windows = [Win(app: 0, title: "Apple (Switzerland) – Official Site", aspect: wide)]
            for k in 0..<9 {
                windows.append(Win(app: 1, title: "server-\(k + 1) — ssh — 120×36", aspect: aspects[k % aspects.count]))
                if k == 1 { windows.append(Win(app: 2, title: "Shopping list", aspect: tall)) }
                if k == 5 { windows.append(Win(app: 2, title: "Ideas", aspect: tall)) }
            }
            return (apps, windows)
        case .longTitles:
            let apps = [App(name: "Remote Desktop Connection Client – Enterprise Edition (Beta)", iconApp: "Screen Sharing", hue: 0.55),
                        App(name: "Photo Library Manager Professional – Catalogue Edition", iconApp: "Photos", hue: 0.08),
                        App(name: "Integrated Development Environment Insiders (Universal Build)", iconApp: "TextEdit", dark: true, hue: 0.62),
                        App(name: "Video Conferencing Workplace – Meetings, Team Chat & Whiteboards", iconApp: "FaceTime", hue: 0.36)]
            let windows = [
                Win(app: 0, title: "Production Cluster Jump Host 07 (Primary Data Centre, Rack C, Maintenance Window)", aspect: wide),
                Win(app: 1, title: "Summer Holidays 2026 – Selected Favourites, Exported for Printing (Large Format)", aspect: classic),
                Win(app: 2, title: "AppDelegate.swift — paneless — Edited — Untracked Changes in Working Copy", aspect: ultraWide),
                Win(app: 0, title: "Staging Environment Bastion (Secondary Site) – Session Recording Enabled", aspect: wide),
                Win(app: 3, title: "Weekly Team Meeting with a Remarkably Long Meeting Title That Never Ends", aspect: 16.0 / 9.0),
                Win(app: 2, title: "Untitled-1 — Scratch Buffer With Notes About Everything That Still Needs Doing", aspect: tall)]
            return (apps, windows)
        case .single:
            return ([App(name: "Notes", iconApp: "Notes", hue: 0.13)],
                    [Win(app: 0, title: "Shopping list", aspect: tall)])
        case .twoWindows:
            return ([App(name: "Safari", iconApp: "Safari", hue: 0.58)],
                    [Win(app: 0, title: "Apple (Switzerland) – Official Site", aspect: wide),
                     Win(app: 0, title: "GitHub – 0xUP3K0/paneless", aspect: wide)])
        }
    }

    private static func title(_ app: String, _ n: Int) -> String {
        let titles: [String: [String]] = [
            "Safari": ["Apple (Switzerland) – Official Site", "GitHub – 0xUP3K0/paneless"],
            "Finder": ["Downloads", "Documents"],
            "Notes": ["Shopping list", "Ideas"],
            "Mail": ["Inbox – 3 unread", "New Message"],
            "Terminal": ["paneless — zsh — 160×40", "~ — zsh — 80×24"],
            "Preview": ["Invoice-2026-11.pdf", "Screenshot 2026-12-08.png"],
            "Calendar": ["December 2026", "Week 50"],
            "Music": ["Recently Played", "Library"],
            "Photos": ["Library", "Favourites"],
            "Messages": ["Messages", "Family"],
            "System Settings": ["Desktop & Dock", "Privacy & Security"],
            "Maps": ["Apple Park", "Directions"],
            "Reminders": ["Today", "Groceries"],
            "Contacts": ["All Contacts", "My Card"],
            "TextEdit": ["Untitled", "README.txt"],
            "Calculator": ["Calculator", "Converter"]]
        let list = titles[app] ?? [app]
        return list[n % list.count]
    }

    // MARK: Building

    private static func build(apps: [App], windows: [Win]) -> Sample {
        var infos: [WindowInfo] = []
        var thumbnails: [CGWindowID: NSImage] = [:]
        for (i, w) in windows.enumerated() {
            let app = apps[w.app]
            let id = CGWindowID(1000 + i)
            infos.append(WindowInfo(id: id, pid: pid_t(70000 + w.app), appName: app.name, title: w.title,
                                    frame: CGRect(x: 0, y: 0, width: 800 * w.aspect, height: 800),
                                    icon: icon(app.iconApp), isMinimized: w.minimized, isElsewhere: w.elsewhere))
            if !w.noPreview {
                thumbnails[id] = windowImage(aspect: w.aspect, hue: app.hue, dark: app.dark, seed: i)
            }
        }
        // Second window of the second app (apps in order of their first window), else the second window.
        var order: [pid_t] = []
        for w in infos where !order.contains(w.pid) { order.append(w.pid) }
        let selected: CGWindowID?
        if order.count >= 2 {
            let second = infos.filter { $0.pid == order[1] }
            selected = second.count >= 2 ? second[1].id : second.first?.id
        } else {
            selected = infos.count >= 2 ? infos[1].id : infos.first?.id
        }
        return Sample(windows: infos, thumbnails: thumbnails, selectedID: selected)
    }

    private static func icon(_ app: String) -> NSImage? {
        if let cached = icons[app] { return cached }
        let paths = ["/System/Applications/\(app).app", "/System/Applications/Utilities/\(app).app",
                     "/Applications/\(app).app", "/System/Library/CoreServices/\(app).app",
                     "/System/Library/CoreServices/Applications/\(app).app",
                     "/System/Volumes/Preboot/Cryptexes/App/System/Applications/\(app).app"]
        guard let path = paths.first(where: { FileManager.default.fileExists(atPath: $0) }) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: path)
        icons[app] = image
        return image
    }

    /// A drawn stand-in for a window's content: title bar, sidebar, a coloured header and text lines.
    private static func windowImage(aspect: CGFloat, hue: CGFloat, dark: Bool, seed: Int) -> NSImage? {
        let longSide: CGFloat = 640
        let width = aspect >= 1 ? longSide : (longSide * aspect).rounded()
        let height = aspect >= 1 ? (longSide / aspect).rounded() : longSide
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        drawWindow(in: NSRect(x: 0, y: 0, width: width, height: height), hue: hue, dark: dark, seed: seed)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    private static func drawWindow(in r: NSRect, hue: CGFloat, dark: Bool, seed: Int) {
        let radius = min(r.width, r.height) * 0.035
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).addClip()
        (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.98, alpha: 1)).setFill()
        r.fill()

        // Title bar with the three window buttons.
        let bar = max(18, r.height * 0.07)
        (dark ? NSColor(white: 0.2, alpha: 1) : NSColor(white: 0.9, alpha: 1)).setFill()
        NSRect(x: r.minX, y: r.maxY - bar, width: r.width, height: bar).fill()
        let dot = bar * 0.42
        for (i, color) in [NSColor.systemRed, NSColor.systemYellow, NSColor.systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: r.minX + bar * 0.5 + CGFloat(i) * dot * 1.7,
                                        y: r.maxY - bar + (bar - dot) / 2, width: dot, height: dot)).fill()
        }

        let pad = max(8, r.width * 0.04)
        var contentMinX = r.minX + pad
        if r.width > r.height * 1.1 {
            // Sidebar with a few items.
            let side = r.width * 0.22
            (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.94, alpha: 1)).setFill()
            NSRect(x: r.minX, y: r.minY, width: side, height: r.height - bar).fill()
            (dark ? NSColor(white: 0.3, alpha: 1) : NSColor(white: 0.82, alpha: 1)).setFill()
            var y = r.maxY - bar - pad * 1.5
            while y > r.minY + pad {
                NSBezierPath(roundedRect: NSRect(x: r.minX + pad * 0.8, y: y, width: side - pad * 1.6, height: pad * 0.5),
                             xRadius: pad * 0.25, yRadius: pad * 0.25).fill()
                y -= pad * 1.2
            }
            contentMinX = r.minX + side + pad
        }

        // Coloured header block, then text lines of varying length.
        let contentWidth = r.maxX - pad - contentMinX
        let contentTop = r.maxY - bar - pad
        let hero = (r.height - bar) * 0.3
        NSColor(calibratedHue: hue, saturation: dark ? 0.6 : 0.5, brightness: dark ? 0.8 : 0.9, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: contentMinX, y: contentTop - hero, width: contentWidth, height: hero),
                     xRadius: pad * 0.4, yRadius: pad * 0.4).fill()
        (dark ? NSColor(calibratedHue: hue, saturation: 0.35, brightness: 0.7, alpha: 1)
              : NSColor(white: 0.78, alpha: 1)).setFill()
        let line = max(4, (r.height - bar) * 0.035)
        var y = contentTop - hero - pad - line
        var k = 0
        while y > r.minY + pad {
            let fraction = 0.45 + 0.5 * CGFloat((k * 7 + seed * 3) % 10) / 10
            NSBezierPath(roundedRect: NSRect(x: contentMinX, y: y, width: contentWidth * fraction, height: line),
                         xRadius: line / 2, yRadius: line / 2).fill()
            y -= line * 2.1
            k += 1
        }
    }
}

// MARK: - Settings preview

/// Live preview of an Alt-Tab layout (Settings → Alt-Tab): the real switcher views with sample windows,
/// sized for the main screen like the real switcher and scaled down to fit. Inert: no events, no window
/// list, no screen capture, and its own model.
@MainActor
struct AltTabLayoutPreview: View {
    let layout: AppSettings.AltTabLayout
    let tileWidth: CGFloat
    let iconSize: CGFloat
    /// Visible frame of the screen to size for; nil = the main screen.
    var visibleSize: CGSize? = nil
    var maxHeight: CGFloat = 260

    var body: some View {
        let model = AltTabMockData.model(.preview, layout: layout, tileWidth: tileWidth, iconSize: iconSize,
                                         visibleSize: visibleSize ?? Self.mainScreenSize)
        let panel = Self.panelSize(of: model)
        // A box with the panel's aspect ratio, as wide as the row allows (at most the real size and
        // `maxHeight` tall); the panel is scaled into it.
        Color.clear
            .aspectRatio(panel.width / panel.height, contentMode: .fit)
            .frame(maxWidth: panel.width, maxHeight: min(maxHeight, panel.height))
            .overlay {
                GeometryReader { geo in
                    SwitcherView(model: model, chrome: .material, reportsHitFrames: false)
                        .frame(width: panel.width, height: panel.height)
                        .scaleEffect(min(1, geo.size.width / panel.width, geo.size.height / panel.height))
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Preview of the \(layout.title) layout"))
    }

    static var mainScreenSize: CGSize {
        NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 875)
    }

    /// The switcher panel's size for a model (content plus padding; exact, see SwitcherGeometry).
    static func panelSize(of model: SwitcherModel) -> CGSize {
        let pad = 2 * SwitcherLimits.panelPadding
        return CGSize(width: max(1, model.geometry.size.width + pad), height: max(1, model.geometry.size.height + pad))
    }

    /// Height the preview takes at a given width.
    static func displayHeight(panel: CGSize, width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        let scale = min(1, width / panel.width, maxHeight / panel.height)
        return (panel.height * scale).rounded(.up)
    }
}
