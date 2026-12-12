.DEFAULT_GOAL := help

.PHONY: help test coverage icon build build-adhoc dmg dmg-native package check run clean

help: ## Show available make targets
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make \033[36m<target>\033[0m\n\nTargets:\n"} /^[a-zA-Z0-9_-]+:.*?##/ { printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2 } END {print ""}' $(MAKEFILE_LIST)

test: ## Run unit tests (MicuCoreTests)
	swift test

coverage: ## Run unit tests and print MicuCore code coverage report
	swift test --enable-code-coverage
	@BIN_DIR="$$(swift build --show-bin-path)" && \
	TEST_BIN="$$(find "$$BIN_DIR" -maxdepth 4 -path "*.xctest/Contents/MacOS/*" -type f | head -n 1)" && \
	test -n "$$TEST_BIN" && \
	xcrun llvm-cov report "$$TEST_BIN" -instr-profile="$$BIN_DIR/codecov/default.profdata" Sources/MicuCore

icon: ## Generate Resources/AppIcon.icns via CoreGraphics
	swift scripts/generate_icon.swift

build: ## Build Release .app bundle (signed with Apple Development cert)
	./scripts/build_app.sh

build-adhoc: ## Build Release .app bundle with ad-hoc signature (for CI or cert-free testing)
	./scripts/build_app.sh --adhoc

package: ## Package dist/micu.app into a local zip and SHA-256 checksum
	./scripts/package_release.sh

dmg: ## Build Universal (arm64 + x86_64) installer dist/micu.dmg
	./scripts/build_dmg.sh

dmg-native: ## Build native-arch dist/micu.dmg without Finder styling (for CI)
	./scripts/build_dmg.sh --native --no-finder

check: test ## Run unit tests and app bundle self-check
	@if [ ! -x dist/micu.app/Contents/MacOS/micu ]; then ./scripts/build_app.sh --adhoc; fi
	dist/micu.app/Contents/MacOS/micu --self-check

run: ## Launch built dist/micu.app
	open dist/micu.app

clean: ## Remove Swift build artifacts and dist/
	swift package clean
	rm -rf dist
