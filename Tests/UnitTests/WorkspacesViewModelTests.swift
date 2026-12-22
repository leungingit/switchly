import AppKit
import Combine
import XCTest
@testable import Switchly

final class WorkspacesViewModelTests: XCTestCase {
    @MainActor
    func testAppearanceNotificationPreservesWorkspaceEditingState() async throws {
        let fixture = try SettingsEditFixture()
        let shortcuts = WorkspaceTestShortcutService()
        let viewModel = WorkspacesViewModel(
            settingsService: fixture.service,
            shortcutService: shortcuts,
            installedAppsService: nil
        )
        let selectedID = viewModel.settings.workspaces[1].id
        viewModel.selectedWorkspaceID = selectedID
        viewModel.settings.workspaces[1].name = "正在编辑的工作区"
        viewModel.errorMessage = "保留当前错误状态"

        let updated = expectation(description: "外观设置实时同步")
        let observation = viewModel.$settings
            .first { $0.preferencesGlassOpacity == 0.24 }
            .sink { _ in updated.fulfill() }
        defer { observation.cancel() }

        var savedSettings = fixture.changedPreferences()
        try fixture.service.saveSettings(savedSettings)
        await fulfillment(of: [updated], timeout: 2)

        XCTAssertEqual(viewModel.settings.preferencesGlassOpacity, 0.24)
        XCTAssertEqual(viewModel.settings.crystalMaterial, savedSettings.crystalMaterial)
        XCTAssertTrue(viewModel.settings.enableBackgroundBlur)
        XCTAssertTrue(viewModel.settings.gridEnabled)
        XCTAssertFalse(viewModel.settings.activityTracking.enabled)
        XCTAssertFalse(viewModel.settings.usageStatisticsEnabled)
        XCTAssertEqual(viewModel.settings.theme, savedSettings.theme)
        XCTAssertEqual(viewModel.selectedWorkspace?.name, "正在编辑的工作区")
        XCTAssertEqual(viewModel.selectedWorkspaceID, selectedID)
        XCTAssertEqual(viewModel.errorMessage, "保留当前错误状态")

        // 第二次外部保存后不让出主线程，覆盖主队列尚未派发通知的情况。
        savedSettings.pluginGrants.removeAll()
        savedSettings.gridLayouts["display"] = Array(1...9)
        savedSettings.efficiencyBaselinePreset = .conservative
        try fixture.service.saveSettings(savedSettings)

        savedSettings.workspaces[1].name = "工作区新名称"
        try fixture.assertSave(expected: savedSettings) {
            viewModel.updateSelectedWorkspace { $0.name = "工作区新名称" }
        }
        XCTAssertEqual(viewModel.settings, savedSettings)
        XCTAssertEqual(viewModel.selectedWorkspaceID, selectedID)
        XCTAssertEqual(shortcuts.setupCount, 1)
    }
}

final class StatisticsBaselineSettingsTests: XCTestCase {
    @MainActor
    func testFirstSubscriptionCatchesUpAndCustomPresetStartsFromLatestValues() throws {
        let fixture = try SettingsEditFixture()
        let viewModel = StatisticsViewModel(
            service: UsageStatisticsService(writer: RecordingStatisticsWriter()),
            settingsService: fixture.service
        )
        // 先访问插件页并保存，再进入常规页订阅变更。
        var latest = fixture.changedPreferences()
        try fixture.service.saveSettings(latest)
        viewModel.observeSettingsChanges()
        XCTAssertEqual(viewModel.language, .simplifiedChinese)
        XCTAssertFalse(viewModel.isEnabled)
        XCTAssertFalse(viewModel.didLoad)

        latest.efficiencyBaselinePreset = .conservative
        latest.workspaces[0].name = "刚改名"
        try fixture.service.saveSettings(latest)
        latest.efficiencyBaselinePreset = .custom
        latest.efficiencyBaselineCustom = .conservative
        try fixture.assertSave(expected: latest) { viewModel.setPreset(.custom) }
        XCTAssertEqual(viewModel.baseline, EfficiencyBaseline(preset: .custom, values: .conservative))
    }

    @MainActor
    func testCustomEditAndResetKeepChangesPendingNotification() throws {
        let fixture = try SettingsEditFixture()
        let viewModel = StatisticsViewModel(
            service: UsageStatisticsService(writer: RecordingStatisticsWriter()),
            settingsService: fixture.service
        )
        viewModel.observeSettingsChanges()
        var latest = fixture.changedPreferences()
        latest.efficiencyBaselinePreset = .custom
        latest.efficiencyBaselineCustom = .standard
        latest.efficiencyBaselineCustom?.quickSwitchMouseSeconds = 17
        try fixture.service.saveSettings(latest)

        latest.efficiencyBaselineCustom?.workspaceKeyboardSeconds = 4
        try fixture.assertSave(expected: latest) {
            viewModel.setCustomSeconds(4, feature: .workspace, keyboard: true)
        }
        XCTAssertEqual(viewModel.baseline.values, latest.efficiencyBaselineCustom)

        latest.pluginGrants.removeAll()
        latest.usageStatisticsEnabled = true
        try fixture.service.saveSettings(latest)
        latest.efficiencyBaselinePreset = .standard
        latest.efficiencyBaselineCustom = nil
        try fixture.assertSave(expected: latest) { viewModel.restoreRecommendedBaseline() }
        XCTAssertEqual(viewModel.baseline, .recommended)
        XCTAssertTrue(viewModel.isEnabled)
    }
}

private final class SettingsEditFixture {
    private let suiteName: String
    private let defaults: UserDefaults
    let service: SettingsService

    init() throws {
        let suiteName = "com.switchly.tests.SettingsEdits.\(UUID().uuidString)"
        self.suiteName = suiteName
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        self.defaults = defaults
        service = SettingsService(defaults: defaults)
        var initial = AppSettings.default
        initial.enableBackgroundBlur = false
        initial.crystalMaterial.glassStyle = .opaque
        initial.gridEnabled = false
        initial.usageStatisticsEnabled = true
        initial.workspaces = [Workspace(name: "工作区一"), Workspace(name: "工作区二")]
        initial.activityTracking.enabled = true
        initial.activityTracking.screenshotsEnabled = true
        initial.pluginGrants["example"] = PluginGrant(isEnabled: true, permissions: ["activity.read"])
        try service.saveSettings(initial)
    }

    deinit { defaults.removePersistentDomain(forName: suiteName) }

    func changedPreferences() -> AppSettings {
        var updated = service.loadSettings()
        updated.activityTracking.enabled = false
        updated.activityTracking.screenshotsEnabled = false
        updated.usageStatisticsEnabled = false
        updated.pluginGrants["example"] = PluginGrant(isEnabled: false, permissions: [])
        updated.preferencesGlassOpacity = 0.24
        updated.crystalMaterial.glassStyle = .transparent
        updated.enableBackgroundBlur = true
        updated.gridEnabled = true
        updated.crystalMaterial.topSheenOpacity = 0.31
        updated.language = .simplifiedChinese
        updated.gridLayouts["display"] = [2, 1, 3, 4, 5, 6, 7, 8, 9]
        return updated
    }

    func assertSave(expected: AppSettings, file: StaticString = #filePath, line: UInt = #line,
                    edit: () -> Void) throws {
        var observed: [AppSettings] = []
        let subscription = NotificationCenter.default.publisher(for: .settingsDidChange)
            .sink { [service] _ in observed.append(service.loadSettings()) }
        defer { subscription.cancel() }
        edit()
        XCTAssertEqual(observed, [expected], file: file, line: line)
        XCTAssertEqual(service.loadSettings(), expected, file: file, line: line)
        let fresh = SettingsService(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        XCTAssertEqual(fresh.loadSettings(), expected, file: file, line: line)
    }
}

private final class WorkspaceTestShortcutService: ShortcutServiceProtocol {
    private(set) var setupCount = 0
    func setupGlobalShortcuts() { setupCount += 1 }
    func registerShortcut(for app: MonitoredApp, key: String) {}
    func unregisterShortcut(for app: MonitoredApp) {}
    func updateGlobalShortcut(_ key: String?) {}
    func unregisterAllShortcuts() {}
}
