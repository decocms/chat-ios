.PHONY: help setup project build run test e2e screenshot logs loop clean

# Xcode is installed but not `xcode-select`ed (that needs sudo). Pointing
# DEVELOPER_DIR at it works for every tool here without root.
DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
export DEVELOPER_DIR

SCHEME    := Deco
BUNDLE_ID := cx.deco.ios
DERIVED   := $(CURDIR)/.build/DerivedData
APP       := $(DERIVED)/Build/Products/Debug-iphonesimulator/Deco.app
ARTIFACTS := $(CURDIR)/artifacts
SIM        = $(shell ./scripts/sim.sh)

help: ## Show this help
	@grep -hE '^[a-z-]+:.*?## ' $(MAKEFILE_LIST) | awk -F':.*?## ' '{printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

setup: ## Install toolchain (idempotent)
	brew install xcodegen xcbeautify maestro

project: ## Regenerate Deco.xcodeproj from project.yml (run after adding files)
	@xcodegen generate --quiet
	@# ponytail: XcodeGen 2.46 always stamps objectVersion 77 (Xcode 16+) and Xcode
	@# 15.4 refuses to open it. We use explicit source groups, not Xcode 16
	@# synchronized folders, so 56 is an honest downgrade. Delete once Xcode >= 16.
	@sed -i '' 's/objectVersion = 77;/objectVersion = 56;/' Deco.xcodeproj/project.pbxproj

build: project ## Build for simulator. Only errors/warnings reach stdout.
	@set -o pipefail; xcodebuild build \
		-project Deco.xcodeproj -scheme $(SCHEME) \
		-destination 'generic/platform=iOS Simulator' \
		-derivedDataPath $(DERIVED) \
		| xcbeautify --quiet

run: build ## Boot simulator, install, relaunch. Prints the new PID.
	@udid=$(SIM); \
	xcrun simctl terminate $$udid $(BUNDLE_ID) >/dev/null 2>&1 || true; \
	xcrun simctl install $$udid "$(APP)"; \
	xcrun simctl launch $$udid $(BUNDLE_ID)

test: project ## Unit tests
	@set -o pipefail; xcodebuild test \
		-project Deco.xcodeproj -scheme $(SCHEME) \
		-destination "id=$(SIM)" \
		-derivedDataPath $(DERIVED) \
		| xcbeautify --quiet

e2e: run ## Maestro E2E flows
	@maestro test Maestro/

screenshot: ## Capture the current screen to artifacts/screen.png
	@mkdir -p $(ARTIFACTS)
	@xcrun simctl io $(SIM) screenshot --type=png $(ARTIFACTS)/screen.png
	@echo "$(ARTIFACTS)/screen.png"

logs: ## Tail this app's os_log output (Ctrl-C to stop)
	@xcrun simctl spawn $(SIM) log stream --level debug \
		--predicate 'subsystem == "cx.deco.ios"'

loop: run screenshot ## The agent loop: build, launch, capture. Read the PNG afterwards.

clean:
	@rm -rf .build artifacts Deco.xcodeproj
