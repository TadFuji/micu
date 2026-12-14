> 🇯🇵 **[日本語 README](README.md)** · 🇺🇸 English

<p align="center">
  <img src="assets/micu-banner.svg" alt="micu — Fast Push-to-Talk Voice Dictation & English Mode for macOS" width="840">
</p>

<p align="center">
  <strong>Hold to speak → Cleanly structured text → Auto-pasted at your cursor</strong><br>
  A zero-dependency, pure Swift 6 macOS menu bar app for ultra-fast voice dictation and English organization
</p>

<p align="center">
  <a href="https://github.com/TadFuji/micu/actions/workflows/ci.yml"><img src="https://github.com/TadFuji/micu/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/Swift-6.0-F05138.svg?logo=swift&logoColor=white" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000.svg?logo=apple&logoColor=white" alt="macOS 14.0+">
  <img src="https://img.shields.io/badge/Dependencies-0-10B981.svg" alt="Zero Dependencies">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT"></a>
</p>

<p align="center">
  <a href="#key-highlights">Key Highlights</a> ·
  <a href="#hud-preview">HUD Preview</a> ·
  <a href="#comparison">Comparison</a> ·
  <a href="#measured-footprint--speed">Footprint &amp; Speed</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#processing-pipeline">Pipeline</a> ·
  <a href="#engineering-highlights">Engineering</a> ·
  <a href="docs/ARCHITECTURE.md">Architecture</a> ·
  <a href="docs/DEVELOPMENT.md">Development</a>
</p>

---

**micu** is a native, push-to-talk macOS menu bar dictation utility powered by Google's **Gemini Transcribe 1** (`gemini-transcribe-1`).  
Built entirely with Apple system frameworks and zero third-party packages, it handles audio capture, silence gating, API transcription, custom dictionary replacement, clipboard-safe pasting, and token usage tracking in a minimal native binary.

---

## Key Highlights

| Feature | Details |
| --- | --- |
| **Single-Pass Fast Dictation** | Hold **Right `Command`** (configurable) to record 16 kHz mono AAC audio. On release, `gemini-transcribe-1` (`smart` mode) transcribes and strips fillers/self-corrections in a single round-trip and pastes directly into the active app. |
| **`Shift + Right ⌘` English Mode** | Hold **`Shift` + Right `Command`** (or press `Shift` anytime after pressing Right `Command`) to turn spoken Japanese, rough English, or mixed speech into clear, natural, well-organized English. The floating HUD switches to a blue `EN` badge while recording. |
| **Zero Dependencies · Swift 6** | Zero external Swift packages. Cleanly split into a testable pure-Swift `MicuCore` library and a `@MainActor`-isolated `MicuApp` host target under Swift 6 strict concurrency. |
| **1,000-Term Custom Dictionary** | Define domain terms and deterministic replacement rules (`wrong => right`) in `dictionary.txt` or the Settings UI—applied immediately without restarting the app. |
| **Privacy & Hardening First** | Ephemeral audio files use `0700`/`0600` permissions and are deleted immediately upon reading into memory or cancelling. Requests send `store: false`, API keys live in macOS Keychain, secure input fields (`IsSecureEventInputEnabled()`) and mid-request app switches abort auto-paste, and concealed/1Password/promise pasteboard items are never copied into restore snapshots. |
| **Token Usage & Cost Tracker** | Aggregates input, output, and thought token counts (Today / This Month / All Time / Last 10 runs) plus estimated USD costs locally on your Mac. |

---

## Controls Quick Reference

| Action | Behavior | Notes |
| --- | --- | --- |
| **Hold Right `⌘` → Release** | Normal dictation & paste | Trigger key can be changed to Right `Option` or `Fn` in Settings |
| **Hold `Shift` + Right `⌘` → Release** | English organization mode | Speaks Japanese or English → outputs polished, organized English |
| **Press `Shift` mid-recording** | Seamlessly upgrades to English mode | Works regardless of whether `Shift` is pressed before or after Right `⌘` |
| **Press `Esc` while recording** | Cancel recording | Discards audio immediately |
| **Press any other key (`⌘+C`, click, etc.)** | Auto-cancel recording | Prevents interfering with normal keyboard shortcuts |
| **Menu → Retry Last Failed Audio** | Resend failed audio | Preserves normal vs. English mode across retries |

---

## HUD Preview

<p align="center">
  <img src="assets/hud-preview.svg" alt="micu Floating HUD states: Normal Recording, English Mode, Organizing, and Done" width="840">
</p>

Displayed in a non-activating floating `NSPanel` (`.ultraThinMaterial`), the HUD transitions smoothly across four real-time states:

- **Normal Recording** (red dot + live waveform): Records while Right `⌘` is held; releasing transcribes and auto-pastes at your cursor.
- **English Mode** (blue dot + `EN` badge): Activated via `Shift + Right ⌘` (or pressing `Shift` mid-recording); turns Japanese, English, or mixed speech into clean, structured English.
- **Organizing / Done** (spinner → green checkmark): Confirms organization progress, paste completion, or instant cancellation (`Esc` or chorded keys) without stealing focus.

---

## Comparison

| Dimension | `micu` (Pure Swift 6 Native) | macOS Built-in Dictation | Electron / Cloud Dictation Apps |
| --- | --- | --- | --- |
| **Binary Footprint & Deps** | **~1.3 MB binary** (~2.7 MB `.app` incl. icon) / **0** external dependencies | Built into macOS (0 extra install) | Often 150–400 MB+ (bundled runtime) |
| **Custom Dictionary** | **Up to 1,000 local entries** (`wrong => right` non-chaining replacement) | OS user dictionary only (no alias rules) | App-specific dictionary (usually cloud-synced) |
| **`Shift + Right ⌘` English Mode** | **Instant switch even mid-recording** (Japanese/mixed → organized English) | Requires manual input language switching (no organization) | Usually requires separate mode toggles or presets |
| **Clipboard & Input Privacy** | **Skips 1Password / concealed / transient items on restore**, halts on `IsSecureEventInputEnabled()`, `0700`/`0600` immediate audio deletion, `store: false` | OS-managed (bypasses clipboard) | Clipboard protection and audio retention vary by app |
| **Cost Transparency (BYOK)** | **Your own Gemini API key** (macOS Keychain) + local token & USD cost tracker (no subscription markup) | Free | Typically recurring monthly subscription |

---

## Measured Footprint & Speed

| Metric | Measured Value | Notes |
| --- | --- | --- |
| **Release Binary / `.app` Size** | **~1.3 MB binary** (~2.7 MB `.app` incl. icon) | `dist/micu.app` built via `./scripts/build_app.sh` (~1.7 MB release zip) |
| **External Swift Packages** | **0** | Pure Swift 6 + Apple system frameworks only |
| **Audio Payload Size** | **~20 KB per 5 s speech** | 32 kbps / 16 kHz mono AAC (`< -50 dB` silence skipped locally) |
| **Offline Unit Test Suite** | **< 0.05 s (~0.03 s)** | `make test` (`MicuCoreTests` via `MockTransport`, zero network calls) |

---

## Quick Start

### Install via DMG Installer

You can install `micu` directly using the `micu.dmg` installer without building from source:

1. [**Download the latest `micu.dmg` directly**](https://github.com/TadFuji/micu/releases/latest/download/micu.dmg) (or visit the [Releases page](https://github.com/TadFuji/micu/releases/latest)).
2. Open `micu.dmg` and drag **`micu.app` into the `Applications` folder** inside the mounted window.
3. Launch `micu` from `/Applications`.
   - **First-launch & update note (ad-hoc signed / unnotarized)**: If macOS Gatekeeper blocks the initial launch, follow Apple's standard steps in **System Settings → Privacy & Security → Open Anyway**. Because public DMG builds use ad-hoc signing, upgrading to a newer DMG requires re-enabling Accessibility permission and confirming Keychain access once.

<details>
<summary>Optional: Verify download integrity (SHA-256 checksum)</summary>

Download both `micu.dmg` and `micu.dmg.sha256` from the [Releases page](https://github.com/TadFuji/micu/releases/latest), then run:

```zsh
shasum -a 256 -c micu.dmg.sha256
```

</details>

### Prerequisites
- **macOS 14.0+** (Sonoma or newer; DMG builds are Universal binaries for both Apple Silicon and Intel Macs)
- **Xcode 16+ / Swift 6.0+** (or Command Line Tools for Xcode when building from source)
- A **Google AI Studio** Gemini API key (`AQ.` or `AIza` prefix)

### Build & Run from Source

```bash
# 1. Clone the repository
git clone https://github.com/TadFuji/micu.git
cd micu

# 2. Run unit tests (fully offline with mocked HTTPTransport)
make test

# 3. Build the .app bundle (outputs to dist/micu.app)
#   With an Apple Development certificate (keeps macOS Accessibility TCC stable):
make build

#   Without a signing certificate (ad-hoc signed for local/CI testing):
make build-adhoc

# 4. Run self-check and launch
make check
make run

# 5. Additional targets (DMG installer, code coverage, reproducible app icon, release zip)
make dmg
make coverage
make icon
make package
```

> See `make help` or [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for signing, bundle ID customization, and troubleshooting.

### First-Time Setup
1. Open the **General (基本設定)** tab in Settings, paste your Gemini API key, and click **Save (保存) → Test Connection (接続テスト)**.
2. Open **Permissions (権限チェック)** and grant:
   - **Microphone** access (to capture speech).
   - **Accessibility** access (to deliver synthetic `Cmd+V` into other apps).
3. Click any text input field, hold **Right `Command`** (or **`Shift + Right Command`** for English mode), speak, and release.

---

## Processing Pipeline

```mermaid
flowchart LR
    A["GlobalHotkeyMonitor<br/>(Right Cmd / Shift + Right Cmd)"] --> B["AudioRecorder<br/>(16kHz AAC, 0600, -50dB gate)"]
    B -->|"Speech detected"| C["Gemini Transcribe 1<br/>(/v1beta/interactions, store:false)"]
    B -->|"Silent / Too short"| Z["Discard Immediately"]
    C --> D["DictionaryStore<br/>(Longest-alias single-pass replace)"]
    D --> E{"English Mode or<br/>2nd-Pass Polish?"}
    E -->|"No"| G["PasteController<br/>(Safe snapshot + Cmd+V + restore)"]
    E -->|"Yes"| F["Gemini GenerateContent<br/>(English organize / JP polish)"]
    F --> D2["DictionaryStore Re-apply"]
    D2 --> G
    G --> H["UsageStore<br/>(Atomic token & cost logging)"]
```

---

## Engineering Highlights

`micu` separates pure business logic (`MicuCore`) from macOS desktop integration (`MicuApp`) so every state transition, request builder, dictionary rule, and usage store edge case is unit-tested without GUI flakiness:

| Area | Source | Highlights |
| --- | --- | --- |
| **Side-Aware Hotkey State Machine** | [HotkeyStateMachine.swift](Sources/MicuCore/HotkeyStateMachine.swift) / [GlobalHotkeyMonitor.swift](Sources/MicuApp/GlobalHotkeyMonitor.swift) | Distinguishes Left vs. Right `Command`/`Option` via device-dependent modifier masks (`0x0008`/`0x0010`), observes system sleep/screen-lock notifications, and blocks recording whenever `IsSecureEventInputEnabled()` is active. |
| **Clipboard-Safe Paste Delivery** | [PasteController.swift](Sources/MicuApp/PasteController.swift) | Re-checks `IsSecureEventInputEnabled()` and frontmost app PID right before pasting; excludes `ConcealedType`, `TransientType`, `AutoGeneratedType`, 1Password, `promise` types, and >5 MB entries from restore snapshots; posts `Cmd+V` through `CGEventSource(.privateState)`; restores only if `changeCount` matches. |
| **Single-Pass Dictionary Replacer** | [DictionaryStore.swift](Sources/MicuCore/DictionaryStore.swift) | First-character bucket indexing + longest-alias-first matching in one forward scan guarantees replacement outputs never chain into unintended secondary replacements, backed by `mtime`/size/generation caching. |
| **Self-Healing Usage Persistence** | [UsageStore.swift](Sources/MicuCore/UsageStore.swift) | Thread-safe `NSLock` + `.atomic` writes. On malformed JSON, backs up the corrupt file with a timestamped filename and salvages valid array records element-by-element. |
| **Audio Privacy & Transport Tuning** | [AudioRecorder.swift](Sources/MicuApp/AudioRecorder.swift) / [GeminiClient.swift](Sources/MicuCore/GeminiClient.swift) | `0700` temp dir & `0600` audio files, orphan cleanup on launch, `-50 dB` silence threshold, `assumesHTTP3Capable`, `.withoutEscapingSlashes` for compact Base64 JSON, and model-aware `thinkingLevel`. |

Read the full technical deep dive in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

---

## Custom Dictionary Format

Manage up to **1,000 entries** via the Settings UI or `~/Library/Application Support/micu/dictionary.txt`:  
Dictionary terms are sent to the Google Gemini API (`custom_vocabulary` up to 1,000 terms for transcription, and up to 300 prioritized entries including `alias => term` rules during 2nd-pass polish or English mode), so avoid storing sensitive secrets in `dictionary.txt`.

```text
# One term per line (# comments and blank lines are ignored)
micu
SwiftUI
Yamada

# Deterministic local replacement rule: wrong_reading => correct_term
みく => micu
じぇみに => Gemini
```

---

## How It Was Built / Iterations

Key engineering iterations shaped the current codebase:

1. **Two-pass by default → Single-pass fast pipeline (Plan A)**: Early prototypes always ran transcription followed by a separate LLM polish call. Switching to `gemini-transcribe-1` (`smart` mode) as the single-pass default, paired with 16 kHz / 32 kbps AAC audio, `-50 dB` silence skipping, and local alias replacement cut end-to-end latency substantially while keeping the 2nd-pass LLM optional.
2. **Preventing macOS Accessibility TCC resets**: Rebuilding ad-hoc signed binaries frequently invalidates Accessibility permissions. `scripts/build_app.sh` defaults to `Apple Development` + Hardened Runtime signing for stable TCC identity, with an explicit `--adhoc` flag for CI and contributors without a signing certificate.
3. **Hardening desktop edge cases**: Added an explicit `setupMainMenu()` so `Cmd+V` works inside the `LSUIElement` Settings window, prevented Keychain ACL failures from falling back to stale keys, excluded sensitive pasteboard types, and added corrupt-JSON recovery in `UsageStore`.
4. **Seamless English mode switching (`Command` first → `Shift` later)**: Initially a 0.15 s grace window gated mid-recording `Shift` presses, which inadvertently cancelled dictation when users pressed `Shift` slightly later than Right `Command`. Removing the cutoff lets `Shift` upgrade an active recording into English mode at any point while still cancelling on regular keys or clicks.

---

## Notes & Limitations

- **macOS 14.0+ only**: Relies on modern Swift 6 / macOS 14 APIs.
- **Accessibility permission required for auto-paste**: Without Accessibility trust, `micu` safely copies the result to the clipboard and notifies you via the HUD.
- **Network, API key & usage scope**: Transcription and English organization call Google's Gemini API over HTTPS using your own API key. `UsageStore` retains up to the latest **5,000** records locally, and custom models without built-in pricing display `$0.0000`.
- **Focus changes & concealed clipboard items**: If you switch apps or enter a secure field while waiting for an API response, auto-paste is aborted safely (copying to the clipboard unless a concealed item is currently present). Note that when pasting into the original app while a concealed/1Password item is on the clipboard, that item is not stored in memory and will be replaced rather than restored.
- **Scope**: Provided as-is under the MIT License without warranty for upstream API changes.

---

## Dependencies

**Zero external package dependencies.** Built purely on Apple system frameworks (`Foundation`, `AppKit`, `SwiftUI`, `AVFoundation`, `Carbon.HIToolbox`, `ApplicationServices`, `Security`).

| Integration | Purpose | Auth & Privacy | Reference |
| --- | --- | --- | --- |
| Google Gemini API (`v1beta/interactions`) | Speech transcription (`gemini-transcribe-1`) | `x-goog-api-key` header / `store: false` | [Google AI for Developers](https://ai.google.dev/) |
| Google Gemini API (`v1beta/models/...:generateContent`) | English mode & optional 2nd-pass polish | `x-goog-api-key` header | [Google AI for Developers](https://ai.google.dev/) |

---

## Documentation & Community

- [README.md](README.md) — Japanese documentation
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Module layout, state diagram, privacy & security architecture
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) — Build targets, signing, bundle ID customization, troubleshooting
- [CHANGELOG.md](CHANGELOG.md) — Release history
- [CONTRIBUTING.md](CONTRIBUTING.md) — Contribution guidelines
- [SECURITY.md](SECURITY.md) — Security policy & vulnerability reporting

---

## Third-Party Notices

- **Google** and **Gemini** are trademarks of Google LLC. `micu` is an independent open-source client and is not affiliated with or endorsed by Google LLC.
- **Apple**, **macOS**, **Swift**, and **SwiftUI** are trademarks of Apple Inc.

## License

[MIT License](LICENSE) © 2026 TadFuji
