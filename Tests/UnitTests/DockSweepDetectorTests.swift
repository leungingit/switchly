import XCTest
@testable import Switchly

final class DockSweepDetectorTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    func testFirstIconIsNotAPass() {
        var detector = DockSweepDetector()
        XCTAssertFalse(detector.isPassing(at: start))
    }

    func testEverydaySweepSpeedCountsAsPassing() {
        var detector = DockSweepDetector()
        _ = detector.isPassing(at: start)
        for step in 1...8 {
            XCTAssertTrue(detector.isPassing(at: start.addingTimeInterval(Double(step) * 0.25)))
        }
    }

    func testRestingOnAnIconEndsTheSweep() {
        var detector = DockSweepDetector()
        _ = detector.isPassing(at: start)
        XCTAssertTrue(detector.isPassing(at: start.addingTimeInterval(0.05)))
        XCTAssertFalse(detector.isPassing(at: start.addingTimeInterval(1)))
    }

    func testResetAndClockRollbackDoNotLeaveAStaleSweep() {
        var detector = DockSweepDetector()
        _ = detector.isPassing(at: start)
        XCTAssertFalse(detector.isPassing(at: start.addingTimeInterval(-10)))
        detector.reset()
        XCTAssertFalse(detector.isPassing(at: start))
    }
}
