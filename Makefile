.PHONY: help all bootstrap generate build build-release test test-unit clean dist package zip checksums github-release open run version bump-patch bump-minor bump-major bump-build release-patch release-minor release-major release-build plugin-preview-generate plugin-preview-build plugin-preview-app plugin-preview-worker plugin-preview-run plugin-preview-contract-check plugin-preview-native-test plugin-preview-baseline-test plugin-preview-regression plugin-preview-package plugin-preview-toolkit-test plugin-preview-cleanroom

.DEFAULT_GOAL := help

# Configuration
PROJECT_NAME := Switchly
SCHEME := Switchly
APP_NAME := Switchly
BUILD_DIR := ./build
DERIVED_DATA := ./DerivedData
PLUGIN_PREVIEW_SCHEME := SwitchlyPluginPreview
PLUGIN_PREVIEW_WORKER_SCHEME := SwitchlyPluginPreviewWorker
PLUGIN_PREVIEW_DERIVED_DATA := $(DERIVED_DATA)/PluginPreview

# Marketing version, read from Info.plist (the single source of truth).
VERSION := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist 2>/dev/null || echo 0.0.0)
BUILD_NUMBER := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleVersion" Resources/Info.plist 2>/dev/null || echo 0)

# Colors
RED := \033[0;31m
GREEN := \033[0;32m
YELLOW := \033[1;33m
BLUE := \033[0;34m
NC := \033[0m

help: ## Show this help message
	@echo "📱 ${BLUE}${PROJECT_NAME}${NC} Build System"
	@echo ""
	@echo "Usage: make [command]"
	@echo ""
	@echo "Commands:"
	@grep -E '^[a-zA-Z0-9_-]+:.*## ' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*## "}; {printf "  ${GREEN}%-15s${NC} %s\n", $$1, $$2}'
	@echo ""
	@echo "${BLUE}Quick Start:${NC}"
	@echo "  1. make bootstrap   - Generate Xcode project"
	@echo "  2. make open        - Open in Xcode"
	@echo "  3. make build       - Build the app"
	@echo "  4. make test-unit   - Run the unit tests"
	@echo "  5. make run         - Build and launch"
	@echo ""
	@echo "${BLUE}Release:${NC}"
	@echo "  make release-minor && git push origin main --tags"

all: bootstrap build ## Bootstrap and build the project

# --- Bootstrapping ---

bootstrap: check-xcodegen prepare-plugins ## Generate Xcode project
	@echo "${YELLOW}📦 Bootstrapping ${PROJECT_NAME}...${NC}"
	@xcodegen generate
	@echo "${GREEN}✅ Project generated!${NC}"

check-xcodegen:
	@which xcodegen > /dev/null || (echo "${RED}❌ xcodegen not found!${NC} Please install: brew install xcodegen"; exit 1)

generate: prepare-plugins ## Regenerate Xcode project
	@echo "${YELLOW}🔄 Generating Xcode project...${NC}"
	@xcodegen generate
	@echo "${GREEN}✅ Project regenerated!${NC}"

# --- Building ---
# Signing identity resolution order (highest wins):
#   1. make build SIGN_IDENTITY="..."  — explicit one-off override
#   2. local git-ignored Config/Local.xcconfig — stable dev certificate
#   3. Config/Base.xcconfig defaults — ad-hoc "-" (fresh clones & CI)
ifdef SIGN_IDENTITY
SIGN_FLAG := CODE_SIGN_IDENTITY="$(SIGN_IDENTITY)"
endif

build: version prepare-plugins mediaremote-adapter-verify ## Build the project (Debug)
	@echo "${YELLOW}🔨 Building ${PROJECT_NAME} (Debug)...${NC}"
	@Scripts/xcodebuild-no-warnings.sh -project $(PROJECT_NAME).xcodeproj \
		-scheme $(SCHEME) \
		-configuration Debug \
		-destination 'generic/platform=macOS' \
		-derivedDataPath $(DERIVED_DATA) \
		$(SIGN_FLAG) \
		-quiet \
		build
	@echo "${GREEN}✅ Build complete!${NC}"
	@echo "   ${BLUE}→ $(DERIVED_DATA)/Build/Products/Debug/$(APP_NAME).app${NC}"
	@echo "   ${BLUE}   运行最新版: make run（会先退出旧实例）${NC}"

build-release: version prepare-plugins verify-plugin-release mediaremote-adapter-verify ## Build the project (Release)
	@echo "${YELLOW}🔨 Building ${PROJECT_NAME} (Release)...${NC}"
	@Scripts/xcodebuild-no-warnings.sh -project $(PROJECT_NAME).xcodeproj \
		-scheme $(SCHEME) \
		-configuration Release \
		-destination 'generic/platform=macOS' \
		-derivedDataPath $(DERIVED_DATA) \
		$(SIGN_FLAG) \
		-quiet \
		build
	@echo "${GREEN}✅ Release build complete!${NC}"
	@echo "   ${BLUE}→ $(DERIVED_DATA)/Build/Products/Release/$(APP_NAME).app${NC}"
	@echo "   ${BLUE}   更新 build/ 下的可分发副本: make dist 或 ./build.sh${NC}"

# --- Testing ---

test: prepare-plugins mediaremote-adapter-verify ## Run the full test suite (unit + UI)
	@echo "${YELLOW}🧪 Running tests...${NC}"
	@xcodebuild -project $(PROJECT_NAME).xcodeproj \
		-scheme $(SCHEME) \
		-derivedDataPath $(DERIVED_DATA) \
		$(SIGN_FLAG) \
		test
	@echo "${GREEN}✅ Tests complete!${NC}"

test-unit: prepare-plugins mediaremote-adapter-verify ## Run unit tests only (what CI runs)
	@echo "${YELLOW}🧪 Running unit tests...${NC}"
	@xcodebuild -project $(PROJECT_NAME).xcodeproj \
		-scheme $(SCHEME) \
		-derivedDataPath $(DERIVED_DATA) \
		$(SIGN_FLAG) \
		-skip-testing:SwitchlyUITests \
		test
	@echo "${GREEN}✅ Unit tests complete!${NC}"

# --- Distribution ---

.PHONY: mediaremote-adapter-verify mediaremote-adapter-build mediaremote-adapter-stage mediaremote-adapter-test
mediaremote-adapter-verify: ## 离线校验固定 MediaRemote Adapter 源码
	@python3 Scripts/mediaremote-adapter.py verify

mediaremote-adapter-build: ## 显式离线构建媒体依赖（须传 MEDIAREMOTE_OUTPUT）
	@test -n "$(MEDIAREMOTE_OUTPUT)" || (echo '请指定 MEDIAREMOTE_OUTPUT 输出目录'; exit 1)
	@python3 Scripts/mediaremote-adapter.py build --output "$(MEDIAREMOTE_OUTPUT)"

mediaremote-adapter-stage: ## 在新路径生成未签名验收的候选 App（须传 MEDIAREMOTE_APP / MEDIAREMOTE_OUTPUT）
	@test -n "$(MEDIAREMOTE_APP)" -a -n "$(MEDIAREMOTE_OUTPUT)" || (echo "请指定 MEDIAREMOTE_APP 和 MEDIAREMOTE_OUTPUT"; exit 1)
	@python3 Scripts/mediaremote-adapter.py stage --app "$(MEDIAREMOTE_APP)" --output "$(MEDIAREMOTE_OUTPUT)"

mediaremote-adapter-test: ## 校验媒体依赖的篡改、缺失与额外文件拒绝
	@python3 -B Tests/MediaRemote/test_dependency.py

dist: build-release ## Build and copy app to build/ directory
	@echo "${YELLOW}📦 Preparing distribution build...${NC}"
	@mkdir -p $(BUILD_DIR)
	@# A running instance keeps the old binary in memory and `open` would only
	@# re-activate it, so the fresh copy would look stale — quit it first.
	@-pkill -x "$(APP_NAME)" 2>/dev/null || true
	@sleep 1
	@rm -rf "$(BUILD_DIR)/$(APP_NAME).app"
	@cp -R "$(DERIVED_DATA)/Build/Products/Release/$(APP_NAME).app" $(BUILD_DIR)/
	@echo "${GREEN}✅ App copied to $(BUILD_DIR)/$(APP_NAME).app${NC}"
	@echo "   ${BLUE}→ 运行测试: open $(BUILD_DIR)/$(APP_NAME).app${NC}"

package: zip ## Alias for `zip` — deterministic build/Switchly-<version>.zip

zip: dist ## Create a deterministic release zip: build/Switchly-<version>.zip + .sha256
	@echo "${YELLOW}📦 Creating release archive for v$(VERSION)...${NC}"
	@ASSET="$(APP_NAME)-$(VERSION).zip"; \
	rm -f "$(BUILD_DIR)/$$ASSET" "$(BUILD_DIR)/$$ASSET.sha256"; \
	ditto -c -k --keepParent "$(BUILD_DIR)/$(APP_NAME).app" "$(BUILD_DIR)/$$ASSET"; \
	cd $(BUILD_DIR) && shasum -a 256 "$$ASSET" > "$$ASSET.sha256"; \
	echo "${GREEN}✅ $(BUILD_DIR)/$$ASSET${NC}"; \
	echo "${GREEN}✅ $(BUILD_DIR)/$$ASSET.sha256${NC}"

checksums: ## Print SHA-256 checksums for everything in build/
	@cd $(BUILD_DIR) && shasum -a 256 *.zip

github-release: ## Tag and publish a GitHub Release (requires the gh CLI; TAG=vX.Y.Z)
	@which gh > /dev/null || (echo "${RED}❌ gh CLI not found!${NC} Install: brew install gh"; exit 1)
	@test -n "$(TAG)" || (echo "${RED}❌ TAG is required, e.g. make github-release TAG=v1.0.0${NC}"; exit 1)
	@echo "$(TAG)" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+' || (echo "${RED}❌ TAG must look like vX.Y.Z${NC}"; exit 1)
	@test "$(TAG)" = "v$(VERSION)" || (echo "${RED}❌ TAG $(TAG) does not match Info.plist version v$(VERSION)${NC}"; exit 1)
	@if git rev-parse -q --verify "refs/tags/$(TAG)" >/dev/null; then \
		if [ "$$(git rev-parse "$(TAG)^{commit}")" != "$$(git rev-parse HEAD)" ]; then \
			echo "${RED}❌ Tag $(TAG) exists but does not point at HEAD${NC}"; exit 1; \
		fi; \
		echo "${BLUE}ℹ️  Tag $(TAG) already exists at HEAD — pushing it.${NC}"; \
	else \
		echo "${YELLOW}🏷️  Creating tag $(TAG)...${NC}"; \
		git tag -a "$(TAG)" -m "$(TAG)"; \
	fi
	@git push origin "$(TAG)"
	@echo "${GREEN}✅ Tag pushed. GitHub Actions (.github/workflows/release.yml) will publish the release.${NC}"
	@echo "${BLUE}ℹ️  To publish locally instead, run:${NC}"
	@echo "   make zip && gh release create $(TAG) build/$(APP_NAME)-$(VERSION).zip build/$(APP_NAME)-$(VERSION).zip.sha256 --title $(TAG) --notes-file CHANGELOG.md"

# --- Cleanup ---

clean: ## Clean build artifacts (keeps the tracked Xcode project)
	@echo "${YELLOW}🧹 Cleaning up...${NC}"
	@rm -rf $(BUILD_DIR)
	@rm -rf $(DERIVED_DATA)
	@echo "${GREEN}✅ Clean complete!${NC}"

# --- Development helpers ---

open: ## Open the project in Xcode
	@if [ ! -d "$(PROJECT_NAME).xcodeproj" ]; then \
		echo "${YELLOW}⚠️ Project not found, generating first...${NC}"; \
		xcodegen generate; \
	fi
	@open $(PROJECT_NAME).xcodeproj

run: ## Build and run the app (Debug)
	@make build
	@# `open` only re-activates an already-running instance of the same bundle id
	@# instead of loading the new binary — kill it first so the fresh build runs.
	@-pkill -f "$(DERIVED_DATA)/Build/Products/Debug/$(APP_NAME).app/Contents/MacOS/$(APP_NAME)" 2>/dev/null || true
	@-pkill -x "$(APP_NAME)" 2>/dev/null || true
	@sleep 1
	@open $(DERIVED_DATA)/Build/Products/Debug/$(APP_NAME).app

version: ## Print current version and build number
	@./Scripts/version.sh show

bump-patch: ## Bump patch version (0.1.0 → 0.1.1); edits Info.plist only
	@./Scripts/version.sh bump patch

bump-minor: ## Bump minor version (0.1.0 → 0.2.0); edits Info.plist only
	@./Scripts/version.sh bump minor

bump-major: ## Bump major version (0.1.0 → 1.0.0); edits Info.plist only
	@./Scripts/version.sh bump major

bump-build: ## Bump build number (1 → 2); edits Info.plist only
	@./Scripts/version.sh bump build

# Atomic releases: bump + promote CHANGELOG + commit + tag, in one step. Nothing
# is pushed — `git push origin main --tags` hands the tag to CI, which builds,
# packages and publishes the GitHub Release.
release-patch: ## Cut a patch release: bump, CHANGELOG, commit, tag vX.Y.Z
	@./Scripts/version.sh release patch

release-minor: ## Cut a minor release: bump, CHANGELOG, commit, tag vX.Y.Z
	@./Scripts/version.sh release minor

release-major: ## Cut a major release: bump, CHANGELOG, commit, tag vX.Y.Z
	@./Scripts/version.sh release major

release-build: bump-build zip ## Bump build number & package (build numbers are not tagged)

# 插件源码在独立仓库；此步骤只校验并复制本地固定制品，不联网。
.PHONY: prepare-plugins
prepare-plugins: ## Verify and stage external preinstalled plugin artifacts
	@python3 Scripts/prepare-plugins.py $(PLUGIN_FLAGS)

.PHONY: update-plugin-lock
update-plugin-lock: ## Explicitly accept external plugin artifacts into the preinstall lock
	@python3 Scripts/update-plugin-lock.py

.PHONY: verify-plugin-release
verify-plugin-release: ## Require an immutable external source revision before release builds
	@python3 -c 'import json,re; d=json.load(open("Plugins/bundled-plugins.lock.json")); assert re.fullmatch("[0-9a-f]{40}", d.get("sourceRevision") or ""), "发布前请先提交外仓，再执行 make update-plugin-lock 锁定来源提交"'

.PHONY: plugin-verifier
plugin-verifier: ## Build the standalone verifier using the real JSC runtime and decoders
	@mkdir -p .build/tools
	@xcrun swiftc -swift-version 5 -parse-as-library -o .build/tools/switchly-plugin-verify Tools/PluginVerifier.swift Sources/Models/Plugins/PluginManifest.swift Sources/Models/Plugins/PluginUINode.swift Sources/Models/Plugins/PluginScene.swift Sources/Services/Plugins/PluginRegistry.swift Sources/Services/Plugins/PluginPackageValidator.swift Sources/Services/Plugins/PluginRuntime.swift Sources/Services/Plugins/PluginVirtualClock.swift Sources/Services/Plugins/PluginFileReader.swift Sources/Services/Plugins/PluginStorage.swift Sources/Services/Plugins/MediaBridge.swift Sources/Utilities/AppLogger.swift

# T04: build wiring for the independent preview. Generation intentionally
# skips prepare-plugins and the targets carry no host resources, services, or
# entitlements. The entry points are compile shells until T06/T08 land.
.PHONY: plugin-preview-generate
plugin-preview-generate: check-xcodegen ## Generate the project for preview targets
	@# The preview targets use no bundled plugins, but xcodegen validates the whole spec and the host target
	@# references .build/Plugins (produced by `make prepare-plugins` from the private plugin repo). Make sure the
	@# directory exists so the preview toolchain builds from a clean clone without that repo.
	@mkdir -p .build/Plugins
	@xcodegen generate

.PHONY: plugin-preview-app
plugin-preview-app: plugin-preview-generate ## Build the standalone preview app shell
	@Scripts/xcodebuild-no-warnings.sh -project $(PROJECT_NAME).xcodeproj \
		-scheme $(PLUGIN_PREVIEW_SCHEME) \
		-configuration Debug \
		-destination 'generic/platform=macOS' \
		-derivedDataPath $(PLUGIN_PREVIEW_DERIVED_DATA) \
		$(SIGN_FLAG) \
		-quiet \
		build
	@echo "${BLUE}→ $(PLUGIN_PREVIEW_DERIVED_DATA)/Build/Products/Debug/$(PLUGIN_PREVIEW_SCHEME).app${NC}"

.PHONY: plugin-preview-worker
plugin-preview-worker: plugin-preview-generate ## Build the standalone preview worker shell
	@Scripts/xcodebuild-no-warnings.sh -project $(PROJECT_NAME).xcodeproj \
		-scheme $(PLUGIN_PREVIEW_WORKER_SCHEME) \
		-configuration Debug \
		-destination 'generic/platform=macOS' \
		-derivedDataPath $(PLUGIN_PREVIEW_DERIVED_DATA) \
		$(SIGN_FLAG) \
		-quiet \
		build
	@echo "${BLUE}→ $(PLUGIN_PREVIEW_DERIVED_DATA)/Build/Products/Debug/$(PLUGIN_PREVIEW_WORKER_SCHEME)${NC}"

.PHONY: plugin-preview-build
plugin-preview-build: plugin-preview-app plugin-preview-worker ## Build preview app and worker targets
	@echo "${GREEN}✅ Plugin preview build wiring complete${NC}"

.PHONY: plugin-preview-run
plugin-preview-run: plugin-preview-build ## Build and launch the standalone preview app (launcher window)
	@# Same as `run`: `open` would only re-activate a running instance, so stop the old one first.
	@-pkill -f "SwitchlyPluginPreview.app/Contents/MacOS" 2>/dev/null || true
	@sleep 1
	@open -n "$(PLUGIN_PREVIEW_DERIVED_DATA)/Build/Products/Debug/$(PLUGIN_PREVIEW_SCHEME).app"

.PHONY: plugin-preview-contract-check
plugin-preview-contract-check: ## Verify contract hash, renderer revision and shared-source guard
	@./Tools/PluginPreview/contract-hash.sh --check
	@./Tools/PluginPreview/renderer-revision.sh --check
	@./Tools/PluginPreview/shared-source-check.sh

.PHONY: plugin-preview-native-test
plugin-preview-native-test: plugin-preview-build ## T15 native-input regression (needs GUI + Screen Recording; exits 77 if unavailable)
	@./Tests/PluginPreview/run-native-input-tests.sh

.PHONY: plugin-preview-background-test
plugin-preview-background-test: plugin-preview-build ## 后台输入与隔离回归（需要 GUI 与屏幕录制授权；缺环境退出 77）
	@./Tests/PluginPreview/run-background-input-tests.sh $(PLUGINS_REPO)

.PHONY: plugin-preview-baseline-test
plugin-preview-baseline-test: plugin-preview-build ## T16 visual-baseline regression (needs GUI + Screen Recording; exits 77 if unavailable)
	@./Tests/PluginPreview/run-baseline-tests.sh

# G2 regression: native input, visual baseline, dev lifecycle and every scenario of the plugin repo.
# Needs a GUI session and Screen Recording; each script exits 77 (not a pass) when the environment is unavailable.
PLUGINS_REPO ?= ../switchly-plugins
.PHONY: plugin-preview-regression
plugin-preview-regression: plugin-preview-contract-check plugin-preview-build ## G2 GUI regression suite (set PLUGINS_REPO=<dir> for the plugin repo)
	@./Tests/PluginPreview/run-native-input-tests.sh
	@./Tests/PluginPreview/run-background-input-tests.sh $(PLUGINS_REPO)
	@./Tests/PluginPreview/run-baseline-tests.sh
	@./Tests/PluginPreview/run-dev-lifecycle-tests.sh
	@./Tests/PluginPreview/run-failure-modes-tests.sh
	@./Tests/PluginPreview/run-plugin-scenarios.sh $(PLUGINS_REPO)

# T18: offline toolkit. Forces ad-hoc signing so no private identity or Config/Local.xcconfig value can leak
# into the distributable; the package script fails if the app is not ad-hoc signed.
PLUGIN_PREVIEW_RELEASE_DERIVED_DATA := $(DERIVED_DATA)/PluginPreviewRelease
PLUGIN_PREVIEW_TOOLKIT_DIR ?= $(PLUGIN_PREVIEW_RELEASE_DERIVED_DATA)/toolkit
.PHONY: plugin-preview-package
plugin-preview-package: plugin-preview-generate plugin-preview-contract-check ## Build the Release preview app and package the offline toolkit
	@Scripts/xcodebuild-no-warnings.sh -project $(PROJECT_NAME).xcodeproj \
		-scheme $(PLUGIN_PREVIEW_SCHEME) \
		-configuration Release \
		-destination 'generic/platform=macOS' \
		-derivedDataPath $(PLUGIN_PREVIEW_RELEASE_DERIVED_DATA) \
		CODE_SIGN_IDENTITY="-" DEVELOPMENT_TEAM="" CODE_SIGN_STYLE=Manual \
		-quiet \
		build
	@rm -rf "$(PLUGIN_PREVIEW_TOOLKIT_DIR)"
	@./Tools/PluginPreview/package-toolkit.sh "$(PLUGIN_PREVIEW_RELEASE_DERIVED_DATA)/Build/Products/Release/$(PLUGIN_PREVIEW_SCHEME).app" "$(PLUGIN_PREVIEW_TOOLKIT_DIR)"

.PHONY: plugin-preview-toolkit-test
plugin-preview-toolkit-test: plugin-preview-package ## T18 acceptance: run the packaged toolkit with no Xcode, no network (needs GUI + Screen Recording)
	@./Tests/PluginPreview/run-toolkit-tests.sh "$(PLUGIN_PREVIEW_TOOLKIT_DIR)"/switchly-plugin-preview-toolkit-*.tar.gz
	@./Tests/PluginPreview/run-guide-check.sh "$(PLUGIN_PREVIEW_TOOLKIT_DIR)"/switchly-plugin-preview-toolkit-*.tar.gz

.PHONY: plugin-preview-cleanroom
plugin-preview-cleanroom: plugin-preview-package ## T19 author journey with only the plugin repo + toolkit (needs GUI + Screen Recording; PLUGINS_REPO=<dir>)
	@./Tests/PluginPreview/run-clean-room.sh "$(PLUGIN_PREVIEW_TOOLKIT_DIR)"/switchly-plugin-preview-toolkit-*.tar.gz $(PLUGINS_REPO)
