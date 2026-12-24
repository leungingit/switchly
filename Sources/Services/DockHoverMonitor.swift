//
//  DockHoverMonitor.swift
//  Switchly
//
//  Monitors global mouse movement to detect when the cursor hovers over a
//  specific app icon in the Dock, then triggers a per-app window preview
//  positioned directly above that icon.
//

import Foundation
import AppKit
import ApplicationServices

/// Represents a Dock icon detected via the Accessibility API.
struct DockIconInfo {
    let appName: String
    let frame: CGRect
    let bundleURL: URL?
    var originalBundleURL: URL? = nil
    var identity: DockIconIdentity? = nil
    var isRunning: Bool = false
}

/// Pure decisions for the dock-hover pointer loop.
///
/// Kept free of AppKit, timers and the panel so the two states that decide
/// whether the preview is stranded — "the panel is on screen" and "a
/// presentation is still in flight" — can be exercised headless.
enum DockHoverState {
    enum IconTransition: Equatable {
        /// The pointer is still on the same product, so an existing hover
        /// delay must keep its original deadline.
        case retain
        /// A delay for a different product must replace the previous one.
        case startDelay
        /// The panel is already visible; switch products without another delay.
        case switchImmediately
    }

    /// Whether the monitor's bookkeeping must be reset because the panel it
    /// believes it is showing is gone (dismissed by Escape, a card click, or
    /// any other path that bypasses the monitor).
    ///
    /// A presentation that is still in flight is deliberately *not* a desync.
    /// `DockPreviewPanel.show` refreshes the window list before it orders the
    /// panel on screen, and that Accessibility work can pump the run loop and
    /// land a poll tick here in between. Reading that in-between state as a
    /// desync reset `isShowing`/`currentIcon` *after* `showPreview()` had
    /// claimed them, so the panel then appeared while the monitor no longer
    /// tracked it and never auto-hid.
    static func isDesynced(isShowing: Bool,
                           isPresentationPending: Bool,
                           panelVisible: Bool) -> Bool {
        isShowing && !isPresentationPending && !panelVisible
    }

    /// Whether an on-screen panel must be dismissed for this pointer sample.
    ///
    /// The caller's own `isShowing` flag is intentionally not consulted: the
    /// panel is dismissed whenever it is actually visible and the pointer is
    /// outside both the Dock and the panel, so stale bookkeeping can never
    /// leave a panel stranded on screen.
    static func shouldDismiss(panelVisible: Bool,
                              pointerInDockArea: Bool,
                              pointerInPanel: Bool) -> Bool {
        panelVisible && !pointerInDockArea && !pointerInPanel
    }

    /// Native snapshots retain the element across frame and layout changes.
    static func iconsIdentical(_ lhs: DockIconInfo?, _ rhs: DockIconInfo) -> Bool {
        guard let lhs else { return false }
        if let lhsIdentity = lhs.identity, let rhsIdentity = rhs.identity { return lhsIdentity == rhsIdentity }
        if let lhsURL = lhs.bundleURL, let rhsURL = rhs.bundleURL {
            return lhsURL.standardizedFileURL == rhsURL.standardizedFileURL
        }
        return lhs.appName == rhs.appName
    }

    /// Decides whether a pointer sample changes the hover-delay target.
    /// Magnified Dock frames move while the pointer remains on one icon, so
    /// frame geometry cannot participate in this decision.
    static func iconTransition(currentIcon: DockIconInfo?,
                               hoveredIcon: DockIconInfo,
                               isShowing: Bool) -> IconTransition {
        if iconsIdentical(currentIcon, hoveredIcon) {
            return .retain
        }
        return isShowing ? .switchImmediately : .startDelay
    }

    /// Which Dock icon does the pointer rest on?
    ///
    /// The AX position coordinate system does not always match NSEvent's
    /// bottom-left origin (it varies across macOS versions and Dock states),
    /// so only the axis the icons are laid out along is trusted: x for a
    /// bottom Dock, y for a left/right Dock. Matching a side Dock by x (the
    /// old behaviour) hit every icon in the column — they share the x span —
    /// and the near-identical x distances made the pick arbitrary, so
    /// hovering one icon previewed another.
    static func bestIcon(in icons: [DockIconInfo],
                         at location: NSPoint,
                         orientation: String) -> DockIconInfo? {
        let vertical = (orientation == "left" || orientation == "right")
        var bestIcon: DockIconInfo?
        var bestDistance: CGFloat = .greatestFiniteMagnitude

        for icon in icons {
            let frame = icon.frame
            let along = vertical ? location.y : location.x
            let spanMin = vertical ? frame.minY : frame.minX
            let spanMax = vertical ? frame.maxY : frame.maxX
            guard along >= spanMin, along <= spanMax else { continue }

            let distance = abs(along - (spanMin + spanMax) / 2)
            if distance < bestDistance {
                bestDistance = distance
                bestIcon = icon
            }
        }
        return bestIcon
    }

    /// How far from the screen edge an auto-hidden Dock extends.
    ///
    /// A fixed 80 pt strip is too thin once Dock magnification is on: a
    /// magnified icon is ~150 pt tall, so a pointer resting on it sits outside
    /// the strip. Leaving the strip clears the "Dock revealed" latch, and the
    /// preview then stays dead until the pointer touches the screen edge again
    /// — every app at once, recovering seconds later. The extent therefore
    /// follows the tallest icon (thickness axis) the last Dock walk reported.
    static func autohideExtent(icons: [DockIconInfo],
                               orientation: String,
                               minimum: CGFloat = 80,
                               margin: CGFloat = 16) -> CGFloat {
        let vertical = (orientation == "left" || orientation == "right")
        let thickest = icons.map { vertical ? $0.frame.width : $0.frame.height }.max() ?? 0
        return max(minimum, thickest + margin)
    }
}

/// 高频鼠标事件只保留一个待处理的最新位置，避免主线程忙时积压过时目标。
final class DockPointerSamples {
    private let lock = NSLock()
    private var latest: NSPoint?
    private var scheduled = false

    func offer(_ point: NSPoint) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        latest = point
        guard !scheduled else { return false }
        scheduled = true
        return true
    }

    func take() -> NSPoint? {
        lock.lock()
        defer { lock.unlock() }
        let point = latest
        latest = nil
        scheduled = false
        return point
    }

    func clear() {
        lock.lock()
        latest = nil
        lock.unlock()
    }
}

class DockHoverMonitor {
    static let shared = DockHoverMonitor()

    private var globalMonitor: Any?
    private var pollTimer: Timer?
    private var showDelayTimer: Timer?
    private var hideTimer: Timer?
    /// 快速滑过 Dock 时推迟的内容切换；存在时面板仍显示上一个应用。
    private var switchTimer: Timer?
    private var switchPacer = DockSwitchPacer()
    private var isShowing = false
    /// True from the moment `showPreview()` claims the panel until
    /// `DockPreviewPanel.show` has actually ordered it on screen.
    ///
    /// The presentation refreshes the window list first, and that Accessibility
    /// work can pump the run loop and land a poll tick in between. Without this
    /// flag that tick looks exactly like a desync (see `processMouseLocation`),
    /// resets the monitor's state, and strands the panel once it appears.
    private var isPresentationPending = false
    private var currentIcon: DockIconInfo?
    private var lastProcessedLocation: NSPoint?
    private let pointerSamples = DockPointerSamples()
    private let pollInterval: TimeInterval = 0.05

    // Tracks whether the autohide Dock has actually slid out.
    // macOS only reveals the Dock when the cursor enters the screen edge
    // (~2px). Without this flag, isInDockArea() would return true for the
    // entire 80px strip, causing the preview to appear when the Dock is
    // still hidden.
    private var isDockRevealed = false

    // Cached configuration to avoid reading UserDefaults on every poll tick.
    private var cachedHoverDelay: Double = 0.4
    private var cachedDockAutohide = false
    private var cachedDockOrientation = "bottom"
    private var lastDockDefaultsRefresh: Date?
    private var cachedDockMagnification = false
    private var lastSampledLocation: NSPoint?
    private var layoutSettlingUntil = Date.distantPast

    /// Dock icon layout from the last Accessibility walk, with the time it was
    /// taken. Rebuilding the layout costs 5+ AX IPC calls per Dock icon, and
    /// the pointer loop samples at up to mouseMoved frequency while the cursor
    /// is inside the Dock strip, so the walk is throttled: within
    /// `dockIconCacheInterval` the cached frames decide which icon is hovered.
    /// Icons do not move on that timescale (Dock magnification shifts frames,
    /// but a ≤120 ms stale frame is imperceptible for preview switching).
    private var dockIconCache: (date: Date, icons: [DockIconInfo])?
    /// The AX walk runs on one serial queue. Keep the in-flight flag set until
    /// that walk finishes so stop/start churn cannot enqueue another stale scan
    /// behind the current one.
    private var dockIconScanInFlight = false
    /// Incremented whenever pending scan results no longer belong to the
    /// current monitor configuration or lifecycle.
    private var dockIconScanGeneration = 0
    private let dockIconScanQueue: DispatchQueue
    private let dockIconQuery: () -> [DockIconInfo]
    private let dockPointQuery: ((CGPoint) -> DockIconInfo?)?
    private var cachedPointLocation: NSPoint?
    private let now: () -> Date
    private let prewarmPluginEngine: (URL) -> Void
    /// Auto-hidden Dock thickness, grown with magnified icons (see
    /// `DockHoverState.autohideExtent`). Defaults to the unmagnified strip.
    private var autohideDockExtent: CGFloat = 80
    /// How long a Dock icon layout stays authoritative between AX walks.
    private let dockIconCacheInterval: TimeInterval = 0.12
    private let tracksNativeInstances: Bool
    private var instanceResolver = DockInstanceResolver()
    private var observedDockPID: pid_t?
    private var instanceScan: Task<Void, Never>?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var clickMonitor: Any?
    private var clickedIcon: (icon: DockIconInfo, time: Date)?
    private var displayedTarget: DockWindowTarget?

    init(queryDockIcons: (() -> [DockIconInfo])? = nil,
         queryDockIconAtPoint: ((CGPoint) -> DockIconInfo?)? = nil,
         prewarmPluginEngine: @escaping (URL) -> Void = { PluginHost.shared.prewarmEngine(for: $0) },
         now: @escaping () -> Date = Date.init) {
        tracksNativeInstances = queryDockIcons == nil && queryDockIconAtPoint == nil
        dockIconQuery = queryDockIcons ?? { Self.queryDockSnapshot()?.icons ?? [] }
        dockPointQuery = queryDockIconAtPoint ?? (queryDockIcons == nil ? Self.queryDockIconAtPoint : nil)
        self.now = now
        self.prewarmPluginEngine = prewarmPluginEngine
        dockIconScanQueue = DispatchQueue(label: "com.switchly.dock-hover.ax",
                                          qos: .userInitiated)
    }

    func start() {
        guard globalMonitor == nil else { return }
        refreshCache()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            self?.enqueueMouseLocation(NSEvent.mouseLocation)
        }
        if pollTimer == nil {
            pollTimer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
                self?.enqueueMouseLocation(NSEvent.mouseLocation)
            }
        }
        if tracksNativeInstances { startInstanceTracking() }
        AppLogger.info("DockHoverMonitor started")
    }

    func stop() {
        instanceScan?.cancel()
        instanceScan = nil
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        clickedIcon = nil
        displayedTarget = nil
        instanceResolver = DockInstanceResolver()
        observedDockPID = nil
        pointerSamples.clear()
        dockIconScanGeneration += 1
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        pollTimer?.invalidate()
        pollTimer = nil
        showDelayTimer?.invalidate()
        showDelayTimer = nil
        hideTimer?.invalidate()
        hideTimer = nil
        cancelPendingSwitch()
        if isPresentationPending { DockPreviewPanel.shared.hide() }
        isShowing = false
        isPresentationPending = false
        currentIcon = nil
        lastProcessedLocation = nil
        lastSampledLocation = nil
        layoutSettlingUntil = .distantPast
        isDockRevealed = false
        dockIconCache = nil
        autohideDockExtent = 80
        AppLogger.info("DockHoverMonitor stopped")
    }

    func updateSettings() {
        let settings = SettingsService.shared.loadSettings()
        if settings.dockPreviewEnabled && settings.dockPreviewHoverEnabled {
            refreshCache()
            start()
        } else {
            stop()
        }
    }

    private func refreshCache() {
        dockIconScanGeneration += 1
        let settings = SettingsService.shared.loadSettings()
        cachedHoverDelay = settings.dockPreviewHoverDelay

        refreshDockDefaultsCache(force: true)
    }

    private func enqueueMouseLocation(_ location: NSPoint) {
        guard pointerSamples.offer(location) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let latest = self.pointerSamples.take() else { return }
            self.processMouseLocation(latest)
        }
    }

    private func processMouseLocation(_ location: NSPoint) {
        // 外部 Dock 设置也必须在几何门控之前更新，否则关闭自动隐藏后仍会等待触边。
        refreshDockDefaultsCache()
        let timestamp = now()
        if lastSampledLocation.map({ abs($0.x - location.x) >= 1 || abs($0.y - location.y) >= 1 }) ?? true {
            lastSampledLocation = location
            layoutSettlingUntil = timestamp.addingTimeInterval(MotionTokens.morphDuration + 2 * dockIconCacheInterval)
        }
        // State recovery: if the monitor thinks the panel is showing but it's
        // actually hidden (e.g. dismissed via Escape key, thumbnail click, or
        // any other external path), reset the internal state so the next hover
        // can re-trigger the preview. Without this check, isShowing stays true
        // and currentIcon stays set, preventing any future show/hide cycle.
        // A presentation that is still in flight is not a desync: the panel is
        // not on screen yet by design, and resetting here would drop the state
        // `showPreview()` just claimed (see `DockHoverState.isDesynced`).
        if DockHoverState.isDesynced(isShowing: isShowing,
                                     isPresentationPending: isPresentationPending,
                                     panelVisible: DockPreviewPanel.shared.isVisible) {
            AppLogger.info("DockHoverMonitor state desync detected: isShowing=true but panel not visible. Resetting state.")
            isShowing = false
            cancelPendingSwitch()
            currentIcon = nil
            lastProcessedLocation = nil
            showDelayTimer?.invalidate()
            showDelayTimer = nil
            hideTimer?.invalidate()
            hideTimer = nil
        }

        let inDockArea = isInDockArea(location)
        let layoutIsFresh = dockIconCache.map { now().timeIntervalSince($0.date) < dockIconCacheInterval } ?? false
        // Skip duplicate processing for the same location (reduces timer noise).
        // BUT: if the cursor is in the Dock area and we haven't identified an
        // icon yet, keep retrying - the Dock may still be sliding out (autohide)
        // and the AX tree may not be available yet.
        if let last = lastProcessedLocation,
           abs(last.x - location.x) < 1, abs(last.y - location.y) < 1,
           (currentIcon != nil || (timestamp >= layoutSettlingUntil && !isDockRevealed)),
           (!inDockArea || layoutIsFresh || timestamp >= layoutSettlingUntil) {
            return
        }
        lastProcessedLocation = location

        // The Dock-area decision is purely geometric: the visible-frame
        // reservation for a pinned Dock, and the edge-reveal band for an
        // auto-hidden Dock — the same conditions under which macOS itself
        // shows the Dock. There is deliberately no "frontmost app obscures
        // the Dock" gate: a full-screen window still appears in the on-screen
        // window list (so the old check never caught full-screen apps), and
        // the frontmost app legitimately having no on-screen windows (its
        // last window closed, all windows minimized, Finder after a desktop
        // click) left the Dock fully usable while the gate silently disabled
        // the preview until a windowed app was frontmost again.
        // Membership is derived from the panel itself: a panel that is on
        // screen keeps the preview alive even if the monitor's own bookkeeping
        // was reset, so the pointer can still travel up to it and click a card.
        let inPanel = DockPreviewPanel.shared.isVisible && isInPanelArea(location)

        // Keep the panel visible while the cursor is in the Dock area OR in
        // the preview panel itself. This allows the user to move the mouse
        // from the Dock icon up to the panel and click on a thumbnail.
        if inDockArea || inPanel {
            // Cancel any pending hide timer.
            hideTimer?.invalidate()
            hideTimer = nil
        }

        if inDockArea {
            // Cursor is in the Dock area. Try to identify which icon it's over.
            let hoveredIcon = dockIconAtLocation(location)

            if let icon = hoveredIcon {
                if tracksNativeInstances, let pid = icon.identity?.dockPID, observedDockPID != pid {
                    observedDockPID = pid
                    instanceResolver = DockInstanceResolver()
                    scheduleInstanceScan()
                }
                hideTimer?.invalidate()
                hideTimer = nil

                // The AX element distinguishes separate tiles with the same URL.
                let transition = DockHoverState.iconTransition(currentIcon: currentIcon,
                                                               hoveredIcon: icon,
                                                               isShowing: isShowing)
                if transition != .retain {
                    showDelayTimer?.invalidate()
                    showDelayTimer = nil
                    currentIcon = icon
                    if let bundleURL = icon.bundleURL { prewarmPluginEngine(bundleURL) }
                    if transition == .switchImmediately {
                        scheduleSwitch(at: timestamp)
                    }
                } else {
                    // 放大动画会在指针不动时改变同一图标的中心与高度；保留延时，只更新锚点。
                    if let previous = currentIcon, !DockPanelMetrics.sameAnchor(previous.frame, icon.frame,
                                                                                                 edge: DockEdge(orientation: cachedDockOrientation)) {
                        layoutSettlingUntil = max(layoutSettlingUntil, timestamp.addingTimeInterval(2 * dockIconCacheInterval))
                    }
                    currentIcon = icon
                    // 等待切换期间面板还是上一个应用的内容，不能先移到新图标上。
                    if isShowing, switchTimer == nil {
                        DockPreviewPanel.shared.updateAnchorFrame(icon.frame)
                    }
                }

                if !isShowing && showDelayTimer == nil {
                    showDelayTimer = Timer.scheduledTimer(withTimeInterval: cachedHoverDelay, repeats: false) { [weak self] _ in
                        DispatchQueue.main.async {
                            self?.showPreview()
                        }
                    }
                }
            } else if isShowing {
                // Cursor is in the Dock area but AX didn't return an icon yet
                // (e.g. Dock is still sliding out with autohide). Keep the current
                // state unchanged - don't cancel the show timer or schedule a hide.
                // The next poll tick will retry the AX query.
            }
        } else if !inPanel {
            // Cursor left both the Dock area and the panel - schedule a hide.
            showDelayTimer?.invalidate()
            showDelayTimer = nil
            if isPresentationPending && !DockPreviewPanel.shared.isVisible {
                hidePreview()
                return
            }

            // Dismiss whenever the panel is actually on screen, even when the
            // monitor's isShowing flag is stale (a desync must never strand a
            // visible panel until something else dismisses it).
            if DockHoverState.shouldDismiss(panelVisible: DockPreviewPanel.shared.isVisible,
                                            pointerInDockArea: inDockArea,
                                            pointerInPanel: inPanel),
               hideTimer == nil {
                hideTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
                    DispatchQueue.main.async {
                        self?.hidePreview()
                    }
                }
            }
        }
        // If inPanel but not inDockArea, nothing to do - the panel stays visible.
    }

    /// Checks whether the cursor is within the preview panel's frame.
    /// This allows the user to interact with the panel (click thumbnails)
    /// without the panel being dismissed when the cursor leaves the Dock.
    private func isInPanelArea(_ point: NSPoint) -> Bool {
        let panel = DockPreviewPanel.shared
        guard panel.isVisible else { return false }
        let panelFrame = panel.frame
        return panelFrame.contains(point)
    }

    /// Quick geometric check: is the cursor in the Dock area?
    /// Used as a cheap pre-filter before the expensive AX query.
    private func isInDockArea(_ point: NSPoint) -> Bool {
        // Auto-hidden Dock thickness: covers the full Dock strip when slid out.
        let autohideDockSize = autohideDockExtent

        for screen in NSScreen.screens {
            let fullFrame = screen.frame
            guard fullFrame.contains(point) else { continue }

            if cachedDockAutohide || dockPointQuery != nil {
                // With autohide, the Dock only slides out when the cursor
                // enters the screen edge (~2px). We track that state so the
                // preview only triggers when the Dock is actually visible.
                let edgeThreshold: CGFloat = 2
                switch cachedDockOrientation {
                case "left":
                    let atEdge = point.x >= fullFrame.minX && point.x <= fullFrame.minX + edgeThreshold
                    let inDock = point.x >= fullFrame.minX && point.x <= fullFrame.minX + autohideDockSize
                    if atEdge { isDockRevealed = true }
                    else if !inDock { isDockRevealed = false }
                    return inDock && (dockPointQuery != nil || isDockRevealed)
                case "right":
                    let atEdge = point.x >= fullFrame.maxX - edgeThreshold && point.x <= fullFrame.maxX
                    let inDock = point.x >= fullFrame.maxX - autohideDockSize && point.x <= fullFrame.maxX
                    if atEdge { isDockRevealed = true }
                    else if !inDock { isDockRevealed = false }
                    return inDock && (dockPointQuery != nil || isDockRevealed)
                default: // "bottom"
                    let atEdge = point.y >= fullFrame.minY && point.y <= fullFrame.minY + edgeThreshold
                    let inDock = point.y >= fullFrame.minY && point.y <= fullFrame.minY + autohideDockSize
                    if atEdge { isDockRevealed = true }
                    else if !inDock { isDockRevealed = false }
                    return inDock && (dockPointQuery != nil || isDockRevealed)
                }
            }

            // Visible (non-autohidden) Dock: use the visibleFrame gap.
            let visibleFrame = screen.visibleFrame
            let dockHeight = visibleFrame.minY - fullFrame.minY
            let dockWidthLeft = visibleFrame.minX - fullFrame.minX
            let dockWidthRight = fullFrame.maxX - visibleFrame.maxX
            let tolerance: CGFloat = 12

            if dockHeight > 4 {
                return point.y >= fullFrame.minY && point.y <= visibleFrame.minY + tolerance
            } else if dockWidthLeft > 4 {
                return point.x >= fullFrame.minX && point.x <= visibleFrame.minX + tolerance
            } else if dockWidthRight > 4 {
                return point.x >= visibleFrame.maxX - tolerance && point.x <= fullFrame.maxX
            }
        }
        return false
    }

    /// Finds the Dock icon at the given screen location.
    ///
    /// A fresh cache answers immediately. An expired or missing cache schedules
    /// one background AX walk and returns nil for this sample; the completed
    /// layout is published on the main thread for the next pointer sample.
    /// The Dock's own orientation/autohide preferences are refreshed when a
    /// scan is scheduled, so a Dock moved to a screen side mid-session is
    /// matched against the right axis instead of a stale one.
    func dockIconAtLocation(_ location: NSPoint) -> DockIconInfo? {
        refreshDockDefaultsCache()
        let pointMode = dockPointQuery != nil
        if let cache = dockIconCache,
           now().timeIntervalSince(cache.date) < dockIconCacheInterval {
            if pointMode {
                if let cachedPointLocation, abs(cachedPointLocation.x - location.x) < 1,
                   abs(cachedPointLocation.y - location.y) < 1 { return cache.icons.first }
            } else {
                return DockHoverState.bestIcon(in: cache.icons, at: location, orientation: cachedDockOrientation)
            }
        }
        scheduleDockIconScanIfNeeded(at: location, pointMode: pointMode)
        return nil
    }

    private func scheduleDockIconScanIfNeeded(at location: NSPoint, pointMode: Bool) {
        guard !dockIconScanInFlight else { return }
        dockIconScanInFlight = true

        let generation = dockIconScanGeneration
        let query = dockIconQuery
        let pointQuery = dockPointQuery
        let systemPoint = CGPoint(x: location.x, y: CGDisplayBounds(CGMainDisplayID()).height - location.y)
        dockIconScanQueue.async { [weak self] in
            let icons = pointMode ? pointQuery?(systemPoint).map { [$0] } ?? [] : query()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.dockIconScanInFlight = false
                guard generation == self.dockIconScanGeneration else { return }

                self.dockIconCache = (self.now(), icons)
                self.cachedPointLocation = pointMode ? location : nil
                if !icons.isEmpty {
                    self.autohideDockExtent = DockHoverState.autohideExtent(
                        icons: icons,
                        orientation: self.cachedDockOrientation
                    )
                }
                // Re-evaluate the current pointer position even if it stopped
                // moving while the background scan was in progress.
                self.lastProcessedLocation = nil
                if self.globalMonitor != nil {
                    self.enqueueMouseLocation(NSEvent.mouseLocation)
                }
            }
        }
    }

    var cachedDockIcons: [DockIconInfo]? {
        dockIconCache?.icons
    }

    var isDockIconScanInFlight: Bool {
        dockIconScanInFlight
    }

    /// Re-reads the Dock's own preference keys. CFPreferences caches in
    /// process, so reading them at the icon-cache cadence (≈8/s while
    /// hovering) is cheap next to the AX walk it accompanies.
    private func refreshDockDefaultsCache(force: Bool = false) {
        let timestamp = now()
        guard force || (lastDockDefaultsRefresh.map({ timestamp.timeIntervalSince($0) >= dockIconCacheInterval }) ?? true) else { return }
        lastDockDefaultsRefresh = timestamp
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        let autohide = dockDefaults?.bool(forKey: "autohide") ?? false
        let orientation = dockDefaults?.string(forKey: "orientation") ?? "bottom"
        let magnification = dockDefaults?.bool(forKey: "magnification") ?? false
        if cachedDockAutohide != autohide || cachedDockOrientation != orientation || cachedDockMagnification != magnification {
            cachedDockAutohide = autohide
            cachedDockOrientation = orientation
            cachedDockMagnification = magnification
            dockIconScanGeneration += 1
            dockIconCache = nil
            cachedPointLocation = nil
            autohideDockExtent = 80
            isDockRevealed = false
            lastProcessedLocation = nil
            layoutSettlingUntil = timestamp.addingTimeInterval(MotionTokens.morphDuration + 2 * dockIconCacheInterval)
        }
    }

    /// Walks the Dock's Accessibility tree and returns every app icon with its
    /// frame and product-root bundle URL. Location matching is not done here —
    /// see `DockHoverState.bestIcon` for why only the layout axis is trusted.
    private static func queryDockSnapshot() -> (pid: pid_t, icons: [DockIconInfo])? {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        AXUIElementSetMessagingTimeout(dockElement, 0.5)

        // Dock -> AXList -> [AXDockItem] (each icon)
        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute as CFString, &childrenValue) == .success,
              let children = childrenValue as? [AXUIElement],
              let listElement = children.first(where: { element in
                  var role: CFTypeRef?
                  AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
                  return role as? String == kAXListRole as String
              }) else {
            return nil
        }

        var iconsValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(listElement, kAXChildrenAttribute as CFString, &iconsValue) == .success,
              let axIcons = iconsValue as? [AXUIElement] else {
            return nil
        }

        return (dockApp.processIdentifier, axIcons.compactMap { dockIconInfo($0, dockPID: dockApp.processIdentifier) })
    }

    private static func dockIconInfo(_ icon: AXUIElement, dockPID: pid_t) -> DockIconInfo? {
        var subroleValue: CFTypeRef?
        AXUIElementCopyAttributeValue(icon, kAXSubroleAttribute as CFString, &subroleValue)
        let subrole = subroleValue as? String ?? ""

        // Only consider app icons (not Trash, Downloads, minimized windows).
        guard subrole == "AXApplicationDockItem" else { return nil }

        var titleValue: CFTypeRef?
        AXUIElementCopyAttributeValue(icon, kAXTitleAttribute as CFString, &titleValue)
        guard let appName = titleValue as? String, !appName.isEmpty else { return nil }

        var urlValue: CFTypeRef?
        AXUIElementCopyAttributeValue(icon, kAXURLAttribute as CFString, &urlValue)
        let bundleURL = urlValue as? URL

        // Read position and size to build the icon's frame.
        var posValue: CFTypeRef?
        AXUIElementCopyAttributeValue(icon, kAXPositionAttribute as CFString, &posValue)
        var sizeValue: CFTypeRef?
        AXUIElementCopyAttributeValue(icon, kAXSizeAttribute as CFString, &sizeValue)

        guard let posValue, let sizeValue,
              CFGetTypeID(posValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }

        let frame = CGRect(origin: position, size: size)

        var runningValue: CFTypeRef?
        AXUIElementCopyAttributeValue(icon, "AXIsApplicationRunning" as CFString, &runningValue)
        return DockIconInfo(appName: appName, frame: frame,
                            bundleURL: WindowAttribution.productRootURL(for: bundleURL),
                            originalBundleURL: bundleURL?.standardizedFileURL,
                            identity: DockIconIdentity(dockPID: dockPID, element: icon),
                            isRunning: runningValue as? Bool == true)
    }

    /// 放大和自动隐藏时，真实 Dock 命中优先于旧矩形；只接受 Dock 进程的应用图标。
    private static func queryDockIconAtPoint(_ point: CGPoint) -> DockIconInfo? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.5)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &hit) == .success else { return nil }
        for _ in 0..<8 {
            guard let element = hit else { return nil }
            var pid: pid_t = 0
            guard AXUIElementGetPid(element, &pid) == .success, pid == dock.processIdentifier else { return nil }
            AXUIElementSetMessagingTimeout(element, 0.5)
            if let icon = dockIconInfo(element, dockPID: pid) { return icon }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            hit = (parent as! AXUIElement)
        }
        return nil
    }

    private func startInstanceTracking() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.activationPolicy == .regular || app.bundleIdentifier == "com.apple.dock" else { return }
                self?.refreshInstancePresentation()
                self?.scheduleInstanceScan()
            }
            workspaceObservers.append(observer)
        }
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                      object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.confirmClickedInstance(app)
        })
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self else { return }
            self.clickedIcon = nil
            // An unmoving pointer can outlive the short layout cache. Require
            // the actual click to agree with the last native hover hit.
            guard let click = event.cgEvent?.location, let point = self.cachedPointLocation,
                  abs(point.x - click.x) < 1,
                  abs(CGDisplayBounds(CGMainDisplayID()).height - point.y - click.y) < 1,
                  let icon = self.currentIcon, let hit = self.dockIconCache?.icons.first,
                  DockHoverState.iconsIdentical(icon, hit), hit.frame.contains(click),
                  self.isShowing, icon.isRunning, self.displayedTarget == .unresolved else { return }
            self.clickedIcon = (icon, self.now())
        }
        scheduleInstanceScan()
    }

    private func confirmClickedInstance(_ app: NSRunningApplication?) {
        let click = clickedIcon
        clickedIcon = nil
        guard let click, now().timeIntervalSince(click.time) < 0.8,
              let app, let url = click.icon.originalBundleURL,
              url.path == app.bundleURL?.standardizedFileURL.path,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
              let icon = click.icon.identity, let process = DockProcessIdentity(pid: app.processIdentifier) else { return }
        instanceResolver.confirm(path: url.path, icon: icon, process: process)
        refreshInstancePresentation()
    }

    private func scheduleInstanceScan() {
        instanceScan?.cancel()
        instanceScan = Task { @MainActor [weak self] in
            var previous: (pid: pid_t, groups: [String: DockInstanceResolver.Group])?
            for delay in [0, 180, 350, 750, 1500] {
                do { try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000) } catch { return }
                guard let self else { return }
                let snapshot = await withCheckedContinuation { continuation in
                    self.dockIconScanQueue.async {
                        continuation.resume(returning: Self.queryDockSnapshot())
                    }
                }
                guard !Task.isCancelled else { return }
                guard let snapshot else { previous = nil; continue }
                var groups: [String: DockInstanceResolver.Group] = [:]
                for icon in snapshot.icons where icon.isRunning {
                    guard let path = icon.originalBundleURL?.path, let identity = icon.identity else { continue }
                    groups[path, default: .init()].icons.append(identity)
                }
                for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                    guard let path = app.bundleURL?.standardizedFileURL.path, groups[path] != nil,
                          let process = DockProcessIdentity(pid: app.processIdentifier) else { continue }
                    groups[path]?.processes.insert(process)
                }
                if let previous, previous.pid == snapshot.pid, previous.groups == groups {
                    self.observedDockPID = snapshot.pid
                    self.instanceResolver.update(dockPID: snapshot.pid, groups: groups)
                    self.refreshInstancePresentation()
                }
                previous = (snapshot.pid, groups)
            }
        }
    }

    private func windowTarget(for icon: DockIconInfo) -> DockWindowTarget {
        guard let url = icon.originalBundleURL, let identity = icon.identity else { return .product }
        guard NSRunningApplication(processIdentifier: identity.dockPID)?.bundleIdentifier == "com.apple.dock" else { return .unresolved }
        let target = instanceResolver.target(path: url.path, icon: identity,
                                             livePIDs: DockInstanceResolver.livePIDs(path: url.path))
        if !icon.isRunning, target != .product { return .unresolved }
        return target
    }

    private func refreshInstancePresentation() {
        guard isShowing, let icon = currentIcon else { return }
        let target = windowTarget(for: icon)
        guard target != displayedTarget else { return }
        present(icon, target: target)
    }

    /// 预览已显示时换到 `currentIcon`；快速滑过的图标只保留最后一个。
    private func scheduleSwitch(at time: Date) {
        switchTimer?.invalidate()
        switchTimer = nil
        let delay = switchPacer.delayForIconChange(at: time)
        guard delay > 0 else {
            switchToCurrentIcon()
            return
        }
        switchTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.switchToCurrentIcon()
        }
    }

    private func switchToCurrentIcon() {
        switchTimer = nil
        guard isShowing, let icon = currentIcon else { return }
        AppLogger.info("Dock hover switched app. appName=\(icon.appName), bundleURL=\(icon.bundleURL?.path ?? "nil")")
        present(icon)
    }

    private func cancelPendingSwitch() {
        switchTimer?.invalidate()
        switchTimer = nil
        switchPacer.reset()
    }

    private func present(_ icon: DockIconInfo, target resolvedTarget: DockWindowTarget? = nil) {
        let target = resolvedTarget ?? windowTarget(for: icon)
        displayedTarget = target
        switchTimer?.invalidate()
        switchTimer = nil
        switchPacer.didPresent()
        isPresentationPending = true
        DockPreviewPanel.shared.show(forApp: icon.appName, aboveIconFrame: icon.frame, bundleURL: icon.bundleURL,
                                     originalBundleURL: icon.originalBundleURL, target: target) { [weak self] in
            self?.isPresentationPending = false
        }
    }

    private func showPreview() {
        guard !isShowing, !isPresentationPending, let icon = currentIcon else { return }
        isShowing = true
        AppLogger.info("Dock hover triggered show. appName=\(icon.appName), bundleURL=\(icon.bundleURL?.path ?? "nil"), iconFrame=\(icon.frame)")
        present(icon)
    }

    private func hidePreview() {
        // Hide whenever the panel is actually on screen, not only when the
        // monitor's flag agrees: that is what keeps a stranded panel from
        // staying up forever.
        guard isShowing || DockPreviewPanel.shared.isVisible else { return }
        isShowing = false
        cancelPendingSwitch()
        isPresentationPending = false
        currentIcon = nil
        displayedTarget = nil
        AppLogger.info("Dock hover leave triggered hide")
        DockPreviewPanel.shared.hide()
    }
}
