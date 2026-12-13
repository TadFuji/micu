# Architecture

`micu` is structured as a strict two-target Swift 6 package with zero third-party dependencies. All pure business logic lives in `MicuCore` for deterministic unit testing, while macOS hardware, UI, and accessibility integrations live in `MicuApp`.

---

## 1. Module Separation

| Target | Path | Responsibilities | Testability |
| --- | --- | --- | --- |
| **`MicuCore`** | `Sources/MicuCore/` | Hotkey state machine, Gemini REST client, custom dictionary parser & replacer, token usage & cost aggregation, persistent settings models | Tested offline via `swift test` / `make coverage` (`MicuCoreTests`, `MockTransport`) |
| **`MicuApp`** | `Sources/MicuApp/` | `NSStatusBar` menu bar app, global hotkey monitor, `AVAudioRecorder` lifecycle, floating SwiftUI HUD (`NSPanel`), Keychain storage, `CGEvent` clipboard-safe pasting, Settings UI | Verified via `--self-check` and live macOS app execution |

### File-by-File Map

```text
Sources/
├── MicuCore/
│   ├── Models.swift              # TriggerKey, LanguagePreset, AppSettings, DictationMode, AppPhase, HistoryItem
│   ├── HotkeyStateMachine.swift  # Pure state machine for Push-to-Talk, Shift English upgrade, Esc/chord cancel
│   ├── GeminiClient.swift        # Interactions & GenerateContent requests, HTTPTransport DI, thinkingLevel tuning
│   ├── DictionaryStore.swift     # 1,000-entry parser, mtime/size cache, bucketed non-chaining local replacer
│   └── UsageStore.swift          # NSLock-guarded atomic JSON ledger, corrupt-file backup & element salvage
└── MicuApp/
    ├── main.swift                # Entry point + `--self-check` CLI diagnostic mode
    ├── AppDelegate.swift         # Pipeline orchestration, retry state, menu bar, settings window lifecycle
    ├── GlobalHotkeyMonitor.swift # Global/local NSEvent monitors, side-specific modifier masks, sleep/lock hooks
    ├── AudioRecorder.swift       # 16 kHz / 32 kbps mono AAC capture, 0700/0600 perms, -50 dB silence gate
    ├── FloatingHUD.swift         # Non-activating floating NSPanel + waveform & EN mode badge
    ├── PasteController.swift     # Sensitive pasteboard filtering, CGEvent Cmd+V, changeCount-guarded restore
    ├── KeychainStore.swift       # macOS Keychain storage + ACL-safe caching + GEMINI_API_KEY fallback
    └── SettingsView.swift        # SwiftUI Settings tabs (General, Dictionary, Usage, Permissions)
```

---

## 2. Swift 6 Concurrency Model

- **UI & Hardware Isolation**: `AppDelegate`, `GlobalHotkeyMonitor`, `AudioRecorder`, `FloatingHUDController`, `PasteController`, `KeychainStore`, and `SettingsModel` are `@MainActor`-isolated, eliminating data races across AppKit callbacks and SwiftUI state updates.
- **Sendable Value Types & Transport Injection**: `MicuCore` models (`AppSettings`, `DictationMode`, `AppPhase`, `HotkeyAction`, `TokenUsage`, `UsageRecord`, `DictionaryEntry`) conform to `Sendable`. `GeminiClient` accepts an `HTTPTransport: Sendable` protocol so tests inject `MockTransport` without touching the network.
- **Synchronized File Stores**: `DictionaryStore` uses `NSRecursiveLock` and `UsageStore` uses `NSLock` with `.atomic` writes; `AppDelegate` dispatches usage reads/writes via `Task.detached(priority: .utility)` and caches today's summary in memory so menu bar opens never block the UI thread.

---

## 3. Hotkey State Machine & Modifier Detection

### State Transitions (`HotkeyStateMachine`)

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> RecordingNormal : "triggerPressed(mode: .normal)"
    Idle --> RecordingEnglish : "triggerPressed(mode: .english)"
    RecordingNormal --> RecordingEnglish : "shiftPressedWhileRecording / switchMode(.english)"
    RecordingNormal --> Idle : "triggerReleased (< minRecordingSeconds) -> cancel(.tooShort)"
    RecordingNormal --> Idle : "triggerReleased (>= minRecordingSeconds) -> finish(.normal)"
    RecordingEnglish --> Idle : "triggerReleased (< minRecordingSeconds) -> cancel(.tooShort)"
    RecordingEnglish --> Idle : "triggerReleased (>= minRecordingSeconds) -> finish(.english)"
    RecordingNormal --> Idle : "otherKeyPressed / escapePressed -> cancel"
    RecordingEnglish --> Idle : "otherKeyPressed / escapePressed -> cancel"
```

### Device-Dependent Modifier Masks (`GlobalHotkeyMonitor`)

macOS `NSEvent.ModifierFlags` only exposes generic `.command` and `.option` flags through high-level accessors. `GlobalHotkeyMonitor` inspects raw IOKit/NSEvent device-dependent bitmasks so left-hand shortcuts never trigger right-hand dictation:

| Key | Virtual KeyCode | Device Mask (`rawValue`) |
| --- | --- | --- |
| Left Command | — | `0x0000_0008` |
| Right Command (`rightCommand`) | `54` | `0x0000_0010` |
| Left Option | — | `0x0000_0020` |
| Right Option (`rightOption`) | `61` | `0x0000_0040` |
| Fn / Globe (`functionKey`) | `63` | `NSEvent.ModifierFlags.function` |

- **Chord & Shortcut Safety**: Any non-Shift unexpected modifier (`Left Cmd`, `Option`, `Control`) or any `.keyDown` / mouse click cancels an active recording immediately as `.chordedShortcut`.
- **Releasing Shift in English Mode**: Once in `.english` mode, releasing `Shift` while keeping the trigger key held keeps recording in `.english` mode.
- **Secure Input, Focus & Sleep Guard**: `IsSecureEventInputEnabled()` blocks dictation start and cancels mid-recording (polling every 50 ms) when password fields are focused. `NSWorkspace` observers cancel recording on `willSleepNotification`, `screensDidSleepNotification`, `sessionDidResignActiveNotification`, and `didActivateApplicationNotification` (`⌘+Tab` app switching).

---

## 4. Audio Privacy & Lifecycle (`AudioRecorder`)

- **Directory & File Permissions**: Audio is captured to `<TemporaryDirectory>/micu-audio/` (`0o700`) as `micu-<UUID>.m4a` (`0o600`).
- **Format**: 16 kHz mono MPEG-4 AAC at 32 kbps (`kAudioFormatMPEG4AAC`), minimizing upload payload size and latency.
- **Silence Gate**: Tracks peak meter power during capture; if peak power stays below `-50.0 dB` (`silenceThresholdDb`), the file is deleted immediately and `AudioRecorderError.silentAudio` skips the API call.
- **Duration Cap**: Hard limit of `180` seconds (`maxRecordingSeconds`), cleanly finishing dictation when reached.
- **Immediate Disk Cleanup**: `stopAndReadData()` deletes the temporary `.m4a` file via `defer` immediately after reading `Data` into memory (even if a subsequent network call fails and holds audio in memory for retry). On startup, `AudioRecorder.cleanupOrphanedFiles()` sweeps any leftover `micu-*.m4a` files from previous abnormal exits.

---

## 5. Clipboard-Safe Auto-Paste (`PasteController`)

`PasteController.paste(text:restoreClipboard:expectedFrontmostPID:)` avoids leaking sensitive clipboard contents, pasting into the wrong app, or clobbering concurrent user copies:

1. **Pre-Paste Security & Focus Re-check**: Aborts immediately if `IsSecureEventInputEnabled()` became active while waiting for the API response, or if the foreground app PID no longer matches the app where dictation began (copying to the clipboard safely unless an excluded/concealed item is currently present).
2. **Snapshot Filtering**: Before overwriting `NSPasteboard.general`, snapshots are skipped (`nil`) if any pasteboard item contains:
   - `org.nspasteboard.ConcealedType`
   - `org.nspasteboard.TransientType`
   - `org.nspasteboard.AutoGeneratedType`
   - `com.agilebits.onepassword`
   - Any type containing `"promise"` (case-insensitive)
   - Any single item or total snapshot exceeding `5 MB` (`5 * 1024 * 1024` bytes)
3. **Pasteboard Markers**: Writes the dictated string tagged with `TransientType` and `AutoGeneratedType` so clipboard managers know not to archive transient dictation pastes.
4. **Synthetic `Cmd+V`**: Checks `AXIsProcessTrusted()`; if trusted, waits 8 ms, verifies `IsSecureEventInputEnabled()`, frontmost PID, and `pasteboard.changeCount`, then posts `CGEvent` keyDown/keyUp for `'v'` (`CGKeyCode(9)`) with `.maskCommand` using `CGEventSource(stateID: .privateState)`.
5. **Guarded Restore**: After `700 ms`, restores the snapshot **only if** `pasteboard.changeCount == writtenChangeCount`.

---

## 6. Custom Dictionary Engine (`DictionaryStore`)

- **Capacity**: Up to `1,000` deduplicated entries (`#` comments and empty lines ignored; supports plain `term` and `alias => term` rules).
- **Non-Chaining Longest-Alias Replacer**:
  - Builds a `[Character: [(alias: String, term: String)]]` lookup table keyed by each alias's first character, sorted descending by `alias.count`.
  - Scans the input string left-to-right in a single pass; when an alias matches, it appends `term` and advances past the alias length, preventing replacement outputs from triggering subsequent rules.
- **File Cache**: `loadEntries()` checks `cacheGeneration`, file `modificationDate`, and `size` before re-reading `dictionary.txt`.

---

## 7. Resilient Usage Persistence (`UsageStore`)

- Stores up to `5,000` `UsageRecord` items as pretty-printed, key-sorted ISO-8601 JSON in `~/Library/Application Support/micu/usage.json`.
- If decoding fails due to partial or total JSON corruption:
  1. Writes a one-time backup `usage.corrupted-<timestamp>-<shortId>.json` in the same directory.
  2. Attempts element-by-element JSON array salvage so valid historical entries survive instead of crashing or losing all data.

---

## 8. Gemini API Contract (`GeminiClient`)

| Call | Endpoint | Key Parameters |
| --- | --- | --- |
| **Transcribe** | `POST /v1beta/interactions` | `model: "gemini-transcribe-1"`, `store: false`, `transcription_config.mode: "smart"`, `language_codes` (empty omitted; in English mode, `.japanese` expands to `["ja-JP", "en-US"]`), `custom_vocabulary` (up to `1,000`), `.withoutEscapingSlashes`, `assumesHTTP3Capable = true` |
| **Polish / English Mode** | `POST /v1beta/models/{model}:generateContent` | `systemInstruction` (Japanese cleanup or English translator/organizer), up to `300` prioritized dictionary entries (aliases first), model-aware `thinkingConfig.thinkingLevel` (`minimal` for `gemini-3.5-flash-lite` / `gemini-3.6-flash`; `low` for `gemini-3.8-flash` / `gemini-4-`; omitted otherwise) |
| **Verify Key** | `GET /v1beta/models/gemini-transcribe-1` | `x-goog-api-key` header |

---

## 9. Reproducible Icon & Release Build Pipeline

To keep the repository self-contained and verifiable without checked-in binary design files from third-party editors, `micu` generates its application icon directly from Swift source:

```mermaid
flowchart LR
    A["scripts/generate_icon.swift<br/>(CoreGraphics / AppKit)"] -->|"iconutil -c icns"| B["Resources/AppIcon.icns<br/>(Multi-resolution .icns)"]
    B --> C["scripts/build_app.sh<br/>(Release + Hardened Runtime)"]
    D["Resources/Info.plist<br/>(CFBundleIconFile: AppIcon)"] --> C
    E["Sources/ (Swift 6 Release)"] --> C
    C --> F["dist/micu.app<br/>(~1.3 MB binary / ~2.7 MB .app)"]
    F --> G["scripts/package_release.sh<br/>(Release archive + checksum)"]
```

- **Icon Generation (`make icon` / `scripts/generate_icon.swift`)**: Renders the vector mic icon across macOS iconset resolutions using Apple `AppKit` / `CoreGraphics` and compiles `Resources/AppIcon.icns` with `iconutil`, making icon updates deterministic and reviewable in diff form.
- **App Assembly (`make build` / `make build-adhoc`)**: `scripts/build_app.sh` compiles the Swift 6 Release executable, copies `Resources/Info.plist` (`CFBundleIdentifier = dev.micu.app`, `CFBundleIconFile = AppIcon`) and `Resources/AppIcon.icns` into `dist/micu.app/Contents/Resources/`, and signs with Hardened Runtime + `Resources/micu.entitlements`.
- **Release Packaging (`make package` / `scripts/package_release.sh`)**: Packages the built `dist/micu.app` bundle into a distributable release archive with verification metadata.
