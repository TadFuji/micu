// SPDX-License-Identifier: MIT

import Foundation

/// Modifier key used to trigger push-to-talk dictation.
///
/// Conforms to `Sendable` as an immutable value type.
public enum TriggerKey: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Right Command key (`kVK_RightCommand`, key code `54`).
    case rightCommand
    /// Right Option key (`kVK_RightOption`, key code `61`).
    case rightOption
    /// Function / Globe key (`kVK_Function`, key code `63`).
    case functionKey

    /// Stable identifier backed by `rawValue`.
    public var id: String { rawValue }

    /// macOS virtual key code corresponding to this trigger key.
    public var keyCode: UInt16 {
        switch self {
        case .rightCommand: return 54
        case .rightOption: return 61
        case .functionKey: return 63
        }
    }

    /// Localized Japanese display label shown in settings UI.
    public var displayName: String {
        switch self {
        case .rightCommand: return "右 Command キー長押し（おすすめ）"
        case .rightOption: return "右 Option キー長押し"
        case .functionKey: return "Fn（地球儀）キー長押し"
        }
    }

    /// Compact badge label for menu bar and status indicators.
    public var shortName: String {
        switch self {
        case .rightCommand: return "右 ⌘"
        case .rightOption: return "右 ⌥"
        case .functionKey: return "Fn"
        }
    }
}

/// Speech recognition language preference sent to the transcription API.
///
/// Conforms to `Sendable` as an immutable value type.
public enum LanguagePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Prioritize Japanese (`ja-JP`).
    case japanese
    /// Support both Japanese (`ja-JP`) and English (`en-US`).
    case japaneseAndEnglish
    /// Omit explicit language hints and let the model auto-detect.
    case auto

    /// Stable identifier backed by `rawValue`.
    public var id: String { rawValue }

    /// BCP-47 language codes passed to the transcription configuration, or empty for auto-detection.
    public var languageCodes: [String] {
        switch self {
        case .japanese: return ["ja-JP"]
        case .japaneseAndEnglish: return ["ja-JP", "en-US"]
        case .auto: return []
        }
    }

    /// Localized Japanese display label shown in settings UI.
    public var displayName: String {
        switch self {
        case .japanese: return "日本語優先（おすすめ）"
        case .japaneseAndEnglish: return "日本語＋英語"
        case .auto: return "自動判定"
        }
    }
}

/// Persisted user preferences for hotkey behavior, transcription, and text polishing.
///
/// Conforms to `Sendable` as a pure value type containing only `Sendable` properties.
public struct AppSettings: Codable, Sendable, Equatable {
    /// Default Gemini model identifier used for optional post-transcription polishing.
    public static let defaultPolishModel = "gemini-3.5-flash-lite"
    private static let defaultsKey = "dev.micu.app.settings"

    /// Modifier key held down to record dictation.
    public var triggerKey: TriggerKey
    /// Preferred speech recognition language preset.
    public var languagePreset: LanguagePreset
    /// Whether normal-mode dictation runs an extra LLM polish pass after transcription.
    public var enablePolish: Bool
    /// Gemini model identifier used when polishing or translating into English.
    public var polishModel: String
    /// Whether the user's previous clipboard contents are restored after pasting dictated text.
    public var restoreClipboard: Bool
    /// Minimum hold duration, in seconds, required before a recording is transcribed rather than discarded.
    public var minRecordingSeconds: Double

    /// Creates a settings value with explicit or default options.
    ///
    /// - Parameters:
    ///   - triggerKey: Modifier key used for push-to-talk. Defaults to `.rightCommand`.
    ///   - languagePreset: Speech recognition language preset. Defaults to `.japanese`.
    ///   - enablePolish: Whether to polish normal-mode transcripts. Defaults to `false`.
    ///   - polishModel: Gemini model identifier for polishing. Defaults to ``defaultPolishModel``.
    ///   - restoreClipboard: Whether to restore the prior clipboard after pasting. Defaults to `true`.
    ///   - minRecordingSeconds: Minimum recording duration in seconds. Defaults to `0.35`.
    public init(
        triggerKey: TriggerKey = .rightCommand,
        languagePreset: LanguagePreset = .japanese,
        enablePolish: Bool = false,
        polishModel: String = AppSettings.defaultPolishModel,
        restoreClipboard: Bool = true,
        minRecordingSeconds: Double = 0.35
    ) {
        self.triggerKey = triggerKey
        self.languagePreset = languagePreset
        self.enablePolish = enablePolish
        self.polishModel = polishModel
        self.restoreClipboard = restoreClipboard
        self.minRecordingSeconds = minRecordingSeconds
    }

    /// Decodes persisted settings with forward-compatible defaults for missing fields.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        self.triggerKey = try container.decodeIfPresent(TriggerKey.self, forKey: .triggerKey) ?? defaults.triggerKey
        self.languagePreset = try container.decodeIfPresent(LanguagePreset.self, forKey: .languagePreset) ?? defaults.languagePreset
        self.enablePolish = try container.decodeIfPresent(Bool.self, forKey: .enablePolish) ?? defaults.enablePolish
        self.polishModel = try container.decodeIfPresent(String.self, forKey: .polishModel) ?? defaults.polishModel
        self.restoreClipboard = try container.decodeIfPresent(Bool.self, forKey: .restoreClipboard) ?? defaults.restoreClipboard
        self.minRecordingSeconds = try container.decodeIfPresent(Double.self, forKey: .minRecordingSeconds) ?? defaults.minRecordingSeconds
    }

    /// Loads settings from `UserDefaults`, returning default ``AppSettings`` if absent or unreadable.
    ///
    /// - Parameter defaults: `UserDefaults` store to read from. Defaults to `.standard`.
    /// - Returns: The decoded settings, or default ``AppSettings`` if none exist or decoding fails.
    public static func load(from defaults: UserDefaults = .standard) -> AppSettings {
        if let data = defaults.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            return decoded
        }
        return AppSettings()
    }

    /// Encodes and persists the settings as JSON in `UserDefaults`.
    ///
    /// - Parameter defaults: `UserDefaults` store to write to. Defaults to `.standard`.
    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}

/// Single recorded dictation entry storing both raw transcription and final output text.
///
/// Conforms to `Sendable` as an immutable value type.
public struct HistoryItem: Identifiable, Codable, Sendable, Equatable {
    /// Unique identifier for this history entry.
    public let id: UUID
    /// Timestamp when the dictation completed.
    public let timestamp: Date
    /// Raw transcript text before optional polishing or English translation.
    public let rawText: String
    /// Final text inserted at the cursor after local dictionary replacements and optional polishing.
    public let finalText: String

    /// Creates a history item.
    ///
    /// - Parameters:
    ///   - id: Unique identifier. Defaults to a new `UUID`.
    ///   - timestamp: Completion timestamp. Defaults to the current date.
    ///   - rawText: Raw transcription text.
    ///   - finalText: Final processed text.
    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        rawText: String,
        finalText: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.rawText = rawText
        self.finalText = finalText
    }
}

/// Output mode for a dictation session.
///
/// Conforms to `Sendable` as an immutable value type.
public enum DictationMode: String, Codable, Sendable, Equatable {
    /// Standard dictation mode preserving the spoken language.
    case normal
    /// English translation and organization mode triggered by holding Shift alongside the trigger key.
    case english
}

/// Observable lifecycle state of the dictation pipeline for HUD and menu bar presentation.
///
/// Conforms to `Sendable` so state updates can safely cross actor or concurrency boundaries.
public enum AppPhase: Sendable, Equatable {
    /// No dictation is active.
    case idle
    /// Audio capture is active with elapsed seconds, normalized input level, and active ``DictationMode``.
    case recording(elapsed: TimeInterval, level: Float, mode: DictationMode)
    /// Recorded audio is being transcribed by the Gemini API.
    case transcribing(mode: DictationMode)
    /// Transcript is being polished or translated into English.
    case polishing(mode: DictationMode)
    /// Dictation finished and pasted text, carrying a user-facing completion message.
    case done(String)
    /// Dictation failed, carrying a user-facing error message.
    case error(String)
}
