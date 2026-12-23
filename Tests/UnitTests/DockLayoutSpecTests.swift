//
//  DockLayoutSpecTests.swift
//  SwitchlyTests
//

import XCTest
@testable import Switchly

final class DockLayoutSpecTests: XCTestCase {
    private let screen = CGSize(width: 1440, height: 900)

    func testHorizontalMatchesHistoricalSizing() {
        // 3 cards at width 120: 3 * 132 + 2 * 10 + 24 wide; 40 + 20 + (75 + 38) high.
        let size = DockPanelMetrics.panelSize(spec: DockPreviewLayout.horizontal.spec, count: 3, cardWidth: 120, visibleSize: screen)
        XCTAssertEqual(size.width, 440)
        XCTAssertEqual(size.height, 173)
    }

    func testHorizontalClampsToScreenWidth() {
        let size = DockPanelMetrics.panelSize(spec: DockPreviewLayout.horizontal.spec, count: 40, cardWidth: 120, visibleSize: screen)
        XCTAssertEqual(size.width, screen.width - DockPanelMetrics.screenMargin)
    }

    func testVerticalStacksOneColumnAndClampsHeight() {
        let spec = DockPreviewLayout.vertical.spec
        let few = DockPanelMetrics.panelSize(spec: spec, count: 2, cardWidth: 120, visibleSize: screen)
        XCTAssertEqual(few.width, 132 + 24)
        let fewHeight: CGFloat = 40 + 2 * 113 + 10 + 20
        XCTAssertEqual(few.height, fewHeight)
        let many = DockPanelMetrics.panelSize(spec: spec, count: 40, cardWidth: 120, visibleSize: screen)
        XCTAssertEqual(many.height, screen.height - DockPanelMetrics.screenMargin)
    }

    func testGridWrapsIntoColumns() {
        let spec = DockPreviewLayout.grid.spec
        XCTAssertEqual(spec.columns(for: 2), 2)
        XCTAssertEqual(spec.columns(for: 7), DockLayoutSpec.gridColumns)
        let size = DockPanelMetrics.panelSize(spec: spec, count: 7, cardWidth: 120, visibleSize: screen)
        let gridWidth: CGFloat = 3 * 132 + 2 * 10 + 24
        let gridHeight: CGFloat = 40 + 3 * 113 + 2 * 10 + 20
        XCTAssertEqual(size.width, gridWidth)
        XCTAssertEqual(size.height, gridHeight)
    }

    /// Main 1512×982 screen plus a smaller one to its right whose origin is offset.
    private func geometries() -> [DockScreenGeometry] {
        let screens = [(CGRect(x: 0, y: 0, width: 1512, height: 982), CGFloat(38)),
                       (CGRect(x: 1512, y: 200, width: 1024, height: 640), CGFloat(25))]
        return screens.flatMap { full, menuBar in
            [DockEdge.bottom, .left, .right].flatMap { edge in
                [true, false].map { autohide in
                    let dock: CGFloat = autohide ? 0 : 70
                    var visible = CGRect(x: full.minX, y: full.minY, width: full.width, height: full.height - menuBar)
                    switch edge {
                    case .bottom: visible.origin.y += dock; visible.size.height -= dock
                    case .left: visible.origin.x += dock; visible.size.width -= dock
                    case .right: visible.size.width -= dock
                    }
                    return DockScreenGeometry(frame: full, visibleFrame: visible, primaryHeight: 982,
                                              edge: edge, autohide: autohide)
                }
            }
        }
    }

    func testPanelStaysOnScreenAndClearOfTheDockForEveryEdgeScreenAndIcon() {
        for screen in geometries() {
            for icon in [CGFloat(56), 128] {
                for position in stride(from: CGFloat(0), through: 1, by: 0.1) {
                    let along = screen.edge.isVertical
                        ? CGPoint(x: screen.frame.minX, y: 982 - (screen.frame.minY + screen.frame.height * position))
                        : CGPoint(x: screen.frame.minX + screen.frame.width * position, y: 0)
                    let iconFrame = CGRect(x: along.x - icon / 2, y: along.y - icon / 2, width: icon, height: icon)
                    for (layout, count) in [(DockPreviewLayout.horizontal, 1), (.vertical, 12), (.grid, 12)] {
                        let size = DockPanelMetrics.panelSize(
                            spec: layout.spec, count: count, cardWidth: 480,
                            visibleSize: DockPanelMetrics.sizingArea(iconSize: iconFrame.size, on: screen))
                        let panel = DockPanelMetrics.panelFrame(size: size, iconFrame: iconFrame, on: screen)
                        let context = "\(screen) icon=\(icon) layout=\(layout) panel=\(panel)"
                        XCTAssertTrue(screen.visibleFrame.insetBy(dx: -0.5, dy: -0.5).contains(panel), context)
                        XCTAssertEqual(panel.size.width, size.width, accuracy: 0.5, "content would be cut off: \(context)")
                        XCTAssertEqual(panel.size.height, size.height, accuracy: 0.5, "content would be cut off: \(context)")
                        switch screen.edge {
                        case .bottom: XCTAssertGreaterThanOrEqual(panel.minY, screen.frame.minY + icon, context)
                        case .left: XCTAssertGreaterThanOrEqual(panel.minX, screen.frame.minX + icon, context)
                        case .right: XCTAssertLessThanOrEqual(panel.maxX, screen.frame.maxX - icon, context)
                        }
                    }
                }
            }
        }
    }

    func testSideDockPanelFollowsTheHoveredIcon() {
        let screen = geometries().first { $0.edge == .left && !$0.autohide }!
        let size = CGSize(width: 300, height: 180)
        for iconTop in [CGFloat(300), 500, 700] {
            let icon = CGRect(x: 8, y: iconTop, width: 56, height: 56)
            let panel = DockPanelMetrics.panelFrame(size: size, iconFrame: icon, on: screen)
            XCTAssertEqual(panel.midY, 982 - icon.midY, accuracy: 0.5)
            XCTAssertEqual(panel.minX, screen.visibleFrame.minX + DockPanelMetrics.dockGap, accuracy: 0.5)
        }
        let icon = CGRect(x: 8, y: 300, width: 56, height: 56)
        XCTAssertFalse(DockPanelMetrics.sameAnchor(icon, icon.offsetBy(dx: 0, dy: 40), edge: .left))
        XCTAssertTrue(DockPanelMetrics.sameAnchor(icon, icon.offsetBy(dx: 40, dy: 0), edge: .left))
    }

    func testEmptyUsesFixedWidth() {
        let size = DockPanelMetrics.panelSize(spec: DockPreviewLayout.grid.spec, count: 0, cardWidth: 120, visibleSize: screen)
        XCTAssertEqual(size.width, DockPanelMetrics.emptyWidth)
    }

    func testLayoutDecodesWithOldAndUnknownValues() throws {
        XCTAssertEqual(AppSettings.default.dockPreviewLayout, .horizontal)
        let data = try JSONEncoder().encode(AppSettings.default)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "dockPreviewLayout")
        let old = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.dockPreviewLayout, .horizontal)
        json["dockPreviewLayout"] = "future-layout"
        let unknown = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(unknown.dockPreviewLayout, .horizontal)
        json["dockPreviewLayout"] = "grid"
        let grid = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(grid.dockPreviewLayout, .grid)
    }

    func testOnlyNearMatchingScreenshotsFillTheSlot() {
        let slot = CGSize(width: 120, height: 75)
        func fills(_ width: CGFloat, _ height: CGFloat) -> Bool {
            DockPanelMetrics.thumbnailFills(image: CGSize(width: width, height: height), slot: slot,
                                            tolerance: DesignTokens.Thumbnail.fillTolerance)
        }
        XCTAssertTrue(fills(1600, 1000))
        XCTAssertTrue(fills(1920, 1080))
        XCTAssertTrue(fills(1500, 1000))
        XCTAssertFalse(fills(1024, 768), "4:3 窗口完整显示")
        XCTAssertFalse(fills(2560, 1080))
        XCTAssertFalse(fills(400, 800))
        XCTAssertFalse(fills(0, 0))
    }
}
