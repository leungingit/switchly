import XCTest
import ApplicationServices
@testable import Switchly

final class DockInstanceResolverTests: XCTestCase {
    private let path = "/Applications/Browser.app"
    private let dockPID: pid_t = 500
    private let processA = DockProcessIdentity(pid: 101, startedAt: Date(timeIntervalSince1970: 1))
    private let processB = DockProcessIdentity(pid: 102, startedAt: Date(timeIntervalSince1970: 2))

    private func icon(_ ref: pid_t, dock: pid_t = 500) -> DockIconIdentity {
        DockIconIdentity(dockPID: dock, element: AXUIElementCreateApplication(ref))
    }

    func testSequentialLaunchRetainsIdentityAcrossReorderAndDelayedTile() {
        let a = icon(301)
        let b = icon(302)
        var resolver = DockInstanceResolver()
        resolver.update(dockPID: dockPID, groups: [path: .init(icons: [a], processes: [processA])])
        resolver.update(dockPID: dockPID, groups: [path: .init(icons: [a], processes: [processA, processB])])
        resolver.update(dockPID: dockPID, groups: [path: .init(icons: [b, a], processes: [processA, processB])])
        XCTAssertEqual(resolver.boundProcess(path: path, icon: a), processA)
        XCTAssertEqual(resolver.boundProcess(path: path, icon: b), processB)
    }

    func testColdStartAndSimultaneousLaunchWaitForOneToOneEvidence() {
        let a = icon(301)
        let b = icon(302)
        var resolver = DockInstanceResolver()
        resolver.update(dockPID: dockPID, groups: [path: .init(icons: [a, b], processes: [processA, processB])])
        XCTAssertNil(resolver.boundProcess(path: path, icon: a))
        XCTAssertNil(resolver.boundProcess(path: path, icon: b))
        resolver.confirm(path: path, icon: b, process: processA)
        XCTAssertEqual(resolver.boundProcess(path: path, icon: b), processA)
        XCTAssertEqual(resolver.boundProcess(path: path, icon: a), processB)
    }

    func testExitInvalidatesBindingAndDockRestartCannotReuseElements() {
        let a = icon(301)
        let b = icon(302)
        var resolver = DockInstanceResolver()
        resolver.update(dockPID: dockPID, groups: [path: .init(icons: [a, b], processes: [processA, processB])])
        resolver.update(dockPID: dockPID, groups: [path: .init(icons: [a], processes: [processA])])
        XCTAssertEqual(resolver.boundProcess(path: path, icon: a), processA)
        XCTAssertNil(resolver.boundProcess(path: path, icon: b))

        let aAfterRestart = icon(301, dock: 501)
        let bAfterRestart = icon(302, dock: 501)
        resolver.update(dockPID: 501, groups: [path: .init(icons: [aAfterRestart, bAfterRestart],
                                                          processes: [processA, processB])])
        XCTAssertNil(resolver.boundProcess(path: path, icon: a))
        XCTAssertNil(resolver.boundProcess(path: path, icon: aAfterRestart))
    }

    func testHoverUsesElementIdentityForSameBundleEvenWhenItsFrameMoves() {
        let url = URL(fileURLWithPath: path)
        let a = DockIconInfo(appName: "Browser", frame: .zero, bundleURL: url, identity: icon(301))
        let b = DockIconInfo(appName: "Browser", frame: .zero, bundleURL: url, identity: icon(302))
        let movedA = DockIconInfo(appName: "Browser", frame: CGRect(x: 100, y: 0, width: 30, height: 30),
                                  bundleURL: url, identity: icon(301))
        XCTAssertEqual(DockHoverState.iconTransition(currentIcon: a, hoveredIcon: b, isShowing: true), .switchImmediately)
        XCTAssertEqual(DockHoverState.iconTransition(currentIcon: a, hoveredIcon: movedA, isShowing: true), .retain)
    }
}
