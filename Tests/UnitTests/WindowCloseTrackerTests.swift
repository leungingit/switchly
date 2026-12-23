import CoreGraphics
import XCTest
@testable import Switchly

final class WindowCloseTrackerTests: XCTestCase {
    private var onScreen: Set<CGWindowID> = []
    private var scheduled: [() -> Void] = []
    private var clock = Date(timeIntervalSince1970: 100)
    private var notifications = 0

    private func makeTracker() -> WindowCloseTracker {
        WindowCloseTracker(isOnScreen: { self.onScreen.contains($0) },
                           schedule: { _, work in self.scheduled.append(work) },
                           now: { self.clock },
                           notify: { self.notifications += 1 })
    }

    private func window(_ id: CGWindowID) -> WindowInfo {
        WindowInfo(id: id, ownerPID: 10, ownerName: "Fixture", windowTitle: "W\(id)",
                   bounds: CGRect(x: 0, y: 0, width: 400, height: 250), isOnCurrentSpace: true, windowNumber: Int(id))
    }

    private func ids(_ tracker: WindowCloseTracker, onScreen: [CGWindowID] = [], cached: [CGWindowID] = []) -> [CGWindowID] {
        let result = tracker.visibleWindows(onScreen: onScreen.map(window), cached: cached.map(window))
        return (result.onScreen + result.cached).map(\.id)
    }

    func testCardDisappearsBeforeTheAppResponds() {
        let tracker = makeTracker()
        onScreen = [1, 2]
        tracker.begin(1)
        XCTAssertEqual(notifications, 1, "点击后立即触发一次列表刷新")
        XCTAssertEqual(ids(tracker, onScreen: [1, 2]), [2])
        tracker.begin(1)
        XCTAssertEqual(notifications, 1, "重复点击不重复刷新")
    }

    func testClosedWindowStaysHiddenUntilCachedListIsRebuilt() {
        let tracker = makeTracker()
        onScreen = [1]
        tracker.begin(1)
        tracker.awaitClose(of: 1)
        onScreen = []
        scheduled.removeFirst()()
        XCTAssertTrue(scheduled.isEmpty, "确认关闭后停止轮询")
        XCTAssertEqual(ids(tracker, cached: [1, 2]), [2], "应用保留的离屏窗口不能从旧缓存回到预览")

        tracker.cachedListRefreshed(startedAt: clock.addingTimeInterval(-1))
        XCTAssertEqual(ids(tracker, cached: [1]), [], "关闭前开始的枚举仍可能包含旧窗口")
        tracker.cachedListRefreshed(startedAt: clock.addingTimeInterval(1))
        XCTAssertEqual(ids(tracker, cached: [1]), [1], "关闭后开始的枚举是新的事实")
    }

    func testReopenedWindowWithSameIDIsShown() {
        let tracker = makeTracker()
        tracker.begin(1)
        tracker.awaitClose(of: 1)
        XCTAssertEqual(ids(tracker, onScreen: [1]), [1])
        XCTAssertEqual(ids(tracker, cached: [1]), [1])
    }

    func testWindowKeptOpenByTheAppIsRestoredAfterBoundedWait() {
        let tracker = makeTracker()
        onScreen = [1]
        tracker.begin(1)
        tracker.awaitClose(of: 1)
        var polls = 0
        while !scheduled.isEmpty { polls += 1; scheduled.removeFirst()() }
        XCTAssertEqual(polls, WindowCloseTracker.maxPolls)
        XCTAssertEqual(ids(tracker, onScreen: [1]), [1], "未保存提示等情况必须恢复卡片")
        XCTAssertEqual(notifications, 2)
    }

    func testFailedRequestRestoresImmediately() {
        let tracker = makeTracker()
        tracker.begin(1)
        tracker.cancel(1)
        XCTAssertEqual(ids(tracker, onScreen: [1]), [1])
        XCTAssertEqual(notifications, 2)
        tracker.cancel(1)
        XCTAssertEqual(notifications, 2)
    }
}
