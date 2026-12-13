// SPDX-License-Identifier: MIT

import XCTest
@testable import MicuCore

final class ModelsTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "dev.micu.app.tests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDownWithError() throws {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
    }

    func testTriggerKeyProperties() {
        XCTAssertEqual(TriggerKey.allCases, [.rightCommand, .rightOption, .functionKey])

        XCTAssertEqual(TriggerKey.rightCommand.id, "rightCommand")
        XCTAssertEqual(TriggerKey.rightCommand.keyCode, 54)
        XCTAssertEqual(TriggerKey.rightCommand.displayName, "右 Command キー長押し（おすすめ）")
        XCTAssertEqual(TriggerKey.rightCommand.shortName, "右 ⌘")

        XCTAssertEqual(TriggerKey.rightOption.id, "rightOption")
        XCTAssertEqual(TriggerKey.rightOption.keyCode, 61)
        XCTAssertEqual(TriggerKey.rightOption.displayName, "右 Option キー長押し")
        XCTAssertEqual(TriggerKey.rightOption.shortName, "右 ⌥")

        XCTAssertEqual(TriggerKey.functionKey.id, "functionKey")
        XCTAssertEqual(TriggerKey.functionKey.keyCode, 63)
        XCTAssertEqual(TriggerKey.functionKey.displayName, "Fn（地球儀）キー長押し")
        XCTAssertEqual(TriggerKey.functionKey.shortName, "Fn")
    }

    func testLanguagePresetProperties() {
        XCTAssertEqual(LanguagePreset.allCases, [.japanese, .japaneseAndEnglish, .auto])

        XCTAssertEqual(LanguagePreset.japanese.id, "japanese")
        XCTAssertEqual(LanguagePreset.japanese.languageCodes, ["ja-JP"])
        XCTAssertEqual(LanguagePreset.japanese.displayName, "日本語優先（おすすめ）")

        XCTAssertEqual(LanguagePreset.japaneseAndEnglish.id, "japaneseAndEnglish")
        XCTAssertEqual(LanguagePreset.japaneseAndEnglish.languageCodes, ["ja-JP", "en-US"])
        XCTAssertEqual(LanguagePreset.japaneseAndEnglish.displayName, "日本語＋英語")

        XCTAssertEqual(LanguagePreset.auto.id, "auto")
        XCTAssertEqual(LanguagePreset.auto.languageCodes, [])
        XCTAssertEqual(LanguagePreset.auto.displayName, "自動判定")
    }

    func testAppSettingsLoadDefaultsAndRoundTripOnIsolatedSuite() {
        let initial = AppSettings.load(from: defaults)
        XCTAssertEqual(initial, AppSettings())
        XCTAssertEqual(initial.triggerKey, .rightCommand)
        XCTAssertEqual(initial.languagePreset, .japanese)
        XCTAssertFalse(initial.enablePolish)
        XCTAssertEqual(initial.polishModel, AppSettings.defaultPolishModel)
        XCTAssertTrue(initial.restoreClipboard)
        XCTAssertEqual(initial.minRecordingSeconds, 0.35, accuracy: 0.0001)

        let custom = AppSettings(
            triggerKey: .rightOption,
            languagePreset: .japaneseAndEnglish,
            enablePolish: true,
            polishModel: "gemini-3.6-flash",
            restoreClipboard: false,
            minRecordingSeconds: 0.6
        )
        custom.save(to: defaults)

        let reloaded = AppSettings.load(from: defaults)
        XCTAssertEqual(reloaded, custom)
        XCTAssertNotNil(defaults.data(forKey: "dev.micu.app.settings"))
    }

    func testAppSettingsLoadFallsBackToDefaultsOnCorruptedData() {
        defaults.set(Data("{invalid-json".utf8), forKey: "dev.micu.app.settings")

        let loaded = AppSettings.load(from: defaults)
        XCTAssertEqual(loaded, AppSettings())
    }

    func testAppSettingsForwardCompatibleDecodeWithPartialJSON() throws {
        // 将来フィールドが増減しても既知フィールドを保持し欠損項目を既定値で補完できること
        let partialJSON = #"{"triggerKey":"rightOption","enablePolish":true}"#
        defaults.set(Data(partialJSON.utf8), forKey: "dev.micu.app.settings")

        let loaded = AppSettings.load(from: defaults)
        XCTAssertEqual(loaded.triggerKey, .rightOption)
        XCTAssertTrue(loaded.enablePolish)
        XCTAssertEqual(loaded.languagePreset, .japanese)
        XCTAssertEqual(loaded.polishModel, AppSettings.defaultPolishModel)
        XCTAssertTrue(loaded.restoreClipboard)
        XCTAssertEqual(loaded.minRecordingSeconds, 0.35, accuracy: 0.0001)
    }

    func testHistoryItemAndAppPhaseValues() throws {
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let id = UUID()
        let item = HistoryItem(
            id: id,
            timestamp: timestamp,
            rawText: "raw transcript",
            finalText: "final transcript"
        )
        let data = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(HistoryItem.self, from: data)
        XCTAssertEqual(decoded, item)

        XCTAssertEqual(DictationMode.normal.rawValue, "normal")
        XCTAssertEqual(DictationMode.english.rawValue, "english")

        XCTAssertEqual(AppPhase.idle, .idle)
        XCTAssertEqual(
            AppPhase.recording(elapsed: 1.5, level: 0.4, mode: .english),
            .recording(elapsed: 1.5, level: 0.4, mode: .english)
        )
        XCTAssertEqual(AppPhase.transcribing(mode: .normal), .transcribing(mode: .normal))
        XCTAssertEqual(AppPhase.polishing(mode: .english), .polishing(mode: .english))
        XCTAssertEqual(AppPhase.done("ok"), .done("ok"))
        XCTAssertEqual(AppPhase.error("failed"), .error("failed"))
    }
}
