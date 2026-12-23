//
//  AboutPanel.swift
//  Switchly
//
//  Shows the standard About panel above the app the user is working in.
//

import AppKit

@MainActor
enum AboutPanel {
    /// AppKit owns the panel and reuses it, but offers no accessor for it.
    private(set) static weak var panel: NSWindow?

    static func show() {
        let visible = NSApp.windows.filter(\.isVisible)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
        if let opened = NSApp.windows.first(where: { $0.isVisible && !visible.contains($0) }) {
            panel = opened
        }
        guard let panel else {
            AppLogger.warning("About panel could not be located after opening")
            return
        }
        // Open on the desktop the user is on instead of jumping to an old one.
        panel.collectionBehavior.insert(.moveToActiveSpace)
        // The system may decline to activate a menu bar app, which leaves its
        // windows below the frontmost app's.
        panel.orderFrontRegardless()
    }
}
