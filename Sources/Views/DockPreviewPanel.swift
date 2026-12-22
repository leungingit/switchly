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
        hostingView.autoresizingMask = [.width, .height]
        self.contentView = hostingView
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
                guard let self, self.isVisible, self.viewModel.isPanelVisible, !self.isPresentationScheduled else { return }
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
              completion: (() -> Void)? = nil) {
        currentIconFrame = iconFrame
        presentationRevision += 1
        let revision = presentationRevision
        isPresentationScheduled = true
        presentationCancellable?.cancel()
        viewModel.showPanel(forApp: appName, bundleURL: bundleURL, originalBundleURL: originalBundleURL, target: target)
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
        guard !DockPanelMetrics.sameAnchor(frame, currentIconFrame) else { return }
        currentIconFrame = frame
        guard isVisible, !isDismissing, !isPresentationScheduled else { return }
        moveToContentFrame()
    }

    /// The frame the panel needs for its current content, positioned above
    /// the hovered Dock icon. Single source of truth for both the instant
    /// resize path and the animated slide between icons.
    ///
    /// AX icon positions may use a different coordinate origin than NSEvent
    /// (it varies across macOS versions and Dock magnification states), so we
    /// only trust the x coordinate for horizontal alignment. The vertical
    /// position is derived from the screen geometry (Dock edge + gap).
    private func frameForCurrentContent(size: CGSize? = nil) -> NSRect {
        let panelWidth = size?.width ?? viewModel.panelWidth
        let panelHeight = size?.height ?? viewModel.panelHeight
        let gap: CGFloat = 8 // Space between the Dock and the panel.

        // Use the icon's x center for horizontal alignment.
        let iconCenterX = currentIconFrame.midX
        let originX = iconCenterX - panelWidth / 2

        // Find the screen containing the mouse cursor.
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) ?? NSScreen.main
        guard let screen else {
            return NSRect(
                x: max(0, (NSScreen.main?.frame.midX ?? 400) - panelWidth / 2),
                y: max(0, (NSScreen.main?.frame.midY ?? 300) - panelHeight / 2),
                width: panelWidth,
                height: panelHeight
            )
        }

        let fullFrame = screen.frame
        let visibleFrame = screen.visibleFrame

        // Clamp x so the panel stays on-screen.
        let clampedX = max(visibleFrame.minX, min(originX, visibleFrame.maxX - panelWidth))

        // Determine vertical position based on Dock orientation / autohide.
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        let autohide = dockDefaults?.bool(forKey: "autohide") ?? false
        let orientation = dockDefaults?.string(forKey: "orientation") ?? "bottom"

        let originY: CGFloat
        switch orientation {
        case "left":
            originY = visibleFrame.midY - 90
        case "right":
            originY = visibleFrame.midY - 90
        default: // "bottom"
            let restingTopY = autohide ? fullFrame.minY + 80 : visibleFrame.minY
            // Magnification lifts the hovered icon above the resting Dock
            // (~150 pt vs ~80 pt), so clear whichever is taller. Only the
            // icon's size is trusted, not its AX origin (see above).
            let magnifiedTopY = fullFrame.minY + currentIconFrame.height
            originY = max(restingTopY, magnifiedTopY) + gap
        }

        return NSRect(x: clampedX, y: originY, width: panelWidth, height: panelHeight)
    }

    func hide() {
        layoutTarget = nil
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
