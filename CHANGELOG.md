# Changelog

All notable changes to `micu` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Bilingual documentation (`README.md` and `README_EN.md`), `docs/ARCHITECTURE.md`, `docs/DEVELOPMENT.md`, SVG hero banner, `assets/hud-preview.svg`, `Makefile`, `.editorconfig`, `LICENSE` (MIT), `CODE_OF_CONDUCT.md` (Contributor Covenant v2.1), `CONTRIBUTING.md`, `SECURITY.md`, `.github/dependabot.yml`, and GitHub Actions CI workflow (`.github/workflows/ci.yml`).
- `--adhoc` and `--help` CLI options in `scripts/build_app.sh`, reproducible app icon pipeline (`scripts/generate_icon.swift` -> `Resources/AppIcon.icns`), Universal DMG installer pipeline (`scripts/build_dmg.sh`, `scripts/generate_dmg_bg.swift`, `make dmg`, `make dmg-native`), and `make icon`, `make coverage`, and `make package` targets.
- DocC `///` documentation comments across public `MicuCore` APIs and expanded `MicuCoreTests` coverage (`ModelsTests`, `GeminiClientTests`, `HotkeyStateMachineTests`, `UsageStoreTests`).

### Changed
- Enhanced `.github/workflows/ci.yml` with read-only `contents: read` permissions, `swift test --enable-code-coverage` and `MicuCore` `llvm-cov` reporting, `zsh -n scripts/*.sh` syntax verification, ad-hoc `.app` signature checks, and headless Universal DMG build & verification.
- Hardened pre-release privacy, focus safety, and packaging: added frontmost-app & secure-input re-checks before auto-paste, `didActivateApplicationNotification` cancellation on app switching, immediate audio file deletion upon reading into memory, `AppSettings` forward-compatible `Codable` decoding, Keychain test/save race guards, `make build-adhoc` / `make package` forced ad-hoc isolation, and removal of legacy migration code.
- Updated `CONTRIBUTING.md` (documenting `make coverage`, `make icon`, `Package.swift` header order, and DocC `///` API comments) and `SECURITY.md` (documenting Dependabot monitoring, focus/clipboard protections, and verification-only CI).

## [1.0.0] - 2026-12-11

### Added
- **English Mode (`Shift + Trigger Key`)**: Hold `Shift` alongside the trigger key (or press `Shift` anytime while recording) to translate and organize spoken Japanese, rough English, or mixed speech into clean English, with a blue `EN` HUD indicator and retry mode preservation.
- **Single-Pass Fast Dictation (Plan A)**: Push-to-talk transcription via `gemini-transcribe-1` (`smart` mode) with 16 kHz / 32 kbps mono AAC recording, `-50 dB` silence skipping, HTTP/3 support (`assumesHTTP3Capable`), and optional 2nd-pass polish (`gemini-3.5-flash-lite` default).
- **Custom Dictionary (`DictionaryStore`)**: Up to 1,000 terms and deterministic `alias => term` non-chaining local replacement rules with instant file-cache invalidation.
- **Token Usage & Cost Dashboard (`UsageStore`)**: Local JSON tracking for Today, This Month, All Time, and recent 10 requests with corrupt-JSON backup & salvage.
- **Security & Clipboard Hardening**: Keychain API key storage, `store: false` API payloads, `0700`/`0600` ephemeral audio permissions with orphan cleanup, `IsSecureEventInputEnabled()` guard, Apple Development Hardened Runtime signing, and `ConcealedType` / 1Password / `promise`-type pasteboard snapshot exclusions.
