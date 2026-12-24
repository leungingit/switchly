import AppKit
import XCTest
@testable import Switchly

final class RunningAppIndexTests: XCTestCase {
    private var time = Date(timeIntervalSince1970: 1_000)
    private var listings = 0
    private var listed: [NSRunningApplication] = []

    private func makeIndex() -> RunningAppIndex {
        RunningAppIndex(runningApps: { [unowned self] in listings += 1; return listed },
                        observesWorkspace: false, now: { [unowned self] in time })
    }

    private func finder() throws -> (app: NSRunningApplication, url: URL) {
        let app = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        return (app, try XCTUnwrap(app.bundleURL))
    }

    func testRepeatedLookupsListTheSystemOnce() throws {
        let (app, url) = try finder()
        listed = [app, .current]
        let index = makeIndex()
        for _ in 0..<20 {
            XCTAssertEqual(index.apps(inProduct: url).map(\.processIdentifier), [app.processIdentifier])
            XCTAssertEqual(index.apps(bundlePath: url.standardizedFileURL.path).map(\.processIdentifier),
                           [app.processIdentifier])
        }
        XCTAssertEqual(listings, 1)
    }

    func testInvalidationPicksUpProcessChanges() throws {
        let (app, url) = try finder()
        listed = [app]
        let index = makeIndex()
        XCTAssertEqual(index.apps(inProduct: url).count, 1)
        listed = []
        index.invalidate()
        XCTAssertTrue(index.apps(inProduct: url).isEmpty)
    }

    /// 漏掉启动通知时也要能找到新应用；查找未运行的应用不能每次都重新枚举。
    func testMissRebuildsOnlyAfterTheIntervalElapses() throws {
        let (app, url) = try finder()
        let index = makeIndex()
        XCTAssertTrue(index.apps(inProduct: url).isEmpty)
        for _ in 0..<10 { XCTAssertTrue(index.apps(inProduct: url).isEmpty) }
        XCTAssertEqual(listings, 1)

        listed = [app]
        time.addTimeInterval(RunningAppIndex.missRebuildInterval)
        XCTAssertEqual(index.apps(inProduct: url).count, 1)
        XCTAssertEqual(listings, 2)
    }

    /// 不在应用列表里的进程仍要逐个确认，不能直接当作不属于该产品。
    func testProcessFilterFallsBackForUnlistedProcesses() throws {
        let (app, url) = try finder()
        let pid = app.processIdentifier
        let own = ProcessInfo.processInfo.processIdentifier
        let index = makeIndex()
        XCTAssertEqual(index.pids([pid, own], inProduct: url), [pid])
        listed = [app, .current]
        index.invalidate()
        XCTAssertEqual(index.pids([pid, own], inProduct: url), [pid])
        XCTAssertTrue(index.pids([], inProduct: url).isEmpty)
    }

    func testPathContainmentRequiresAPathBoundary() {
        XCTAssertTrue(WindowAttribution.path("/A/X.app", isInside: "/A/X.app"))
        XCTAssertTrue(WindowAttribution.path("/A/X.app/Contents/Y.app", isInside: "/A/X.app"))
        XCTAssertFalse(WindowAttribution.path("/A/X.app2", isInside: "/A/X.app"))
        XCTAssertFalse(WindowAttribution.path("", isInside: "/A/X.app"))
    }
}
