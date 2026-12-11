// SPDX-License-Identifier: MIT

import XCTest
@testable import MicuCore

final class DictionaryStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("micu-dict-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testParseIgnoresCommentsAndBlankLinesAndDeduplicatesPreservingOrder() {
        let input = """
        # コメント行
           
          SwiftUI  
        みくあぷり => MicuApp
        # 途中コメント
        SwiftUI
        => Gemini
        壊れた行 =>   
        Obsidian
        """

        let entries = DictionaryStore.parse(text: input)
        XCTAssertEqual(entries, [
            DictionaryEntry(term: "SwiftUI", alias: nil),
            DictionaryEntry(term: "MicuApp", alias: "みくあぷり"),
            DictionaryEntry(term: "Gemini", alias: nil),
            DictionaryEntry(term: "Obsidian", alias: nil)
        ])
    }

    func testParseLimitsToMax1000Terms() {
        let lines = (1...1200).map { "Term\($0)" }.joined(separator: "\n")
        let entries = DictionaryStore.parse(text: lines)
        XCTAssertEqual(entries.count, 1000)
        XCTAssertEqual(entries.first?.term, "Term1")
        XCTAssertEqual(entries.last?.term, "Term1000")
    }

    func testEnsureDefaultFileExistsCreatesZeroEntryTemplate() throws {
        let fileURL = tempDir.appendingPathComponent("nested/dictionary.txt")
        let store = DictionaryStore(fileURL: fileURL)

        try store.ensureDefaultFileExists()
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        let entries = try store.loadEntries()
        XCTAssertEqual(entries.count, 0)
    }

    func testAppendTermAndSaveRawText() throws {
        let fileURL = tempDir.appendingPathComponent("dictionary.txt")
        let store = DictionaryStore(fileURL: fileURL)

        XCTAssertTrue(try store.appendTerm("Gemini Transcribe"))
        XCTAssertTrue(try store.appendTerm("やまだ => 山田"))
        // 重複は追加されない
        XCTAssertFalse(try store.appendTerm("Gemini Transcribe"))
        // コメントや空行も追加されない
        XCTAssertFalse(try store.appendTerm("# comment"))
        XCTAssertFalse(try store.appendTerm("   "))

        let entries = try store.loadEntries()
        XCTAssertEqual(entries, [
            DictionaryEntry(term: "Gemini Transcribe", alias: nil),
            DictionaryEntry(term: "山田", alias: "やまだ")
        ])

        try store.saveRawText("CustomWord\n")
        XCTAssertEqual(try store.loadEntries(), [DictionaryEntry(term: "CustomWord", alias: nil)])
    }

    func testApplyLocalReplacementsUsesLongestAliasFirst() {
        let entries = [
            DictionaryEntry(term: "山田", alias: "やま"),
            DictionaryEntry(term: "山田太郎", alias: "やまだたろう"),
            DictionaryEntry(term: "micu", alias: "みく"),
            DictionaryEntry(term: "Obsidian", alias: nil)
        ]

        let input = "やまだたろうさん、みくを使ってね。"
        let output = DictionaryStore.applyLocalReplacements(to: input, entries: entries)
        XCTAssertEqual(output, "山田太郎さん、micuを使ってね。")
    }

    func testLoadEntriesCacheInvalidatesAfterSaveAndAppend() throws {
        let fileURL = tempDir.appendingPathComponent("cache-dict.txt")
        let store = DictionaryStore(fileURL: fileURL)

        try store.saveRawText("Alpha\n")
        XCTAssertEqual(try store.loadEntries().map(\.term), ["Alpha"])

        // 2回目はキャッシュヒットでも同じ結果を返す
        XCTAssertEqual(try store.loadEntries().map(\.term), ["Alpha"])

        // appendTerm 後に即反映
        XCTAssertTrue(try store.appendTerm("Beta"))
        XCTAssertEqual(try store.loadEntries().map(\.term), ["Alpha", "Beta"])
    }

    func testParseAllowsMultipleAliasesAndPlainTermForSameTarget() {
        let input = """
        micu
        みく => micu
        ミク => micu
        みく => micu
        micu
        """
        let entries = DictionaryStore.parse(text: input)
        XCTAssertEqual(entries, [
            DictionaryEntry(term: "micu", alias: nil),
            DictionaryEntry(term: "micu", alias: "みく"),
            DictionaryEntry(term: "micu", alias: "ミク")
        ])
        XCTAssertEqual(DictionaryStore.uniqueTerms(from: entries), ["micu"])
    }

    func testApplyLocalReplacementsDoesNotChainReplace() {
        let entries = [
            DictionaryEntry(term: "xyz", alias: "abc"),
            DictionaryEntry(term: "123", alias: "xy")
        ]
        let output = DictionaryStore.applyLocalReplacements(to: "abc and xy", entries: entries)
        XCTAssertEqual(output, "xyz and 123")
    }

    func testAppendTermRejectsMultilineAndAllowsMultipleAliasesForSameTerm() throws {
        let fileURL = tempDir.appendingPathComponent("append-rules.txt")
        let store = DictionaryStore(fileURL: fileURL)

        XCTAssertFalse(try store.appendTerm("Alpha\nBeta"))
        XCTAssertTrue(try store.appendTerm("micu"))
        XCTAssertTrue(try store.appendTerm("みく => micu"))
        XCTAssertTrue(try store.appendTerm("ミク => micu"))
        XCTAssertFalse(try store.appendTerm("みく => micu"))

        let entries = try store.loadEntries()
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(DictionaryStore.uniqueTerms(from: entries), ["micu"])
    }
}
