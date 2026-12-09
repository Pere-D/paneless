// Paneless – Alt-Tab layouts: the classic grid and the ones grouped by app (app groups, app tabs, app rows).
// https://github.com/0xUP3K0/paneless · MIT License

import Cocoa
import SwiftUI

// MARK: - Shared building blocks

/// Wraps its subviews into lines, like text, at `maxWidth`; lines are top-aligned. It is as wide as its
/// widest line and never wider than `maxWidth`. The proposal is ignored on purpose: AppKit also measures
/// with tiny widths (minimum size), and wrapping tighter then made the panel ask for a height several
/// times too large, so the window grew off the bottom of the screen. Uses the same line breaking as
/// SwitcherGeometry, so the computed sizes match.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8
    var maxWidth: CGFloat
    /// Centre every line (otherwise lines start at the leading edge).
    var centered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let widths = sizes.map { $0.width }
        let lines = layoutLines(widths, proposal: proposal)
        let width = lines.map { SwitcherMetrics.lineWidth(of: $0, widths: widths, spacing: spacing) }.max() ?? 0
        let height = lines.map { lineHeight($0, sizes) }.reduce(0, +) + CGFloat(max(0, lines.count - 1)) * lineSpacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let widths = sizes.map { $0.width }
        var y = bounds.minY
        for line in layoutLines(widths, proposal: proposal) {
            var x = bounds.minX
            if centered {
                let w = SwitcherMetrics.lineWidth(of: line, widths: widths, spacing: spacing)
                x += ((bounds.width - w) / 2).rounded(.down)
            }
            for i in line {
                subviews[i].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(sizes[i]))
                x += sizes[i].width + spacing
            }
            y += lineHeight(line, sizes) + lineSpacing
        }
    }

    private func lineHeight(_ line: [Int], _ sizes: [CGSize]) -> CGFloat {
        line.map { sizes[$0].height }.max() ?? 0
    }

    /// Lines wrapped at `maxWidth`, whatever width is proposed (see above): the layout never reflows, so
    /// its height always matches the one the panel was sized for.
    private func layoutLines(_ widths: [CGFloat], proposal: ProposedViewSize) -> [[Int]] {
        SwitcherMetrics.wrap(widths, spacing: spacing, limit: maxWidth)
    }
}

enum SwitcherColors {
    /// Fill of the open app tab and its drawer. Opaque, so the open tab can cover the drawer's top
    /// border; follows light / dark mode (including Paneless' own appearance setting).
    static let drawer = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x2C / 255.0, green: 0x2C / 255.0, blue: 0x2F / 255.0, alpha: 1)
            : NSColor(srgbRed: 0xEC / 255.0, green: 0xEC / 255.0, blue: 0xEF / 255.0, alpha: 1)
    })
}

/// A window preview inside an app group, drawer or row: the grid's tile without the app icon (the app
/// is shown once per group), reported for mouse hit-testing. Only call it with a valid index.
@MainActor
func groupedWindowTile(_ model: SwitcherModel, _ idx: Int, width: CGFloat, showsTitle: Bool = true,
                       padding: CGFloat, reportsHits: Bool = true) -> some View {
    let item = model.items[idx]
    return WindowTile(item: item, thumbnail: model.thumbnails[item.id], width: width,
                      selected: idx == model.selected, showsIcon: false, showsTitle: showsTitle, padding: padding,
                      titleHeight: showsTitle ? SwitcherGeometry.titleHeight : nil)
        .switcherHitTarget(reportsHits ? SwitcherHitTarget.window(idx) : nil)
}

/// A rectangle reaching `slack` points beyond the left and right edge: clips scrolled content at the top
/// and bottom only, so borders at the sides stay whole.
struct SideSlackRectangle: Shape {
    var slack: CGFloat = 2

    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: -slack, dy: 0))
    }
}

/// Shows content that is taller than the room it has: a viewport that follows the selection (moving as
/// little as possible) with a slim position indicator. Driven by the layout geometry instead of a
/// ScrollView, so the live panel, the settings preview and renders show exactly the same state – and the
/// scroll wheel stays free for resizing the previews.
@MainActor
struct VerticalScroller<Content: View>: View {
    let width: CGFloat
    let viewport: CGFloat
    let contentHeight: CGFloat
    /// Range of the content (without inset) to keep in view.
    let focus: ClosedRange<CGFloat>
    let content: Content
    @State private var offset: CGFloat = 0

    /// Room above and below the content, so the borders at its ends aren't cut.
    private static var inset: CGFloat { 2 }

    init(width: CGFloat, viewport: CGFloat, contentHeight: CGFloat, focus: ClosedRange<CGFloat>,
         @ViewBuilder content: () -> Content) {
        self.width = width
        self.viewport = viewport
        self.contentHeight = contentHeight
        self.focus = focus
        self.content = content()
    }

    var body: some View {
        let inset = Self.inset
        let total = contentHeight + 2 * inset
        let maxScroll = max(0, total - viewport)
        let y = ScrollMath.position(previous: offset,
                                    focus: (focus.lowerBound + inset)...(focus.upperBound + inset),
                                    viewport: viewport, content: total, margin: 6)
        GeometryReader { geo in
            content
                .frame(width: width, height: contentHeight, alignment: .top)
                .padding(.vertical, inset)
                .offset(y: -y)
                // Only the visible part can be hovered or clicked.
                .environment(\.switcherHitClip, geo.frame(in: .named("switcher")))
        }
        .frame(width: width, height: viewport)
        .clipShape(SideSlackRectangle(slack: 2))
        .overlay(alignment: .topTrailing) {
            if maxScroll > 0 {
                let barHeight = max(24, viewport * viewport / total)
                Capsule()
                    .fill(Color.primary.opacity(0.25))
                    .frame(width: 3, height: barHeight)
                    .offset(x: 8, y: (viewport - barHeight) * (y / maxScroll)) // in the panel's margin
            }
        }
        .onChange(of: y) { _, newValue in offset = newValue }
    }
}

// MARK: - Grid (classic)

/// All windows side by side, most recently used first.
@MainActor
struct GridLayoutView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        let g = model.geometry
        if let viewport = g.viewport {
            VerticalScroller(width: g.size.width, viewport: viewport, contentHeight: g.contentHeight,
                             focus: g.focusRange(selected: model.selected, groups: model.groups)) {
                grid(g)
            }
        } else {
            grid(g)
        }
    }

    private func grid(_ g: SwitcherGeometry) -> some View {
        VStack(spacing: SwitcherGeometry.gridSpacing) {
            ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: SwitcherGeometry.gridSpacing) {
                    ForEach(row, id: \.self) { idx in
                        if idx < model.items.count { tile(idx, g) }
                    }
                }
            }
        }
    }

    private func tile(_ idx: Int, _ g: SwitcherGeometry) -> some View {
        let item = model.items[idx]
        return WindowTile(item: item, thumbnail: model.thumbnails[item.id], width: g.tileWidth,
                          selected: idx == model.selected, iconSize: g.tileIcon,
                          titleHeight: max(SwitcherGeometry.titleHeight, g.tileIcon))
            .switcherHitTarget(.window(idx))
    }
}

// MARK: - App groups

/// Every app in its own frame with its windows; the frames wrap into evenly filled, centred lines.
@MainActor
struct AppGroupsLayoutView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        let g = model.geometry
        if let viewport = g.viewport {
            VerticalScroller(width: g.size.width, viewport: viewport, contentHeight: g.contentHeight,
                             focus: g.focusRange(selected: model.selected, groups: model.groups)) {
                boxes(g)
            }
        } else {
            boxes(g)
        }
    }

    private func boxes(_ g: SwitcherGeometry) -> some View {
        let active = model.selectedGroup
        let flow = FlowLayout(spacing: SwitcherGeometry.groupSpacing, lineSpacing: SwitcherGeometry.groupSpacing,
                              maxWidth: g.wrapWidth, centered: true)
        return flow {
            ForEach(model.groups.indices, id: \.self) { i in
                groupBox(i, g: g, isActive: i == active)
            }
        }
    }

    private func groupBox(_ i: Int, g: SwitcherGeometry, isActive: Bool) -> some View {
        let indices = model.indices(of: i)
        let tilesWidth = i < g.groupTilesWidth.count ? g.groupTilesWidth[i] : g.tile.width
        let tiles = FlowLayout(spacing: SwitcherGeometry.groupedTileSpacing,
                               lineSpacing: SwitcherGeometry.groupedTileSpacing, maxWidth: tilesWidth)
        return VStack(alignment: .leading, spacing: SwitcherGeometry.headerSpacing) {
            // As wide as the previews (a long app name is truncated) and always the same height.
            header(i, count: indices.count)
                .frame(width: tilesWidth, height: SwitcherGeometry.headerHeight, alignment: .leading)
            tiles {
                ForEach(indices, id: \.self) { idx in
                    groupedWindowTile(model, idx, width: g.tileWidth, padding: SwitcherGeometry.groupedTilePadding)
                }
            }
        }
        .padding(.top, SwitcherGeometry.groupPaddingTop)
        .padding([.leading, .trailing, .bottom], SwitcherGeometry.groupPadding)
        .appFrame(tint: model.appTint(of: i), isActive: isActive)
        // The whole frame: a click on the header (or between the previews) selects the app.
        .switcherHitTarget(.group(i))
    }

    private func header(_ i: Int, count: Int) -> some View {
        let side = SwitcherGeometry.headerIconSize(model.iconSize)
        return HStack(spacing: 7) {
            if let icon = model.appIcon(of: i) {
                Image(nsImage: icon).resizable().frame(width: side, height: side)
            }
            Text(model.appName(of: i))
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if count >= 2 {
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.10)))
                    .fixedSize() // the name gives way, never the count
            }
        }
    }
}

// MARK: - App tabs

/// App tab picture: the app's first window, with one or two cards behind it when it has more windows.
@MainActor
struct AppTabStack: View {
    let thumbnail: NSImage?
    let icon: NSImage?
    let windowCount: Int
    var width: CGFloat = 84
    /// How far each card behind the picture is shifted (it must stay within the tab's padding).
    var step: CGFloat = 3

    var body: some View {
        let w = width
        let h = (w * 0.62).rounded()
        let card = RoundedRectangle(cornerRadius: 6, style: .continuous)
        ZStack {
            if windowCount >= 3 {
                card.fill(Color.primary.opacity(0.14)).frame(width: w, height: h).offset(x: 2 * step, y: -2 * step)
            }
            if windowCount >= 2 {
                card.fill(Color.primary.opacity(0.22)).frame(width: w, height: h).offset(x: step, y: -step)
            }
            if let img = thumbnail {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: w, height: h)
                    .clipShape(card)
            } else {
                card.fill(Color.primary.opacity(0.10))
                    .frame(width: w, height: h)
                    .overlay {
                        if let icon {
                            Image(nsImage: icon).resizable().frame(width: h * 0.7, height: h * 0.7)
                        }
                    }
            }
        }
        .frame(width: w, height: h)
    }
}

/// Outline of the open app tab: left, top and right edge only, so the tab flows into the drawer.
struct OpenTabOutline: Shape {
    var radius: CGFloat = 14
    /// The side edges stop this far above the bottom (where the drawer's top border is).
    var bottomInset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height / 2)
        let bottom = rect.maxY - bottomInset
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: bottom))
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                 tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: r)
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                 tangent2End: CGPoint(x: rect.maxX, y: bottom), radius: r)
        p.addLine(to: CGPoint(x: rect.maxX, y: bottom))
        return p
    }
}

/// Mask that fades the content out towards the leading and/or trailing edge (only its alpha counts).
struct EdgeFadeMask: View {
    let leading: Bool
    let trailing: Bool
    var length: CGFloat = 28

    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [Color.primary.opacity(leading ? 0 : 1), Color.primary],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: length)
            Color.primary
            LinearGradient(colors: [Color.primary, Color.primary.opacity(trailing ? 0 : 1)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: length)
        }
    }
}

/// A bar with one tab per app; below it a drawer with the open app's windows.
@MainActor
struct AppTabsLayoutView: View {
    @ObservedObject var model: SwitcherModel
    /// First tab shown when the bar scrolls (whole tabs only); moves as little as possible.
    @State private var barFirst = 0

    /// The open tab reaches this far into the drawer, covering the drawer's top border below it.
    private static let overlap: CGFloat = 1

    init(model: SwitcherModel) {
        _model = ObservedObject(wrappedValue: model)
    }

    var body: some View {
        if !model.groups.isEmpty {
            barAndDrawer
        }
    }

    @ViewBuilder
    private var barAndDrawer: some View {
        let g = model.geometry
        let count = model.groups.count
        let open = min(model.selectedGroup ?? 0, count - 1)
        let width = g.size.width
        let first = firstVisibleTab(open: open, count: count, g: g)
        // Where the open tab sits above the drawer: the visible part of the bar is centred over it.
        // When the tab touches the drawer's leading / trailing edge (e.g. the first / last tab of a full
        // bar), that top corner of the drawer is square, so the open tab and the drawer join cleanly.
        let rowStart = (width - g.barWidth) / 2 - CGFloat(first) * g.tabPitch
        let openMinX = rowStart + CGFloat(open) * g.tabPitch
        let squareLeading = openMinX < SwitcherGeometry.cornerRadius
        let squareTrailing = width - (openMinX + g.tabWidth) < SwitcherGeometry.cornerRadius
        VStack(spacing: 0) {
            bar(open: open, first: first, g: g)
                .frame(width: width)
                .padding(.bottom, -Self.overlap)
                .zIndex(1) // the open tab is drawn over the drawer's top border
            drawer(open: open, g: g, squareLeading: squareLeading, squareTrailing: squareTrailing)
        }
        .onChange(of: open) { _, newOpen in
            barFirst = firstVisibleTab(open: newOpen, count: count, g: g)
        }
    }

    /// First tab shown when the bar scrolls: keeps the open tab – and, when at least 3 tabs fit, its
    /// neighbours, so it never sits under an edge fade – in view, moving as little as possible.
    private func firstVisibleTab(open: Int, count: Int, g: SwitcherGeometry) -> Int {
        let shown = g.visibleTabs
        guard g.tabBarScrolls, shown > 0, count > shown else { return 0 }
        let margin = shown >= 3 ? 1 : 0
        let lo = max(0, open - margin)
        let hi = min(count - 1, open + margin)
        var first = min(max(barFirst, 0), count - shown)
        if lo < first { first = lo }
        if hi > first + shown - 1 { first = hi - shown + 1 }
        return min(max(first, 0), count - shown)
    }

    // MARK: Bar

    @ViewBuilder
    private func bar(open: Int, first: Int, g: SwitcherGeometry) -> some View {
        let height = g.tabHeight + Self.overlap
        if g.tabBarScrolls {
            // Even the narrowest tabs don't fit: the bar shows whole tabs and scrolls by tabs (driven by
            // the selection – the scroll wheel resizes the previews). A soft fade marks each side with
            // more tabs. Tabs outside the visible part can't be hovered or clicked (hit clip).
            let fadeLeading = first > 0
            let fadeTrailing = first + g.visibleTabs < model.groups.count
            GeometryReader { geo in
                tabRow(open: open, g: g)
                    .fixedSize()
                    .offset(x: -CGFloat(first) * g.tabPitch)
                    .environment(\.switcherHitClip, geo.frame(in: .named("switcher")))
            }
            .frame(width: g.barWidth, height: height)
            .mask {
                // 1 pt of slack, so the borders at an edge without a fade stay whole.
                EdgeFadeMask(leading: fadeLeading, trailing: fadeTrailing, length: min(28, g.tabWidth * 0.4))
                    .padding(-1)
            }
        } else {
            tabRow(open: open, g: g)
                .frame(height: height)
        }
    }

    private func tabRow(open: Int, g: SwitcherGeometry) -> some View {
        HStack(alignment: .bottom, spacing: SwitcherGeometry.tabSpacing) {
            ForEach(model.groups.indices, id: \.self) { i in
                tab(i, isOpen: i == open, g: g)
            }
        }
    }

    private func tab(_ i: Int, isOpen: Bool, g: SwitcherGeometry) -> some View {
        let indices = model.indices(of: i)
        let first = indices.first.map { model.items[$0] }
        let icon = model.appIcon(of: i)
        let inner = g.tabStackWidth
        return VStack(spacing: SwitcherGeometry.tabLabelSpacing) {
            AppTabStack(thumbnail: first.flatMap { model.thumbnails[$0.id] }, icon: first?.icon ?? icon,
                        windowCount: indices.count, width: inner, step: g.tabPadding >= 8 ? 3 : 2)
            HStack(spacing: 4) {
                if let icon {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                }
                Text(model.appName(of: i))
                    .font(.system(size: g.tabFontSize, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(isOpen ? Color.primary : Color.secondary)
            }
            .frame(width: inner, height: SwitcherGeometry.tabLabelHeight)
        }
        .padding(g.tabPadding)
        .frame(width: g.tabWidth, height: g.tabHeight + Self.overlap, alignment: .top)
        .background(tabBackground(isOpen: isOpen, hovered: model.hoveredGroup == i))
        .switcherHitTarget(.tab(i))
    }

    @ViewBuilder
    private func tabBackground(isOpen: Bool, hovered: Bool) -> some View {
        let r = SwitcherGeometry.cornerRadius
        if isOpen {
            // Circular corners like the outline (a hand-drawn open path), so fill and border match exactly.
            UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: 0,
                                   bottomTrailingRadius: 0, topTrailingRadius: r, style: .circular)
                .fill(SwitcherColors.drawer)
                .overlay(OpenTabOutline(radius: r, bottomInset: Self.overlap / 2)
                    .stroke(Color.primary.opacity(0.35), lineWidth: 1))
        } else if hovered {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .padding(.bottom, Self.overlap)
        }
    }

    // MARK: Drawer

    private func drawer(open: Int, g: SwitcherGeometry, squareLeading: Bool, squareTrailing: Bool) -> some View {
        let r = SwitcherGeometry.cornerRadius
        let shape = UnevenRoundedRectangle(topLeadingRadius: squareLeading ? 0 : r, bottomLeadingRadius: r,
                                           bottomTrailingRadius: r, topTrailingRadius: squareTrailing ? 0 : r,
                                           style: .continuous)
        let inner = g.size.width - 2 * SwitcherGeometry.drawerPadding
        return drawerContent(open: open, g: g, width: inner)
            .frame(width: inner)
            .padding(SwitcherGeometry.drawerPadding)
            .background(shape.fill(SwitcherColors.drawer))
            .overlay(shape.stroke(Color.primary.opacity(0.35), lineWidth: 1))
    }

    @ViewBuilder
    private func drawerContent(open: Int, g: SwitcherGeometry, width: CGFloat) -> some View {
        if let viewport = g.viewport {
            // Too many windows for the screen even with small previews: only the open app's previews, in
            // a viewport that keeps the selection in view.
            let height = open < g.drawerTilesHeight.count ? g.drawerTilesHeight[open] : 0
            VerticalScroller(width: width, viewport: viewport, contentHeight: height,
                             focus: g.focusRange(selected: model.selected, groups: model.groups)) {
                drawerTiles(open, g: g, isOpen: true)
            }
        } else {
            ZStack(alignment: .top) {
                // Every app's previews are laid out, only the open app's are shown and hit-tested: the
                // drawer (and the panel) keeps its size while switching apps instead of jumping around.
                ForEach(model.groups.indices, id: \.self) { i in
                    drawerTiles(i, g: g, isOpen: i == open)
                        .opacity(i == open ? 1 : 0)
                        .allowsHitTesting(i == open)
                        .accessibilityHidden(i != open)
                }
            }
            .frame(width: width, height: g.contentHeight, alignment: .top)
        }
    }

    private func drawerTiles(_ i: Int, g: SwitcherGeometry, isOpen: Bool) -> some View {
        let tilesWidth = i < g.drawerTilesWidth.count ? g.drawerTilesWidth[i] : g.tile.width
        let tiles = FlowLayout(spacing: SwitcherGeometry.groupedTileSpacing,
                               lineSpacing: SwitcherGeometry.groupedTileSpacing, maxWidth: tilesWidth, centered: true)
        return tiles {
            ForEach(model.indices(of: i), id: \.self) { idx in
                groupedWindowTile(model, idx, width: g.tileWidth, padding: SwitcherGeometry.groupedTilePadding,
                                  reportsHits: isOpen)
            }
        }
    }
}

// MARK: - App rows

/// One framed row per app: the app on the left, its windows as a filmstrip of small previews.
@MainActor
struct AppRowsLayoutView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        let g = model.geometry
        if let viewport = g.viewport {
            VerticalScroller(width: g.rowWidth, viewport: viewport, contentHeight: g.contentHeight,
                             focus: g.focusRange(selected: model.selected, groups: model.groups)) {
                rowStack(g)
            }
        } else {
            rowStack(g)
        }
    }

    private func rowStack(_ g: SwitcherGeometry) -> some View {
        let active = model.selectedGroup
        return VStack(spacing: SwitcherGeometry.rowSpacing) {
            ForEach(model.groups.indices, id: \.self) { i in
                row(i, g: g, isActive: i == active)
            }
        }
    }

    private func row(_ i: Int, g: SwitcherGeometry, isActive: Bool) -> some View {
        let indices = model.indices(of: i)
        let height = i < g.rowHeights.count ? g.rowHeights[i] : SwitcherGeometry.rowMinContentHeight
        let strip = FlowLayout(spacing: SwitcherGeometry.stripSpacing, lineSpacing: SwitcherGeometry.stripSpacing,
                               maxWidth: g.stripWidth)
        return HStack(spacing: SwitcherGeometry.rowColumnSpacing) {
            appColumn(i, indices: indices, isActive: isActive)
                .frame(width: SwitcherGeometry.appColumnWidth, alignment: .leading)
            strip {
                ForEach(indices, id: \.self) { idx in
                    groupedWindowTile(model, idx, width: g.tileWidth, showsTitle: false,
                                      padding: SwitcherGeometry.stripTilePadding)
                }
            }
            .frame(width: g.stripWidth, alignment: .leading)
        }
        .padding(.horizontal, SwitcherGeometry.rowPaddingH)
        .frame(width: g.rowWidth, height: height, alignment: .leading)
        .appFrame(tint: model.appTint(of: i), isActive: isActive)
        // The whole row: a click on the app column (or between the previews) selects the app.
        .switcherHitTarget(.group(i))
    }

    private func appColumn(_ i: Int, indices: [Int], isActive: Bool) -> some View {
        let subtitle: String
        if isActive, let item = model.selectedItem {
            subtitle = item.displayTitle
        } else if indices.count >= 2 {
            subtitle = "\(indices.count) windows"
        } else {
            subtitle = indices.first.map { model.items[$0].displayTitle } ?? ""
        }
        return HStack(spacing: 8) {
            if let icon = model.appIcon(of: i) {
                Image(nsImage: icon).resizable().frame(width: 24, height: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(model.appName(of: i))
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(isActive ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }
}
