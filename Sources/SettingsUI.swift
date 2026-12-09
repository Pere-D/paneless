// Paneless – Settings window (SwiftUI, toolbar tabs).
// https://github.com/0xUP3K0/paneless · MIT License

import SwiftUI
import Combine
import ServiceManagement
import Carbon.HIToolbox

// MARK: - Window

/// Settings window with the tabs integrated into the window's toolbar (like System Settings / Safari).
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    var isOpen: Bool { window?.isVisible ?? false }

    private func page<V: View>(_ view: V, title: String, symbol: String) -> NSTabViewItem {
        let host = NSHostingController(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity))
        host.sizingOptions = []
        host.title = title
        let item = NSTabViewItem(viewController: host)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }

    func show() {
        if window == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            // No crossfade: on macOS 26 a tab switch animated while the window is inactive can leave a
            // second, blurred toolbar band over the top of the new page.
            tabs.transitionOptions = []
            tabs.canPropagateSelectedChildViewControllerTitle = false // keep "Paneless" as window title
            tabs.addTabViewItem(page(GeneralTab(), title: "General", symbol: "gearshape"))
            tabs.addTabViewItem(page(SnappingTab(), title: "Snapping", symbol: "rectangle.split.2x1"))
            tabs.addTabViewItem(page(AltTabTab(), title: "Alt-Tab", symbol: "rectangle.on.rectangle"))
            tabs.addTabViewItem(page(ShortcutsTab(), title: "Shortcuts", symbol: "keyboard"))

            let w = NSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.titlebarSeparatorStyle = .none   // no line/shadow under the tabs (also in full screen)
            w.toolbarStyle = .preference
            w.title = appDisplayName
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 460, height: 420)
            w.setContentSize(NSSize(width: 680, height: 680))
            if !w.setFrameUsingName("MainWindow") { w.center() }
            w.setFrameAutosaveName("MainWindow")
            w.delegate = self
            window = w
        }
        // Show the Dock icon while the window is open.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                NSApp.activate()
                SettingsWindowController.shared.window?.makeKeyAndOrderFront(nil)
            }
        }
    }

    /// Closing the window: keep running in the background, hide the Dock icon (if enabled).
    /// Full screen: keep the title and the tabs visible instead of hiding them with the menu bar.
    func window(_ window: NSWindow,
                willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions = []
    ) -> NSApplication.PresentationOptions {
        [.fullScreen, .autoHideMenuBar, .autoHideDock]
    }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { DockIcon.update() }
        }
    }
}

// MARK: - Snapping

@MainActor
struct SnappingTab: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var macTilingActive = MacTiling.isActive
    @State private var appleZoomMenuShown = AppleZoomMenu.isShown
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            if settings.dragToSnap && macTilingActive {
                Section {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("macOS' own window tiling is also on")
                            Text("It reacts to the same screen edges, shows a grey preview and adds margins – windows end up smaller than intended.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Turn Off") {
                            MacTiling.disable()
                            macTilingActive = MacTiling.isActive
                        }
                        Button("Settings…") { MacTiling.openSettings() }
                    }
                }
            }
            Section {
                Toggle("Snap windows by dragging them to screen edges and corners", isOn: $settings.dragToSnap)
                Toggle(isOn: $settings.doubleClickMaximize) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Double-click a title bar to maximize / restore")
                        Text("Double-click again to make the window smaller. Replaces the macOS title-bar double-click action.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Picker("Size when making it smaller", selection: $settings.restoreSize) {
                    ForEach(AppSettings.RestoreSize.allCases) { Text($0.title).tag($0) }
                }
                .disabled(!settings.doubleClickMaximize)
                Toggle(isOn: $settings.snapLayouts) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Snap Layouts")
                        Text("Drag a window towards the top middle of the screen, then drop it on a zone (halves, thirds, quarters …).")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(!settings.dragToSnap)
                Toggle(isOn: $settings.zoomButtonLayouts) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Window menu on the green button")
                        Text("Hover the green button of any window to move, resize or arrange it – macOS' options plus thirds, quarters and Snap Layouts.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: Binding(get: { !appleZoomMenuShown },
                                     set: { hide in
                                         AppleZoomMenu.setShown(!hide)
                                         appleZoomMenuShown = AppleZoomMenu.isShown
                                     })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hide macOS' own green-button menu")
                        Text("Applies to apps opened afterwards. Log out and back in to apply it everywhere.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(!settings.zoomButtonLayouts)
                Toggle(isOn: $settings.snapAssist) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Snap Assist")
                        Text("After snapping to a half or third, pick another window to fill the rest of the screen.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $settings.cycleWidths) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Repeat ← / → to cycle widths")
                        Text("Pressing Left/Right Half again cycles ½ → ⅓ → ⅔ of the screen.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $settings.dockClickMinimizes) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Click the Dock icon again to minimize")
                        Text("Clicking the Dock icon of the app you're using minimizes its windows; click again to bring them all back.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

        }
        .formStyle(.grouped)
        .onReceive(timer) { _ in
            macTilingActive = MacTiling.isActive
            appleZoomMenuShown = AppleZoomMenu.isShown
        }
    }
}

@MainActor
struct ShortcutRecorder: View {
    let action: SnapAction
    @ObservedObject private var settings = AppSettings.shared
    @State private var monitor: Any?

    private var isRecording: Bool { settings.recordingAction == action }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if isRecording { stop() } else { start() }
            } label: {
                Text(isRecording ? "Press shortcut…" : (settings.shortcuts[action]?.displayString ?? "None"))
                    .frame(minWidth: 120)
                    .foregroundStyle(isRecording ? Color.accentColor : (settings.shortcuts[action] == nil ? Color.secondary : Color.primary))
            }
            Button {
                settings.setShortcut(nil, for: action)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .opacity(settings.shortcuts[action] == nil || isRecording ? 0 : 1)
            .disabled(settings.shortcuts[action] == nil || isRecording)
            .help("Remove shortcut")
        }
        .onChange(of: settings.recordingAction) { _, newValue in
            if newValue != action { removeMonitor() }
        }
        .onDisappear {
            if isRecording { settings.recordingAction = nil }
            removeMonitor()
        }
    }

    private func start() {
        removeMonitor()
        settings.recordingAction = action // pauses global hotkeys
        let target = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let consumed = MainActor.assumeIsolated { ShortcutRecorder.record(event: event, for: target) }
            return consumed ? nil : event
        }
    }

    private func stop() {
        settings.recordingAction = nil
        removeMonitor()
    }

    private func removeMonitor() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }

    static func record(event: NSEvent, for action: SnapAction) -> Bool {
        let s = AppSettings.shared
        guard s.recordingAction == action else { return false }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods.isEmpty && event.keyCode == UInt16(kVK_Escape) {
            s.recordingAction = nil
            return true
        }
        if mods.isEmpty && (event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete)) {
            s.setShortcut(nil, for: action)
            s.recordingAction = nil
            return true
        }
        if let shortcut = Shortcut(event: event) {
            s.setShortcut(shortcut, for: action)
            s.recordingAction = nil
        } else {
            NSSound.beep() // needs at least one of ⌃ ⌥ ⌘
        }
        return true
    }
}

// MARK: - Shortcuts

@MainActor
struct ShortcutsTab: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Form {
            Section {
                Picker("Alt-Tab switcher", selection: $settings.altTabTrigger) {
                    ForEach(AppSettings.AltTabTrigger.allCases) { Text($0.title).tag($0) }
                }
                .disabled(!settings.altTabEnabled)
            }

            ForEach(SnapAction.groups) { group in
                Section(group.title) {
                    ForEach(group.actions) { action in
                        LabeledContent {
                            ShortcutRecorder(action: action)
                        } label: {
                            HStack(spacing: 6) {
                                Text(action.title)
                                if settings.failedShortcuts.contains(action) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.yellow)
                                        .help("This shortcut is already taken by macOS or another app.")
                                }
                            }
                        }
                    }
                }
            }

            Section {
                HStack {
                    Text("Click a shortcut, then press the new key combination. Esc cancels, ⌫ clears.")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset to Defaults") { settings.resetShortcuts() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Alt-Tab

@MainActor
struct AltTabTab: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Form {
            Section {
                Toggle("Enable Alt-Tab window switcher", isOn: $settings.altTabEnabled)
                Picker("Shortcut", selection: $settings.altTabTrigger) {
                    ForEach(AppSettings.AltTabTrigger.allCases) { Text($0.title).tag($0) }
                }
                .disabled(!settings.altTabEnabled)
                Picker("Layout", selection: $settings.altTabLayout) {
                    ForEach(AppSettings.AltTabLayout.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .disabled(!settings.altTabEnabled)
                // Sample windows in the chosen layout; follows the preview and icon size sliders below.
                AltTabLayoutPreview(layout: settings.altTabLayout, tileWidth: CGFloat(settings.thumbnailWidth),
                                    iconSize: CGFloat(settings.iconSize))
                    .padding(.vertical, 4)
                    .opacity(settings.altTabEnabled ? 1 : 0.45)
            } footer: {
                VStack(spacing: 6) {
                    FooterNote("Hold the modifier and press Tab to cycle through all open windows. Add ⇧ to go backwards, use the arrow keys or the mouse to pick a window, release the modifier to switch, Esc to cancel.")
                    FooterNote("\(settings.altTabLayout.title): \(settings.altTabLayout.summary)")
                }
            }

            Section {
                Toggle(isOn: $settings.altTabAllSpaces) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show windows from all desktops")
                        Text("Includes windows on your other desktops (Spaces) and of hidden apps. Picking one switches to its desktop.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("Include minimized windows", isOn: $settings.altTabIncludeMinimized)
                LabeledContent("Preview size") {
                    Slider(value: $settings.thumbnailWidth, in: AppSettings.thumbnailWidthRange, step: 10) {
                        EmptyView()
                    } minimumValueLabel: {
                        Image(systemName: "rectangle").imageScale(.small)
                    } maximumValueLabel: {
                        Image(systemName: "rectangle").imageScale(.large)
                    }
                    .frame(width: 260)
                }
                LabeledContent("App icon size") {
                    Slider(value: $settings.iconSize, in: AppSettings.iconSizeRange, step: 2) {
                        EmptyView()
                    } minimumValueLabel: {
                        Image(systemName: "app").imageScale(.small)
                    } maximumValueLabel: {
                        Image(systemName: "app").imageScale(.large)
                    }
                    .frame(width: 260)
                }
            } header: {
                Text("Switcher")
            } footer: {
                FooterNote("Tip: while the switcher is open, scroll or press + / − to resize the previews. Hover a preview to select it, click to switch.")
            }
            .disabled(!settings.altTabEnabled)

        }
        .formStyle(.grouped)
    }
}

@MainActor
struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? Color.green : Color.orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("Granted").font(.caption).foregroundStyle(.secondary)
            } else {
                Button("Grant…", action: action)
            }
        }
    }
}

// MARK: - Appearance

@MainActor
struct AppearanceCard: View {
    let option: AppSettings.Appearance
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(previewFill)
                        .frame(width: 130, height: 82)
                    Image(systemName: option.symbol)
                        .font(.system(size: 26))
                        .foregroundStyle(option == .dark ? Color.white : (option == .light ? Color.orange : Color.primary))
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: selected ? 3 : 1))
                Text(option.title).font(.callout.weight(selected ? .semibold : .regular))
            }
        }
        .buttonStyle(.plain)
    }

    private var previewFill: AnyShapeStyle {
        switch option {
        case .light: return AnyShapeStyle(Color(white: 0.95))
        case .dark: return AnyShapeStyle(Color(white: 0.15))
        case .system: return AnyShapeStyle(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.15)],
                                                          startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

// MARK: - General

@MainActor
struct GeneralTab: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var launchAtLogin = LoginItem.isRegistered
    @State private var loginNeedsApproval = LoginItem.needsApproval
    @State private var loginError: String?
    @State private var axAccess = isTrusted(prompt: false)
    @State private var screenAccess = CGPreflightScreenCaptureAccess()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(appDisplayName).font(.title2.weight(.semibold))
                        Text(appTagline)
                            .font(.callout).foregroundStyle(.secondary)
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }

            Section {
                HStack(spacing: 14) {
                    ForEach(AppSettings.Appearance.allCases) { option in
                        AppearanceCard(option: option, selected: settings.appearance == option) {
                            settings.appearance = option
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            } header: {
                Text("Appearance")
            } footer: {
                FooterNote("Applies to the settings window, the Alt-Tab switcher and the snap preview.")
            }

            Section {
                Toggle(isOn: $launchAtLogin) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launch at login")
                        Text("Starts quietly in the background when you log in, so snapping and Alt-Tab are ready right away.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: launchAtLogin) { _, enabled in
                    guard enabled != LoginItem.isRegistered else { return }
                    loginError = LoginItem.set(enabled)
                    refreshLogin()
                }
                if loginNeedsApproval {
                    HStack {
                        Label("macOS wants you to allow the app under Login Items.", systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Toggle(isOn: $settings.hideDockIconWhenClosed) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hide from the Dock when this window is closed")
                        Text("Paneless keeps running in the background. Open it again via the menu bar icon, Spotlight or Launchpad.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("Show icon in the menu bar", isOn: $settings.showMenuBarIcon)
            } header: {
                Text("Startup")
            } footer: {
                FooterNote("Closing this window keeps Paneless running in the background. To quit it completely, press ⌘Q while this window is open or use Quit in the menu bar icon.")
            }

            Section("Permissions") {
                PermissionRow(title: "Accessibility",
                              detail: "Required to move and resize windows and for the Alt-Tab shortcut.",
                              granted: axAccess) {
                    _ = isTrusted(prompt: true)
                    openAccessibilitySettings()
                }
                PermissionRow(title: "Screen Recording",
                              detail: "Required for live window previews in Alt-Tab.",
                              granted: screenAccess) {
                    _ = CGRequestScreenCaptureAccess()
                    openScreenRecordingSettings()
                }
            }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Permission ticked but not working?")
                        Text("Reset removes this app's old entries and asks again. Screen Recording takes effect after a relaunch.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset Permissions…") { resetPermissions() }
                }
                HStack {
                    Spacer()
                    Button("Relaunch") { relaunch() }
                    Button("Quit") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(timer) { _ in
            axAccess = isTrusted(prompt: false)
            screenAccess = CGPreflightScreenCaptureAccess()
            refreshLogin()
        }
        .onReceive(NotificationCenter.default.publisher(for: .loginItemChanged)) { _ in refreshLogin() }
    }

    private func refreshLogin() {
        let registered = LoginItem.isRegistered
        if launchAtLogin != registered { launchAtLogin = registered }
        loginNeedsApproval = LoginItem.needsApproval
    }

    private func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}

// MARK: - Shared

/// Centered explanation text below a settings section.
@MainActor
struct FooterNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}
