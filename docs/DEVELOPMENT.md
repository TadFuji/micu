# Development Guide

This guide covers building, testing, signing, customizing, and troubleshooting `micu`.

---

## 1. Prerequisites

- **macOS 14.0 (Sonoma)** or later
- **Xcode 16+** or **Command Line Tools for Xcode** providing **Swift 6.0+**
- Verify your toolchain:
  ```bash
  swift --version
  ```

---

## 2. Build & Test Commands

All common workflows are exposed through the `Makefile` and `scripts/`:

| Command | Description |
| --- | --- |
| `make help` | List all available targets |
| `make test` | Run `swift test` (`MicuCoreTests`, completely offline via `MockTransport`) |
| `make coverage` | Run `swift test --enable-code-coverage` and print `xcrun llvm-cov report` for `MicuCore` |
| `make icon` | Regenerate `Resources/AppIcon.icns` reproducibly from `scripts/generate_icon.swift` |
| `make build` | Build Release binary and sign `dist/micu.app` using your `Apple Development` certificate |
| `make build-adhoc` | Build Release binary and sign `dist/micu.app` with an ad-hoc signature (`--adhoc`) |
| `make check` | Run unit tests and execute `dist/micu.app/Contents/MacOS/micu --self-check` |
| `make package` | Package `dist/micu.app` into a distributable release archive via `scripts/package_release.sh` |
| `make dmg` | Build a Universal (`arm64` + `x86_64`) `dist/micu.dmg` installer with custom Retina background |
| `make dmg-native` | Build a native-arch `dist/micu.dmg` without Finder styling (for CI/headless sessions) |
| `make run` | Open `dist/micu.app` |
| `make clean` | Clean `.build/` and `dist/` |

### Direct Script Options

```bash
./scripts/build_app.sh --help
./scripts/build_app.sh --adhoc
./scripts/build_dmg.sh --help
./scripts/build_dmg.sh --native --no-finder
swift scripts/generate_icon.swift
swift scripts/generate_dmg_bg.swift /tmp/dmg-bg.png
./scripts/package_release.sh
```

### Reproducible App Icon Pipeline

`Resources/AppIcon.icns` is generated deterministically from `scripts/generate_icon.swift` using macOS `AppKit`/`CoreGraphics` and `iconutil -c icns` (zero external design tools or third-party dependencies). After editing the icon script, regenerate and verify the bundle icon with:

```bash
make icon
make build-adhoc
test -f dist/micu.app/Contents/Resources/AppIcon.icns
```

`Resources/Info.plist` references `AppIcon` via `CFBundleIconFile`, and `scripts/build_app.sh` copies `Resources/AppIcon.icns` into `dist/micu.app/Contents/Resources/` during bundling.

---

## 3. Code Signing & macOS TCC Permissions

macOS tracks **Microphone** and **Accessibility** permissions against an app's code-signing identity and Designated Requirement:

- **Recommended (`make build`)**: `scripts/build_app.sh` automatically looks up the first `"Apple Development: ..."` identity in your Keychain (or you can specify `MICU_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)"`) and signs with Hardened Runtime (`--options runtime`) and `Resources/micu.entitlements`. Because the Designated Requirement stays constant across rebuilds, you do **not** have to re-grant Accessibility permissions every time you rebuild.
- **Ad-hoc (`make build-adhoc`)**: Passes `--adhoc`, which forces `--sign -` (skipping local `Apple Development` certificate lookup). Ideal for CI and clean redistributable builds, though macOS may require re-toggling Accessibility permission after rebuilding.
- **Public ZIP (`make package`) & DMG (`make dmg`)**: Both stage a fresh `micu.app` in a temporary directory and default to **ad-hoc Hardened Runtime signing** (`-`) without touching your local `dist/micu.app` (`make dmg` compiles Universal `arm64` + `x86_64`). This ensures personal `Apple Development` certificate identities are never embedded inside distributable archives or DMGs (override via `--sign-identity`, `MICU_PACKAGE_SIGN_IDENTITY`, or `MICU_DMG_SIGN_IDENTITY` if distributing with a Developer ID certificate).

---

## 4. Customizing Bundle Identifier (Forks & Redistribution)

By default, `Resources/Info.plist`, `Sources/MicuApp/KeychainStore.swift`, and `Sources/MicuCore/Models.swift` use `dev.micu.app` as the bundle/service identifier.

If you fork or redistribute your own build, update the identifier consistently in:
1. `Resources/Info.plist` (`CFBundleIdentifier`)
2. `Sources/MicuApp/KeychainStore.swift` (`service` and `UserDefaults` keys)
3. `Sources/MicuCore/Models.swift` (`defaultsKey`)

---

## 5. Testing & Diagnostics

- **Unit Tests (`swift test`)**:
  - `DictionaryStoreTests`: comment/blank parsing, 1,000-term cap, longest-alias-first non-chaining replacement, cache invalidation.
  - `GeminiClientTests`: request JSON structure (`store: false`, `withoutEscapingSlashes`, `assumesHTTP3Capable`), interaction & generateContent parsing, token usage extraction, English mode prompt & empty-candidate error guard, `thinkingLevel` selection.
  - `HotkeyStateMachineTests`: normal & English mode press/release, mid-recording `Shift` upgrade, `tooShort`, `Esc`, and chorded shortcut cancellation.
  - `UsageStoreTests`: date bucketing, USD cost estimation, corrupt JSON backup + record salvage, concurrent thread safety.
- **Code Coverage (`make coverage`)**:
  Runs `swift test --enable-code-coverage` and generates an `xcrun llvm-cov report` summary across `Sources/MicuCore/` so regressions in core state machine, API client, dictionary, or usage logic are easy to spot.
- **Self-Check Binary Mode**:
  `dist/micu.app/Contents/MacOS/micu --self-check` validates temporary `DictionaryStore` setup and `GeminiClient` request construction without launching the GUI or calling the network, exiting `0` and printing `micu self-check OK`.

---

## 6. Troubleshooting

- **Auto-paste does not insert text (falls back to clipboard copy)**  
  Open **System Settings → Privacy & Security → Accessibility** (macOS Sequoia/Tahoe may label this **Device Control & Data Access** / デバイスの制御とデータへのアクセス) and ensure `micu` is enabled. If you recently switched from ad-hoc signing to `Apple Development` signing (or vice versa), remove the old `micu` entry with `−` and re-add `dist/micu.app` with `+`.
- **Keychain prompt or API key not found after switching signing identities**  
  When changing signing identities, macOS Keychain ACLs may block access to an item created by the previous signature (`KeychainStore` surfaces a clear hint in Settings). Re-save or test your Gemini API key in Settings → General. When no Keychain item exists at all, launching with `GEMINI_API_KEY` set in the environment works as a fallback.
- **Dictation does not start inside password fields or Terminal Secure Keyboard Entry**  
  By design, `GlobalHotkeyMonitor` and `AudioRecorder` abort whenever `IsSecureEventInputEnabled()` is `true`. In Terminal.app, verify **Terminal → Secure Keyboard Entry** is unchecked if you want dictation inside terminal windows.
