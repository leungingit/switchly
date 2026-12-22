<p align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-128.png" width="80" alt="Switchly app icon">
</p>

<h1 align="center">Switchly</h1>
<p align="center"><strong>Your next window, already in sight.</strong><br>A native macOS menu-bar app for visual window preview and switching.</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a>
</p>
<p align="center">
  <a href="https://github.com/leungingit/switchly/releases/latest"><strong>Download for macOS →</strong></a> ·
  <a href="#get-started">Get started</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="https://leungingit.github.io/switchly/">Website</a> ·
  <a href="https://leungingit.github.io/switchly/plugins.html">Plugin API</a>
</p>
<p align="center">
  <a href="https://github.com/leungingit/switchly/releases/latest"><img src="https://img.shields.io/github/v/release/leungingit/switchly?sort=semver" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-12%2B-333333?logo=apple&amp;logoColor=white" alt="macOS 12 or later">
  <a href="https://github.com/leungingit/switchly/actions/workflows/ci.yml"><img src="https://github.com/leungingit/switchly/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT license"></a>
</p>

![Illustration of Switchly’s visual window selection workflow](docs/assets/images/hero-en.svg)

*Feature illustration with sample content, not a live screenshot. The images describe the current source tree; released versions may differ.*

You know the window you want. It’s the document behind the browser, the other editor window, the reference you opened a moment ago. **Switchly brings window previews into view so you can choose by what you see.** Open the panel, search a title if you need to, and click the window to return to your work.

**Lives in your menu bar. Works on your Mac. No account, no uploaded window content, and no network requests unless you turn on the optional online weather.**

## Three ways back to your work

![Three illustrated workflows: preview panel, Dock hover, and workspaces](docs/assets/images/workflow-en.svg)

### See the window before you switch

Bring up thumbnails of your open windows with a global shortcut. Search window titles, then select the one you need—even when several belong to the same app. Show every app, or keep the panel focused on the apps you configure.

Want a closer look? Use Window replica mode to preview the highlighted window at its original size and position. Prefer a compact overview? Keep Highlight only mode. Close, minimize, and zoom windows from the preview controls.

Choose all desktops or the current desktop for the global preview; app-specific and Dock previews include all desktops. Windows on other desktops, minimized windows, and hidden windows are marked separately; icons and titles remain when a screenshot is unavailable. Cross-desktop switching still awaits live acceptance; see the [verification record](docs/reviews/all-spaces-window-preview.md).

### Give your Dock a window view

Hover a Dock icon to see that app’s window thumbnails. Choose a horizontal, vertical, or grid card layout, with scrolling when there are many windows. Go straight to the document you recognize without opening the full preview panel. Prefer pointer gestures? Enable a screen-edge hotspot or shake-to-open in Preferences.

For separate running instances of the same app, Switchly shows the windows of each Dock icon once it can identify its instance. A newly launched instance can be identified automatically.

Hovering Apple Music also shows play / pause, previous, next and Love controls, even when its window is closed. The first time, macOS asks you to allow Switchly to control Music (Automation).

### Make room for different kinds of work

Group apps into named workspaces—for example, **Build**, **Write**, and **Plan**. Give each workspace a shortcut and choose its window ordering, then open it with that shortcut or from **Open Workspace** in the menu bar.

Workspaces organize app groups and access to their windows; they do not create macOS Spaces or save and restore desktop layouts.

## Dock preview plugins

![Built-in Music plugin on the Dock preview: cover, track, playback and Love controls](Website/images/shots/music.png)

*Rendered from the current source with sample content, not a live screenshot.*

Add useful controls directly to Dock previews. The built-in Music plugin shows playback controls, and Weather Gacha combines a card reveal with a song from your Music library. Optional online weather is off by default; without it, weather uses the configured manual values.

Manage built-in and locally installed plugins in **Preferences → Plugins**. Search and filter the list, inspect details and permissions, reload plugins, or remove user-installed packages. User plugins start disabled, require renewed authorization after an update, and cannot replace a built-in plugin with the same ID. Plugins have no direct network or process access; read-only folder access requires explicit permission.

Built-in plugin source and assets live in the separate [switchly-plugins repository](https://github.com/leungingit/switchly-plugins); the app bundles hash-locked artifacts for offline use. The local SDK and CLI are not published to npm. See the [API reference](docs/plugins/plugin-api-reference.md) and [roadmap](docs/plugins/plugin-api-roadmap.md).

### New features, at a glance

#### Activity timeline: see the shape of your day

![Native activity timeline with sample app trends, duration ranking, sessions and snapshots](Website/images/shots/activity.png)

*Native view rendered with synthetic data, not personal history or a live desktop capture.*

Compare app trends and time spent, then follow sessions and snapshots down the timeline. Snapshots follow the current session page. Enable it in **Preferences → Plugins → Activity Timeline**. **Recording and snapshots are off by default; collection and plugin access require separate consent.** Snapshots also need system permission and an app allowlist. No window titles or uploads. Default retention: 400 days / 64 MiB for durations, 7 days / 256 MiB for snapshots; stop or clear at any time. [Setup and data boundaries →](docs/plugins/activity-timeline-plan.md)

#### Window capture: keep just what matters

![Illustrated capture flow: camera entry, frozen region selection, results and reselect](Website/images/shots/capture-flow.svg)

*Illustrated workflow, not a product screenshot; diagram labels are in Chinese.*

Enable and explicitly authorize the plugin, then capture a Dock window card or select a region at its original position. Copy, save, or use macOS sharing. View at original size, fit to window, or reselect; edit in Preview, save and close, then explicitly reload. Screen Recording permission is required; minimized or unreadable windows report failure. [Tested scope →](docs/reviews/window-capture-validation-2026-11-11.md)

#### Standalone preview: try plugins with sample data

![Illustrated plugin preview pipeline from synthetic scenarios through the production runtime to images and reports](Website/images/shots/preview-flow.svg)

*Illustrated workflow, not a product screenshot; diagram labels are in Chinese.*

Use the same runtime and renderer without running Switchly: exercise actions, export screenshots and reports, and compare visual baselines. Build the local toolkit with `make plugin-preview-package`; it is not published to npm. `run --background` avoids visible windows and global input, but still needs a graphical session and Screen Recording permission. Tested on arm64 / macOS 27.2 only; real Dock, multiple displays and older systems need separate acceptance. [Preview guide →](docs/plugins/preview/plugin-preview-guide.md) · [Coverage →](docs/plugins/preview/plugin-preview-coverage.md)

## Desktop Grid: all your desktops, one glance away

![Desktop Grid: a 3×3 overview of macOS desktops and the gestures that drive it](docs/assets/images/desktop-grid-en.svg)

*Illustration with sample content, not a live screenshot.*

Spaces are great until you have six of them and can't remember which one holds the spreadsheet. Desktop Grid lays your macOS desktops out as a 3×3 map — each cell shows its number, its windows and the apps behind them — and lets you move around it with your fingers.

- **Swipe to move, in any of eight directions.** Four fingers take you to the neighbouring desktop — left, right, up, down, even diagonally. A small HUD shows where you're headed, and the direction follows your fingers just like macOS (or flip it, if you prefer).
- **Five fingers down for the whole picture.** Open the overview, see every desktop at once, then click, use the arrow keys, or press `Return` to go. `⌃1`–`⌃9` jump straight to any desktop from anywhere.
- **Your trackpad keeps working the way you expect.** While the grid is on, Switchly answers four-finger swipes instead of macOS, so you never get two moves at once — and you don't have to dig through System Settings to switch anything off. Five fingers up opens Mission Control for adding desktops, and three-finger dragging is left untouched.
- **Arrange the grid your way.** Drag one desktop onto another in the overview to swap their places — put your home desktop in the middle and every other desktop is one swipe away. The arrangement is remembered per display and survives restarts, and swipes, keyboard navigation and the HUD all follow it. `⌃1`–`⌃9` and the number on each card still mean the real desktop.
- **Lost track of where you are?** Rest four fingers on the trackpad for a second and the HUD shows the map with your current desktop highlighted. Nothing switches; lift your fingers and it goes away.
- **Set up in a minute.** The **Desktop Grid** tab in Preferences checks what macOS needs — Accessibility, Screen Recording, at least two desktops, and the system “Switch to Desktop” shortcuts — and every missing item opens the right System Settings pane. A setup guide walks through the same list.

Turn it on in **Preferences → Desktop Grid** (it is off by default). The grid works with the desktops macOS already has; it does not create, delete or reorder them in the system — rearranging only changes how Switchly lays them out. macOS plays its slide animation in the real desktop order, so with a rearranged grid it can run against your finger direction; turn on Reduce Motion in System Settings to make it a fade. Taking over the four-finger swipes relies on undocumented macOS behaviour — if a future macOS release changes it, switch off **Take over the system's four-finger swipes** and the system gestures come straight back.

## Small details that fit your day

| When you… | Switchly helps you… |
| --- | --- |
| Return to the same apps all day | Assign per-app shortcuts; multiple apps can share a shortcut. |
| Target an app with just one window | Enable auto-switch to go directly to it. |
| Alternate keyboard and mouse | Use shortcuts, Dock hover, or optional pointer triggers. |
| Prefer a quieter desktop | Keep Switchly in the menu bar, with no Dock icon; optionally launch at login. |
| Want the panel to feel like yours | Choose light, dark, or system appearance; choose clear or frosted glass, adjust shared density and tint, or turn glass off in the Appearance tab. On macOS 26+, **Remove glass overlays** restores the selected native material without added density, tint, or reflections. Settings groups keep their outlines in every material. A dedicated **Window cards** group sets the backing colour behind each window card in the preview grid, Dock preview and workspace bar; advanced controls adjust card separation and white reflections and include a live thumbnail-matte sample. |
| Want to understand your usage | View local keyboard/mouse counts and estimated time savings; clear them at any time. Estimates are not measured productivity gains. |

English and Simplified Chinese are built in. Animations respect the system **Reduce Motion** setting.

<details>
<summary><strong>A look at the native preferences</strong></summary>

![Switchly native preferences showing window source, thumbnail size, preview interaction, and pointer trigger settings](docs/assets/images/preferences-source-render.png)

*Rendered from native SwiftUI source during the appearance review, rather than captured from a live desktop. This image shows layout and controls; it does not demonstrate live backdrop blur or the complete set of settings.*

</details>

## Get started

**Requires macOS 12 or later.** Release packaging targets Apple Silicon and Intel with a universal app; only Apple Silicon has been tested. You do not need Xcode to use a downloaded app.

1. **[Open Releases](https://github.com/leungingit/switchly/releases/latest)** and download `Switchly-<version>.zip`. Unzip it and move `Switchly.app` to **Applications**.
2. **Open Switchly** and grant **Accessibility** to let it find and focus windows. Grant **Screen Recording** to show window thumbnails. These permissions live in **System Settings → Privacy & Security**; older macOS versions use System Preferences.
3. **Set up your first preview.** In Switchly’s menu-bar Preferences, open **General → Window source** and choose **Preview All Windows**. The default is **Only Configured Apps**, so you can instead add apps in the **Apps** tab.
4. **Press `⌘ ⌥ P`**, the default preview shortcut. Find a window and click it. Change the shortcut in Preferences if it conflicts with another app.

**Try it with two windows from the same app.** That is where choosing by preview becomes especially useful.

### First-launch questions

<details>
<summary><strong>macOS warns when opening the app</strong></summary>

Unless a release explicitly says otherwise, builds are ad-hoc signed and not notarized. Check that you downloaded from this repository’s Releases page, read that release’s signing notes, then use the macOS **Open** / **Open Anyway** flow if you trust the download. Availability and wording vary by macOS version.

To verify archive integrity, download the matching `.sha256` file into the same directory and run the following, replacing `<version>` with the downloaded version:

```sh
shasum -a 256 -c Switchly-<version>.zip.sha256
```

A checksum checks file integrity; it does not replace macOS signature verification.

</details>

<details>
<summary><strong>The preview panel is empty</strong></summary>

Open some app windows. Then choose **General → Window source → Preview All Windows**, or add running apps in **Apps**. Verify that Accessibility is granted to the copy of Switchly you are actually running.

</details>

<details>
<summary><strong>I see app icons and titles, but no window images</strong></summary>

Enable Screen Recording for Switchly. On recent macOS versions this permission is called **Screen & System Audio Recording**; Switchly does not record audio. Without it, icons and titles remain available and window switching still works when Accessibility is granted.

</details>

## Your windows stay on your Mac

Window contents are personal. Switchly processes them locally, with no account, online license check, or telemetry SDK. The only network feature is optional online weather, which is off by default.

- **Thumbnails:** compressed small previews can be cached locally for up to **24 hours from capture**, within a **64 MB** disk budget. Full-size enlarged previews are not saved to disk.
- **Cache identity:** reuse requires the same system boot session, target app process, and matching window identity. Restarting Switchly can reuse eligible thumbnails; restarting the target app or your Mac cannot.
- **Control:** delete `~/Library/Caches/Switchly/Thumbnails/` to clear disk previews. Expired files are rejected on read; cleanup also runs at launch and on writes. Files that expire while Switchly is closed are cleaned at the next launch.
- **Usage statistics:** local counts and estimated savings, with a clear action in the app. Nothing is uploaded.

Cached images can contain window content and are not additionally encrypted. See the [privacy policy](PRIVACY_POLICY.md) and [thumbnail cache details](docs/engineering/thumbnail-cache.md) for storage and retention behavior.

Design and interface work follows the [design system](docs/product/design-system.md) and [UI engineering guidelines](docs/product/ui-guidelines.md).

## Build from source

Use **Xcode 26+**, Swift 5.9, and [XcodeGen](https://github.com/yonaskolb/XcodeGen). `project.yml` defines the project configuration and macOS 12 deployment target. Clear glass uses AppKit’s native `NSGlassEffectView` on macOS 26+, with a system-material fallback on older versions. Frosted and opaque surfaces remain available.

```sh
git clone https://github.com/leungingit/switchly.git
cd switchly
brew install xcodegen
# Clone switchly-plugins into the adjacent directory and build its artifacts first
(cd ../switchly-plugins && npm run build)
make bootstrap
make build
make test-unit
make run
```

`make run` quits an existing Switchly instance before launching the Debug build. The app is built at `DerivedData/Build/Products/Debug/Switchly.app`. Run `make help` for all targets. `make dist` or `./build.sh` prepares a distribution copy in `build/`.

<details>
<summary><strong>Signing and stable development permissions</strong></summary>

A fresh clone uses ad-hoc signing (`CODE_SIGN_IDENTITY = -`) without an Apple Developer account. Signing precedence is:

1. Explicit `make build SIGN_IDENTITY="…"` override.
2. Your git-ignored `Config/Local.xcconfig`.
3. `Config/Base.xcconfig` defaults.

Ad-hoc rebuilds can cause macOS to request permissions again. For a stable local identity, run `Scripts/create-dev-cert.sh` and configure `Config/Local.xcconfig` from the example. See [CONTRIBUTING.md](CONTRIBUTING.md) for the complete setup.

```sh
make build SIGN_IDENTITY="Apple Development: Your Name (TEAMID)"
make dist SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
```

Release automation uses Developer ID signing and notarization when the required secrets are configured, and ad-hoc signing otherwise. See [the release guide](docs/engineering/RELEASING.md).

</details>

## Help shape Switchly

Found a window that will not focus, or have an idea for a smoother workflow? [Open an issue](https://github.com/leungingit/switchly/issues) with your macOS version, chip, affected app, and reproduction steps. Please follow [SECURITY.md](SECURITY.md) for private security reports.

The website and plugin API pages live in `Website/`; preview them with `mise run pages:serve`. Contributors can start with [CONTRIBUTING.md](CONTRIBUTING.md), the [Code of Conduct](CODE_OF_CONDUCT.md), and the MVVM directories: `Sources/App/`, `Sources/Models/`, `Sources/ViewModels/`, `Sources/Views/`, `Sources/Services/`, and `Sources/Utilities/`. Before publishing, `./verify.sh` checks toolchain, versions, tracked artifacts, and privacy hygiene. Release procedures live in [docs/engineering/RELEASING.md](docs/engineering/RELEASING.md); changes live in [CHANGELOG.md](CHANGELOG.md). Everything under `docs/` is indexed by area in the [documentation index](docs/README.md).

[MIT licensed](LICENSE).

---

**Less looking for windows. More time in the right one.**

[Download Switchly for macOS →](https://github.com/leungingit/switchly/releases/latest)
