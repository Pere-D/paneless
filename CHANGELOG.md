# Changelog

## Unreleased

- **Alt-Tab layouts:** choose how the switcher arranges your windows in Settings → Alt-Tab → Layout. The classic grid stays the default
- **App groups:** every app in its own frame with its windows; ← → move between windows, ↑ ↓ jump to the next app
- **App tabs:** one tab per app with a stack preview, the open app's windows in a drawer below; ← → switch apps, ↑ ↓ switch windows, hover a tab to open it
- **App rows:** one row per app with a filmstrip of its windows; ↑ ↓ switch apps, ← → switch windows
- In the grouped layouts, Tab / ⇧Tab still go through all windows, and clicking an app's frame or name selects its first window without switching yet
- **Live preview** of the chosen layout in Settings → Alt-Tab, with sample windows; it follows the preview and icon size sliders
- The switcher always fits on the screen: with many windows (or large previews) the previews get smaller, like on Windows; only very long lists scroll, keeping the selection in view
- Evenly filled lines in every layout (e.g. 6 + 5 previews instead of 9 + 2). In App groups a big app wraps its previews inside its frame instead of taking a whole line, frames line up at the top and the header has the same height at every icon size
- **App tabs:** with many apps the tabs get narrower; if they still don't fit, the bar scrolls by whole tabs and fades out at the edges

## 0.3.0 (2026-12-08)

- **Window menu on the green button:** hover the green button of any window for a menu like macOS' own (Move & Resize, Fill & Arrange, Full Screen), extended with quarters, thirds, center, Snap Layouts with Snap Assist and Move to Next Display (Settings → Snapping)
- Option to hide macOS' own green-button menu so the two don't overlap (asked once; Settings → Snapping)
- **Dock click to minimize:** click the Dock icon of the app you're using to minimize its windows, click again to bring them all back, like the Windows taskbar (Settings → Snapping)
- **Alt-Tab** lists windows by last use, across all desktops: the window you used before is always next, like on Windows
- Settings window keeps its title and tabs visible in full screen
- Removed the "Maximize fills the entire screen" switch: maximize always fills the screen (only the menu bar stays visible)

## 0.2.0 (2026-12-08)

Based on the first round of tester feedback.

- **Snap Layouts:** drag a window towards the top middle of the screen and drop it on a layout zone (halves, ⅔ + ⅓, thirds, half + quarters, quarters) – like Windows 11
- **Snap Assist** now walks through all remaining zones of a layout and offers every open window, including minimized ones and the Paneless window
- **Alt-Tab** shows windows from all desktops (Spaces) and of hidden apps, with previews; picking one switches to its desktop
- **Double-click a title bar** on a maximized window now always makes it smaller (default 70 % of the screen)
- Snap zones share exact grid lines, so neighbouring windows have the same size and meet without gaps
- New **Shortcuts** tab in the settings with all keyboard mappings; appearance moved into General
- Dragging a window to the top edge always maximizes it (the thirds option was removed; thirds are on the bottom edge and in Snap Layouts)
- Double-click maximize/restore resizes directly, without the blue preview
- Windows that can't get as small as a zone (minimum size) stay flush with the zone's edge instead of overlapping the neighbour
- **Alt-Tab:** adjustable preview size and app icon size (Settings → Alt-Tab), or scroll / press + / − while the switcher is open
- **Alt-Tab:** hover a preview to select it, click to switch
- **Installer:** releases now ship as a disk image with the familiar "drag into Applications" window; when started from the disk image or Downloads, Paneless offers to move itself into Applications
- **Fix:** previews of windows on another display or desktop were shown tiny in Alt-Tab and Snap Assist
- **Fix:** selecting a window with the mouse in Alt-Tab only worked the first time
- **Fix:** switching to the Paneless window with Alt-Tab from some apps (e.g. Electron apps) selected it but did not bring it to the front

## 0.1.0 – Alpha (2026-12-05)

First alpha for testers.

- Window snapping by dragging to screen edges and corners, with a frosted blue preview
- Keyboard shortcuts for halves, quarters, thirds, two-thirds, maximize, center, restore and moving between displays (all customizable)
- Windows-style repeat presses: ⌃⌥↑↑ maximize, ⌃⌥↓ restore, ⌃⌥←/→ cycles ½ → ⅓ → ⅔
- Snap Assist: fill the remaining space with another window
- Double-click a title bar to maximize / restore (size configurable)
- Alt-Tab switcher with live window previews (⌥ Tab, ⌘ Tab or ⌃ Tab)
- Show Desktop (⌃⌥⌘D): minimize everything, press again to restore in the original order
- Maximize fills the whole screen (optionally covering the Dock) on every display
- Light / Dark / System appearance, launch at login, optional menu bar icon
- Offers to turn off macOS' own edge tiling, which conflicts with drag-to-snap
