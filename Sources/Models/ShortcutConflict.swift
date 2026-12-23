//
//  ShortcutConflict.swift
//  Switchly
//
//  One answer to "is this key already taken?" for every place that assigns a
//  shortcut. All shortcuts share one modifier prefix, and ShortcutService skips
//  a workspace whose key is taken, so an unchecked assignment in one window
//  silently disables a shortcut configured in another.
//

import Foundation

enum ShortcutConflict: String, Equatable {
    case togglePreview = "Shortcut conflicts with Toggle Preview."
    case application = "Shortcut conflicts with an app shortcut."
    case workspace = "Shortcut conflicts with a workspace."
    case otherWorkspace = "Shortcut conflicts with another workspace."

    func message(language: AppLanguage) -> String { language.localizedString(rawValue) }
}

extension AppSettings {
    /// Keys taken by workspaces, normalised for comparison.
    var workspaceShortcutKeys: Set<String> {
        Set(workspaces.compactMap { Self.normalizedShortcut($0.shortcutKey) })
    }

    /// Several apps may deliberately share one key, so apps never conflict
    /// with each other.
    func appShortcutConflict(for key: String?) -> ShortcutConflict? {
        guard let key = Self.normalizedShortcut(key) else { return nil }
        if Self.normalizedShortcut(globalShortcutKey) == key { return .togglePreview }
        return workspaceShortcutKeys.contains(key) ? .workspace : nil
    }

    func globalShortcutConflict(for key: String?) -> ShortcutConflict? {
        guard let key = Self.normalizedShortcut(key) else { return nil }
        if monitoredApps.contains(where: { Self.normalizedShortcut($0.shortcutKey) == key }) { return .application }
        return workspaceShortcutKeys.contains(key) ? .workspace : nil
    }

    /// - Parameter enabledAppsOnly: disabled apps register nothing, so they do
    ///   not block a stored key, but a new assignment still avoids them.
    func workspaceShortcutConflict(for key: String?, workspaceID: UUID?,
                                   enabledAppsOnly: Bool = false) -> ShortcutConflict? {
        guard let key = Self.normalizedShortcut(key) else { return nil }
        if Self.normalizedShortcut(globalShortcutKey) == key { return .togglePreview }
        if monitoredApps.contains(where: {
            Self.normalizedShortcut($0.shortcutKey) == key && ($0.isEnabled || !enabledAppsOnly)
        }) { return .application }
        if workspaces.contains(where: { $0.id != workspaceID && Self.normalizedShortcut($0.shortcutKey) == key }) {
            return .otherWorkspace
        }
        return nil
    }

    private static func normalizedShortcut(_ key: String?) -> String? {
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !key.isEmpty else {
            return nil
        }
        return key
    }
}
