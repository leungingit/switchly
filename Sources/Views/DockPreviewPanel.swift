//
//  DockPreviewPanel.swift
//  Switchly
//
//  NSPanel for per-app dock preview - positioned directly above the
//  hovered Dock icon, showing that app's window thumbnails.
//

import SwiftUI
import AppKit
import Combine

class DockPreviewPanel: NSPanel {
    static let shared = DockPreviewPanel(viewModel: DockPreviewViewModel(),
                                         statisticsService: UsageStatisticsService.shared)

    private var keyDownMonitor: Any?
    private var isDismissing = false
    private var isSwitching = false

    /// Bumped on every show; a dismissal animation only closes the panel
    /// when its generation is still current (see `hide()`).
    private var generation = 0

    private let viewModel: DockPreviewViewModel
    private let statisticsService: UsageStatisticsServiceProtocol
    private let overlayPresentationDeadline: () -> AnyPublisher<Void, Never>
    private var panelWidthCancellable: AnyCancellable?
    private var interestCancellable: AnyCancellable?
    private var currentIconFrame: CGRect = .zero
    private var presentationRevision = 0
    private var isPresentationScheduled = false
    private var presentationCancellable: AnyCancellable?
    private var layoutTarget: NSRect?
    private let glanceView = DockGlanceView()
    /// 速览对应的完整展示请求，指针停下后执行；非空表示正在显示速览。
    private var pendingFullPresentation: (() -> Void)?
    private var glanceSize: CGSize = .zero

    init(viewModel: DockPreviewViewModel,
         statisticsService: UsageStatisticsServiceProtocol,
         overlayPresentationDeadline: @escaping () -> AnyPublisher<Void, Never> = {
             Just(()).delay(for: .milliseconds(250), scheduler: DispatchQueue.main).eraseToAnyPublisher()
         }) {
        self.viewModel = viewModel
        self.statisticsService = statisticsService
        self.overlayPresentationDeadline = overlayPresentationDeadline
        let contentRect = NSRect(x: 0, y: 0, width: 300, height: 180)
        let styleMask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]

        super.init(
            contentRect: contentRect,
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isMovableByWindowBackground = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isOpaque = false
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false

        self.standardWindowButton(.closeButton)?.isHidden = true
        self.standardWindowButton(.miniaturizeButton)?.isHidden = true
        self.standardWindowButton(.zoomButton)?.isHidden = true

        let hostingView = NSHostingView(rootView: DockPreviewView(viewModel: viewModel))
        let container = NSView(frame: contentRect)
        for view in [hostingView, glanceView] {
            view.frame = container.bounds
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
        }
        self.contentView = container
        applyRoundedCorners()

        setupKeyHandling()
        observePanelWidth()
        observeRefreshInterest()
    }

    deinit {
        if let keyDownMonitor { NSEvent.removeMonitor(keyDownMonitor) }
    }

    /// Points the thumbnail auto-refresh tick at the windows this panel shows
    /// while it is on screen, and clears the interest when it dismisses —
    /// otherwise the tick kept re-capturing (and re-animating) every cached
    /// window in the app while the user was doing something else entirely.
    private func observeRefreshInterest() {
        interestCancellable = viewModel.$windows
            .receive(on: DispatchQueue.main)
            .sink { [weak self] windows in
                guard let self, self.isVisible, !self.isPresentationScheduled else { return }
                ThumbnailService.shared.setRefreshInterest(Set(windows.map(\.id)), owner: self)
            }
    }

    private func publishRefreshInterest() {
        guard isVisible else { return }
        ThumbnailService.shared.setRefreshInterest(Set(viewModel.windows.map(\.id)), owner: self)
    }

    private func observePanelWidth() {
        panelWidthCancellable = Publishers.CombineLatest(viewModel.$panelWidth, viewModel.$panelHeight)
            .dropFirst()
            .map { CGSize(width: $0.0, height: $0.1) }
            .removeDuplicates()
            .debounce(for: .zero, scheduler: DispatchQueue.main)
            .sink { [weak self] size in
                guard let self, self.isVisible, self.viewModel.isPanelVisible,
                      !self.isPresentationScheduled, !self.viewModel.isGlancing else { return }
                // Content width changed while visible (icon switch, or the
                // window list refreshed): spring to the new frame.
                // @Published 在赋值前通知，使用发布值，不能重读到旧尺寸后误判为重复。
                self.moveToContentFrame(size: size)
            }
    }

    override var canBecomeKey: Bool {
        false
    }

    override func keyDown(with event: NSEvent) {
        if handleKey(event) {
            return
        }
        super.keyDown(with: event)
    }

    /// Show the per-app preview positioned above the hovered Dock icon.
    ///
    /// `bundleURL` is the app bundle URL read from the Dock AX item (AXURL).
    /// When present it uniquely identifies the hovered product even when
    /// several products share a display name (e.g. ChatGPT and ChatGPT Atlas).
    ///
    /// `completion` runs on the main thread once the panel has been ordered on
    /// screen. The caller uses it to tell an in-flight presentation from a
    /// desync: the window list is refreshed (with Accessibility work that can
    /// pump the run loop) before the panel is ordered front, so until this
    /// fires the panel is legitimately not visible yet.
    func show(forApp appName: String,
              aboveIconFrame iconFrame: CGRect,
              bundleURL: URL? = nil,
              originalBundleURL: URL? = nil,
              target: DockWindowTarget = .product,
              glance: Bool = false,
              completion: (() -> Void)? = nil) {
        if glance, isVisible, !isDismissing {
            showGlance(forApp: appName, aboveIconFrame: iconFrame, bundleURL: bundleURL,
                       originalBundleURL: originalBundleURL, target: target)
            completion?()
            return
        }
        pendingFullPresentation = nil
        currentIconFrame = iconFrame
        presentationRevision += 1
        let revision = presentationRevision
        isPresentationScheduled = true
        presentationCancellable?.cancel()
        updateSizingArea()
        viewModel.showPanel(forApp: appName, bundleURL: bundleURL, originalBundleURL: originalBundleURL, target: target)
        glanceView.handOff()
        guard presentationRevision == revision else { return }
        // 慢查询最多延后首次展示 250 ms。未复核的窗口组由服务暂缓发布。
        presentationCancellable = viewModel.$isResolvingWindowOverlays
            .filter { !$0 }
            .map { _ in () }
            .merge(with: overlayPresentationDeadline())
            .receive(on: DispatchQueue.main)
            .prefix(1)
            .sink { [weak self] in
                guard let self, self.presentationRevision == revision else { return }
                self.presentPreparedPreview(appName: appName, bundleURL: bundleURL)
                completion?()
            }
    }

    /// 快速滑过 Dock 时的第一步：立即换成已有内容，面板只平移。
    ///
    /// 不做尺寸动画：逐帧改变尺寸会让整个界面每帧重新布局和重绘，是滑动时最大的
    /// 开销；平移由窗口服务器完成，几乎没有成本。
    private func showGlance(forApp appName: String, aboveIconFrame iconFrame: CGRect, bundleURL: URL?,
                            originalBundleURL: URL?, target: DockWindowTarget) {
        currentIconFrame = iconFrame
        presentationRevision += 1
        presentationCancellable?.cancel()
        presentationCancellable = nil
        isPresentationScheduled = false
        generation += 1
        pendingFullPresentation = { [weak self] in
            guard let self else { return }
            // 停留期间 Dock 放大可能移动了图标，以最新位置为准。
            self.show(forApp: appName, aboveIconFrame: self.currentIconFrame, bundleURL: bundleURL,
                      originalBundleURL: originalBundleURL, target: target)
        }

        let area = Self.currentScreenGeometry().map { DockPanelMetrics.sizingArea(iconSize: iconFrame.size, on: $0) }
        let content = viewModel.glanceContent(forApp: appName, bundleURL: bundleURL, originalBundleURL: originalBundleURL,
                                              target: target, sizingArea: area)
        if !viewModel.isGlancing {
            viewModel.beginGlance()
            // 完整内容已撤下，不再替上一个应用定时截图；补全后重新登记。
            ThumbnailService.shared.clearRefreshInterest(owner: self)
        }
        glanceView.show(content)
        glanceSize = content.size
        glide()
    }

    /// 第二步：指针停在当前图标上，换成完整预览。
    func settle() {
        guard isVisible, !isDismissing, let present = pendingFullPresentation else { return }
        present()
    }

    private func glide() {
        let target = frameForCurrentContent(size: glanceSize)
        guard layoutTarget != target else { return }
        layoutTarget = target
        if frame.size != target.size {
            setFrame(Self.resizedInPlace(frame, toSizeOf: target), display: false)
        }
        Motion.movePanel(self, to: target, duration: MotionTokens.morphDuration)
    }

    /// 原地换成目标尺寸：贴着 Dock 的一边不动，沿 Dock 方向保持中心。
    static func resizedInPlace(_ frame: NSRect, toSizeOf target: NSRect) -> NSRect {
        var result = NSRect(x: frame.midX - target.width / 2, y: frame.midY - target.height / 2,
                            width: target.width, height: target.height)
        if frame.minX == target.minX {
            result.origin.x = target.minX
        } else if frame.maxX == target.maxX {
            result.origin.x = target.maxX - target.width
        }
        if frame.minY == target.minY { result.origin.y = target.minY }
        return result
    }

    private func presentPreparedPreview(appName: String, bundleURL: URL?) {
        isPresentationScheduled = false
        // A new presentation also invalidates any dismissal animation.
        generation += 1
        isDismissing = false
        if isVisible {
            moveToContentFrame()
            Motion.fadePanel(self, to: 1, duration: MotionTokens.morphDuration)
        } else {
            // First show: grow out of the Dock icon and count the presentation once.
            statisticsService.record(.previewPresented, source: .dockHover, at: Date())
            let finalFrame = frameForCurrentContent()
            var startFrame = finalFrame
            startFrame.origin.y -= MotionTokens.dockLift
            setFrame(startFrame, display: true)
            alphaValue = 0
            orderFront(nil)
            layoutTarget = finalFrame
            Motion.fadePanel(self, to: 1, duration: MotionTokens.morphDuration)
            Motion.movePanel(self, to: finalFrame, duration: MotionTokens.morphDuration)
        }
        // The window list can publish before the panel is ordered front.
        publishRefreshInterest()
        AppLogger.info("Showing dock preview panel. appName=\(appName), bundleURL=\(bundleURL?.path ?? "nil"), isVisible=\(isVisible)")
    }

    private func moveToContentFrame(size: CGSize? = nil) {
        let frame = frameForCurrentContent(size: size)
        guard layoutTarget != frame else { return }
        layoutTarget = frame
        Motion.movePanel(self, to: frame, duration: MotionTokens.morphDuration)
    }

    /// Dock 放大只改变锚点，不重新枚举窗口或重新挂载插件。
    func updateAnchorFrame(_ frame: CGRect) {
        let edge = DockEdge(orientation: UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation"))
        guard !DockPanelMetrics.sameAnchor(frame, currentIconFrame, edge: edge) else { return }
        currentIconFrame = frame
        if pendingFullPresentation != nil {
            if isVisible, !isDismissing { glide() }
            return
        }
        updateSizingArea()
        guard isVisible, !isDismissing, !isPresentationScheduled else { return }
        moveToContentFrame()
    }

    /// The frame the panel needs for its current content, positioned beside
    /// the hovered Dock icon. Single source of truth for both the instant
    /// resize path and the animated slide between icons.
    ///
    /// Only the icon's position along the Dock and its size are used; the
    /// distance from the screen edge comes from the screen geometry.
    private func frameForCurrentContent(size: CGSize? = nil) -> NSRect {
        let size = size ?? CGSize(width: viewModel.panelWidth, height: viewModel.panelHeight)
        guard let geometry = Self.currentScreenGeometry() else { return NSRect(origin: .zero, size: size) }
        return DockPanelMetrics.panelFrame(size: size, iconFrame: currentIconFrame, on: geometry)
    }

    /// The Dock is on the screen under the pointer while its icons are hovered.
    private static func currentScreenGeometry() -> DockScreenGeometry? {
        let mouseLocation = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) ?? NSScreen.main else {
            return nil
        }
        let defaults = UserDefaults(suiteName: "com.apple.dock")
        return DockScreenGeometry(frame: screen.frame,
                                  visibleFrame: screen.visibleFrame,
                                  primaryHeight: CGDisplayBounds(CGMainDisplayID()).height,
                                  edge: DockEdge(orientation: defaults?.string(forKey: "orientation")),
                                  autohide: defaults?.bool(forKey: "autohide") ?? false)
    }

    /// Sizes the content for the screen the panel will appear on, which can be
    /// smaller than the main one.
    private func updateSizingArea() {
        guard let geometry = Self.currentScreenGeometry() else { return }
        viewModel.setSizingArea(DockPanelMetrics.sizingArea(iconSize: currentIconFrame.size, on: geometry))
    }

    func hide() {
        layoutTarget = nil
        pendingFullPresentation = nil
        presentationRevision += 1
        isPresentationScheduled = false
        presentationCancellable?.cancel()
        presentationCancellable = nil
        if viewModel.isPanelVisible { viewModel.hidePanel() }
        guard !isDismissing else {
            return
        }
        isDismissing = true
        let generationAtDismiss = generation
        AppLogger.info("Hiding dock preview panel. isVisible=\(isVisible)")
        Motion.fadePanel(self, to: 0, duration: MotionTokens.panelDuration) { [weak self] in
            guard let self else {
                return
            }
            guard generationAtDismiss == self.generation else {
                // Another Dock icon was hovered mid-animation; the panel was
                // re-shown and must stay on screen.
                self.isDismissing = false
                return
            }
            ThumbnailService.shared.clearRefreshInterest(owner: self)
            self.orderOut(nil)
            self.glanceView.dismiss()
            self.alphaValue = 1
            self.isDismissing = false
        }
    }

    /// Pointer-only commit path: the click on a window card. Recorded as a
    /// confirmed switch so it reaches the flows and the counts.
    func switchToWindowAndHide(_ window: WindowInfo) {
        isSwitching = true
        statisticsService.record(.previewSwitchCommitted, source: .dockHover, at: Date())
        viewModel.selectedWindow = window
        hide()
        Task { [weak self] in
            guard let self else { return }
            let success = await self.viewModel.switchToWindowAndHide(window)
            await MainActor.run {
                self.isSwitching = false
                if !success { WindowSwitchFeedback.logFailure(source: "dockClick", window: window) }
            }
        }
    }

    private func setupKeyHandling() {
        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.isVisible else {
                return event
            }
            return self.handleKey(event) ? nil : event
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        // 速览时完整内容还是上一个应用的，先补全再响应选择。
        if event.keyCode != 53 { settle() }
        switch event.keyCode {
        case 53: // Escape
            hide()
            return true
        case 48: // Tab
            viewModel.selectWindow(offset: event.modifierFlags.contains(.shift) ? -1 : 1)
            return true
        case 123: // Left
            viewModel.selectWindow(offset: -1)
            return true
        case 124: // Right
            viewModel.selectWindow(offset: 1)
            return true
        case 36, 76: // Enter
            guard viewModel.selectedWindow != nil else {
                return true
            }
            // Hide the panel itself, not just the view model: the switch only
            // flips `isPanelVisible`, which fades the SwiftUI content but
            // leaves an invisible NSPanel floating above the Dock until the
            // hover monitor happens to dismiss it. The click path
            // (`switchToWindowAndHide`) already went through `hide()`.
            hide()
            Task {
                let success = await viewModel.switchToSelectedWindow()
                if !success {
                    WindowSwitchFeedback.logFailure(source: "dockKeyboard")
                }
            }
            return true
        default:
            return false
        }
    }

    private func applyRoundedCorners() {
        guard let contentView else { return }
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.clear.cgColor
        contentView.layer?.cornerRadius = GlassPanelCorner.radius
        contentView.layer?.cornerCurve = .continuous
        contentView.layer?.masksToBounds = true
    }

}

extension Notification.Name {
    static let toggleDockPreview = Notification.Name("com.switchly.toggleDockPreview")
}
