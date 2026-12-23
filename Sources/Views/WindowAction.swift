//
//  WindowAction.swift
//  Switchly
//
//  Accessibility-backed window operations (close, minimize, zoom) shared by
//  every preview surface that draws traffic light buttons.
//

import ApplicationServices
import Foundation

/// Helper to perform common window operations (close, minimize, zoom)
/// via the Accessibility API.
enum WindowAction {
    /// Finding the window and its button takes several Accessibility round
    /// trips that a busy app can stall for seconds, so none run on the main thread.
    private static let queue = DispatchQueue(label: "com.switchly.windowAction", qos: .userInitiated)

    static func close(_ window: WindowInfo) {
        let tracker = WindowCloseTracker.shared
        tracker.begin(window.id)
        queue.async {
            let requested = requestClose(window)
            DispatchQueue.main.async {
                requested ? tracker.awaitClose(of: window.id) : tracker.cancel(window.id)
            }
        }
    }

    private static func requestClose(_ window: WindowInfo) -> Bool {
        guard let axWindow = AccessibilityService.shared.findAXWindow(for: window) else {
            AppLogger.warning("WindowAction.close: could not find AX window. windowID=\(window.id)")
            return false
        }
        guard let button = trafficLightButton(in: axWindow, attribute: kAXCloseButtonAttribute, subrole: "AXCloseButton") else {
            AppLogger.warning("WindowAction.close: could not find close button. windowID=\(window.id)")
            return false
        }
        let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
        // An app that answers with a modal dialog does not reply in time even
        // though it handled the press; the tracker decides from the screen.
        guard result == .success || result == .cannotComplete else {
            AppLogger.warning("WindowAction.close: press action failed. windowID=\(window.id), ax=\(result.rawValue)")
            return false
        }
        AppLogger.info("Window close requested via preview. windowID=\(window.id), ax=\(result.rawValue)")
        return true
    }

    static func minimize(_ window: WindowInfo) {
        queue.async {
            guard let axWindow = AccessibilityService.shared.findAXWindow(for: window) else {
                AppLogger.warning("WindowAction.minimize: could not find AX window. windowID=\(window.id)")
                return
            }
            if AXUIElementSetAttributeValue(axWindow, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success {
                AppLogger.info("Window minimized via dock preview. windowID=\(window.id)")
                notifyWindowListChanged()
            } else {
                AppLogger.warning("WindowAction.minimize: failed to set minimized attribute. windowID=\(window.id)")
            }
        }
    }

    static func zoom(_ window: WindowInfo) {
        queue.async {
            guard let axWindow = AccessibilityService.shared.findAXWindow(for: window) else {
                AppLogger.warning("WindowAction.zoom: could not find AX window. windowID=\(window.id)")
                return
            }
            guard let button = trafficLightButton(in: axWindow, attribute: kAXZoomButtonAttribute, subrole: "AXZoomButton") else {
                AppLogger.warning("WindowAction.zoom: could not find zoom button. windowID=\(window.id)")
                return
            }
            if AXUIElementPerformAction(button, kAXPressAction as CFString) == .success {
                AppLogger.info("Window zoomed via dock preview. windowID=\(window.id)")
                notifyWindowListChanged()
            } else {
                AppLogger.warning("WindowAction.zoom: press action failed. windowID=\(window.id)")
            }
        }
    }

    /// Posts a notification so the preview panels refresh their window list
    /// immediately after an AX window operation.
    private static func notifyWindowListChanged() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NotificationCenter.default.post(name: .windowListDidRefresh, object: nil)
        }
    }

    /// Reads a title bar button from the window's own attribute, falling back
    /// to scanning its direct children for apps that do not provide it.
    private static func trafficLightButton(in axWindow: AXUIElement, attribute: String, subrole: String) -> AXUIElement? {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(axWindow, attribute as CFString, &value) == .success,
           let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
            let button = value as! AXUIElement
            AXUIElementSetMessagingTimeout(button, 0.5)
            return button
        }
        return findTrafficLightButton(in: axWindow, subrole: subrole)
    }

    /// Finds a traffic light button (close/minimize/zoom) by its AX subrole
    /// from the direct children of the given window element.
    /// Sets a short messaging timeout to avoid hanging on slow apps.
    private static func findTrafficLightButton(in axWindow: AXUIElement, subrole: String) -> AXUIElement? {
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axWindow, kAXChildrenAttribute as CFString, &children) == .success,
              let buttons = children as? [AXUIElement] else {
            return nil
        }
        for button in buttons {
            AXUIElementSetMessagingTimeout(button, 0.5)
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(button, kAXSubroleAttribute as CFString, &role)
            if (role as? String) == subrole {
                return button
            }
        }
        return nil
    }
}
