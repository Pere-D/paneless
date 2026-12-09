// Paneless – Alt-Tab switcher: window list, live previews (ScreenCaptureKit) and keyboard handling.
// https://github.com/0xUP3K0/paneless · MIT License

import Cocoa
import SwiftUI
import ScreenCaptureKit
import Carbon.HIToolbox

// Private but widely used (AltTab, Rectangle …): maps an AX window to its CGWindowID.
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: UnsafeMutablePointer<CGWindowID>) -> AXError

// MARK: - Window model

struct WindowInfo: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let frame: CGRect          // CG/AX coordinates (top-left origin)
    let icon: NSImage?
    var isMinimized: Bool = false
    var axWindow: AXUIElement? = nil
    /// On another desktop (Space) or belonging to a hidden app.
    var isElsewhere: Bool = false

    var displayTitle: String { title.isEmpty ? appName : title }
}

enum WindowEnumerator {
    /// Visible windows on the current Space, front-to-back (= most recently used first).
    static func onScreenWindows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        var apps: [pid_t: NSRunningApplication] = [:]
        var result: [WindowInfo] = []

        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let number = w[kCGWindowNumber as String] as? NSNumber,
                  let pidNumber = w[kCGWindowOwnerPID as String] as? NSNumber,
                  let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 80, bounds.height >= 50 else { continue }
            let pid = pid_t(pidNumber.int32Value)
            if let alpha = w[kCGWindowAlpha as String] as? Double, alpha < 0.05 { continue }

            let app = apps[pid] ?? NSRunningApplication(processIdentifier: pid)
            guard let app, app.activationPolicy == .regular else { continue }
            apps[pid] = app

            result.append(WindowInfo(
                id: CGWindowID(number.uint32Value),
                pid: pid,
                appName: app.localizedName ?? (w[kCGWindowOwnerName as String] as? String ?? ""),
                title: w[kCGWindowName as String] as? String ?? "",
                frame: bounds,
                icon: app.icon))
        }
        return result
    }

    /// Windows for the switcher: the current desktop first (most recent first), then windows on
    /// other desktops (Spaces), of hidden apps and minimized ones.
    static func allDesktopWindows() -> [WindowInfo] {
        let visible = onScreenWindows()
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return visible }
        let ownPid = getpid()
        var known = Set(visible.map(\.id))
        var apps: [pid_t: NSRunningApplication] = [:]
        var others: [WindowInfo] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowIsOnscreen as String] as? Bool) != true,
                  let number = w[kCGWindowNumber as String] as? NSNumber,
                  let pidNumber = w[kCGWindowOwnerPID as String] as? NSNumber,
                  let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 160, bounds.height >= 100,
                  // Real windows elsewhere have a title; untitled ones are mostly hidden helper windows.
                  let title = w[kCGWindowName as String] as? String, !title.isEmpty else { continue }
            let id = CGWindowID(number.uint32Value)
            let pid = pid_t(pidNumber.int32Value)
            if pid == ownPid || known.contains(id) { continue }
            if let alpha = w[kCGWindowAlpha as String] as? Double, alpha < 0.05 { continue }
            let app = apps[pid] ?? NSRunningApplication(processIdentifier: pid)
            guard let app, app.activationPolicy == .regular else { continue }
            apps[pid] = app
            known.insert(id)
            others.append(WindowInfo(id: id, pid: pid, appName: app.localizedName ?? "", title: title,
                                     frame: bounds, icon: app.icon, isElsewhere: true))
        }
        return visible + others
    }

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(element, &id) == .success && id != 0 ? id : nil
    }

    /// Minimized windows of all regular apps (runs on a background queue).
    static func minimizedWindows(apps: [(pid_t, String)], excluding known: Set<CGWindowID>) -> [WindowInfo] {
        var out: [WindowInfo] = []
        for (pid, name) in apps {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, 0.15)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
                  let windows = value as? [AXUIElement] else { continue }
            for w in windows {
                var minimized: CFTypeRef?
                guard AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &minimized) == .success,
                      (minimized as? Bool) == true,
                      let id = windowID(of: w), !known.contains(id) else { continue }
                var title: CFTypeRef?
                AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &title)
                out.append(WindowInfo(id: id, pid: pid, appName: name, title: (title as? String) ?? "",
                                      frame: .zero, icon: nil, isMinimized: true, axWindow: w))
            }
        }
        return out
    }
}

// MARK: - Bringing a window to the front

/// WindowServer call used by window switchers to make a process frontmost with a specific window.
/// Looked up at runtime so Paneless keeps working (with the plain AppKit fallback) if it ever disappears.
enum FrontProcess {
    private typealias SetFront = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> Int32
    private typealias GetCurrent = @convention(c) (UnsafeMutableRawPointer) -> Int32

    private static let setFront: SetFront? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let sym = dlsym(h, "_SLPSSetFrontProcessWithOptions") else { return nil }
        return unsafeBitCast(sym, to: SetFront.self)
    }()
    private static let getCurrent: GetCurrent? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "GetCurrentProcess") else { return nil }
        return unsafeBitCast(sym, to: GetCurrent.self)
    }()

    static func bringToFront(windowID: CGWindowID) {
        guard let setFront, let getCurrent else { return }
        var psn = ProcessSerialNumber()
        withUnsafeMutableBytes(of: &psn) { raw in
            guard let p = raw.baseAddress, getCurrent(p) == 0 else { return }
            _ = setFront(p, windowID, 0x200) // kCPSUserGenerated
        }
    }
}

@MainActor
enum WindowFocuser {
    static func focus(_ info: WindowInfo) {
        if info.pid == getpid() {
            if let w = NSApp.windows.first(where: { $0.windowNumber == Int(info.id) }) {
                focusOwn(w)
            }
            return
        }
        let appElement = AXUIElementCreateApplication(info.pid)
        let window = info.axWindow ?? findAXWindow(appElement: appElement, info: info)

        if window == nil {
            // On another desktop (Space) or in a hidden app: activating the app makes macOS switch
            // to its desktop; then raise the exact window once it's reachable.
            let app = NSRunningApplication(processIdentifier: info.pid)
            if app?.isHidden == true { app?.unhide() }
            AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            app?.activate(options: [])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                MainActor.assumeIsolated {
                    let el = AXUIElementCreateApplication(info.pid)
                    if let w = WindowFocuser.findAXWindow(appElement: el, info: info) {
                        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
                        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
                    }
                }
            }
            return
        }

        if let w = window {
            var minimized: CFTypeRef?
            if AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &minimized) == .success,
               (minimized as? Bool) == true {
                AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        }
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: info.pid)?.activate(options: [])
        if let w = window { AXUIElementPerformAction(w, kAXRaiseAction as CFString) }
    }

    /// Brings one of our own windows to the front. Since macOS 14, `NSApp.activate()` is cooperative:
    /// it is ignored when the frontmost app does not yield (e.g. Electron apps) and no click is involved,
    /// which is the case when Alt-Tab is released on the keyboard. So the window is also brought
    /// forward through the WindowServer, the way window switchers do it.
    static func focusOwn(_ w: NSWindow) {
        if w.isMiniaturized { w.deminiaturize(nil) }
        NSApp.unhide(nil)
        NSApp.activate()
        FrontProcess.bringToFront(windowID: CGWindowID(w.windowNumber))
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
        // Activation is asynchronous; try once more if another app still holds the focus.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            MainActor.assumeIsolated {
                if !NSApp.isActive || NSApp.keyWindow !== w {
                    FrontProcess.bringToFront(windowID: CGWindowID(w.windowNumber))
                    NSApp.activate()
                    w.makeKeyAndOrderFront(nil)
                }
            }
        }
    }

    static func axWindow(for info: WindowInfo) -> AXUIElement? {
        info.axWindow ?? findAXWindow(appElement: AXUIElementCreateApplication(info.pid), info: info)
    }

    fileprivate static func findAXWindow(appElement: AXUIElement, info: WindowInfo) -> AXUIElement? {
        var value: CFTypeRef?
        var status = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
        if status != .success {
            usleep(40_000) // some apps only answer the second request
            status = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
        }
        guard status == .success, let windows = value as? [AXUIElement] else { return nil }
        if let match = windows.first(where: { WindowEnumerator.windowID(of: $0) == info.id }) { return match }
        // Fallback: same frame
        return windows.first { w in
            guard let f = WindowManager.shared.frame(of: w) else { return false }
            return f.approxEqual(info.frame)
        }
    }
}

// MARK: - Live previews (ScreenCaptureKit, needs Screen Recording permission)

@MainActor
final class ThumbnailProvider {
    static let shared = ThumbnailProvider()
    private var cache: [CGWindowID: NSImage] = [:]
    private var askedThisLaunch = false
    private(set) var isCapturing = false
    /// Set when ScreenCaptureKit refused (no Screen Recording permission).
    private(set) var permissionDenied = false

    func cached(for ids: [CGWindowID]) -> [CGWindowID: NSImage] {
        var out: [CGWindowID: NSImage] = [:]
        for id in ids { if let img = cache[id] { out[id] = img } }
        return out
    }

    /// Captures the current content of the given windows in parallel.
    func capture(ids: [CGWindowID], tileWidth: CGFloat,
                 update: @escaping @MainActor (CGWindowID, NSImage) -> Void,
                 completion: (@MainActor () -> Void)? = nil) {
        guard !ids.isEmpty, !isCapturing else { completion?(); return }
        if !CGPreflightScreenCaptureAccess() && !askedThisLaunch {
            askedThisLaunch = true
            _ = CGRequestScreenCaptureAccess()
        }
        isCapturing = true
        Task { @MainActor in
            defer {
                self.isCapturing = false
                completion?()
            }
            let content: SCShareableContent
            do {
                content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                self.permissionDenied = false
            } catch {
                self.permissionDenied = true
                return
            }
            let wanted = Set(ids)
            let targets = content.windows.filter { wanted.contains($0.windowID) }

            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                for window in targets {
                    group.addTask { await ThumbnailProvider.grab(window, tileWidth: tileWidth) }
                }
                for await (id, cg) in group {
                    guard let cg else { continue }
                    let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                    self.cache[id] = image
                    update(id, image)
                }
            }
            if self.cache.count > 300 { self.cache.removeAll() }
        }
    }

    nonisolated static func grab(_ window: SCWindow, tileWidth: CGFloat) async -> (CGWindowID, CGImage?) {
        let f = window.frame
        guard f.width > 1, f.height > 1 else { return (window.windowID, nil) }
        // Request ~2 px per preview point. scalesToFit makes macOS scale the window content into
        // that size on every display – without it, windows on a display with a different pixel
        // density (e.g. a non-Retina external monitor) end up as a small image in a corner.
        let factor = min(2, (tileWidth * 2) / f.width)
        let config = SCStreamConfiguration()
        config.width = max(1, Int(f.width * factor))
        config.height = max(1, Int(f.height * factor))
        config.scalesToFit = true
        config.preservesAspectRatio = true
        config.captureResolution = .best
        config.showsCursor = false
        if #available(macOS 14.2, *) { config.ignoreShadowsSingleWindow = true }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return (window.windowID, image)
    }
}

// MARK: - Switcher UI

@MainActor
final class SwitcherModel: ObservableObject {
    @Published var items: [WindowInfo] = []
    @Published var thumbnails: [CGWindowID: NSImage] = [:]
    @Published var selected: Int = 0
    @Published var tileWidth: CGFloat = 220
    @Published var iconSize: CGFloat = 28
    @Published var columns: Int = 1
    @Published var previewsUnavailable = false
    /// Layout captured when the switcher opens, so a settings change mid-session can't mix layouts.
    @Published var layout: AppSettings.AltTabLayout = .grid
    /// Grouped layouts: the windows of each app as a contiguous range of `items` (empty for the grid).
    @Published var groups: [Range<Int>] = []
    /// Sizes of the current layout (see SwitcherGeometry); rebuilt by `applyLimits` / `updateGeometry`.
    @Published var geometry = SwitcherGeometry()
    /// App tab under the mouse (tabs layout), set by the controller's hit-testing.
    @Published var hoveredGroup: Int? = nil
    /// Room for the content on the current screen (panel size limit minus padding).
    private(set) var contentLimit = SwitcherLimits(visibleSize: CGSize(width: 1440, height: 875)).content
    var onPick: ((Int) -> Void)?

    var rows: [[Int]] {
        let cols = max(columns, 1)
        return stride(from: 0, to: items.count, by: cols).map { Array($0..<min($0 + cols, items.count)) }
    }

    var selectedItem: WindowInfo? { items.indices.contains(selected) ? items[selected] : nil }

    func step(_ delta: Int) {
        guard !items.isEmpty else { return }
        selected = ((selected + delta) % items.count + items.count) % items.count
    }

    // MARK: Sizing

    /// Sizes the content for a screen with this visible frame (same limits the panel is clamped to).
    func applyLimits(visibleSize: CGSize) {
        contentLimit = SwitcherLimits(visibleSize: visibleSize).content
        updateGeometry()
    }

    /// Recomputes the layout sizes, e.g. after the window list, the preview size or the layout changed.
    func updateGeometry() {
        var limit = contentLimit
        if previewsUnavailable { limit.height = max(0, limit.height - SwitcherGeometry.warningHeight) }
        geometry = SwitcherGeometry.compute(layout: layout, itemCount: items.count,
                                            groupCounts: layout.isGrouped ? groups.map { $0.count } : [],
                                            tileWidth: tileWidth, iconSize: iconSize, limit: limit)
        if columns != geometry.columns { columns = geometry.columns }
    }

    // MARK: Grouping by app

    /// Index of the group (app) that contains the window at `index`.
    func group(containing index: Int) -> Int? { groups.firstIndex { $0.contains(index) } }

    var selectedGroup: Int? { group(containing: selected) }

    /// Window indices of one group, limited to `items` (views stay safe even mid-update).
    func indices(of group: Int) -> [Int] {
        guard groups.indices.contains(group) else { return [] }
        return groups[group].filter { $0 < items.count }
    }

    func appName(of group: Int) -> String {
        indices(of: group).first.map { items[$0].appName } ?? ""
    }

    func appIcon(of group: Int) -> NSImage? {
        for i in indices(of: group) { if let icon = items[i].icon { return icon } }
        return nil
    }

    /// The app's icon colour for its frame in App groups / App rows (nil: neutral frame).
    func appTint(of group: Int) -> NSColor? {
        guard let icon = appIcon(of: group) else { return nil }
        return AppTint.color(for: icon, key: appName(of: group))
    }

    /// Grouped layouts: reorders `items` app by app and rebuilds `groups`. Apps keep the order of their
    /// most recently used window, windows keep their order inside the app, and the selection stays on
    /// the same window. Running it again on a grouped list changes nothing.
    func regroup() {
        guard layout.isGrouped else {
            if !groups.isEmpty { groups = [] }
            return
        }
        let selectedID = selectedItem?.id
        var order: [pid_t] = []
        var byApp: [pid_t: [WindowInfo]] = [:]
        for item in items {
            if byApp[item.pid] == nil { order.append(item.pid) }
            byApp[item.pid, default: []].append(item)
        }
        var ordered: [WindowInfo] = []
        ordered.reserveCapacity(items.count)
        var ranges: [Range<Int>] = []
        for pid in order {
            let windows = byApp[pid] ?? []
            ranges.append(ordered.count ..< ordered.count + windows.count)
            ordered.append(contentsOf: windows)
        }
        items = ordered
        groups = ranges
        if let selectedID, let i = items.firstIndex(where: { $0.id == selectedID }), i != selected {
            selected = i
        }
    }

    /// Adds a window found after opening (minimized): right after its app's other windows in the grouped
    /// layouts, at the end in the grid. The selection stays on the same window. Call `regroup()` afterwards.
    func insertLate(_ info: WindowInfo) {
        let selectedID = selectedItem?.id
        if layout.isGrouped, let last = items.lastIndex(where: { $0.pid == info.pid }) {
            items.insert(info, at: last + 1)
        } else {
            items.append(info)
        }
        if let selectedID, let i = items.firstIndex(where: { $0.id == selectedID }), i != selected {
            selected = i
        }
    }

    /// Jumps to the first window of the previous / next app (wrapping).
    func stepGroup(_ delta: Int) {
        guard !groups.isEmpty else { step(delta); return }
        let n = groups.count
        let target = (((selectedGroup ?? 0) + delta) % n + n) % n
        if !groups[target].isEmpty { selected = groups[target].lowerBound }
    }

    /// Previous / next window of the current app (wrapping inside the app).
    func stepInGroup(_ delta: Int) {
        guard let g = selectedGroup, !groups[g].isEmpty else { step(delta); return }
        let range = groups[g]
        let offset = selected - range.lowerBound
        selected = range.lowerBound + ((offset + delta) % range.count + range.count) % range.count
    }

    /// Selects an app: its first window – or, with `keepingSelectionInside`, the current selection
    /// if it already belongs to that app.
    func selectGroup(_ group: Int, keepingSelectionInside keep: Bool) {
        guard groups.indices.contains(group), !groups[group].isEmpty else { return }
        let range = groups[group]
        if keep && range.contains(selected) { return }
        if selected != range.lowerBound { selected = range.lowerBound }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// What is drawn behind the switcher content.
enum SwitcherChrome {
    /// The real panel: HUD material blending with what is behind the window.
    case hud
    /// Inside a window (the settings preview).
    case material
    /// Transparent (the render harness draws its own backdrop; the HUD material can't be captured).
    case transparent
}

@MainActor
struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel
    var chrome: SwitcherChrome = .hud
    /// Only the real panel reports its hit-test frames to the controller (previews must not overwrite them).
    var reportsHitFrames = true

    var body: some View {
        let live = reportsHitFrames
        VStack(spacing: 12) {
            if model.previewsUnavailable {
                Button {
                    openScreenRecordingSettings()
                } label: {
                    Label("Live previews need Screen Recording permission – click to open System Settings, then relaunch the app.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
            }
            if model.items.isEmpty {
                Text("No open windows").font(.headline).foregroundStyle(.secondary).padding(30)
            } else {
                switch model.layout {
                case .grid:
                    GridLayoutView(model: model)
                case .groups:
                    AppGroupsLayoutView(model: model)
                case .tabs:
                    AppTabsLayoutView(model: model)
                case .rows:
                    AppRowsLayoutView(model: model)
                }
            }
        }
        .padding(SwitcherLimits.panelPadding)
        .background(chromeBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.primary.opacity(0.12), lineWidth: 1))
        .coordinateSpace(.named("switcher"))
        .onPreferenceChange(TileFrameKey.self) { frames in
            guard live else { return }
            MainActor.assumeIsolated { AltTabController.shared.tileFrames = frames }
        }
    }

    @ViewBuilder
    private var chromeBackground: some View {
        switch chrome {
        case .hud: VisualEffectBackground()
        case .material: Rectangle().fill(.regularMaterial)
        case .transparent: Color.clear
        }
    }
}

/// What the mouse can point at in the switcher.
enum SwitcherHitTarget: Hashable {
    /// A window preview (index into `items`): hover selects it, click switches to it.
    case window(Int)
    /// An app's frame (group header / row app column): click selects its first window without switching.
    case group(Int)
    /// An app tab: hover and click select that app without switching.
    case tab(Int)

    var isWindow: Bool {
        if case .window = self { return true }
        return false
    }
}

/// Frames of the switcher's hit targets (top-left based, in the switcher view) for mouse hit-testing.
struct TileFrameKey: PreferenceKey {
    static var defaultValue: [SwitcherHitTarget: CGRect] { [:] }
    static func reduce(value: inout [SwitcherHitTarget: CGRect], nextValue: () -> [SwitcherHitTarget: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Visible area of a scrolling part of the switcher (in the switcher view). Hit targets inside it are
/// clipped to it, so content scrolled out of view can't be hovered or clicked.
private struct SwitcherHitClipKey: EnvironmentKey {
    static let defaultValue: CGRect? = nil
}

extension EnvironmentValues {
    var switcherHitClip: CGRect? {
        get { self[SwitcherHitClipKey.self] }
        set { self[SwitcherHitClipKey.self] = newValue }
    }
}

/// Reports the view's frame as a hit target (see TileFrameKey); nil reports nothing.
struct SwitcherHitTargetModifier: ViewModifier {
    let target: SwitcherHitTarget?
    @Environment(\.switcherHitClip) private var clip

    init(target: SwitcherHitTarget?) {
        self.target = target
    }

    func body(content: Content) -> some View {
        content.background(GeometryReader { g in
            Color.clear.preference(key: TileFrameKey.self, value: frames(in: g))
        })
    }

    private func frames(in g: GeometryProxy) -> [SwitcherHitTarget: CGRect] {
        guard let target else { return [:] }
        let frame = g.frame(in: .named("switcher"))
        return [target: clip.map { frame.intersection($0) } ?? frame]
    }
}

extension View {
    func switcherHitTarget(_ target: SwitcherHitTarget?) -> some View {
        modifier(SwitcherHitTargetModifier(target: target))
    }
}

/// One window preview (used by the Alt-Tab switcher and Snap Assist).
@MainActor
struct WindowTile: View {
    let item: WindowInfo
    let thumbnail: NSImage?
    let width: CGFloat
    let selected: Bool
    var iconSize: CGFloat = 20
    /// The grouped Alt-Tab layouts show the app once per group instead of on every tile.
    var showsIcon: Bool = true
    var showsTitle: Bool = true
    var padding: CGFloat = 8
    /// Fixed height of the title row, so the Alt-Tab layouts know their exact size; nil = natural height.
    var titleHeight: CGFloat? = nil

    var body: some View {
        let w = width
        let h = (w * 0.62).rounded()
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let img = thumbnail {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    } else if let icon = item.icon {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: h * 0.7, height: h * 0.7)
                    }
                }
                .frame(width: w, height: h)

                if item.isElsewhere {
                    Image(systemName: "square.on.square")
                        .font(.system(size: 10, weight: .bold))
                        .padding(4)
                        .background(Circle().fill(.ultraThinMaterial))
                        .padding(4)
                        .help("On another desktop")
                } else if item.isMinimized {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 10, weight: .bold))
                        .padding(4)
                        .background(Circle().fill(.ultraThinMaterial))
                        .padding(4)
                }
            }
            if showsTitle {
                HStack(spacing: 6) {
                    if showsIcon, let icon = item.icon {
                        Image(nsImage: icon).resizable().frame(width: iconSize, height: iconSize)
                    }
                    Text(item.displayTitle)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(width: w, height: titleHeight)
            }
        }
        .padding(padding)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.28) : Color.clear))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    /// Called (once per run-loop turn) when the SwiftUI content asks for a different size.
    var onSizeChange: (() -> Void)?
    private var sizeChangePending = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        guard onSizeChange != nil, !sizeChangePending else { return }
        sizeChangePending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sizeChangePending = false
                self.onSizeChange?()
            }
        }
    }
}

@MainActor
final class SwitcherPanel {
    private var panel: NSPanel?
    private var hosting: FirstMouseHostingView<SwitcherView>?

    var isVisible: Bool { panel?.isVisible ?? false }
    var frame: CGRect? { panel?.frame }
    /// Debug (`--demo-switcher`): what the hosting view asks for.
    var debugFittingSize: CGSize { hosting?.fittingSize ?? .zero }

    func show(model: SwitcherModel) {
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = .popUpMenu
            p.hidesOnDeactivate = false
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            let h = FirstMouseHostingView(rootView: SwitcherView(model: model))
            // The panel's size is set by fit() only: no min/max size constraints from the hosting view
            // (a transient measurement once grew the panel off the bottom of the screen). When the content
            // asks for another size, the panel is re-fitted and stays centred.
            h.sizingOptions = [.intrinsicContentSize]
            h.onSizeChange = { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.isVisible else { return }
                    self.fit()
                }
            }
            p.contentView = h
            panel = p
            hosting = h
        }
        fit()
        panel?.orderFrontRegardless()
    }

    func fit() {
        guard let p = panel, let h = hosting else { return }
        h.layoutSubtreeIfNeeded()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let f = screen?.visibleFrame else { return }
        // Never larger than the screen allows, whatever the content asks for (the layouts already fit).
        let size = SwitcherLimits(visibleSize: f.size).clampPanel(h.fittingSize)
        p.setFrame(NSRect(x: (f.midX - size.width / 2).rounded(), y: (f.midY - size.height / 2).rounded(),
                          width: size.width, height: size.height), display: true)
    }

    func hide() { panel?.orderOut(nil) }
}

// MARK: - Controller (keyboard via CGEventTap, needs Accessibility)

@MainActor
final class AltTabController {
    static let shared = AltTabController()

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let model = SwitcherModel()
    private let panel = SwitcherPanel()
    private(set) var active = false
    private var session = 0
    private var showWork: DispatchWorkItem?
    /// Hit-target frames reported by the switcher view (see TileFrameKey).
    var tileFrames: [SwitcherHitTarget: CGRect] = [:]
    private var swallowMouseUp = false
    private var refreshTimer: Timer?
    private var firstCaptureDone = false

    private init() {
        model.onPick = { idx in
            let c = AltTabController.shared
            c.model.selected = idx
            c.commit()
        }
    }

    func setEnabled(_ enabled: Bool) {
        if enabled { start() } else { stop() }
    }

    /// Re-creates the keyboard hook, e.g. after permissions changed.
    func restart() {
        stop()
        if AppSettings.shared.altTabEnabled { start() }
    }

    /// macOS can silently disable an event tap – switch it back on.
    func healthCheck() {
        if let t = tap, !CGEvent.tapIsEnabled(tap: t) { CGEvent.tapEnable(tap: t, enable: true) }
    }

    private func start() {
        guard tap == nil, isTrusted(prompt: false) else { return }
        let mask: CGEventMask = (CGEventMask(1) << CGEventType.mouseMoved.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)
            | (CGEventMask(1) << CGEventType.scrollWheel.rawValue)
            | (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
            | (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                        options: .defaultTap, eventsOfInterest: mask,
                                        callback: { _, type, event, _ in
            let swallow = MainActor.assumeIsolated { AltTabController.shared.handle(type: type, event: event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil) else {
            NSLog("\(appDisplayName): could not create event tap")
            return
        }
        tap = t
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    private func stop() {
        cancel()
        if let t = tap {
            CGEvent.tapEnable(tap: t, enable: false)
            CFMachPortInvalidate(t)
        }
        if let s = runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        runLoopSource = nil
    }

    /// Returns true if the event should be swallowed.
    func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return false
        }
        let settings = AppSettings.shared
        guard settings.altTabEnabled, !settings.isRecordingShortcut else { return false }

        let flags = event.flags
        let trigger = settings.altTabTrigger.flag
        let triggerHeld = flags.contains(trigger)
        let allMods: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl]
        let otherMods = allMods.subtracting(trigger)
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))

        switch type {
        case .keyDown:
            if keyCode == kVK_Tab && triggerHeld && flags.intersection(otherMods).isEmpty {
                let backwards = flags.contains(.maskShift)
                if active { model.step(backwards ? -1 : 1) } else { open(backwards: backwards) }
                return true
            }
            guard active else { return false }
            if let delta = resizeKeyDelta(keyCode: keyCode) {
                resizePreviews(by: delta)
                return true
            }
            switch keyCode {
            case kVK_Escape: cancel()
            case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow: arrowKey(keyCode)
            case kVK_Return, kVK_Space: commit()
            default: break
            }
            return true
        case .keyUp:
            return active
        case .flagsChanged:
            if active && !triggerHeld { commit() }
            return false
        case .mouseMoved:
            // Hovering a preview selects it; hovering an app tab selects that app.
            guard active, panel.isVisible else { return false }
            var hoveredTab: Int? = nil
            if let target = hitTarget(at: event.location) {
                switch target {
                case .window(let idx):
                    if idx != model.selected { model.selected = idx }
                case .tab(let g):
                    hoveredTab = g
                    model.selectGroup(g, keepingSelectionInside: true)
                case .group:
                    break // app headers only react to clicks
                }
            }
            if model.hoveredGroup != hoveredTab { model.hoveredGroup = hoveredTab }
            return false
        case .leftMouseDown:
            guard active else { return false }
            if panel.isVisible, let target = hitTarget(at: event.location) {
                swallowMouseUp = true
                switch target {
                case .window(let idx):
                    model.selected = idx
                    commit()
                case .group(let g):
                    // Clicking an app's header only selects it; releasing the modifier switches.
                    model.selectGroup(g, keepingSelectionInside: false)
                case .tab(let g):
                    model.selectGroup(g, keepingSelectionInside: true)
                }
                return true
            }
            cancel() // click outside the switcher
            return false
        case .leftMouseUp:
            if swallowMouseUp {
                swallowMouseUp = false
                return true
            }
            return false
        case .scrollWheel:
            guard active, panel.isVisible else { return false }
            let dy = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            if dy != 0 { resizePreviews(by: dy > 0 ? 20 : -20) }
            return true
        default:
            return false
        }
    }

    /// Arrow keys depend on the layout captured when the switcher opened.
    private func arrowKey(_ keyCode: Int) {
        let horizontal = keyCode == kVK_LeftArrow || keyCode == kVK_RightArrow
        let delta = (keyCode == kVK_RightArrow || keyCode == kVK_DownArrow) ? 1 : -1
        switch model.layout {
        case .grid:
            model.step(horizontal ? delta : delta * model.columns)
        case .groups: // ← → window, ↑ ↓ app
            if horizontal { model.step(delta) } else { model.stepGroup(delta) }
        case .tabs:   // ← → app, ↑ ↓ window of the open app
            if horizontal { model.stepGroup(delta) } else { model.stepInGroup(delta) }
        case .rows:   // ↑ ↓ app, ← → window of the app
            if horizontal { model.stepInGroup(delta) } else { model.stepGroup(delta) }
        }
    }

    // MARK: Mouse & live resizing

    /// What is under a global (top-left based) point. Window previews win over the app frames around them.
    private func hitTarget(at globalPoint: CGPoint) -> SwitcherHitTarget? {
        guard let frame = panel.frame else { return nil }
        let cocoa = Geometry.axPoint(fromCocoa: globalPoint) // the flip works both ways
        let local = CGPoint(x: cocoa.x - frame.minX, y: frame.maxY - cocoa.y)
        let hits = tileFrames.filter { $0.value.contains(local) }.map { $0.key }
        return hits.first { $0.isWindow } ?? hits.first
    }

    /// "+" / "−" (main keyboard or keypad) while the switcher is open.
    private func resizeKeyDelta(keyCode: Int) -> Double? {
        switch keyCode {
        case kVK_ANSI_KeypadPlus, kVK_ANSI_Equal: return 20
        case kVK_ANSI_KeypadMinus, kVK_ANSI_Minus: return -20
        default:
            switch KeyNames.translate(UInt32(keyCode)) {
            case "+": return 20
            case "-": return -20
            default: return nil
            }
        }
    }

    private func resizePreviews(by delta: Double) {
        let settings = AppSettings.shared
        settings.thumbnailWidth = (settings.thumbnailWidth + delta).clamped(to: AppSettings.thumbnailWidthRange)
        model.tileWidth = settings.thumbnailWidth
        updateSizing()
        refit()
    }

    private func open(backwards: Bool) {
        let settings = AppSettings.shared
        var windows = settings.altTabAllSpaces ? WindowEnumerator.allDesktopWindows() : WindowEnumerator.onScreenWindows()
        // Like Windows: most recently used first, across all desktops. The frontmost window of the
        // active app counts as current even if the history hasn't caught up yet.
        let history = FocusHistory.shared
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let current = windows.first(where: { $0.pid == front && !$0.isElsewhere && !$0.isMinimized }) {
            history.touch(current.id)
        }
        windows = history.sorted(windows)
        session += 1
        let current = session
        active = true

        model.layout = settings.altTabLayout
        model.tileWidth = settings.thumbnailWidth
        model.iconSize = settings.iconSize
        model.items = windows
        model.thumbnails = ThumbnailProvider.shared.cached(for: windows.map(\.id))
        // The same window as always is selected first (picked from the most-recently-used order);
        // grouping by app then only moves it, the selection follows.
        model.selected = windows.count > 1 ? (backwards ? windows.count - 1 : 1) : 0
        model.regroup()
        model.hoveredGroup = nil
        updateSizing()

        // Grab what every window shows right now (in parallel).
        firstCaptureDone = false
        ThumbnailProvider.shared.capture(ids: windows.map(\.id), tileWidth: model.tileWidth, update: { id, image in
            let c = AltTabController.shared
            guard c.session == current else { return }
            c.model.thumbnails[id] = image
        }, completion: {
            let c = AltTabController.shared
            guard c.session == current else { return }
            c.firstCaptureDone = true
            c.setPreviewsUnavailable(ThumbnailProvider.shared.permissionDenied)
        })

        // Like Windows: a quick tap switches immediately without flashing the switcher.
        // Otherwise it appears as soon as the fresh previews are ready (at most ~0.35 s).
        scheduleShow(session: current, deadline: Date().addingTimeInterval(0.35), delay: 0.12)

        // Minimized windows: listed (if enabled) – or, when showing all desktops, filtered out again
        // if they're unwanted (the window server can't tell them apart from windows on other desktops).
        let includeMinimized = settings.altTabIncludeMinimized
        if includeMinimized || settings.altTabAllSpaces {
            let apps = NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
                .map { ($0.processIdentifier, $0.localizedName ?? "") }
            let known = Set(windows.filter { !$0.isElsewhere }.map(\.id))
            DispatchQueue.global(qos: .userInteractive).async {
                let minimized = WindowEnumerator.minimizedWindows(apps: apps, excluding: known)
                guard !minimized.isEmpty else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let c = AltTabController.shared
                        guard c.active, c.session == current else { return }
                        let wasEmpty = c.model.items.isEmpty
                        for (id, image) in ThumbnailProvider.shared.cached(for: minimized.map(\.id)) {
                            c.model.thumbnails[id] = image // last known content before minimizing
                        }
                        if !includeMinimized {
                            let ids = Set(minimized.map(\.id))
                            let selectedID = c.model.selectedItem?.id
                            c.model.items.removeAll { ids.contains($0.id) }
                            c.model.selected = c.model.items.firstIndex { $0.id == selectedID } ?? min(c.model.selected, max(0, c.model.items.count - 1))
                            c.model.regroup()
                            c.updateSizing()
                            c.refit()
                            return
                        }
                        for info in minimized {
                            if let i = c.model.items.firstIndex(where: { $0.id == info.id }) {
                                // Already listed (found via the window server) – it's minimized, not on another desktop.
                                c.model.items[i].isMinimized = true
                                c.model.items[i].isElsewhere = false
                                c.model.items[i].axWindow = info.axWindow
                            } else {
                                // Grouped layouts: next to the app's other windows (or as a new app at the end).
                                c.model.insertLate(WindowInfo(id: info.id, pid: info.pid, appName: info.appName,
                                                              title: info.title, frame: info.frame,
                                                              icon: NSRunningApplication(processIdentifier: info.pid)?.icon,
                                                              isMinimized: true, axWindow: info.axWindow))
                            }
                        }
                        c.model.regroup()
                        if wasEmpty { c.model.selected = 0 }
                        c.updateSizing()
                        c.refit()
                    }
                }
            }
        }
    }

    private func scheduleShow(session current: Int, deadline: Date, delay: TimeInterval) {
        let work = DispatchWorkItem {
            MainActor.assumeIsolated {
                let c = AltTabController.shared
                guard c.active, c.session == current else { return }
                if c.firstCaptureDone || Date() >= deadline {
                    c.panel.show(model: c.model)
                    c.refit()
                    c.startLiveRefresh(session: current)
                } else {
                    c.scheduleShow(session: current, deadline: deadline, delay: 0.03)
                }
            }
        }
        showWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Keeps the previews live while the switcher is open.
    private func startLiveRefresh(session current: Int) {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { timer in
            MainActor.assumeIsolated {
                let c = AltTabController.shared
                guard c.active, c.session == current else { timer.invalidate(); return }
                let ids = c.model.items.filter { !$0.isMinimized }.map(\.id)
                ThumbnailProvider.shared.capture(ids: ids, tileWidth: c.model.tileWidth, update: { id, image in
                    guard c.session == current else { return }
                    c.model.thumbnails[id] = image
                }, completion: {
                    guard c.session == current else { return }
                    c.setPreviewsUnavailable(ThumbnailProvider.shared.permissionDenied)
                })
            }
        }
    }

    private func stopLiveRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    /// Sizes the layout for the screen under the mouse (the one the panel appears on): previews shrink
    /// when the content would not fit, the grid's columns follow (see SwitcherGeometry).
    private func updateSizing() {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        model.applyLimits(visibleSize: screen?.visibleFrame.size ?? CGSize(width: 1440, height: 875))
    }

    /// The Screen Recording warning takes room above the content: resize when it appears or goes away.
    private func setPreviewsUnavailable(_ unavailable: Bool) {
        guard model.previewsUnavailable != unavailable else { return }
        model.previewsUnavailable = unavailable
        model.updateGeometry()
        refit()
    }

    private func refit() {
        guard panel.isVisible else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { AltTabController.shared.panel.fit() }
        }
    }

    // MARK: Debug

    /// Debug (`Paneless --demo-switcher <seconds> <log file>`): opens the switcher with the real windows as
    /// if the shortcut were held (no event tap), keeps it open and logs how it was laid out and placed.
    func debugDemo(seconds: Double, logPath: String) {
        open(backwards: false)
        for delay in [1.5, max(2, seconds - 0.5)] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                MainActor.assumeIsolated { AltTabController.shared.debugWriteLog(to: logPath) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
    }

    private func debugWriteLog(to path: String) {
        var lines = ["time: \(Date())",
                     "layout: \(model.layout.rawValue)  items: \(model.items.count)  groups: \(model.groups.count)  tileWidth: \(model.tileWidth)  iconSize: \(model.iconSize)",
                     "geometry: \(model.geometry)",
                     "mouse: \(NSEvent.mouseLocation)"]
        for s in NSScreen.screens {
            lines.append("screen: frame \(s.frame)  visible \(s.visibleFrame)  scale \(s.backingScaleFactor)")
        }
        lines.append("panel visible: \(panel.isVisible)  frame: \(String(describing: panel.frame))")
        lines.append("hosting fittingSize: \(panel.debugFittingSize)")
        let text = lines.joined(separator: "\n") + "\n\n"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            handle.closeFile()
        } else {
            try? text.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    private func commit() {
        guard active else { return }
        active = false
        showWork?.cancel()
        stopLiveRefresh()
        panel.hide()
        if let item = model.selectedItem {
            FocusHistory.shared.touch(item.id)
            WindowFocuser.focus(item)
        }
    }

    private func cancel() {
        active = false
        showWork?.cancel()
        stopLiveRefresh()
        panel.hide()
    }
}
