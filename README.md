<p align="center">
  <img src="Assets/icon-256.png" width="128" alt="Paneless icon">
</p>

<h1 align="center">Paneless</h1>

<p align="center"><b>Windows-style window management for macOS</b></p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-blue">
  <img alt="Apple Silicon & Intel" src="https://img.shields.io/badge/Apple%20Silicon%20%26%20Intel-universal-lightgrey">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-green">
</p>

Paneless brings the window-management habits you know from Windows to macOS: snap windows to halves, thirds and quarters, cycle through windows with live previews on Alt-Tab, fill the other half with Snap Assist and clear the desktop with one shortcut. It is a small native app with no network access, no telemetry and no account.

<!-- Add screenshots/GIFs to docs/ and reference them here, e.g.:
<p align="center"><img src="docs/snap.gif" width="720"></p> -->

## Features

- **Drag to snap:** drag a window to an edge or corner for halves, quarters, thirds or maximize, with a blue preview of where it lands.
- **Green-button menu:** hover a window's green button to move, resize or arrange it – macOS' own options plus thirds, quarters and Snap Layouts.
- **Snap Layouts:** drag a window to the top middle of the screen and drop it on a layout, like on Windows 11.
- **Snap Assist:** after snapping, pick your other windows to fill the rest of the screen.
- **Keyboard shortcuts** for every position, all customizable.
- **Alt-Tab with live previews** of every window, sorted by last use across all desktops, with keyboard or mouse. Pick a layout in **Settings → Alt-Tab → Layout** (with a live preview): the classic grid, app groups, app tabs or app rows. With many windows the previews shrink so the switcher always fits on the screen.
  - Keys in the switcher: Tab / ⇧Tab go through all windows in every layout. Arrows: grid ← → ↑ ↓ move between previews; *App groups* ← → window, ↑ ↓ app; *App tabs* ← → app, ↑ ↓ window; *App rows* ↑ ↓ app, ← → window.
- **Dock click to minimize:** click the active app's Dock icon to minimize it, click again to restore.
- **Show Desktop** (like Win + D) minimizes everything and brings it back with one shortcut.
- **Double-click a title bar** to maximize or make the window smaller again.
- Light/dark mode, launch at login, runs quietly in the background.

## Requirements

- macOS 14 Sonoma or later
- Apple Silicon or Intel Mac

## Installation

1. Download the latest **`Paneless-x.y.z.dmg`** from [**Releases**](https://github.com/0xUP3K0/paneless/releases).
2. Open it and drag **Paneless** onto the **Applications** folder in the window that appears.
3. Open Paneless from Applications. The app isn't notarized by Apple yet, so macOS blocks it the first time:
   - **macOS 15 Sequoia and later:** click **Done**, open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to "Paneless".
   - **macOS 14 Sonoma:** right-click the app → **Open** → **Open**.
4. Grant the permissions Paneless asks for (see below). On first launch it also offers to turn off macOS's own window tiling, which would otherwise get in the way.

If you start Paneless directly from the disk image or your Downloads folder, it offers to move itself into Applications.

<details>
<summary>Build from source</summary>

Requires the Xcode Command Line Tools (`xcode-select --install`). Clone the repository and double-click **`build.command`** (or run `./build.command`). It compiles the app, installs it to `~/Applications` and launches it. To keep permissions across rebuilds, the first build creates a self-signed certificate in a separate keychain (`~/Library/Keychains/paneless-signing.keychain-db`); your login keychain isn't touched.

To check the Alt-Tab layouts without holding the shortcut, run `Paneless.app/Contents/MacOS/Paneless --render-switcher <folder>`: it draws every layout and size with sample windows into PNG files (plus `manifest.json`) and quits.
</details>

## Permissions

| Permission | Needed for | Required? |
|---|---|---|
| **Accessibility** | Moving and resizing windows, the shortcuts, Alt-Tab and title-bar double-click | Yes |
| **Screen Recording** | Live window previews in Alt-Tab and Snap Assist (otherwise app icons are shown) | Optional |

Grant both in **System Settings → Privacy & Security**. After granting Screen Recording, use **General → Relaunch** in the app.

- **Screen Recording reminders:** macOS 15 asks again from time to time whether apps may keep recording the screen. That is a macOS feature.
- **Nothing leaves your Mac:** previews stay in memory only. Nothing is saved to disk or sent anywhere, because the app has no network access.

### Recommended: turn off macOS's own tiling

Since macOS 15, macOS has its own edge tiling. It reacts to the same screen edges, draws a grey preview and adds margins around windows. Paneless offers to turn it off on first launch. You can also do it in **System Settings → Desktop & Dock**: switch off *"Drag windows to screen edges to tile"* and *"Drag windows to menu bar to fill screen"*.

## Default shortcuts

| Action | Shortcut | Action | Shortcut |
|---|---|---|---|
| Left / Right Half | ⌃⌥ ← / → | Left / Center / Right Third | ⌃⌥ D / F / G |
| Top / Bottom Half | ⌃⌥ ↑ / ↓ | Left / Right Two Thirds | ⌃⌥ E / T |
| Top Left / Top Right | ⌃⌥ U / I | Maximize | ⌃⌥ ↩ (or ⌃⌥ ↑ ↑) |
| Bottom Left / Bottom Right | ⌃⌥ J / K | Center | ⌃⌥ C |
| Next / Previous Display | ⌃⌥⌘ → / ← | Restore | ⌃⌥ ⌫ |
| Show Desktop | ⌃⌥⌘ D | Alt-Tab | ⌥ Tab |

All of them can be changed in **Settings → Shortcuts**.

## Troubleshooting

- **Permission is ticked but nothing happens:** open **General → Reset Permissions…** and grant them again. This removes stale entries left over from an older version.
- **Alt-Tab previews show only app icons:** grant Screen Recording, then **General → Relaunch**.
- **Shortcuts don't react in some places:** while a password field has focus, macOS blocks all global shortcuts (Secure Input). This is expected.
- **A window doesn't fill the area exactly:** some apps (e.g. Terminal) only resize in steps. Each maximize is logged to `~/Library/Logs/Paneless.log`, so please attach that file to your bug report.

## Uninstall

1. Quit Paneless (⌘Q) and delete **Paneless.app**.
2. Optionally remove permissions and settings:
   ```bash
   tccutil reset All io.github.up3k0.paneless
   defaults delete io.github.up3k0.paneless
   defaults delete -g NSZoomButtonShowMenu   # only if Paneless hid macOS' green-button menu
   ```

## License

[MIT](LICENSE) © 2026 [0xUP3K0](https://github.com/0xUP3K0)

*Paneless is an independent project and not affiliated with Apple or Microsoft. Windows is a trademark of Microsoft Corporation; macOS is a trademark of Apple Inc.*
