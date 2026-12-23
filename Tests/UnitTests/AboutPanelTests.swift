import AppKit
import XCTest
@testable import Switchly

@MainActor
final class AboutPanelTests: XCTestCase {
    /// Other apps' normal windows that lie above the panel and overlap it.
    private func windowsCovering(_ panel: NSWindow) throws -> Int {
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let list = try XCTUnwrap(CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                            kCGNullWindowID) as? [[String: Any]])
            .filter { $0[kCGWindowLayer as String] as? Int == 0 }
        func bounds(_ entry: [String: Any]) -> CGRect {
            (entry[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
        }
        let index = try XCTUnwrap(list.firstIndex { $0[kCGWindowNumber as String] as? Int == panel.windowNumber },
                                  "About panel is not on screen")
        return list[..<index].filter { bounds($0).intersects(bounds(list[index])) }.count
    }

    func testAboutPanelOpensAboveOtherApps() throws {
        AboutPanel.show()
        let panel = try XCTUnwrap(AboutPanel.panel)
        defer { panel.close() }
        XCTAssertTrue(panel.collectionBehavior.contains(.moveToActiveSpace))
        XCTAssertEqual(try windowsCovering(panel), 0)

        // Choosing the menu item again must raise a panel that got buried.
        panel.orderBack(nil)
        AboutPanel.show()
        XCTAssertTrue(AboutPanel.panel === panel)
        XCTAssertEqual(try windowsCovering(panel), 0)
    }
}
