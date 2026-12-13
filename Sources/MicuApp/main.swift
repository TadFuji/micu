// SPDX-License-Identifier: MIT

import AppKit
import Foundation
import MicuCore

if CommandLine.arguments.contains("--self-check") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("micu-selfcheck-\(UUID().uuidString)", isDirectory: true)
    let cleanupTempDir = {
        try? FileManager.default.removeItem(at: tempDir)
    }

    do {
        let store = DictionaryStore(fileURL: tempDir.appendingPathComponent("dictionary.txt"))
        try store.ensureDefaultFileExists()
        _ = try store.loadEntries()

        let settings = AppSettings.load()
        let client = GeminiClient()
        let sampleReq = try client.buildTranscribeRequest(
            audioData: Data([0x01, 0x02]),
            mimeType: "audio/wav",
            languageCodes: settings.languagePreset.languageCodes,
            customVocabulary: ["micu"],
            apiKey: "dummy-check"
        )
        guard sampleReq.url?.absoluteString.contains("/interactions") == true else {
            fputs("self-check failed: unexpected endpoint\n", stderr)
            cleanupTempDir()
            Foundation.exit(1)
        }
        print("micu self-check OK")
        cleanupTempDir()
        Foundation.exit(0)
    } catch {
        fputs("self-check failed: \(error)\n", stderr)
        cleanupTempDir()
        Foundation.exit(1)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
