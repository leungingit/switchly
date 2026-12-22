//
//  StatusBarView.swift
//  Switchly
//
//  Status bar item with menu
//

import SwiftUI
import AppKit
import Combine
import QuartzCore

class StatusBarController: NSObject, NSMenuDelegate {
    static let shared = StatusBarController()
    
    private var statusItem: NSStatusItem?
    private var popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()
    private var statusIconRestoreWorkItem: DispatchWorkItem?
    private var panelMenuTask: Task<Void, Never>?
    
    private override init() {
        super.init()
        AppLogger.info("Initializing StatusBarController")
        setupStatusItem()
        setupPopover()
        setupObservers()
    }
    
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        AppLogger.debug("Created status item. hasButton=\(statusItem?.button != nil)")
        
        if let button = statusItem?.button {
            configureStatusButton(button)
            button.action = #selector(togglePopover(_:))
            button.target = self
            AppLogger.debug("Configured status item button. hasImage=\(button.image != nil), action=\(String(describing: button.action)), target=\(String(describing: button.target))")
        } else {
            AppLogger.error("Status item button is nil")
        }
        
        setupMenu()
    }

    private func configureStatusButton(_ button: NSStatusBarButton) {
        // Template image: the system tints it for the menu bar's appearance
        // (dark text on a light bar, white on a dark one).
        let symbol = SettingsService.shared.loadSettings().menuBarIcon.symbolName
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Switchly")
        image?.isTemplate = true
        button.image = image
        button.contentTintColor = nil
        button.setAccessibilityLabel("Switchly")
        button.setAccessibilityIdentifier("switchly.status-menu")
    }
    
    private func setupMenu() {
        let menu = Self.makeMenu(settings: SettingsService.shared.loadSettings(), target: self)
        menu.delegate = self
        statusItem?.menu = menu
        refreshPanelMenu(menu)
        AppLogger.info("Configured status menu. itemCount=\(menu.items.count)")
    }

    /// Rebuilt on every settings change, so titles, the grid switch and the
    /// workspace list never go stale.
    static func makeMenu(settings: AppSettings, target: AnyObject) -> NSMenu {
        let menu = NSMenu()
        // AppKit otherwise re-enables every item whose target responds, which
        // made the disabled Desktop Grid entry clickable without effect.
        menu.autoenablesItems = false
        
        let openPreviewItem = NSMenuItem(title: settings.language.localizedString("Open Preview"), action: #selector(openPreview), keyEquivalent: "")
        openPreviewItem.target = target
        menu.addItem(openPreviewItem)

        menu.addItem(makeWorkspaceItem(settings: settings, target: target))

        let desktopGridItem = NSMenuItem(title: settings.language.localizedString("Desktop Grid"), action: #selector(openDesktopGrid), keyEquivalent: "")
        desktopGridItem.target = target
        // R10: the master switch is the only gate. The entry stays visible so
        // the feature is discoverable, but it cannot open the overview while
        // the grid is off (Preferences → Desktop Grid turns it on).
        desktopGridItem.isEnabled = settings.gridEnabled
        menu.addItem(desktopGridItem)

        menu.addItem(NSMenuItem.separator())
        let preferencesItem = NSMenuItem(title: settings.language.localizedString("Preferences..."), action: #selector(openPreferences), keyEquivalent: "")
        preferencesItem.target = target
        menu.addItem(preferencesItem)

        let workspacesItem = NSMenuItem(title: settings.language.localizedString("Workspaces..."), action: #selector(openWorkspaces), keyEquivalent: "")
        workspacesItem.target = target
        menu.addItem(workspacesItem)

        let statisticsItem = NSMenuItem(title: settings.language.localizedString("Statistics..."), action: #selector(openStatistics), keyEquivalent: "")
        statisticsItem.target = target
        menu.addItem(statisticsItem)
        
        let panels = NSMenuItem(title: settings.language.localizedString("Plugin Panels..."), action: #selector(openPluginPanels), keyEquivalent: "")
        panels.target = target; menu.addItem(panels)

        let aboutItem = NSMenuItem(title: settings.language.localizedString("About Switchly"), action: #selector(openAboutWindow), keyEquivalent: "")
        aboutItem.target = target
        menu.addItem(aboutItem)
        
        menu.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: settings.language.localizedString("Quit Switchly"), action: #selector(quitApp), keyEquivalent: "")
        quitItem.target = target
        menu.addItem(quitItem)
        
        return menu
    }

    /// The pointer entry to the workspace bar; a workspace without a shortcut
    /// is reachable only from here.
    private static func makeWorkspaceItem(settings: AppSettings, target: AnyObject) -> NSMenuItem {
        let item = NSMenuItem(title: settings.language.localizedString("Open Workspace"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for workspace in settings.workspaces {
            let entry = NSMenuItem(title: workspace.name, action: #selector(openWorkspace(_:)), keyEquivalent: "")
            entry.target = target
            entry.representedObject = workspace.id
            submenu.addItem(entry)
        }
        if settings.workspaces.isEmpty {
            let empty = NSMenuItem(title: settings.language.localizedString("No workspaces yet"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        }
        item.submenu = submenu
        return item
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshPanelMenu(menu)
    }

    /// 仅发现声明了 panel 的包，不在打开菜单时启动插件或读取活动数据。
    private func refreshPanelMenu(_ menu: NSMenu) {
        panelMenuTask?.cancel()
        panelMenuTask = Task { @MainActor [weak self, weak menu] in
            let installed = await Task.detached(priority: .userInitiated) {
                PluginHost.shared.installedPlugins().filter { $0.package.manifest.supportsPanel }
            }.value
            guard let self, let menu, !Task.isCancelled else { return }
            for item in menu.items where item.action == #selector(openPluginPanel(_:)) {
                menu.removeItem(item)
            }
            let language = SettingsService.shared.loadSettings().language
            let panels = installed.sorted {
                $0.package.manifest.displayName(preferredLanguages: [language.rawValue])
                    .localizedStandardCompare($1.package.manifest.displayName(preferredLanguages: [language.rawValue])) == .orderedAscending
            }
            guard let launcher = menu.items.firstIndex(where: { $0.action == #selector(StatusBarController.openPluginPanels) }) else { return }
            for (offset, plugin) in panels.enumerated() {
                let item = NSMenuItem(title: plugin.package.manifest.displayName(preferredLanguages: [language.rawValue]),
                                      action: #selector(openPluginPanel(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = plugin.id
                menu.insertItem(item, at: launcher + offset)
            }
        }
    }
    
    private func setupPopover() {
        popover.contentSize = NSSize(width: 300, height: 200)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: StatusBarPopoverView())
        AppLogger.debug("Configured status popover. contentSize=\(popover.contentSize)")
    }

    private func setupObservers() {
        NotificationCenter.default.publisher(for: .settingsDidChange)
            .sink { [weak self] _ in
                AppLogger.info("Status bar settings changed; rebuilding menu")
                if let button = self?.statusItem?.button {
                    self?.configureStatusButton(button)
                }
                self?.setupMenu()
            }
            .store(in: &cancellables)

        // A window switch completed without any panel on screen (single-window
        // auto-switch, current-app window shortcut). LSUIElement apps have no
        // Dock icon, so a pulse on the status item is the only confirmation
        // the user gets that the switch happened.
        NotificationCenter.default.publisher(for: .switchDidComplete)
            .sink { [weak self] _ in
                self?.pulseStatusItem()
            }
            .store(in: &cancellables)
    }

    /// Briefly swaps the status icon to a checkmark and scales the button up
    /// and back — a two-beat confirmation that a background switch landed.
    /// Skipped entirely under Reduce Motion.
    private func pulseStatusItem() {
        guard let button = statusItem?.button, !MotionTokens.reduceMotion else {
            return
        }

        // Template image: the status item re-tints it for the menu bar's
        // current appearance. A fixed white hierarchical color was nearly
        // invisible on a light menu bar.
        let checkmark = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
        checkmark?.isTemplate = true
        button.image = checkmark

        button.wantsLayer = true
        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 1.0
        pulse.toValue = 1.3
        pulse.duration = MotionTokens.microDuration
        pulse.autoreverses = true
        pulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
        button.layer?.add(pulse, forKey: "switchlyAutoSwitchPulse")

        statusIconRestoreWorkItem?.cancel()
        let restore = DispatchWorkItem { [weak self] in
            guard let self, let button = self.statusItem?.button else {
                return
            }
            self.configureStatusButton(button)
        }
        statusIconRestoreWorkItem = restore
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: restore)
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        AppLogger.info("Toggling status popover. isShown=\(popover.isShown)")
        if popover.isShown {
            popover.performClose(sender)
        } else {
            if let button = statusItem?.button {
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                AppLogger.debug("Status popover shown")
            } else {
                AppLogger.error("Cannot show status popover because status item button is nil")
            }
        }
    }
    
    @objc private func openPreview() {
        AppLogger.info("Status menu selected: Open Preview")
        PreviewPanel.shared.show(source: .statusMenu)
    }

    @objc private func openDesktopGrid() {
        AppLogger.info("Status menu selected: Desktop Grid")
        Task { @MainActor in
            // The menu item is disabled while the grid is off; the panel's own
            // `show()` re-checks the switch so a stale menu cannot bypass it.
            GridOverviewPanel.shared.toggle()
        }
    }
    
    @objc private func openPreferences() {
        AppLogger.info("Status menu selected: Preferences")
        NotificationCenter.default.post(name: .openPreferences, object: nil)
    }

    @objc private func openWorkspace(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        AppLogger.info("Status menu selected: Open Workspace. id=\(id)")
        Task { @MainActor in WorkspaceBarPanel.shared.show(workspaceID: id, source: .statusMenu) }
    }

    @objc private func openWorkspaces() {
        AppLogger.info("Status menu selected: Workspaces")
        NotificationCenter.default.post(name: .openWorkspaces, object: nil)
    }

    @objc private func openStatistics() {
        AppLogger.info("Status menu selected: Statistics")
        NotificationCenter.default.post(name: .openStatistics, object: nil)
    }
    
    @objc private func openPluginPanels() { NotificationCenter.default.post(name: .openPluginPanels, object: nil) }

    @objc private func openPluginPanel(_ sender: NSMenuItem) {
        guard let pluginID = sender.representedObject as? String else { return }
        NotificationCenter.default.post(name: .openPluginPanel, object: pluginID, userInfo: ["title": sender.title])
    }

    @objc private func openAboutWindow() {
        AppLogger.info("Status menu selected: About")
        NSApplication.shared.orderFrontStandardAboutPanel(nil)
    }
    
    @objc private func quitApp() {
        AppLogger.info("Status menu selected: Quit")
        NSApplication.shared.terminate(nil)
    }
}

struct StatusBarPopoverView: View {
    @StateObject private var viewModel = StatusBarViewModel()
    @State private var settings = SettingsService.shared.loadSettings()
    
    var body: some View {
        VStack(spacing: 16) {
            Text("Switchly")
                .font(.headline)
            
            Button(action: {
                AppLogger.info("Status popover selected: Open Preview")
                PreviewPanel.shared.show(source: .statusPopover)
            }) {
                Label(t("Open Preview"), systemImage: "square.on.square")
            }
            
            Button(action: {
                AppLogger.info("Status popover selected: Preferences")
                NotificationCenter.default.post(name: .openPreferences, object: nil)
            }) {
                Label(t("Preferences..."), systemImage: "gear")
            }

            Button(action: {
                AppLogger.info("Status popover selected: Workspaces")
                NotificationCenter.default.post(name: .openWorkspaces, object: nil)
            }) {
                Label(t("Workspaces..."), systemImage: "square.grid.2x2")
            }

            Button(action: {
                AppLogger.info("Status popover selected: Statistics")
                NotificationCenter.default.post(name: .openStatistics, object: nil)
            }) {
                Label(t("Statistics..."), systemImage: "chart.xyaxis.line")
            }
            
            Divider()
            
            Button(action: {
                viewModel.quitApp()
            }) {
                Label(t("Quit"), systemImage: "power")
            }
        }
        .padding()
        .onReceive(NotificationCenter.default.publisher(for: .settingsDidChange)) { _ in
            settings = SettingsService.shared.loadSettings()
            ThemeApplier.apply(settings.theme)
        }
    }

    private func t(_ key: String) -> String {
        settings.language.localizedString(key)
    }
}

struct StatusBarView: View {
    var body: some View {
        EmptyView()
    }
}

extension Notification.Name {
    static let openPreferences = Notification.Name("com.switchly.openPreferences")
    static let openWorkspaces = Notification.Name("com.switchly.openWorkspaces")
    static let openPluginPanels = Notification.Name("com.switchly.openPluginPanels")
    static let openPluginPanel = Notification.Name("com.switchly.openPluginPanel")
    static let openStatistics = Notification.Name("com.switchly.openStatistics")
}
