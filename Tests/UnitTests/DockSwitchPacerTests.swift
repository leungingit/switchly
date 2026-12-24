import XCTest
@testable import Switchly

final class DockSwitchPacerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    /// 按给定时刻依次经过图标，返回实际发生切换的（时刻, 图标序号）。
    private func switches(iconChangesAt times: [TimeInterval]) -> [(time: TimeInterval, icon: Int)] {
        var pacer = DockSwitchPacer()
        var result: [(time: TimeInterval, icon: Int)] = []
        var pending: (due: TimeInterval, icon: Int)?
        for (icon, time) in times.enumerated() {
            if let due = pending, due.due <= time {
                result.append((due.due, due.icon))
                pacer.didPresent()
            }
            pending = nil
            let delay = pacer.delayForIconChange(at: start.addingTimeInterval(time))
            if delay == 0 {
                result.append((time, icon))
                pacer.didPresent()
            } else {
                pending = (time + delay, icon)
            }
        }
        if let pending { result.append((pending.due, pending.icon)) }
        return result
    }

    func testUnhurriedMovesSwitchImmediately() {
        let times = [0, 0.2, 0.5, 0.9]
        let result = switches(iconChangesAt: times)
        XCTAssertEqual(result.map(\.icon), [0, 1, 2, 3])
        XCTAssertEqual(result.map(\.time), times)
    }

    /// 实测快速滑动约每 50 ms 经过一个图标。
    func testFastSweepSwitchesFarLessOftenAndEndsOnTheLastIcon() throws {
        let times = (0..<60).map { Double($0) * 0.05 }
        let result = switches(iconChangesAt: times)
        XCTAssertLessThanOrEqual(result.count, 14, "3 秒滑过 60 个图标不应逐个切换")
        let last = try XCTUnwrap(result.last)
        XCTAssertEqual(last.icon, 59, "停下后必须显示最后一个图标")
        XCTAssertLessThanOrEqual(last.time - 2.95, DockSwitchPacer.settleDelay + 0.001)
        for (previous, next) in zip(result, result.dropFirst()) {
            XCTAssertLessThanOrEqual(next.time - previous.time, 0.35, "持续滑动时面板仍应跟随")
        }
    }

    func testMovingOnAfterASweepIsImmediateAgain() {
        let result = switches(iconChangesAt: [0, 0.05, 0.1, 0.6])
        XCTAssertEqual(result.last?.icon, 3)
        XCTAssertEqual(result.last?.time, 0.6)
    }

    func testClockGoingBackwardsDoesNotExtendTheWait() {
        var pacer = DockSwitchPacer()
        XCTAssertEqual(pacer.delayForIconChange(at: start), 0)
        XCTAssertEqual(pacer.delayForIconChange(at: start.addingTimeInterval(-3600)), 0)
        XCTAssertGreaterThan(pacer.delayForIconChange(at: start.addingTimeInterval(-3599.95)), 0)
        XCTAssertLessThanOrEqual(pacer.delayForIconChange(at: start.addingTimeInterval(-7200)), DockSwitchPacer.settleDelay)
    }
}
