import XCTest
import AppKit
@testable import Switchly

private final class GlanceMonitor: WindowMonitorServiceProtocol {
    var windows: [WindowInfo] = []
    var fullReads = 0
    var knownReads = 0
    func startMonitoring() {}
    func stopMonitoring() {}
    func getAllWindows() -> [WindowInfo] { windows }
    func getOnScreenWindows() -> [WindowInfo] { windows }
    func getWindows(for bundleIdentifier: String) -> [WindowInfo] { windows }
    func getWindows(for bundleIdentifier: String, appName: String) -> [WindowInfo] { windows }
    func getWindows(for app: MonitoredApp) -> [WindowInfo] { windows }
    func windows(ownedBy bundleURL: URL) -> [WindowInfo] { windows }
    func dockWindows(ownedBy productRoot: URL?, fallbackPID: pid_t) -> DockWindowSnapshot {
        fullReads += 1
        return DockWindowSnapshot(windows: windows, isResolvingOverlays: false)
    }
    func knownDockWindows(ownedBy productRoot: URL?, fallbackPID: pid_t) -> DockWindowSnapshot {
        knownReads += 1
        return DockWindowSnapshot(windows: windows, isResolvingOverlays: false)
    }
    func getVisibleWindowCount(for bundleIdentifier: String) -> Int { windows.count }
    func filterWindows(_ windows: [WindowInfo], by strategy: PreviewStrategy) -> [WindowInfo] { windows }
    func filterWindows(_ windows: [WindowInfo], by searchText: String) -> [WindowInfo] { windows }
}

private final class GlanceNoopSwitcher: WindowSwitchServiceProtocol {
    func switchToWindow(_ window: WindowInfo) async throws {}
    func switchToApplication(pid: pid_t) async throws {}
}

@MainActor
final class DockGlanceTests: XCTestCase {
    private var finder: NSRunningApplication!
    private var monitor: GlanceMonitor!
    private var model: DockPreviewViewModel!
    private var panel: DockPreviewPanel!
    private let icon = CGRect(x: 400, y: 40, width: 64, height: 64)

    override func setUp() async throws {
        finder = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        let suite = "com.switchly.tests.dock-glance.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        monitor = GlanceMonitor()
        model = DockPreviewViewModel(windowMonitorService: monitor, windowSwitchService: GlanceNoopSwitcher(),
                                     settingsService: SettingsService(defaults: defaults))
        let statistics = UsageStatisticsService(writer: RecordingStatisticsWriter())
        addTeardownBlock { await statistics.flush() }
        panel = DockPreviewPanel(viewModel: model, statisticsService: statistics)
        // 测试面板不需要出现在用户眼前。
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        panel.ignoresMouseEvents = true
    }

    override func tearDown() async throws {
        panel.orderOut(nil)
        model.hidePanel()
        ThumbnailService.shared.clearRefreshInterest(owner: panel)
    }

    private func present(glance: Bool) async {
        let done = expectation(description: "presented")
        panel.show(forApp: "Finder", aboveIconFrame: icon, bundleURL: finder.bundleURL, glance: glance) { done.fulfill() }
        await fulfillment(of: [done], timeout: 2)
    }

    func testGlanceReadsKnownWindowsOnlyAndSettleLoadsTheRest() async {
        await present(glance: false)
        let reads = monitor.fullReads

        await present(glance: true)
        XCTAssertTrue(model.isGlancing)
        XCTAssertEqual(monitor.fullReads, reads, "滑过时不能启动完整的窗口查询")
        XCTAssertGreaterThan(monitor.knownReads, 0)

        panel.settle()
        XCTAssertFalse(model.isGlancing)
        XCTAssertGreaterThan(monitor.fullReads, reads, "停留后必须补全")

        let settled = monitor.fullReads
        panel.settle()
        XCTAssertEqual(monitor.fullReads, settled, "没有待补全的速览时不重复加载")
    }

    func testWindowListRefreshDoesNotReloadDuringGlance() async {
        await present(glance: false)
        await present(glance: true)
        let reads = monitor.fullReads
        NotificationCenter.default.post(name: .windowListDidRefresh, object: nil)
        let waited = expectation(description: "refresh delivered")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { waited.fulfill() }
        await fulfillment(of: [waited], timeout: 2)
        XCTAssertEqual(monitor.fullReads, reads)
        XCTAssertTrue(model.isGlancing)
    }

    func testHiddenPanelIgnoresLateSettle() async {
        await present(glance: false)
        await present(glance: true)
        let reads = monitor.fullReads
        panel.hide()
        panel.settle()
        XCTAssertEqual(monitor.fullReads, reads, "离开 Dock 后不能再补全")
    }

    func testFirstPresentationIsAlwaysComplete() async {
        await present(glance: true)
        XCTAssertFalse(model.isGlancing, "面板还没显示时没有可复用的界面，必须完整展示")
        XCTAssertGreaterThan(monitor.fullReads, 0)
    }

    func testResizeKeepsTheDockSideStill() {
        let bottom = DockPreviewPanel.resizedInPlace(NSRect(x: 100, y: 80, width: 200, height: 200),
                                                     toSizeOf: NSRect(x: 400, y: 80, width: 300, height: 280))
        XCTAssertEqual(bottom, NSRect(x: 50, y: 80, width: 300, height: 280))
        let left = DockPreviewPanel.resizedInPlace(NSRect(x: 80, y: 300, width: 200, height: 200),
                                                   toSizeOf: NSRect(x: 80, y: 500, width: 300, height: 280))
        XCTAssertEqual(left, NSRect(x: 80, y: 260, width: 300, height: 280))
        let right = DockPreviewPanel.resizedInPlace(NSRect(x: 700, y: 300, width: 200, height: 200),
                                                    toSizeOf: NSRect(x: 600, y: 500, width: 300, height: 280))
        XCTAssertEqual(right, NSRect(x: 600, y: 260, width: 300, height: 280))
    }

    func testImagePlacementMatchesTheFullCard() {
        let slot = CGSize(width: 300, height: 187.5)
        let fill = DockGlanceLayout.image(CGSize(width: 1600, height: 1050), slot: slot)
        XCTAssertFalse(fill.floats)
        XCTAssertEqual(fill.frame, CGRect(origin: .zero, size: slot))
        XCTAssertEqual(fill.contentsRect.minY, 0, "裁剪只能去掉底部，标题栏要保留")
        let tall = DockGlanceLayout.image(CGSize(width: 400, height: 900), slot: slot)
        XCTAssertTrue(tall.floats)
        XCTAssertEqual(tall.frame.width / tall.frame.height, 400.0 / 900, accuracy: 0.001)
        XCTAssertTrue(CGRect(origin: .zero, size: slot).contains(tall.frame))
    }
}
