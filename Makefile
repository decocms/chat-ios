.PHONY: help setup project build run test device archive testflight screenshot uishots logs loop clean ci-test

# Xcode is installed but not `xcode-select`ed (that needs sudo). Pointing
# DEVELOPER_DIR at it works for every tool here without root.
#
# Checked by content rather than `?=`: an inherited DEVELOPER_DIR pointing at
# CommandLineTools would satisfy `?=` and then fail with "unable to find utility
# simctl", because CommandLineTools ships no simulator platform.
ifeq ($(wildcard $(DEVELOPER_DIR)/Platforms/iPhoneSimulator.platform),)
DEVELOPER_DIR := /Applications/Xcode.app/Contents/Developer
endif
export DEVELOPER_DIR

SCHEME    := Deco
BUNDLE_ID := cx.deco.ios
DERIVED   := $(CURDIR)/.build/DerivedData
APP       := $(DERIVED)/Build/Products/Debug-iphonesimulator/Deco.app
ARTIFACTS := $(CURDIR)/artifacts
SETTLE    ?= 2
SIM        = $(shell ./scripts/sim.sh)

help: ## Show this help
	@grep -hE '^[a-z-]+:.*?## ' $(MAKEFILE_LIST) | awk -F':.*?## ' '{printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

setup: ## Install toolchain (idempotent)
	brew install xcodegen xcbeautify

project: ## Regenerate Deco.xcodeproj from project.yml (run after adding files)
	@xcodegen generate --quiet
	@# ponytail: XcodeGen 2.46 always stamps objectVersion 77 (Xcode 16+) and Xcode
	@# 15.4 refuses to open it. We use explicit source groups, not Xcode 16
	@# synchronized folders, so 56 is an honest downgrade. Delete once Xcode >= 16.
	@sed -i '' 's/objectVersion = 77;/objectVersion = 56;/' Deco.xcodeproj/project.pbxproj

build: project ## Build for simulator. Only errors/warnings reach stdout.
	@set -o pipefail; xcodebuild build -skipPackagePluginValidation \
		-project Deco.xcodeproj -scheme $(SCHEME) \
		-destination 'generic/platform=iOS Simulator' \
		-derivedDataPath $(DERIVED) \
		| xcbeautify --quiet

run: build ## Boot simulator, install, relaunch. TOKEN=<t> skips login.
	@udid=$(SIM); \
	xcrun simctl terminate $$udid $(BUNDLE_ID) >/dev/null 2>&1 || true; \
	xcrun simctl install $$udid "$(APP)"; \
	SIMCTL_CHILD_DECO_ACCESS_TOKEN="$(TOKEN)" \
		xcrun simctl launch $$udid $(BUNDLE_ID)

test: project ## Unit + UI tests (XCUITest drives the app by identifier)
	@set -o pipefail; xcodebuild test -skipPackagePluginValidation \
		-project Deco.xcodeproj -scheme $(SCHEME) \
		-destination "id=$(SIM)" \
		-derivedDataPath $(DERIVED) \
		| xcbeautify --quiet

ci-test: project ## The suite as CI runs it: a limit per test, one more go for what the simulator failed
	@/usr/bin/python3 scripts/ci_test.py

screenshot: ## Capture the current screen to artifacts/screen.png
	@mkdir -p $(ARTIFACTS)
	@# Let the launch fade and any entry animation finish first. Without this you
	@# capture a half-transparent frame and "judge" a screen nobody will ever see.
	@sleep $(SETTLE)
	@xcrun simctl io $(SIM) screenshot --display=1 --type=png $(ARTIFACTS)/screen.png
	@echo "$(ARTIFACTS)/screen.png"

device: project ## Build, sign and install on a connected iPhone. Needs TEAM=<id>.
ifndef TEAM
	$(error TEAM is unset. Xcode > Settings > Accounts > add your Apple ID, then \
	  find the 10-character team id there. A free Apple ID works — the cert just \
	  expires every 7 days. Usage: make device TEAM=ABCDE12345)
endif
	@# The physical device's UDID itself: a name with spaces shifts awk's columns.
	@# Any paired state ("available", "connected (no DDI)"), not just one word.
	@udid=$$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && !/unavailable/' \
		| grep -oE '[0-9A-F]{8}-[0-9A-F]{16}' | head -1); \
	if [ -z "$$udid" ]; then \
		echo "No device found. Plug the iPhone in, trust this Mac, and enable"; \
		echo "Settings > Privacy & Security > Developer Mode."; exit 1; \
	fi; \
	set -o pipefail; \
	xcodebuild build -skipPackagePluginValidation \
		-project Deco.xcodeproj -scheme $(SCHEME) -configuration Release \
		-destination "id=$$udid" \
		-derivedDataPath $(DERIVED) \
		-allowProvisioningUpdates -allowProvisioningDeviceRegistration \
		CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES \
		CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" \
		DEVELOPMENT_TEAM=$(TEAM) \
		| xcbeautify --quiet && \
	xcrun devicectl device install app --device $$udid "$(DERIVED)/Build/Products/Release-iphoneos/Deco.app" && \
	xcrun devicectl device process launch --device $$udid $(BUNDLE_ID)

# Monotonic and unique per run, so two uploads of one commit don't collide.
BUILD_NO ?= $(shell date +%Y%m%d%H%M)
ARCHIVE  := $(CURDIR)/.build/Deco.xcarchive

archive: project ## Release archive for the App Store, signed for TEAM (default V8H62PWVV9), no upload
	@set -o pipefail; xcodebuild archive -skipPackagePluginValidation \
		-project Deco.xcodeproj -scheme $(SCHEME) -configuration Release \
		-destination 'generic/platform=iOS' \
		-derivedDataPath $(DERIVED) -archivePath $(ARCHIVE) \
		-allowProvisioningUpdates $(ASC_AUTH) \
		CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES \
		CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" \
		DEVELOPMENT_TEAM=$(or $(TEAM),V8H62PWVV9) CURRENT_PROJECT_VERSION=$(BUILD_NO) \
		| xcbeautify --quiet
	@echo "$(ARCHIVE) (build $(BUILD_NO))"

# App Store Connect API key (App Manager). Env wins; otherwise the local env
# file (plain KEY=VALUE: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH) fills them in.
ifeq ($(origin ASC_ISSUER_ID),undefined)
-include $(HOME)/.appstoreconnect/deco-ios.env
endif
ASC_KEY_ID   ?= 6XLGST79AD
ASC_KEY_PATH ?= $(HOME)/.appstoreconnect/private_keys/AuthKey_$(ASC_KEY_ID).p8
ASC_AUTH = $(if $(ASC_ISSUER_ID),-authenticationKeyPath "$(ASC_KEY_PATH)" \
	-authenticationKeyID $(ASC_KEY_ID) -authenticationKeyIssuerID $(ASC_ISSUER_ID))

# The export signs by hand (scripts/ExportOptions.plist): the API key may not use
# Apple's cloud-managed certificate. This Mac needs the team's "Apple Distribution"
# certificate in the keychain and the "deco.chat App Store" profile installed.
testflight: ## Archive + upload to TestFlight. Key from env or ~/.appstoreconnect/deco-ios.env.
	@test -n "$(ASC_KEY_ID)" -a -n "$(ASC_ISSUER_ID)" -a -f "$(ASC_KEY_PATH)" || { \
		echo "Set ASC_ISSUER_ID/ASC_KEY_ID/ASC_KEY_PATH, or put them in ~/.appstoreconnect/deco-ios.env."; exit 1; }
	@$(MAKE) --no-print-directory archive
	@set -o pipefail; xcodebuild -exportArchive -archivePath $(ARCHIVE) \
		-exportOptionsPlist scripts/ExportOptions.plist \
		-exportPath $(CURDIR)/.build/export \
		-allowProvisioningUpdates $(ASC_AUTH) \
		| xcbeautify --quiet

logs: ## Tail this app's os_log output (Ctrl-C to stop)
	@xcrun simctl spawn $(SIM) log stream --level debug \
		--predicate 'subsystem == "cx.deco.ios"'

loop: run screenshot ## The agent loop: build, launch, capture. Read the PNG afterwards.

clean:
	@rm -rf .build artifacts Deco.xcodeproj

TESTS ?= test
uishots: ## Copy screenshots the UI tests captured into artifacts/. TESTS=ci-test on CI.
	@# Stale PNGs from earlier runs live on in the simulator's sandbox and would
	@# otherwise be copied out as if they were current.
	@find ~/Library/Developer/CoreSimulator/Devices/$$(cat .simulator)/data \
		-name 'deco-ui-*.png' -delete 2>/dev/null || true
	@rm -f $(ARTIFACTS)/deco-ui-*.png
	@$(MAKE) --no-print-directory $(TESTS)
	@mkdir -p $(ARTIFACTS)
	@found=$$(find ~/Library/Developer/CoreSimulator/Devices/$$(cat .simulator)/data \
		-name 'deco-ui-*.png' 2>/dev/null); \
	if [ -z "$$found" ]; then echo "no UI screenshots found"; exit 1; fi; \
	echo "$$found" | while read -r f; do cp "$$f" $(ARTIFACTS)/; done; \
	ls $(ARTIFACTS)/deco-ui-*.png
