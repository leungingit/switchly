//
//  DockLayoutSpec.swift
//  Switchly
//
//  How the Dock preview arranges one app's window cards. The panel renders
//  and sizes itself from a DockLayoutSpec only; DockPreviewLayout is just the
//  user-facing preset list that maps onto it.
//

import CoreGraphics
import Foundation

/// Built-in Dock preview arrangements the user can pick in Preferences.
enum DockPreviewLayout: String, Codable, CaseIterable, Hashable {
    /// Historical behaviour: one row, scrolling sideways.
    case horizontal
    /// One column, scrolling vertically.
    case vertical
    /// Wrapped rows of `DockLayoutSpec.gridColumns`, scrolling vertically.
    case grid

    /// Localization key for the Preferences picker.
    var title: String {
        switch self {
        case .horizontal: return "Layout Horizontal"
        case .vertical: return "Layout Vertical"
        case .grid: return "Layout Grid"
        }
    }

    var spec: DockLayoutSpec {
        switch self {
        case .horizontal: return DockLayoutSpec(axis: .horizontal)
        case .vertical: return DockLayoutSpec(axis: .vertical)
        case .grid: return DockLayoutSpec(axis: .vertical, lanes: DockLayoutSpec.gridColumns)
        }
    }

    /// Falls back to the historical row so an unknown stored value never
    /// changes what the user sees.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = DockPreviewLayout(rawValue: raw) ?? .horizontal
    }
}

/// Parameters that fully describe a card arrangement.
struct DockLayoutSpec: Equatable {
    enum Axis: Equatable {
        /// Cards flow left to right in a single row.
        case horizontal
        /// Cards fill `lanes` columns top to bottom.
        case vertical
    }

    static let gridColumns = 3

    let axis: Axis
    /// Columns for the vertical axis. The horizontal axis is always one row.
    let lanes: Int
    let spacing: CGFloat

    init(axis: Axis, lanes: Int = 1, spacing: CGFloat = 10) {
        self.axis = axis
        self.lanes = axis == .horizontal ? 1 : max(lanes, 1)
        self.spacing = spacing
    }

    /// Columns actually used for `count` cards (never more than the cards).
    func columns(for count: Int) -> Int {
        axis == .horizontal ? max(count, 1) : max(min(lanes, count), 1)
    }
}

/// The screen edge the Dock sits on, as stored in `com.apple.dock` `orientation`.
enum DockEdge: String {
    case bottom, left, right

    init(orientation: String?) { self = orientation.flatMap(DockEdge.init(rawValue:)) ?? .bottom }

    var isVertical: Bool { self != .bottom }
}

/// The geometry of the screen the Dock is on, in AppKit coordinates.
struct DockScreenGeometry: Equatable {
    let frame: CGRect
    let visibleFrame: CGRect
    /// Height of the primary display; Accessibility frames count down from its top.
    let primaryHeight: CGFloat
    let edge: DockEdge
    let autohide: Bool
}

/// Panel sizing for a Dock preview layout. Pure so it can be unit tested.
enum DockPanelMetrics {
    /// 只比较面板实际使用的锚点分量；底部 Dock 忽略 AX 纵坐标，侧边 Dock 忽略横坐标，均忽略亚像素抖动。
    static func sameAnchor(_ lhs: CGRect, _ rhs: CGRect, edge: DockEdge = .bottom) -> Bool {
        edge.isVertical
            ? abs(lhs.midY - rhs.midY) <= 0.5 && abs(lhs.width - rhs.width) <= 0.5
            : abs(lhs.midX - rhs.midX) <= 0.5 && abs(lhs.height - rhs.height) <= 0.5
    }
    static let dockGap: CGFloat = 8
    /// An auto-hidden Dock is not subtracted from `visibleFrame`.
    static let autohideDockThickness: CGFloat = 80

    /// The part of the screen a panel may cover: everything beyond the Dock.
    /// Magnification lifts the hovered icon above the resting Dock, so
    /// whichever is thicker counts.
    static func panelArea(iconSize: CGSize, on screen: DockScreenGeometry) -> CGRect {
        let full = screen.frame
        var area = screen.visibleFrame
        let resting = screen.autohide ? autohideDockThickness : 0
        switch screen.edge {
        case .bottom:
            let start = max(area.minY, full.minY + max(resting, iconSize.height)) + dockGap
            area = CGRect(x: area.minX, y: start, width: area.width, height: max(1, area.maxY - start))
        case .left:
            let start = max(area.minX, full.minX + max(resting, iconSize.width)) + dockGap
            area = CGRect(x: start, y: area.minY, width: max(1, area.maxX - start), height: area.height)
        case .right:
            let end = min(area.maxX, full.maxX - max(resting, iconSize.width)) - dockGap
            area.size.width = max(1, end - area.minX)
        }
        return area
    }

    /// `panelSize` keeps `screenMargin` free. The panel already starts beyond
    /// the Dock, so only the far edge still needs a gap.
    static func sizingArea(iconSize: CGSize, on screen: DockScreenGeometry) -> CGSize {
        let area = panelArea(iconSize: iconSize, on: screen)
        let slack = screenMargin - dockGap
        return CGSize(width: min(screen.visibleFrame.width, area.width + slack),
                      height: min(screen.visibleFrame.height, area.height + slack))
    }

    /// Centres the panel on the icon along the Dock and keeps it on screen.
    static func panelFrame(size: CGSize, iconFrame: CGRect, on screen: DockScreenGeometry) -> CGRect {
        let area = panelArea(iconSize: iconFrame.size, on: screen)
        let width = min(size.width, area.width)
        let height = min(size.height, area.height)
        let centeredX = max(area.minX, min(iconFrame.midX - width / 2, area.maxX - width))
        let iconMidY = screen.primaryHeight - iconFrame.midY
        let centeredY = max(area.minY, min(iconMidY - height / 2, area.maxY - height))
        switch screen.edge {
        case .bottom: return CGRect(x: centeredX, y: area.minY, width: width, height: height)
        case .left: return CGRect(x: area.minX, y: centeredY, width: width, height: height)
        case .right: return CGRect(x: area.maxX - width, y: centeredY, width: width, height: height)
        }
    }
    static let headerHeight: CGFloat = 40
    static let cardPadding: CGFloat = 12        // 6 + 6 around each card
    static let labelSpacing: CGFloat = 6
    static let labelAllowance: CGFloat = 26
    static let stripHorizontalInset: CGFloat = 24 // 12 + 12
    static let stripVerticalInset: CGFloat = 20   // 10 + 10
    static let emptyWidth: CGFloat = 200
    static let screenMargin: CGFloat = 96       // 48 each side

    /// Whether a screenshot is close enough to the slot's shape to fill it.
    /// Cropping a sliver beats a thin matte band; a clearly wider or taller
    /// window is shown whole instead.
    static func thumbnailFills(image: CGSize, slot: CGSize, tolerance: CGFloat) -> Bool {
        guard image.width > 0, image.height > 0, slot.width > 0, slot.height > 0 else { return false }
        let ratio = (image.width / image.height) / (slot.width / slot.height)
        return max(ratio, 1 / ratio) <= 1 + tolerance
    }

    static func cardSize(cardWidth: CGFloat, titleAccessoryHeight: CGFloat = 0) -> CGSize {
        CGSize(width: cardWidth + cardPadding,
               height: cardWidth * 0.625 + cardPadding + max(labelAllowance, labelSpacing + titleAccessoryHeight))
    }

    /// Size of the whole panel, clamped to `visibleSize` minus a margin.
    static func panelSize(spec: DockLayoutSpec, count: Int, cardWidth: CGFloat, visibleSize: CGSize,
                          titleAccessoryHeight: CGFloat = 0) -> CGSize {
        let card = cardSize(cardWidth: cardWidth, titleAccessoryHeight: titleAccessoryHeight)
        let maxWidth = visibleSize.width - screenMargin
        let maxHeight = visibleSize.height - screenMargin

        guard count > 0 else {
            return CGSize(width: emptyWidth, height: headerHeight + stripVerticalInset + card.height)
        }

        let columns = spec.columns(for: count)
        let rows = Int((Double(count) / Double(columns)).rounded(.up))
        let contentWidth = CGFloat(columns) * card.width + CGFloat(columns - 1) * spec.spacing + stripHorizontalInset
        let contentHeight = CGFloat(rows) * card.height + CGFloat(rows - 1) * spec.spacing + stripVerticalInset
        return CGSize(width: min(maxWidth, contentWidth),
                      height: min(maxHeight, headerHeight + contentHeight))
    }
}
