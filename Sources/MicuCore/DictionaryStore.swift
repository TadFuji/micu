// SPDX-License-Identifier: MIT

import Foundation

/// A custom vocabulary or replacement entry parsed from the user dictionary file.
///
/// Conforms to `Sendable` as an immutable value type.
public struct DictionaryEntry: Equatable, Sendable {
    /// Preferred canonical spelling or target replacement text.
    public let term: String
    /// Optional misrecognition alias to replace with ``term`` (from `alias => term` rules).
    public let alias: String?

    /// Creates a dictionary entry.
    ///
    /// - Parameters:
    ///   - term: Canonical target term.
    ///   - alias: Optional alias/misrecognition string mapped to `term`. Defaults to `nil`.
    public init(term: String, alias: String? = nil) {
        self.term = term
        self.alias = alias
    }
}

/// Thread-safe file store and parser for the user's custom dictionary (`dictionary.txt`).
///
/// Marked `@unchecked Sendable`; all file I/O, legacy migration, and in-memory cache updates are
/// serialized internally via an `NSRecursiveLock`.
public final class DictionaryStore: @unchecked Sendable {
    /// Maximum number of dictionary entries loaded or appended (`1000`).
    public static let maxTerms = 1000

    /// Default dictionary file location under the user's Application Support `micu` directory.
    public static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("micu", isDirectory: true)
            .appendingPathComponent("dictionary.txt", isDirectory: false)
    }

    /// Legacy `TypelessMini` dictionary file location checked for one-time migration.
    public static var legacyFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("TypelessMini", isDirectory: true)
            .appendingPathComponent("dictionary.txt", isDirectory: false)
    }

    /// Initial commented template written when creating a new dictionary file.
    public static let defaultTemplate = """
    # micu 自分の辞書ファイル（最大 1,000 語）
    # ------------------------------------------------------------
    # 1行につき1つの単語・固有名詞を書くと、音声認識と文章整形で優先されます。
    # 「#」で始まる行と空行は無視されます。
    #
    # 【書き方の例】
    # micu
    # 山田太郎
    # SwiftUI
    #
    # よく起きる誤変換を直したい場合は「誤変換 => 正しい表記」と書けます:
    # みく => micu
    # じぇみに => Gemini

    """

    /// Filesystem URL of the dictionary file managed by this store.
    public let fileURL: URL
    private let fileManager: FileManager
    private let lock = NSRecursiveLock()
    private var cacheGeneration: UInt64 = 0
    private var cachedGeneration: UInt64?
    private var cachedModDate: Date?
    private var cachedSize: NSNumber?
    private var cachedEntries: [DictionaryEntry]?

    /// Creates a dictionary store bound to a file URL.
    ///
    /// - Parameters:
    ///   - fileURL: Destination dictionary file URL. Defaults to ``defaultFileURL``.
    ///   - fileManager: File manager used for directory creation and file queries. Defaults to `.default`.
    public init(fileURL: URL = DictionaryStore.defaultFileURL, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
    }

    /// Extracts unique target terms from parsed dictionary entries while preserving first-seen order.
    ///
    /// - Parameter entries: Parsed ``DictionaryEntry`` array.
    /// - Returns: Deduplicated list of `term` strings suitable for transcription `custom_vocabulary`.
    public static func uniqueTerms(from entries: [DictionaryEntry]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in entries {
            if seen.insert(entry.term).inserted {
                result.append(entry.term)
            }
        }
        return result
    }

    /// Applies deterministic single-pass `alias => term` replacements to transcribed text.
    ///
    /// Longer aliases matching at the same index take precedence over shorter ones, and replaced
    /// segments are not re-scanned to prevent chained replacements.
    ///
    /// - Parameters:
    ///   - text: Input text to normalize.
    ///   - entries: Dictionary entries containing optional alias mappings.
    /// - Returns: Text with matching aliases replaced by their target `term`.
    public static func applyLocalReplacements(to text: String, entries: [DictionaryEntry]) -> String {
        var buckets: [Character: [(alias: String, term: String)]] = [:]
        for entry in entries {
            guard let alias = entry.alias, !alias.isEmpty, let first = alias.first else { continue }
            buckets[first, default: []].append((alias, entry.term))
        }

        guard !buckets.isEmpty else { return text }
        for key in buckets.keys {
            buckets[key]?.sort { $0.alias.count > $1.alias.count }
        }

        var output = ""
        output.reserveCapacity(text.count)
        var index = text.startIndex

        while index < text.endIndex {
            let ch = text[index]
            var matched: (alias: String, term: String)?
            if let candidates = buckets[ch] {
                for candidate in candidates {
                    if text[index...].hasPrefix(candidate.alias) {
                        matched = candidate
                        break
                    }
                }
            }

            if let matched {
                output.append(matched.term)
                index = text.index(index, offsetBy: matched.alias.count)
            } else {
                output.append(ch)
                index = text.index(after: index)
            }
        }

        return output
    }

    /// Parses raw dictionary text into deduplicated entries, capped at ``maxTerms``.
    ///
    /// Blank lines and `#` comments are ignored. Lines containing `=>` are parsed as `alias => term`.
    ///
    /// - Parameter text: Raw UTF-8 dictionary file contents.
    /// - Returns: Ordered list of parsed ``DictionaryEntry`` values up to ``maxTerms``.
    public static func parse(text: String) -> [DictionaryEntry] {
        var entries: [DictionaryEntry] = []
        var seenPlainTerms = Set<String>()
        var seenAliases = Set<String>()

        let lines = text.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") {
                continue
            }

            let entry: DictionaryEntry
            if let separatorRange = line.range(of: "=>") {
                let left = String(line[..<separatorRange.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(line[separatorRange.upperBound...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if right.isEmpty {
                    continue
                }
                entry = DictionaryEntry(term: right, alias: left.isEmpty ? nil : left)
            } else {
                entry = DictionaryEntry(term: line, alias: nil)
            }

            if let alias = entry.alias {
                if !seenAliases.insert(alias).inserted {
                    continue
                }
            } else {
                if !seenPlainTerms.insert(entry.term).inserted {
                    continue
                }
            }

            entries.append(entry)

            if entries.count >= maxTerms {
                break
            }
        }

        return entries
    }

    /// Ensures the dictionary file and its parent directory exist, migrating a legacy file if applicable.
    ///
    /// - Throws: File system errors if directory creation, copying, or template writing fails.
    public func ensureDefaultFileExists() throws {
        try lock.withLock {
            try ensureDefaultFileExistsLocked()
        }
    }

    /// Reads the raw text contents of the dictionary file, creating the default file if missing.
    ///
    /// - Returns: Full UTF-8 text of the dictionary file.
    /// - Throws: File system or UTF-8 decoding errors if the file cannot be created or read.
    public func readRawText() throws -> String {
        try lock.withLock {
            try ensureDefaultFileExistsLocked()
            return try String(contentsOf: fileURL, encoding: .utf8)
        }
    }

    /// Atomically writes raw dictionary text to disk and invalidates the parsed entry cache.
    ///
    /// - Parameter text: Full UTF-8 dictionary text to persist.
    /// - Throws: File system errors if directory creation or atomic write fails.
    public func saveRawText(_ text: String) throws {
        try lock.withLock {
            try saveRawTextLocked(text)
        }
    }

    /// Loads and caches parsed dictionary entries, re-parsing only when the file changes.
    ///
    /// - Returns: Parsed ``DictionaryEntry`` array from disk or the in-memory cache.
    /// - Throws: File system or UTF-8 decoding errors if the dictionary file cannot be accessed.
    public func loadEntries() throws -> [DictionaryEntry] {
        try lock.withLock {
            try ensureDefaultFileExistsLocked()
            let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path)
            let modDate = attrs?[.modificationDate] as? Date
            let size = attrs?[.size] as? NSNumber

            if let cachedEntries,
               cachedGeneration == cacheGeneration,
               cachedModDate == modDate,
               cachedSize == size {
                return cachedEntries
            }

            let raw = try String(contentsOf: fileURL, encoding: .utf8)
            let parsed = Self.parse(text: raw)

            cachedGeneration = cacheGeneration
            cachedModDate = modDate
            cachedSize = size
            cachedEntries = parsed
            return parsed
        }
    }

    /// Appends a single term or `alias => term` rule to the dictionary file if valid and non-duplicate.
    ///
    /// Rejects empty strings, `#` comments, multiline input, duplicate rules, and additions beyond ``maxTerms``.
    ///
    /// - Parameter rawInput: Single-line dictionary entry text.
    /// - Returns: `true` if the entry was appended and saved; `false` if rejected or duplicate.
    /// - Throws: File system errors if reading or writing the dictionary file fails.
    @discardableResult
    public func appendTerm(_ rawInput: String) throws -> Bool {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("#"),
              trimmed.rangeOfCharacter(from: .newlines) == nil else {
            return false
        }

        let newParsed = Self.parse(text: trimmed)
        guard let newEntry = newParsed.first else {
            return false
        }

        return try lock.withLock {
            try ensureDefaultFileExistsLocked()
            let currentRaw = try String(contentsOf: fileURL, encoding: .utf8)
            let currentEntries = Self.parse(text: currentRaw)
            if currentEntries.count >= Self.maxTerms {
                return false
            }

            if let newAlias = newEntry.alias {
                if currentEntries.contains(where: { $0.alias == newAlias }) {
                    return false
                }
            } else {
                if currentEntries.contains(where: { $0.alias == nil && $0.term == newEntry.term }) {
                    return false
                }
            }

            var updated = currentRaw
            if !updated.isEmpty && !updated.hasSuffix("\n") {
                updated.append("\n")
            }
            updated.append(trimmed)
            updated.append("\n")
            try saveRawTextLocked(updated)
            return true
        }
    }

    private func ensureDefaultFileExistsLocked() throws {
        let dir = fileURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: dir.path) {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        if !fileManager.fileExists(atPath: fileURL.path) {
            if fileURL == Self.defaultFileURL, fileManager.fileExists(atPath: Self.legacyFileURL.path) {
                do {
                    try fileManager.copyItem(at: Self.legacyFileURL, to: fileURL)
                } catch CocoaError.fileWriteFileExists {
                    // 別プロセスが先に作成した場合はそのまま利用
                }
            } else {
                try Self.defaultTemplate.write(to: fileURL, atomically: true, encoding: .utf8)
            }
        }
    }

    private func saveRawTextLocked(_ text: String) throws {
        let dir = fileURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: dir.path) {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try text.write(to: fileURL, atomically: true, encoding: .utf8)
        cacheGeneration &+= 1
        cachedGeneration = nil
        cachedModDate = nil
        cachedSize = nil
        cachedEntries = nil
    }
}
