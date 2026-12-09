// Paneless – Alt-Tab sizing: screen limits, the preview size that fits, and the geometry of every layout.
// https://github.com/0xUP3K0/paneless · MIT License

import Cocoa

// MARK: - Screen limits

/// The largest the switcher panel may get on a screen, and what that leaves for its content
/// (the panel has 16 pt padding on each side).
struct SwitcherLimits {
    static let panelPadding: CGFloat = 16
    let panel: CGSize

    init(visibleSize s: CGSize) {
        panel = CGSize(width: (s.width * 0.92).rounded(.down), height: (s.height * 0.9).rounded(.down))
    }

    var content: CGSize {
        CGSize(width: max(0, panel.width - 2 * Self.panelPadding),
               height: max(0, panel.height - 2 * Self.panelPadding))
    }

    /// Last line of defence: the panel never gets larger than this, whatever the content asks for.
    func clampPanel(_ size: CGSize) -> CGSize {
        CGSize(width: min(size.width, panel.width), height: min(size.height, panel.height))
    }
}

// MARK: - Arithmetic

/// Width arithmetic for lines of tiles. The layouts size themselves from these numbers (tile sizes are
/// exact), so the panel gets the same size in every layout pass, in the settings preview and in renders.
enum SwitcherMetrics {
    /// How many tiles fit next to each other into `maxWidth`: at least 1, at most `count`.
    static func perLine(_ count: Int, tile: CGFloat, spacing: CGFloat, maxWidth: CGFloat) -> Int {
        guard count > 0 else { return 0 }
        guard maxWidth.isFinite, tile + spacing > 0 else { return count }
        let fit = Int(((maxWidth + spacing + 0.5) / (tile + spacing)).rounded(.down))
        return max(1, min(count, fit))
    }

    /// Tiles per line when `count` tiles are spread evenly over as few lines as fit (5 → 3 + 2, not 4 + 1).
    static func balancedPerLine(_ count: Int, tile: CGFloat, spacing: CGFloat, maxWidth: CGFloat) -> Int {
        let most = perLine(count, tile: tile, spacing: spacing, maxWidth: maxWidth)
        guard most > 0 else { return 0 }
        let lineCount = lines(count, perLine: most)
        return (count + lineCount - 1) / lineCount
    }

    /// Width of one line of `n` tiles.
    static func lineWidth(_ n: Int, tile: CGFloat, spacing: CGFloat) -> CGFloat {
        n > 0 ? CGFloat(n) * tile + CGFloat(n - 1) * spacing : 0
    }

    /// Lines needed for `count` tiles with `perLine` tiles per line.
    static func lines(_ count: Int, perLine: Int) -> Int {
        perLine > 0 ? (count + perLine - 1) / perLine : 0
    }

    /// Greedy line breaking (like text) of items with the given widths. Half a point of tolerance, so a
    /// width computed for exactly these items never wraps the last one. FlowLayout uses the same function.
    static func wrap(_ widths: [CGFloat], spacing: CGFloat, limit: CGFloat) -> [[Int]] {
        var lines: [[Int]] = []
        var line: [Int] = []
        var width: CGFloat = 0
        for (i, w) in widths.enumerated() {
            if line.isEmpty {
                line = [i]
                width = w
            } else if width + spacing + w > limit + 0.5 {
                lines.append(line)
                line = [i]
                width = w
            } else {
                line.append(i)
                width += spacing + w
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }

    static func lineWidth(of line: [Int], widths: [CGFloat], spacing: CGFloat) -> CGFloat {
        line.reduce(CGFloat(0)) { $0 + widths[$1] } + CGFloat(max(0, line.count - 1)) * spacing
    }

    /// The narrowest wrap width that needs no more lines than `maxWidth` does: the lines come out about
    /// equally long instead of a full first line and a lonely last one.
    static func balancedWrapWidth(_ widths: [CGFloat], spacing: CGFloat, maxWidth: CGFloat) -> CGFloat {
        let lineCount = wrap(widths, spacing: spacing, limit: maxWidth).count
        guard lineCount > 1, let widest = widths.max(), widest < maxWidth else { return maxWidth }
        var lo = widest
        var hi = maxWidth
        for _ in 0..<20 {
            let mid = (lo + hi) / 2
            if wrap(widths, spacing: spacing, limit: mid).count <= lineCount { hi = mid } else { lo = mid }
        }
        return min(maxWidth, hi.rounded(.up))
    }
}

/// Keeps a range of the content in view while moving as little as possible (like a scroll view would).
enum ScrollMath {
    static func position(previous: CGFloat, focus: ClosedRange<CGFloat>, viewport: CGFloat,
                         content: CGFloat, margin: CGFloat = 0) -> CGFloat {
        let maxScroll = max(0, content - viewport)
        var p = min(max(previous, 0), maxScroll)
        let lo = focus.lowerBound - margin
        let hi = focus.upperBound + margin
        if hi - lo >= viewport {
            p = lo // taller than the viewport: show its top
        } else if lo < p {
            p = lo
        } else if hi > p + viewport {
            p = hi - viewport
        }
        return min(max(p, 0), maxScroll)
    }
}

// MARK: - Layout geometry

/// Everything the switcher layouts need to know about their size, computed up front from the tile sizes
/// (which are exact). When the content would not fit on the screen, the previews are made smaller, down
/// to a floor, like a real switcher; only then does the content scroll. The live panel, the settings
/// preview and the render harness all use this.
struct SwitcherGeometry {
    // MARK: Constants (the views use the same numbers)

    /// Smallest preview width the switcher shrinks to before it scrolls (grid, groups, tab drawer).
    static let minTileWidth: CGFloat = 104
    /// Same for the small previews in the app rows' filmstrip.
    static let minStripTileWidth: CGFloat = 64
    /// Room for the Screen Recording warning above the content (one line plus spacing).
    static let warningHeight: CGFloat = 30

    /// WindowTile: space between preview and title; title row height without the app icon (12 pt text).
    static let titleSpacing: CGFloat = 6
    static let titleHeight: CGFloat = 16

    static let gridPadding: CGFloat = 8
    static let gridSpacing: CGFloat = 12

    static let groupedTilePadding: CGFloat = 4
    static let groupedTileSpacing: CGFloat = 8
    static let groupSpacing: CGFloat = 12
    static let groupPaddingTop: CGFloat = 8
    static let groupPadding: CGFloat = 10
    static let headerHeight: CGFloat = 28
    static let headerSpacing: CGFloat = 8
    static let cornerRadius: CGFloat = 14
    /// With other apps around, one app's frame (or row) takes at most this share of a line (but always
    /// room for 3 previews): a big app wraps inside its frame instead of pushing the others onto lines
    /// of their own.
    static let groupShare: CGFloat = 0.62

    /// App tabs are this wide, narrower (down to the minimum) when there are many apps.
    static let maxTabWidth: CGFloat = 100
    static let minTabWidth: CGFloat = 68
    static let tabSpacing: CGFloat = 8
    /// Space between a tab's stack picture and its label, and the label's height.
    static let tabLabelSpacing: CGFloat = 6
    static let tabLabelHeight: CGFloat = 16
    static let drawerPadding: CGFloat = 12

    static let stripTilePadding: CGFloat = 3
    static let stripSpacing: CGFloat = 6
    static let appColumnWidth: CGFloat = 150
    static let rowColumnSpacing: CGFloat = 12
    static let rowPaddingV: CGFloat = 8
    static let rowPaddingH: CGFloat = 12
    static let rowSpacing: CGFloat = 6
    /// The app column (name + subtitle) needs about this much height.
    static let rowMinContentHeight: CGFloat = 34

    /// Outer size of a WindowTile: preview (w × 0.62 w), optional title row, padding.
    static func tileSize(width w: CGFloat, padding p: CGFloat, titleHeight t: CGFloat?) -> CGSize {
        let h = (w * 0.62).rounded()
        return CGSize(width: w + 2 * p, height: h + 2 * p + (t.map { titleSpacing + $0 } ?? 0))
    }

    /// App icon in the group headers: one header height for every icon size setting.
    static func headerIconSize(_ iconSize: CGFloat) -> CGFloat {
        min(28, max(16, (iconSize * 0.75).rounded()))
    }

    // MARK: Result

    var layout: AppSettings.AltTabLayout = .grid
    /// Room for the content (the screen limits minus panel padding and warning).
    var limit: CGSize = .zero
    /// Preview width asked for (preview size setting; for app rows the filmstrip's share of it) …
    var requestedTileWidth: CGFloat = 220
    /// … and the width used: smaller when the content would not fit otherwise.
    var tileWidth: CGFloat = 220
    /// App icon next to the grid tiles' titles (never bigger than about a third of the tile).
    var tileIcon: CGFloat = 28
    /// Outer size of the layout's window tiles.
    var tile: CGSize = .zero
    /// The layout block as shown (a scrolling part at its viewport height).
    var size: CGSize = .zero
    /// What the content wanted at the requested preview size (for diagnostics).
    var wantedSize: CGSize = .zero
    /// Full height of the part that can scroll (tabs: the drawer's previews; otherwise everything).
    var contentHeight: CGFloat = 0
    /// Set when that part scrolls: its visible height.
    var viewport: CGFloat? = nil

    // Grid
    var columns = 1
    // App groups
    var wrapWidth: CGFloat = 0
    var groupTilesWidth: [CGFloat] = []
    var groupPerLine: [Int] = []
    var groupTops: [CGFloat] = []
    // App tabs
    var tabWidth: CGFloat = 100
    var tabPadding: CGFloat = 8
    /// Padding + stack picture + spacing + label + padding (90 at full width).
    var tabHeight: CGFloat = 90
    var tabFontSize: CGFloat = 11
    /// All tabs in one line …
    var tabsWidth: CGFloat = 0
    /// … and the part of the bar that is shown: whole tabs only (less than all when the bar scrolls).
    var barWidth: CGFloat = 0
    var visibleTabs = 0
    var drawerTilesWidth: [CGFloat] = []
    var drawerTilesHeight: [CGFloat] = []
    var drawerPerLine: [Int] = []
    // App rows
    var stripPerLine = 1
    var stripWidth: CGFloat = 0
    var rowWidth: CGFloat = 0
    var rowHeights: [CGFloat] = []
    var rowTops: [CGFloat] = []

    var scrolls: Bool { viewport != nil }
    var shrunk: Bool { tileWidth < requestedTileWidth - 0.5 }
    /// The tab bar is wider than the panel and scrolls sideways.
    var tabBarScrolls: Bool { layout == .tabs && tabsWidth > barWidth + 0.5 }
    var tabPitch: CGFloat { tabWidth + Self.tabSpacing }
    var tabStackWidth: CGFloat { tabWidth - 2 * tabPadding }
    private var fits: Bool { size.width <= limit.width + 0.5 && size.height <= limit.height + 0.5 }

    // MARK: Computing

    /// - Parameters:
    ///   - groupCounts: windows per app (grouped layouts).
    ///   - tileWidth: the preview size setting.
    ///   - limit: room for the content.
    static func compute(layout: AppSettings.AltTabLayout, itemCount: Int, groupCounts: [Int],
                        tileWidth requested: CGFloat, iconSize: CGFloat, limit: CGSize) -> SwitcherGeometry {
        let start: CGFloat
        let floor: CGFloat
        if layout == .rows {
            start = max(96, (requested * 0.55).rounded())
            floor = min(start, minStripTileWidth)
        } else {
            start = requested.rounded()
            floor = min(start, minTileWidth)
        }

        func build(_ w: CGFloat) -> SwitcherGeometry {
            var g = SwitcherGeometry()
            g.layout = layout
            g.limit = limit
            g.requestedTileWidth = start
            g.tileWidth = w
            switch layout {
            case .grid: g.buildGrid(itemCount: itemCount, iconSize: iconSize)
            case .groups: g.buildGroups(groupCounts)
            case .tabs: g.buildTabs(groupCounts)
            case .rows: g.buildRows(groupCounts)
            }
            return g
        }

        let wanted = build(start)
        var g = wanted
        var w = start
        // Shrink the previews until everything fits (2 pt steps – cheap, it's only arithmetic).
        while !g.fits && w > floor {
            w = max(floor, w - 2)
            g = build(w)
        }
        g.wantedSize = wanted.size
        if !g.fits { g.scrollVertically() }
        return g
    }

    private mutating func buildGrid(itemCount n: Int, iconSize: CGFloat) {
        tileIcon = min(iconSize, max(16, (tileWidth * 0.35).rounded(.down)))
        tile = Self.tileSize(width: tileWidth, padding: Self.gridPadding, titleHeight: max(Self.titleHeight, tileIcon))
        let s = Self.gridSpacing
        // As many lines as filling them would need, evenly filled (11 → 6 + 5, not 9 + 2).
        columns = max(1, SwitcherMetrics.balancedPerLine(n, tile: tile.width, spacing: s, maxWidth: limit.width))
        let rows = SwitcherMetrics.lines(n, perLine: columns)
        contentHeight = rows > 0 ? CGFloat(rows) * tile.height + CGFloat(rows - 1) * s : 0
        size = CGSize(width: SwitcherMetrics.lineWidth(min(columns, n), tile: tile.width, spacing: s),
                      height: contentHeight)
    }

    /// Tiles of one app spread evenly over as few lines as fit into `maxWidth`.
    private func appTiles(_ count: Int, maxWidth: CGFloat) -> (perLine: Int, width: CGFloat, height: CGFloat) {
        let ts = Self.groupedTileSpacing
        let per = max(1, SwitcherMetrics.balancedPerLine(count, tile: tile.width, spacing: ts, maxWidth: maxWidth))
        let lines = SwitcherMetrics.lines(count, perLine: per)
        let width = SwitcherMetrics.lineWidth(min(per, count), tile: tile.width, spacing: ts)
        let height = lines > 0 ? CGFloat(lines) * tile.height + CGFloat(lines - 1) * ts : 0
        return (per, width, height)
    }

    private mutating func buildGroups(_ counts: [Int]) {
        tile = Self.tileSize(width: tileWidth, padding: Self.groupedTilePadding, titleHeight: Self.titleHeight)
        // A big app wraps inside its own frame (padding on both sides plus the border) instead of
        // overflowing – or, with other apps around, instead of taking a whole line (see groupShare).
        let frameExtra = 2 * Self.groupPadding + 2
        let innerMax = shareLimit(full: limit.width - frameExtra, extra: frameExtra, tile: tile.width,
                                  spacing: Self.groupedTileSpacing, apps: counts.count)
        var boxWidths: [CGFloat] = []
        var boxHeights: [CGFloat] = []
        groupTilesWidth = []
        groupPerLine = []
        for c in counts {
            let t = appTiles(c, maxWidth: innerMax)
            groupPerLine.append(t.perLine)
            groupTilesWidth.append(t.width)
            boxWidths.append(t.width + 2 * Self.groupPadding)
            boxHeights.append(Self.groupPaddingTop + Self.headerHeight + Self.headerSpacing + t.height + Self.groupPadding)
        }
        wrapWidth = SwitcherMetrics.balancedWrapWidth(boxWidths, spacing: Self.groupSpacing, maxWidth: limit.width)
        let lines = SwitcherMetrics.wrap(boxWidths, spacing: Self.groupSpacing, limit: wrapWidth)
        groupTops = Array(repeating: 0, count: counts.count)
        var y: CGFloat = 0
        var width: CGFloat = 0
        for (k, line) in lines.enumerated() {
            if k > 0 { y += Self.groupSpacing }
            for i in line { groupTops[i] = y }
            y += line.map { boxHeights[$0] }.max() ?? 0
            width = max(width, SwitcherMetrics.lineWidth(of: line, widths: boxWidths, spacing: Self.groupSpacing))
        }
        contentHeight = y
        size = CGSize(width: width, height: y)
    }

    private mutating func buildTabs(_ counts: [Int]) {
        tile = Self.tileSize(width: tileWidth, padding: Self.groupedTilePadding, titleHeight: Self.titleHeight)
        let n = counts.count
        let s = Self.tabSpacing
        // Many apps: narrower tabs first (smaller picture and label) …
        if n > 0 && SwitcherMetrics.lineWidth(n, tile: Self.maxTabWidth, spacing: s) > limit.width + 0.5 {
            let fit = ((limit.width - CGFloat(n - 1) * s) / CGFloat(n)).rounded(.down)
            tabWidth = max(Self.minTabWidth, min(Self.maxTabWidth, fit))
        } else {
            tabWidth = Self.maxTabWidth
        }
        tabPadding = tabWidth >= 84 ? 8 : 6
        tabFontSize = tabWidth >= 84 ? 11 : 10
        tabHeight = 2 * tabPadding + (tabStackWidth * 0.62).rounded() + Self.tabLabelSpacing + Self.tabLabelHeight
        tabsWidth = SwitcherMetrics.lineWidth(n, tile: tabWidth, spacing: s)
        // … and only if even the narrowest don't fit, the bar scrolls – showing whole tabs only.
        visibleTabs = tabsWidth > limit.width + 0.5
            ? SwitcherMetrics.perLine(n, tile: tabWidth, spacing: s, maxWidth: limit.width)
            : n
        barWidth = SwitcherMetrics.lineWidth(visibleTabs, tile: tabWidth, spacing: s)
        let innerMax = limit.width - 2 * Self.drawerPadding - 2
        drawerTilesWidth = []
        drawerTilesHeight = []
        drawerPerLine = []
        for c in counts {
            let t = appTiles(c, maxWidth: innerMax)
            drawerPerLine.append(t.perLine)
            drawerTilesWidth.append(t.width)
            drawerTilesHeight.append(t.height)
        }
        // Bar and drawer share one width; the drawer is as tall as the app with the most windows, so the
        // panel keeps its size while switching apps.
        let drawerWidth = (drawerTilesWidth.max() ?? 0) + 2 * Self.drawerPadding
        contentHeight = drawerTilesHeight.max() ?? 0
        size = CGSize(width: min(limit.width, max(barWidth, drawerWidth)),
                      height: tabHeight + 2 * Self.drawerPadding + contentHeight)
    }

    private mutating func buildRows(_ counts: [Int]) {
        tile = Self.tileSize(width: tileWidth, padding: Self.stripTilePadding, titleHeight: nil)
        let rowExtra = 2 * Self.rowPaddingH + Self.appColumnWidth + Self.rowColumnSpacing + 2
        let stripMax = shareLimit(full: limit.width - rowExtra, extra: rowExtra, tile: tile.width,
                                  spacing: Self.stripSpacing, apps: counts.count)
        // Every row is as wide as the widest one; a long filmstrip is spread evenly over its lines.
        stripPerLine = max(1, SwitcherMetrics.balancedPerLine(counts.max() ?? 1, tile: tile.width,
                                                              spacing: Self.stripSpacing, maxWidth: stripMax))
        stripWidth = SwitcherMetrics.lineWidth(stripPerLine, tile: tile.width, spacing: Self.stripSpacing)
        rowWidth = 2 * Self.rowPaddingH + Self.appColumnWidth + Self.rowColumnSpacing + stripWidth
        rowHeights = counts.map { c -> CGFloat in
            let lines = SwitcherMetrics.lines(c, perLine: stripPerLine)
            let strip = lines > 0 ? CGFloat(lines) * tile.height + CGFloat(lines - 1) * Self.stripSpacing : 0
            return 2 * Self.rowPaddingV + max(Self.rowMinContentHeight, strip)
        }
        rowTops = []
        var y: CGFloat = 0
        for (k, h) in rowHeights.enumerated() {
            if k > 0 { y += Self.rowSpacing }
            rowTops.append(y)
            y += h
        }
        contentHeight = y
        size = CGSize(width: rowWidth, height: y)
    }

    /// Room for one app's previews: `full`, or – with other apps around – its share of a line (see
    /// groupShare, `extra` being the frame around the previews), but never less than 3 previews.
    private func shareLimit(full: CGFloat, extra: CGFloat, tile: CGFloat, spacing: CGFloat, apps: Int) -> CGFloat {
        guard apps > 1 else { return full }
        let share = (limit.width * Self.groupShare).rounded(.down) - extra
        return min(full, max(SwitcherMetrics.lineWidth(3, tile: tile, spacing: spacing), share))
    }

    /// Even the smallest previews don't fit: the content scrolls in a viewport as tall as the limit.
    private mutating func scrollVertically() {
        if layout == .tabs {
            let fixed = tabHeight + 2 * Self.drawerPadding
            let visible = max(tile.height, limit.height - fixed)
            viewport = visible
            size.height = fixed + visible
        } else {
            viewport = max(1, limit.height)
            size.height = max(1, limit.height)
        }
    }

    // MARK: Keeping the selection in view

    /// Vertical range of the selected window in the scrolling content, with its app's header (or whole
    /// row) when that fits the viewport too.
    func focusRange(selected: Int, groups: [Range<Int>], margin: CGFloat = 6) -> ClosedRange<CGFloat> {
        let group = groups.firstIndex { $0.contains(selected) }
        let visible = viewport ?? .greatestFiniteMagnitude
        switch layout {
        case .grid:
            let top = CGFloat(selected / max(1, columns)) * (tile.height + Self.gridSpacing)
            return top...(top + tile.height)
        case .groups:
            guard let g = group, g < groupTops.count, g < groupPerLine.count else { return 0...0 }
            let line = (selected - groups[g].lowerBound) / max(1, groupPerLine[g])
            let tileTop = groupTops[g] + Self.groupPaddingTop + Self.headerHeight + Self.headerSpacing
                + CGFloat(line) * (tile.height + Self.groupedTileSpacing)
            let tileBottom = tileTop + tile.height
            if tileBottom - groupTops[g] + 2 * margin > visible { return tileTop...tileBottom }
            return groupTops[g]...tileBottom
        case .tabs:
            guard let g = group, g < drawerPerLine.count else { return 0...0 }
            let line = (selected - groups[g].lowerBound) / max(1, drawerPerLine[g])
            let top = CGFloat(line) * (tile.height + Self.groupedTileSpacing)
            return top...(top + tile.height)
        case .rows:
            guard let g = group, g < rowTops.count, g < rowHeights.count else { return 0...0 }
            let top = rowTops[g]
            let bottom = top + rowHeights[g]
            if bottom - top + 2 * margin > visible {
                let line = (selected - groups[g].lowerBound) / max(1, stripPerLine)
                let tileTop = top + Self.rowPaddingV + CGFloat(line) * (tile.height + Self.stripSpacing)
                return tileTop...(tileTop + tile.height)
            }
            return top...bottom
        }
    }
}
