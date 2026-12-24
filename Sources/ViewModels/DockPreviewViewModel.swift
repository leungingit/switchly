//
//  DockPreviewViewModel.swift
//  Switchly
//
//  ViewModel for the per-app dock preview bar.
//  Shows windows belonging to a single application whose Dock icon is hovered.
//

import Foundation
import Combine
import AppKit

class DockPreviewViewModel: ObservableObject {
    @Published var windows: [WindowInfo] = []
    @Published private(set) var isEnumeratingWindows = false
    @Published private(set) var isResolvingWindowOverlays = false
    @Published private(set) var isWindowDiscoveryLimited = false
    @Published var selectedWindow: WindowInfo?
    @Published var isPanelVisible: Bool = false
    /// 指针正快速滑过 Dock，面板显示轻量速览；完整内容停用，直到指针停下。
    @Published private(set) var isGlancing = false
    @Published var appName: String = ""
    @Published var panelWidth: CGFloat = 200
    @Published var panelHeight: CGFloat = 180
    @Published private(set) var settings: AppSettings
    /// The plugin card replaces the window strip (plugin option).
    @Published private(set) var hidesWindowStrip = false
    /// A plugin card (`center` slot) sits below the window strip.
    private var hasPluginCard = false
    /// Natural height of the plugin card as laid out (0 until measured).
    private var measuredPluginCardHeight: CGFloat = 0
    /// Plugin overlays for the hovered app (docs/dock-preview-plugins-design.md).
    let pluginOverlay: DockPluginOverlayModel

    private let windowMonitorService: WindowMonitorServiceProtocol
    private let windowSwitchService: WindowSwitchServiceProtocol
    private let settingsService: SettingsServiceProtocol
    private let activationTracker: AppActivationTracking
    private var cancellables = Set<AnyCancellable>()
    @Published private(set) var isInstanceUnresolved = false
    private var currentTarget: DockWindowTarget = .product
    private var currentOriginalBundleURL: URL?
    private var refreshRevision = 0
    private var sizingArea: CGSize?
    private var currentBundleID: String?
    private(set) var currentBundleURL: URL?

    init(
        windowMonitorService: WindowMonitorServiceProtocol = WindowMonitorService.shared,
        windowSwitchService: WindowSwitchServiceProtocol = WindowSwitchService.shared,
        settingsService: SettingsServiceProtocol = SettingsService.shared,
        pluginOverlay: DockPluginOverlayModel = DockPluginOverlayModel(),
        activationTracker: AppActivationTracking = AppActivationTracker.shared
    ) {
        self.pluginOverlay = pluginOverlay
        self.activationTracker = activationTracker
        self.windowMonitorService = windowMonitorService
        self.windowSwitchService = windowSwitchService
        self.settingsService = settingsService
        self.settings = settingsService.loadSettings()
        setupObservers()
    }

    func showPanel(forApp appName: String, bundleURL: URL? = nil,
                   originalBundleURL: URL? = nil, target: DockWindowTarget = .product) {
        if isGlancing { isGlancing = false }
        // A Dock panel can stay ordered out while Preferences changes. Read
        // before presenting, even if SwiftUI has not mounted its view yet.
        let latest = settingsService.loadSettings()
        if settings != latest { settings = latest }
        if currentTarget != target || (target != .product && currentOriginalBundleURL != originalBundleURL) {
            clearPreviewWindows()
        }
        currentTarget = target
        currentOriginalBundleURL = originalBundleURL
        self.currentBundleURL = bundleURL
        if self.appName != appName { self.appName = appName }
        if !isPanelVisible { isPanelVisible = true }
        refreshOnlineWeatherIfNeeded()
        refreshWindows(forApp: appName, bundleURL: bundleURL)
    }

    /// 进入速览：撤下完整内容和插件，之后的速览更新不再触动本模型。
    func beginGlance() {
        guard isPanelVisible, !isGlancing else { return }
        refreshRevision += 1
        isGlancing = true
        pluginOverlay.stop()
    }

    /// 速览要显示的内容。只读取已有结果，不发布状态，也不启动扫描、插件或截图。
    func glanceContent(forApp appName: String, bundleURL: URL?, originalBundleURL: URL?,
                       target: DockWindowTarget, sizingArea: CGSize?) -> DockGlanceContent {
        var windows: [WindowInfo] = []
        var accessoryHeight: CGFloat = 0
        var isUnresolved = false
        switch resolveApp(named: appName, bundleURL: bundleURL, originalBundleURL: originalBundleURL, target: target) {
        case .unresolved:
            isUnresolved = true
        case .resolved(let app, let instance):
            guard let app else { break }
            let productRoot = instance == nil ? WindowAttribution.productRootURL(for: bundleURL) : nil
            windows = windowMonitorService.knownDockWindows(ownedBy: productRoot, fallbackPID: app.processIdentifier).windows
            if let bundleID = app.bundleIdentifier, pluginOverlay.hasWindowPlugins(bundleID: bundleID) {
                accessoryHeight = DesignTokens.Plugin.controlSmall
            }
        }
        let size = DockPanelMetrics.panelSize(
            spec: settings.dockPreviewLayout.spec, count: windows.count, cardWidth: settings.dockPreviewCardWidth,
            visibleSize: sizingArea ?? NSScreen.main?.visibleFrame.size ?? CGSize(width: 800, height: 600),
            titleAccessoryHeight: accessoryHeight
        )
        return DockGlanceContent(appName: appName, bundleURL: bundleURL, windows: windows, isUnresolved: isUnresolved, size: size, settings: settings)
    }

    func hidePanel() {
        refreshRevision += 1
        isPanelVisible = false
        pluginOverlay.stop()
    }

    /// Refresh the opt-in online weather at most once per interval; manual
    /// weather never touches the network.
    func refreshOnlineWeatherIfNeeded() {
        guard settings.onlineWeather.enabled else { return }
        OnlineWeatherService.shared.refreshIfNeeded()
    }

    func refreshWindows(forApp appName: String, bundleURL: URL? = nil) {
        refreshRevision += 1
        let revision = refreshRevision
        let instance: DockProcessIdentity?
        let runningApp: NSRunningApplication?
        switch resolveApp(named: appName, bundleURL: bundleURL, originalBundleURL: currentOriginalBundleURL, target: currentTarget) {
        case .unresolved:
            showUnresolvedInstance()
            return
        case .resolved(let app, let process):
            instance = process
            runningApp = app
        }
        guard let runningApp, let bundleID = runningApp.bundleIdentifier else {
            if instance != nil {
                showUnresolvedInstance()
            } else {
                isInstanceUnresolved = false
                clearPreviewWindows()
                updatePanelWidth()
            }
            return
        }

        // 已绑定实例和按名称匹配的目标只查其 PID，避免混入同名产品或另一实例。
        let productRoot = instance == nil ? WindowAttribution.productRootURL(for: bundleURL) : nil
        let snapshot = windowMonitorService.dockWindows(ownedBy: productRoot, fallbackPID: runningApp.processIdentifier)
        let matched = snapshot.windows
        guard revision == refreshRevision else { return }
        if let instance, !instance.isCurrent { showUnresolvedInstance(); return }
        if instance == nil, let path = currentOriginalBundleURL?.path, DockInstanceResolver.livePIDs(path: path).count > 1 {
            showUnresolvedInstance()
            return
        }
        isInstanceUnresolved = false
        currentBundleID = bundleID
        AppLogger.info("Refreshing dock preview windows. appName=\(appName), bundleURL=\(bundleURL?.path ?? "nil"), resolvedPID=\(runningApp.processIdentifier), matchedCount=\(matched.count), resolvingOverlays=\(snapshot.isResolvingOverlays)")

        // 监控器每约 2s 触发一次刷新；@Published 对同值赋值也会发布，
        // 会让面板内容重绘并以相同 frame 重复 setFrame（周期性闪白）。内容未变则不赋值。
        if !Self.sameWindows(windows, matched) { self.windows = matched }
        // 监控器每约 2s 会后台重扫 AX 窗口；已有窗口时的刷新不应让标题栏闪出“正在查找”。
        let enumerating = (windowMonitorService.isEnumeratingWindows || snapshot.isResolvingOverlays) && matched.isEmpty
        if isEnumeratingWindows != enumerating { isEnumeratingWindows = enumerating }
        let limited = windowMonitorService.isWindowDiscoveryLimited
        if isWindowDiscoveryLimited != limited { isWindowDiscoveryLimited = limited }
        let newSelected = matched.first { $0.id == selectedWindow?.id } ?? matched.first
        if selectedWindow?.id != newSelected?.id { selectedWindow = newSelected }
        updatePanelWidth()
        updatePluginOverlay(app: runningApp, bundleID: bundleID)
        if isResolvingWindowOverlays != snapshot.isResolvingOverlays {
            isResolvingWindowOverlays = snapshot.isResolvingOverlays
        }
    }

    private func clearPreviewWindows() {
        currentBundleID = nil
        if !windows.isEmpty { windows = [] }
        if selectedWindow != nil { selectedWindow = nil }
        if isEnumeratingWindows { isEnumeratingWindows = false }
        if isWindowDiscoveryLimited { isWindowDiscoveryLimited = false }
        pluginOverlay.stop()
        if isResolvingWindowOverlays { isResolvingWindowOverlays = false }
    }

    private func showUnresolvedInstance() {
        if !isInstanceUnresolved { isInstanceUnresolved = true }
        clearPreviewWindows()
        updatePanelWidth()
    }

    /// Plugins render per app; the first window (if any) supplies ctx.window.
    /// Apps such as Music are often used with their window closed, so an
    /// empty window list still mounts the overlay.
    private func updatePluginOverlay(app: NSRunningApplication, bundleID: String) {
        guard isPanelVisible else { return }
        let window = windows.first
        pluginOverlay.start(context: PluginRenderContext(
            bundleID: bundleID,
            pid: app.processIdentifier,
            appName: app.localizedName ?? appName,
            windowID: window.map { UInt32($0.id) } ?? 0,
            titleSummary: PluginRenderContext.summarize(title: window?.windowTitle ?? ""),
            lastActiveAt: activationTracker.lastActiveAt(bundleID: bundleID)?.timeIntervalSince1970
        ))
    }

    func pluginContext(for window: WindowInfo) -> PluginRenderContext? {
        guard let bundleID = currentBundleID,
              let started = WindowCaptureProcessIdentity.startedAt(pid: window.ownerPID) else { return nil }
        return PluginRenderContext(bundleID: bundleID, pid: window.ownerPID, appName: appName,
                                   windowID: window.id, titleSummary: PluginRenderContext.summarize(title: window.windowTitle),
                                   captureTarget: WindowCaptureTarget(windowID: window.id, pid: window.ownerPID,
                                                                      processStartedAt: started,
                                                                      isMinimized: window.isMinimized, isHidden: window.isHidden))
    }

    private enum AppResolution {
        case unresolved
        case resolved(NSRunningApplication?, instance: DockProcessIdentity?)
    }

    private func resolveApp(named appName: String, bundleURL: URL?, originalBundleURL: URL?,
                            target: DockWindowTarget) -> AppResolution {
        switch target {
        case .unresolved:
            return .unresolved
        case .instance(let process):
            guard process.isCurrent else { return .unresolved }
            return .resolved(NSRunningApplication(processIdentifier: process.pid), instance: process)
        case .product:
            if let path = originalBundleURL?.path, DockInstanceResolver.livePIDs(path: path).count > 1 {
                return .unresolved
            }
            return .resolved(findRunningApp(named: appName, bundleURL: bundleURL), instance: nil)
        }
    }

    /// Finds the running application for a hovered Dock icon.
    ///
    /// 1. When the Dock AX item's bundle URL is available, match it against
    ///    the running apps' bundle URLs. This is authoritative and resolves
    ///    duplicate display names (e.g. ChatGPT Desktop vs ChatGPT Atlas)
    ///    that name matching cannot tell apart. Returns nil when no running
    ///    app matches — the hovered app is simply not running, and its
    ///    preview must show no windows rather than another app's windows.
    /// 2. Falls back to the display name, with fuzzy matching to handle
    ///    discrepancies between the Dock AX title and the system's localized
    ///    name (e.g. "Visual Studio Code" vs "Code").
    private func findRunningApp(named axTitle: String, bundleURL: URL?) -> NSRunningApplication? {
        if let bundleURL {
            // Match any .regular process belonging to the product root (see
            // WindowAttribution). A nested bundle inside the app (e.g.
            // WeChatAppEx.app within WeChat.app) can run on its own, so an
            // exact URL match would miss the product.
            guard let productRoot = WindowAttribution.productRootURL(for: bundleURL) else {
                AppLogger.warning("Dock preview: could not resolve product root. axTitle=\(axTitle), bundleURL=\(bundleURL.path)")
                return nil
            }
            let byURL = RunningAppIndex.shared.apps(inProduct: productRoot).first {
                $0.activationPolicy == .regular
            }
            if let app = byURL {
                AppLogger.verbose("Dock preview: matched by product root. axTitle=\(axTitle), root=\(productRoot.path), pid=\(app.processIdentifier)")
                return app
            }
            // The hovered product is not running: return nil so the preview
            // shows no windows instead of leaking another app's windows.
            AppLogger.debug("Dock preview: no running app for product root. axTitle=\(axTitle), root=\(productRoot.path)")
            return nil
        }

        // 1. Exact match on localizedName. Several products can share a
        // display name (e.g. ChatGPT and ChatGPT Atlas), so when the name is
        // ambiguous prefer the process that actually has visible windows on
        // the current space — otherwise the wrong app's windows would be
        // shown and switching would jump to that app.
        let runningApps = NSWorkspace.shared.runningApplications
        let exactMatches = runningApps.filter {
            $0.localizedName == axTitle && $0.activationPolicy == .regular
        }
        if let best = disambiguate(exactMatches) {
            AppLogger.debug("Dock preview: exact match. axTitle=\(axTitle), localizedName=\(best.localizedName ?? "nil"), pid=\(best.processIdentifier)")
            return best
        }

        // 2. Fuzzy match: the AX title contains the localized name, or vice versa.
        let axLower = axTitle.lowercased()
        var fuzzyMatches: [NSRunningApplication] = []
        for app in runningApps {
            guard let name = app.localizedName?.lowercased() else { continue }
            if (axLower.contains(name) || name.contains(axLower)) && app.activationPolicy == .regular {
                fuzzyMatches.append(app)
            }
        }
        if let best = disambiguate(fuzzyMatches) {
            AppLogger.debug("Dock preview: fuzzy match. axTitle=\(axTitle), localizedName=\(best.localizedName ?? "nil"), bundleID=\(best.bundleIdentifier ?? "nil"), pid=\(best.processIdentifier)")
            return best
        }

        AppLogger.warning("Dock preview: no match found. axTitle=\(axTitle)")
        return nil
    }

    /// Picks the most likely process among several apps sharing the same
    /// display name. Prefers the one with windows on the current space (the
    /// one the user can actually see in the Dock preview); falls back to the
    /// first match when the name is still ambiguous.
    private func disambiguate(_ candidates: [NSRunningApplication]) -> NSRunningApplication? {
        guard let first = candidates.first else {
            return nil
        }
        guard candidates.count > 1 else {
            return first
        }

        // On-screen windows are all this decision needs (which of two
        // same-named apps has anything visible), and the fast path skips the
        // Accessibility-heavy full enumeration this refresh runs again right
        // afterwards anyway.
        let pidsWithWindows = Set(windowMonitorService.getOnScreenWindows().map(\.ownerPID))
        if let withWindows = candidates.first(where: { pidsWithWindows.contains($0.processIdentifier) }) {
            AppLogger.debug("Dock preview: disambiguated duplicate app name by visible windows. pid=\(withWindows.processIdentifier), candidates=\(candidates.map { $0.processIdentifier })")
            return withWindows
        }

        AppLogger.warning("Dock preview: duplicate app name without window disambiguation. name=\(first.localizedName ?? "?"), pids=\(candidates.map { $0.processIdentifier })")
        return first
    }

    /// Called by the view with the card's laid-out height so the panel grows
    /// to fit whichever layout the plugin renders.
    func pluginCardHeightMeasured(_ height: CGFloat) {
        // Not gated on hasPluginCard: the card can lay out (and report) a
        // frame before the slot publisher flips that flag.
        guard abs(height - measuredPluginCardHeight) > 0.5 else { return }
        measuredPluginCardHeight = height
        updatePanelWidth()
    }

    /// The panel knows which screen it opens on; until it says so, the main
    /// screen is the best guess.
    func setSizingArea(_ area: CGSize) {
        guard sizingArea != area else { return }
        sizingArea = area
        if isPanelVisible { updatePanelWidth() }
    }

    /// Recalculates the panel width and height based on the current card size
    /// setting and window count. The panel exactly fits the content without
    /// clipping or extra padding.
    private func updatePanelWidth() {
        let visible = sizingArea ?? NSScreen.main?.visibleFrame.size ?? CGSize(width: 800, height: 600)
        let size = DockPanelMetrics.panelSize(
            spec: settings.dockPreviewLayout.spec,
            count: windows.count,
            cardWidth: settings.dockPreviewCardWidth,
            visibleSize: visible,
            titleAccessoryHeight: currentBundleID.map { pluginOverlay.hasWindowPlugins(bundleID: $0) } == true ? DesignTokens.Plugin.controlSmall : 0
        )
        let hideStrip = hasPluginCard && pluginOverlay.hidesWindowPreviews(in: settings)
        if hidesWindowStrip != hideStrip { hidesWindowStrip = hideStrip }
        guard hasPluginCard else {
            setPanelSize(width: size.width, height: size.height)
            return
        }

        let cardExtra = measuredPluginCardHeight > 0
            ? measuredPluginCardHeight + DesignTokens.Spacing.sm
            : DesignTokens.Plugin.belowCardHeight
        let minWidth = DesignTokens.Plugin.belowCardMinWidth
        let maxHeight = visible.height - DockPanelMetrics.screenMargin
        // With no windows (or the option on) the card replaces the strip area.
        if windows.isEmpty || hideStrip {
            setPanelSize(width: minWidth, height: min(maxHeight, DockPanelMetrics.headerHeight + cardExtra))
        } else {
            setPanelSize(width: max(size.width, minWidth), height: min(maxHeight, size.height + cardExtra))
        }
    }

    /// 仅在尺寸真实变化时发布，避免相同尺寸触发面板重复 setFrame。
    private func setPanelSize(width: CGFloat, height: CGFloat) {
        if panelHeight != height { panelHeight = height }
        if panelWidth != width { panelWidth = width }
    }

    /// 比较窗口列表的全部展示字段；`WindowInfo.==` 只比 id，不能用于判断“无变化”。
    private static func sameWindows(_ a: [WindowInfo], _ b: [WindowInfo]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy {
            $0.id == $1.id && $0.windowTitle == $1.windowTitle && $0.bounds == $1.bounds
                && $0.isOnCurrentSpace == $1.isOnCurrentSpace && $0.isMinimized == $1.isMinimized
                && $0.isHidden == $1.isHidden && $0.isOnOtherSpace == $1.isOnOtherSpace
        }
    }

    /// Refreshes the current app's windows (called on windowListDidRefresh).
    private func refreshCurrentApp() {
        guard isPanelVisible, !isGlancing, !appName.isEmpty else { return }
        refreshWindows(forApp: appName, bundleURL: currentBundleURL)
    }

    func selectWindow(offset: Int) {
        guard !windows.isEmpty else {
            selectedWindow = nil
            return
        }

        guard let selectedWindow,
              let currentIndex = windows.firstIndex(of: selectedWindow) else {
            self.selectedWindow = windows[0]
            return
        }

        let nextIndex = (currentIndex + offset + windows.count) % windows.count
        self.selectedWindow = windows[nextIndex]
    }

    @discardableResult
    func switchToWindowAndHide(_ window: WindowInfo) async -> Bool {
        do {
            try await windowSwitchService.switchToWindow(window)
            await MainActor.run {
                self.hidePanel()
            }
            return true
        } catch {
            AppLogger.error("Dock preview switch failed. windowID=\(window.id), owner=\(window.ownerName), error=\(error)")
            return false
        }
    }

    @discardableResult
    func switchToSelectedWindow() async -> Bool {
        guard let window = selectedWindow else {
            return false
        }
        return await switchToWindowAndHide(window)
    }

    private func setupObservers() {
        pluginOverlay.slotsPublisher
            .map { $0[.center] != nil }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] has in
                self?.hasPluginCard = has
                self?.updatePanelWidth()
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .settingsDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let latest = self.settingsService.loadSettings()
                let grantsChanged = self.settings.pluginGrants != latest.pluginGrants
                self.settings = latest
                if grantsChanged { self.pluginOverlay.reloadCurrentContext() }
                self.updatePanelWidth()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .windowListDidRefresh)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshCurrentApp()
            }
            .store(in: &cancellables)
    }
}
