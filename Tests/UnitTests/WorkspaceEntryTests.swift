import AppKit
import XCTest
@testable import Switchly

private final class NoopShortcuts: ShortcutServiceProtocol {
    func setupGlobalShortcuts() {}
    func registerShortcut(for app: MonitoredApp, key: String) {}
    func unregisterShortcut(for app: MonitoredApp) {}
    func updateGlobalShortcut(_ key: String?) {}
    func unregisterAllShortcuts() {}
}

private final class SingleWindowMonitor: WindowMonitorServiceProtocol {
    let windows = [WindowInfo(id: 9301, ownerPID: 1, ownerName: "Example", windowTitle: "Docs",
                              bounds: .zero, isOnCurrentSpace: true, windowNumber: 9301)]
    func startMonitoring() {}
    func stopMonitoring() {}
    func getAllWindows() -> [WindowInfo] { windows }
    func getOnScreenWindows() -> [WindowInfo] { windows }
    func getWindows(for bundleIdentifier: String) -> [WindowInfo] { windows }
    func getWindows(for bundleIdentifier: String, appName: String) -> [WindowInfo] { windows }
    func getWindows(for app: MonitoredApp) -> [WindowInfo] { windows }
    func windows(ownedBy bundleURL: URL) -> [WindowInfo] { windows }
    func getVisibleWindowCount(for bundleIdentifier: String) -> Int { windows.count }
    func filterWindows(_ windows: [WindowInfo], by strategy: PreviewStrategy) -> [WindowInfo] { windows }
    func filterWindows(_ windows: [WindowInfo], by searchText: String) -> [WindowInfo] { windows }
    func filterWindows(_ windows: [WindowInfo], for bundleIdentifier: String, appName: String?) -> [WindowInfo] { windows }
}

/// Holds every switch until the test releases it.
@MainActor
private final class HeldSwitcher: WindowSwitchServiceProtocol {
    private var held: [CheckedContinuation<Void, Never>] = []
    var isHolding: Bool { !held.isEmpty }
    func switchToWindow(_ window: WindowInfo) async throws {
        await withCheckedContinuation { held.append($0) }
    }
    func switchToApplication(pid: pid_t) async throws {}
    func release() { held.forEach { $0.resume() }; held = [] }
}

private final class PassiveWorkspacePanel: WorkspaceBarPanel {
    override func takeFocus() { orderFrontRegardless() }
}

/// B03a：工作区快捷键冲突、菜单入口和迟到的切窗结果。
@MainActor
final class WorkspaceEntryTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "com.switchly.tests.workspace-entry.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeService(_ update: (inout AppSettings) -> Void) throws -> SettingsService {
        var settings = AppSettings.default
        settings.language = .english
        settings.globalShortcutKey = "p"
        settings.monitoredApps = []
        update(&settings)
        let service = SettingsService(defaults: defaults)
        try service.saveSettings(settings)
        return service
    }

    private func wait(_ message: String, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition(), message)
    }

    // MARK: Shortcut conflicts

    func testAddingAnAppDoesNotTakeAWorkspaceKey() throws {
        let service = try makeService { $0.workspaces = [Workspace(name: "Work", shortcutKey: "s")] }
        let model = PreferencesViewModel(settingsService: service, shortcutService: NoopShortcuts())
        model.addMonitoredApp(MonitoredApp(bundleIdentifier: "com.example.safari", appName: "Safari"))
        model.addMonitoredApp(MonitoredApp(bundleIdentifier: "com.example.notes", appName: "Notes"))
        XCTAssertEqual(service.loadSettings().monitoredApps.map(\.shortcutKey), [nil, "n"])
    }

    func testAssigningATakenKeyIsRejectedWithAReason() throws {
        let first = MonitoredApp(bundleIdentifier: "a", appName: "A", shortcutKey: "a")
        let second = MonitoredApp(bundleIdentifier: "b", appName: "B", shortcutKey: "b")
        let service = try makeService {
            $0.workspaces = [Workspace(name: "Work", shortcutKey: "S")]
            $0.monitoredApps = [first, second]
        }
        let model = PreferencesViewModel(settingsService: service, shortcutService: NoopShortcuts())

        model.setShortcutKey("s", for: first)
        XCTAssertEqual(model.errorMessage, "Shortcut conflicts with a workspace.")
        model.setShortcutKey("p", for: first)
        XCTAssertEqual(model.errorMessage, "Shortcut conflicts with Toggle Preview.")
        model.setGlobalShortcutKey("b")
        XCTAssertEqual(model.errorMessage, "Shortcut conflicts with an app shortcut.")
        XCTAssertEqual(service.loadSettings().globalShortcutKey, "p")
        XCTAssertEqual(service.loadSettings().monitoredApps.map(\.shortcutKey), ["a", "b"])

        model.errorMessage = nil
        model.setShortcutKey("b", for: first)
        XCTAssertNil(model.errorMessage, "apps may share one key on purpose")
        XCTAssertEqual(service.loadSettings().monitoredApps.map(\.shortcutKey), ["b", "b"])
        model.setShortcutKey(nil, for: first)
        XCTAssertEqual(service.loadSettings().monitoredApps.map(\.shortcutKey), [nil, "b"])
    }

    func testStoredConflictIsExplainedInTheWorkspaceWindow() throws {
        var app = MonitoredApp(bundleIdentifier: "s", appName: "Safari", shortcutKey: "s")
        let workspace = Workspace(name: "Work", shortcutKey: "s")
        var settings = AppSettings.default
        settings.globalShortcutKey = "p"
        settings.workspaces = [workspace]
        settings.monitoredApps = [app]
        XCTAssertEqual(settings.workspaceShortcutConflict(for: "s", workspaceID: workspace.id, enabledAppsOnly: true),
                       .application)
        app.isEnabled = false
        settings.monitoredApps = [app]
        XCTAssertNil(settings.workspaceShortcutConflict(for: "s", workspaceID: workspace.id, enabledAppsOnly: true))
        XCTAssertEqual(settings.workspaceShortcutConflict(for: "s", workspaceID: workspace.id), .application)
    }

    // MARK: Menu

    func testMenuListsWorkspacesAndKeepsTheGridEntryDisabled() throws {
        var settings = AppSettings.default
        settings.language = .english
        settings.gridEnabled = false
        settings.workspaces = [Workspace(name: "Work"), Workspace(name: "Home")]
        let target = StatusBarController.self as AnyObject

        func items(_ settings: AppSettings) throws -> (grid: NSMenuItem, workspaces: NSMenu) {
            let menu = StatusBarController.makeMenu(settings: settings, target: target)
            menu.update()
            let submenu = try XCTUnwrap(menu.items.first { $0.title == "Open Workspace" }?.submenu)
            submenu.update()
            return (try XCTUnwrap(menu.items.first { $0.title == "Desktop Grid" }), submenu)
        }

        var result = try items(settings)
        XCTAssertFalse(result.grid.isEnabled)
        XCTAssertEqual(result.workspaces.items.map(\.title), ["Work", "Home"])
        XCTAssertEqual(result.workspaces.items.compactMap { $0.representedObject as? UUID }, settings.workspaces.map(\.id))
        XCTAssertTrue(result.workspaces.items.allSatisfy(\.isEnabled))

        settings.gridEnabled = true
        settings.workspaces = []
        result = try items(settings)
        XCTAssertTrue(result.grid.isEnabled)
        XCTAssertEqual(result.workspaces.items.map(\.title), ["No workspaces yet"])
        XCTAssertFalse(result.workspaces.items[0].isEnabled)
    }

    func testMenuListsEachPanelOnceBeforeAbout() throws {
        var settings = AppSettings.default
        settings.language = .english
        let target = StatusBarController.self as AnyObject
        let menu = StatusBarController.makeMenu(settings: settings, target: target)
        let plain = menu.items.map(\.title)
        XCTAssertFalse(plain.contains { $0.hasPrefix("Plugin Panels") })

        for _ in 0..<2 {
            StatusBarController.updatePanelItems([(id: "b", title: "Timeline"), (id: "a", title: "Notes")], in: menu, target: target)
        }
        let about = try XCTUnwrap(menu.items.firstIndex { $0.title == "About Switchly" })
        XCTAssertEqual(menu.items[(about - 2)..<about].map(\.title), ["Notes", "Timeline"])
        XCTAssertEqual(menu.items[(about - 2)..<about].compactMap { $0.representedObject as? String }, ["a", "b"])
        XCTAssertTrue(menu.items[(about - 2)..<about].allSatisfy { $0.isEnabled && $0.target === target })

        StatusBarController.updatePanelItems([], in: menu, target: target)
        XCTAssertEqual(menu.items.map(\.title), plain)
    }

    // MARK: Late switch results

    func testLateSwitchDoesNotCloseAReopenedBar() async throws {
        let workspace = Workspace(name: "Work", appItems: [WorkspaceAppItem(bundleIdentifier: "e", appName: "Example")])
        let service = try makeService { $0.workspaces = [workspace] }
        let switcher = HeldSwitcher()
        let model = WorkspaceBarViewModel(settingsService: service, windowMonitorService: SingleWindowMonitor(),
                                          windowSwitchService: switcher)
        let statistics = UsageStatisticsService(writer: RecordingStatisticsWriter())
        let panel = PassiveWorkspacePanel(viewModel: model, statisticsService: statistics)
        defer { panel.orderOut(nil) }

        panel.show(workspaceID: workspace.id, source: .statusMenu)
        XCTAssertEqual(statistics.snapshot().totals().workspacePointer, 1)
        panel.activate(try XCTUnwrap(model.selectedItem))
        await wait("switch started") { switcher.isHolding }
        XCTAssertFalse(model.isVisible)

        panel.show(workspaceID: workspace.id)
        switcher.release()
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertTrue(model.isVisible, "the late result belongs to the previous presentation")
        XCTAssertTrue(panel.isVisible)

        panel.activate(try XCTUnwrap(model.selectedItem))
        await wait("second switch started") { switcher.isHolding }
        switcher.release()
        await wait("an ordinary switch still closes the bar") { !panel.isVisible }
    }
}
