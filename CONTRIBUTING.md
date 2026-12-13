# Contributing to micu

Thank you for your interest in contributing to `micu`! All participants are expected to uphold our [Code of Conduct](CODE_OF_CONDUCT.md).

## Guiding Principles

1. **Zero Third-Party Dependencies**: Keep `Package.swift` free of external dependencies—`micu` relies strictly on Apple system frameworks (`Foundation`, `AppKit`, `SwiftUI`, `AVFoundation`, `Carbon.HIToolbox`, `ApplicationServices`, `Security`).
2. **Core vs. Host Separation**: Put pure logic, models, parsers, and API builders in `Sources/MicuCore/` with unit tests in `Tests/MicuCoreTests/`. Keep macOS hardware, UI, and TCC integrations in `Sources/MicuApp/`.
3. **Swift 6 Strict Concurrency**: Respect `@MainActor` isolation for UI/hardware classes and `Sendable` conformance for shared data and transport mocks.
4. **Offline Deterministic Tests**: Never call live Gemini APIs in `swift test`; inject `HTTPTransport` mocks instead.
5. **Privacy & Clipboard Safety**: Never log API keys, audio payloads, or clipboard contents, and preserve `store: false` and `0600` audio permissions.
6. **Public API Documentation**: Document all public types, properties, enums, cases, and methods in `Sources/MicuCore/` using DocC-style `///` comments.

## Development Workflow

```bash
# Fork & clone, then create a feature branch
git checkout -b feat/your-change

# Run unit tests (or run with MicuCore llvm-cov coverage summary)
make test
make coverage

# Regenerate Resources/AppIcon.icns when updating scripts/generate_icon.swift
make icon

# Build & self-check (use make build-adhoc if you don't have an Apple Development cert)
make build-adhoc
make check
```

## Pull Request Checklist

- [ ] `make test` (and `make coverage`) passes with zero failures or skipped assertions.
- [ ] `make build-adhoc` (or `make build`) and `make check` succeed.
- [ ] If icon generation changed, `make icon` was run so `Resources/AppIcon.icns` is up to date.
- [ ] Public `MicuCore` APIs have accurate DocC `///` comments.
- [ ] New `.swift` files include `// SPDX-License-Identifier: MIT` at the top (`Package.swift` places it on line 2 right below `// swift-tools-version: 6.0`).
- [ ] Documentation (`README.md`, `README_EN.md`, `docs/`) is updated if user-facing behavior or settings change.
- [ ] No API keys, personal identifiers, or local machine paths are included in code or tests.
