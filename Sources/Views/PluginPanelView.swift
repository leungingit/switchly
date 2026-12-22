import SwiftUI

struct PluginPanelView: View {
    @ObservedObject var model: PluginPanelModel
    /// Shown only while the plugin has not drawn its own heading.
    let title: String
    let activityImages: PluginActivityImageResolving?
    @State private var settings: AppSettings
    init(model: PluginPanelModel, title: String = "", activityImages: PluginActivityImageResolving?, settings: AppSettings) {
        self.model = model; self.title = title; self.activityImages = activityImages; _settings = State(initialValue: settings)
    }
    private func t(_ key: String) -> String { settings.language.localizedString(key) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                if model.isLoading { ProgressView().accessibilityLabel(Text(t("Loading"))) }
                if !title.isEmpty, model.errorKey != nil || !model.pendingPermissions.isEmpty {
                    Text(title).font(.title2.bold())
                }
                if !model.pendingPermissions.isEmpty {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        Label(t("Plugin permissions need confirmation"), systemImage: "checkmark.shield")
                            .font(.headline)
                        Text(t("Recording settings and plugin access are separate. Review this plugin's permissions in Plugins settings."))
                            .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                        ForEach(model.pendingPermissions, id: \.rawValue) { permission in
                            Label(permissionLabel(permission), systemImage: permission.systemImageName)
                        }
                        Button(t("Review permissions..."), action: openPluginSettings)
                            .buttonStyle(.borderedProminent)
                    }
                }
                if let key = model.errorKey {
                    Text(t(key)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button(t("Preferences..."), action: openPluginSettings)
                }
                ForEach(model.entries) { entry in
                    PluginOverlayView(node: entry.node, material: settings.crystalMaterial,
                                      isGlassActive: settings.enableBackgroundBlur,
                                      assetDirectory: entry.assetDirectory, pluginID: entry.id,
                                      activityImages: activityImages, onAction: model.perform)
                }
                .id(model.presentationRevision)
            }
            .padding(DesignTokens.Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // A scroll view that touches the title bar's safe area draws under it.
        // Starting just below keeps scrolled text out of the window buttons.
        .padding(.top, DesignTokens.hairline)
        .clipped()
        .modifier(WindowCrystalModifier(density: settings.windowGlassDensity,
                                        material: settings.crystalMaterial, style: .preferences))
        .preferredColorScheme(settings.theme.colorScheme)
        .environment(\.locale, Locale(identifier: settings.language.rawValue))
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .onReceive(NotificationCenter.default.publisher(for: .settingsDidChange)) { _ in settings = SettingsService.shared.loadSettings() }
    }

    private func openPluginSettings() {
        NotificationCenter.default.post(name: .openPreferences, object: nil,
                                        userInfo: ["tab": PreferencesTab.plugins, "pluginID": model.pluginID])
    }

    private func permissionLabel(_ permission: PluginCapability) -> String {
        if case .appleScript(let bundleID) = permission { return String(format: t(permission.displayKey), bundleID) }
        return t(permission.displayKey)
    }
}
