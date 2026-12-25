import CoreGraphics
import XCTest
@testable import Switchly

final class WindowListScanTests: XCTestCase {
    private func entry(id: Int, pid: Int, layer: Int = 0, width: Int = 800, height: Int = 600) -> [String: Any] {
        [
            kCGWindowNumber as String: NSNumber(value: id),
            kCGWindowOwnerPID as String: NSNumber(value: pid),
            kCGWindowLayer as String: NSNumber(value: layer),
            kCGWindowName as String: "W\(id)",
            kCGWindowBounds as String: ["X": 10, "Y": 20, "Width": width, "Height": height] as [String: Any]
        ]
    }

    /// 系统进程可能残留上万个空窗口，不能为它们逐个查询所属应用。
    func testLeakedEmptyWindowsNeverTriggerAppLookups() {
        let leaked = (1...10_000).map { entry(id: $0, pid: 869, width: 0, height: 0) }
        var lookups: [pid_t] = []
        let result = WindowListScan.userWindows(
            in: leaked + [entry(id: 20_001, pid: 50), entry(id: 20_002, pid: 50), entry(id: 20_003, pid: 60)],
            excluding: [], ownPID: 1,
            regularApp: { pid -> String? in lookups.append(pid); return pid == 50 ? "App" : nil }
        )
        XCTAssertEqual(lookups, [50, 60], "每个进程只查一次，包括不是普通应用的进程")
        XCTAssertEqual(result.map(\.id), [20_001, 20_002])
        XCTAssertEqual(result.first?.bounds, CGRect(x: 10, y: 20, width: 800, height: 600))
        XCTAssertEqual(result.first?.title, "W20001")
    }

    func testFiltersOwnSeenLayeredAndDuplicateWindows() {
        let result = WindowListScan.userWindows(
            in: [
                entry(id: 1, pid: 1), entry(id: 2, pid: 5), entry(id: 3, pid: 5, layer: 25),
                entry(id: 4, pid: 5, width: 79), entry(id: 5, pid: 5, height: 59),
                entry(id: 6, pid: 5), entry(id: 6, pid: 5)
            ],
            excluding: [2], ownPID: 1, regularApp: { _ -> String? in "App" }
        )
        XCTAssertEqual(result.map(\.id), [6])
    }

    func testCancellationDiscardsPartialResults() {
        let result = WindowListScan.userWindows(
            in: [entry(id: 1, pid: 5)], excluding: [], ownPID: 1,
            isCancelled: { true }, regularApp: { _ -> String? in "App" }
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testExistingWindowIDsIgnoresUnknownAndEmptyInput() {
        XCTAssertTrue(WindowListScan.existingWindowIDs(among: []).isEmpty)
        XCTAssertTrue(WindowListScan.existingWindowIDs(among: [0x7FFF_FFF0]).isEmpty)
    }

    func testBlankDetectionKeepsVerdictsAcrossColorSpaces() throws {
        for name in [CGColorSpace.sRGB, CGColorSpace.displayP3] {
            let space = try XCTUnwrap(CGColorSpace(name: name))
            func image(_ draw: (CGContext) -> Void) throws -> CGImage {
                let context = try XCTUnwrap(CGContext(
                    data: nil, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ))
                draw(context)
                return try XCTUnwrap(context.makeImage())
            }
            let full = CGRect(x: 0, y: 0, width: 640, height: 400)
            XCTAssertTrue(WindowImageCaptureBackend.isBlankCapture(try image { _ in }))
            XCTAssertTrue(WindowImageCaptureBackend.isBlankCapture(try image {
                $0.setFillColor(CGColor(gray: 1, alpha: 1)); $0.fill(full)
            }))
            XCTAssertTrue(WindowImageCaptureBackend.isBlankCapture(try image {
                $0.setFillColor(CGColor(gray: 0, alpha: 1)); $0.fill(full)
            }))
            XCTAssertFalse(WindowImageCaptureBackend.isBlankCapture(try image {
                $0.setFillColor(CGColor(gray: 1, alpha: 1)); $0.fill(full)
                $0.setFillColor(CGColor(gray: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 320, height: 400))
            }))
        }
    }

    func testContentLayersIncludeOnlyUntitledAlignedLayersInFront() {
        func entry(_ id: CGWindowID, pid: pid_t = 7, name: String? = nil, layer: Int = 0, _ rect: CGRect) -> [String: Any] {
            var entry: [String: Any] = [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid,
                                        kCGWindowLayer as String: layer,
                                        kCGWindowBounds as String: rect.dictionaryRepresentation as! [String: Any]]
            entry[kCGWindowName as String] = name
            return entry
        }
        let window = CGRect(x: 510, y: 240, width: 900, height: 600)
        let content = CGRect(x: 510, y: 280, width: 900, height: 560)
        let entries = [
            entry(1, content), entry(2, name: "", content),
            entry(3, name: "另一个窗口", content),
            entry(4, pid: 8, content),
            entry(5, layer: 3, content),
            entry(6, window),
            entry(7, CGRect(x: 510, y: 280, width: 400, height: 560)),
            entry(10, name: "视频播放器", window),
            entry(11, content),
        ]
        XCTAssertEqual(WindowListScan.contentLayerIDs(of: 10, in: entries), [1, 2])
        XCTAssertEqual(WindowListScan.contentLayerIDs(of: 99, in: entries), [])
    }

    func testOnlyHelpersInsideARegularAppAreScanned() {
        let regular = ["/Applications/Lark.app", "/usr/local/bin/tool"]
        let candidates = ["/Applications/Lark.app/Contents/Helpers/Lark Helper.app", "/Applications/Larky.app",
                          "/System/Library/CoreServices/Dock.app", "/usr/local/bin/tool/child"]
        XCTAssertEqual(WindowListScan.helpers(among: candidates, of: regular, path: { $0 }),
                       ["/Applications/Lark.app/Contents/Helpers/Lark Helper.app"])
    }

    func testWindowOwnersIgnoreTinyAndNonNormalLayers() {
        func entry(pid: pid_t, layer: Int = 0, width: CGFloat = 900, height: CGFloat = 600) -> [String: Any] {
            [kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
             kCGWindowBounds as String: CGRect(x: 0, y: 0, width: width, height: height).dictionaryRepresentation as! [String: Any]]
        }
        let entries = [entry(pid: 1), entry(pid: 1), entry(pid: 2, width: 0, height: 0), entry(pid: 3, layer: 25), entry(pid: 4)]
        XCTAssertEqual(WindowListScan.windowOwners(in: entries), [1, 4])
    }

    func testMinimizedNativeWindowsReportedAsDialogsAreKept() {
        XCTAssertTrue(WindowListScan.isUserWindow(subrole: "AXStandardWindow", isMinimized: false))
        XCTAssertTrue(WindowListScan.isUserWindow(subrole: "AXStandardWindow", isMinimized: true))
        XCTAssertTrue(WindowListScan.isUserWindow(subrole: "AXDialog", isMinimized: true))
        XCTAssertFalse(WindowListScan.isUserWindow(subrole: "AXDialog", isMinimized: false))
        XCTAssertFalse(WindowListScan.isUserWindow(subrole: "AXUnknown", isMinimized: true))
        XCTAssertFalse(WindowListScan.isUserWindow(subrole: nil, isMinimized: true))
    }
}
