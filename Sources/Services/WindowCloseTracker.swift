//
//  WindowCloseTracker.swift
//  Switchly
//
//  Follows a window from the click on its close button until the system
//  confirms it is gone, so preview surfaces can drop the card immediately.
//

import CoreGraphics
import Foundation

protocol WindowCloseTracking: AnyObject {
    /// The close button was clicked: hide the window right away.
    func begin(_ windowID: CGWindowID)
    /// The close request reached the app: wait for the window to leave the screen.
    func awaitClose(of windowID: CGWindowID)
    /// The close request failed: show the window again.
    func cancel(_ windowID: CGWindowID)
    /// Drops windows being closed, plus closed ones a cached list still holds.
    func visibleWindows(onScreen: [WindowInfo], cached: [WindowInfo]) -> (onScreen: [WindowInfo], cached: [WindowInfo])
    /// A full enumeration that began at `startedAt` replaced the cached list.
    func cachedListRefreshed(startedAt: Date)
}

/// Main-thread only. The wait is bounded: an app that keeps its window open
/// (typically to ask about unsaved changes) gets its card back.
final class WindowCloseTracker: WindowCloseTracking {
    static let shared = WindowCloseTracker()

    static let pollInterval: TimeInterval = 0.1
    static let maxPolls = 15

    private var closing: Set<CGWindowID> = []
    /// Apps often keep a closed window alive off screen, so the cached
    /// Accessibility list cannot tell it is gone until it is rebuilt.
    private var closed: [CGWindowID: Date] = [:]

    private let isOnScreen: (CGWindowID) -> Bool
    private let schedule: (TimeInterval, @escaping () -> Void) -> Void
    private let now: () -> Date
    private let notify: () -> Void

    init(isOnScreen: @escaping (CGWindowID) -> Bool = WindowCloseTracker.queryIsOnScreen,
         schedule: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
             DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
         },
         now: @escaping () -> Date = { Date() },
         notify: @escaping () -> Void = {
             NotificationCenter.default.post(name: .windowListDidRefresh, object: nil)
         }) {
        self.isOnScreen = isOnScreen
        self.schedule = schedule
        self.now = now
        self.notify = notify
    }

    func begin(_ windowID: CGWindowID) {
        guard closing.insert(windowID).inserted else { return }
        notify()
    }

    func awaitClose(of windowID: CGWindowID) {
        poll(windowID, remaining: Self.maxPolls)
    }

    func cancel(_ windowID: CGWindowID) {
        guard closing.remove(windowID) != nil else { return }
        notify()
    }

    func visibleWindows(onScreen: [WindowInfo], cached: [WindowInfo]) -> (onScreen: [WindowInfo], cached: [WindowInfo]) {
        guard !closing.isEmpty || !closed.isEmpty else { return (onScreen, cached) }
        // Apps may reopen the same window object: being on screen again wins.
        for window in onScreen { closed[window.id] = nil }
        return (onScreen.filter { !closing.contains($0.id) },
                cached.filter { !closing.contains($0.id) && closed[$0.id] == nil })
    }

    func cachedListRefreshed(startedAt: Date) {
        closed = closed.filter { $0.value >= startedAt }
    }

    private func poll(_ windowID: CGWindowID, remaining: Int) {
        guard closing.contains(windowID) else { return }
        guard isOnScreen(windowID) else {
            closing.remove(windowID)
            closed[windowID] = now()
            AppLogger.info("Window close confirmed. windowID=\(windowID), polls=\(Self.maxPolls - remaining)")
            notify()
            return
        }
        guard remaining > 0 else {
            AppLogger.info("Window still open after close request, restoring card. windowID=\(windowID)")
            cancel(windowID)
            return
        }
        schedule(Self.pollInterval) { [weak self] in
            self?.poll(windowID, remaining: remaining - 1)
        }
    }

    private static func queryIsOnScreen(_ windowID: CGWindowID) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: Any]]
        return list?.contains {
            $0[kCGWindowNumber as String] as? CGWindowID == windowID
                && $0[kCGWindowIsOnscreen as String] as? Bool == true
        } ?? false
    }
}
