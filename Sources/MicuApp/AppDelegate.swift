// SPDX-License-Identifier: MIT

import AppKit
import Carbon.HIToolbox
import SwiftUI
import MicuCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var settings: AppSettings = AppSettings.load()
    private let dictionaryStore = DictionaryStore()
    private let usageStore = UsageStore()
    private let geminiClient = GeminiClient()
    private let audioRecorder = AudioRecorder()
    private let hudController = FloatingHUDController()
    private var hotkeyMonitor: GlobalHotkeyMonitor!
    private var settingsWindow: NSWindow?
    private var settingsModel: SettingsModel?

    private var history: [HistoryItem] = []
    private var isProcessing = false
    private var activeDictationMode: DictationMode = .normal
    private var activeTargetAppPID: pid_t?
    private var failedAudioData: Data?
    private var failedDictationMode: DictationMode = .normal
    private var cachedTodaySummary: UsageBucketSummary = .empty

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        AudioRecorder.cleanupOrphanedFiles()
        try? dictionaryStore.ensureDefaultFileExists()

        setupMainMenu()
        setupStatusBar()
        setupAudioRecorder()
        setupHotkeyMonitor()
        hudController.prewarm()
        refreshTodaySummaryInBackground()

        // 初回起動時（API キー未設定）は起動完了後に設定画面を表示して案内する
        if KeychainStore.load() == nil {
            DispatchQueue.main.async { [weak self] in
                self?.openSettingsWindow()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeyMonitor?.stop()
        audioRecorder.cancel()
        activeDictationMode = .normal
        activeTargetAppPID = nil
        failedAudioData = nil
        failedDictationMode = .normal
    }

    // MARK: - Setup

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        appMenuItem.title = "micu"
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "ウィンドウを閉じる",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "micu を終了",
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quitItem.target = self
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        editMenuItem.title = "編集"
        let editMenu = NSMenu(title: "編集")
        editMenu.addItem(withTitle: "取り消す", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "やり直す", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "カット", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "コピー", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon(for: .idle)

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func setupAudioRecorder() {
        audioRecorder.onMeterUpdate = { [weak self] elapsed, level in
            guard let self else { return }
            if IsSecureEventInputEnabled() {
                self.hotkeyMonitor.forceReset()
                self.audioRecorder.cancel()
                self.activeDictationMode = .normal
                self.activeTargetAppPID = nil
                self.updateStatusIcon(for: .idle)
                self.hudController.update(phase: .error("パスワード入力画面などが開かれたため録音を中止しました"))
                return
            }
            self.hudController.update(phase: .recording(elapsed: elapsed, level: level, mode: self.activeDictationMode))
        }
        audioRecorder.onUnexpectedStop = { [weak self] reason in
            guard let self else { return }
            self.hotkeyMonitor.forceReset()
            self.activeDictationMode = .normal
            self.activeTargetAppPID = nil
            self.updateStatusIcon(for: .idle)
            self.hudController.update(phase: .error(reason))
        }
        audioRecorder.onMaxDurationReached = { [weak self] in
            guard let self else { return }
            self.hotkeyMonitor.forceReset()
            let mode = self.activeDictationMode
            self.activeDictationMode = .normal
            self.finishDictation(mode: mode)
        }
    }

    private func setupHotkeyMonitor() {
        hotkeyMonitor = GlobalHotkeyMonitor(
            triggerKey: settings.triggerKey,
            minRecordingSeconds: settings.minRecordingSeconds
        )
        hotkeyMonitor.onAction = { [weak self] action in
            self?.handleHotkeyAction(action)
        }
        hotkeyMonitor.start()
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let guideTitle = "操作: \(settings.triggerKey.shortName) キーを押しながら話す"
        let guideItem = NSMenuItem(title: guideTitle, action: nil, keyEquivalent: "")
        guideItem.isEnabled = false
        menu.addItem(guideItem)

        let englishGuideTitle = "英語モード: Shift + \(settings.triggerKey.shortName) を押しながら話す"
        let englishGuideItem = NSMenuItem(title: englishGuideTitle, action: nil, keyEquivalent: "")
        englishGuideItem.isEnabled = false
        menu.addItem(englishGuideItem)

        let todaySummary = cachedTodaySummary
        let formattedToday = Self.tokenFormatter.string(from: NSNumber(value: todaySummary.totalTokens)) ?? "\(todaySummary.totalTokens)"
        let usageItem = NSMenuItem(
            title: "今日のトークン: \(formattedToday) トークン（\(todaySummary.requestCount)回）",
            action: #selector(openUsageTabAction),
            keyEquivalent: ""
        )
        usageItem.target = self
        menu.addItem(usageItem)

        if KeychainStore.load() == nil {
            let warnItem = NSMenuItem(title: "⚠ API キーが未設定です（設定から登録）", action: #selector(openSettingsAction), keyEquivalent: "")
            warnItem.target = self
            menu.addItem(warnItem)
        }

        if failedAudioData != nil && !isProcessing {
            let retryTitle = failedDictationMode == .english
                ? "↻ 前回の失敗した音声を再送信（英語モード）"
                : "↻ 前回の失敗した音声を再送信"
            let retryItem = NSMenuItem(
                title: retryTitle,
                action: #selector(retryFailedAudioAction),
                keyEquivalent: ""
            )
            retryItem.target = self
            menu.addItem(retryItem)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "設定を開く...", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let dictItem = NSMenuItem(title: "自分の辞書を開く", action: #selector(openDictionaryAction), keyEquivalent: "")
        dictItem.target = self
        menu.addItem(dictItem)

        menu.addItem(.separator())

        let recentHeader = NSMenuItem(title: "最近の文字起こし（クリックでコピー）", action: nil, keyEquivalent: "")
        recentHeader.isEnabled = false
        menu.addItem(recentHeader)

        if history.isEmpty {
            let emptyItem = NSMenuItem(title: "  まだ履歴はありません", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for (index, item) in history.prefix(5).enumerated() {
                let preview = makePreview(item.finalText)
                let menuItem = NSMenuItem(
                    title: "  \(preview)",
                    action: #selector(copyHistoryItem(_:)),
                    keyEquivalent: ""
                )
                menuItem.target = self
                menuItem.tag = index
                menu.addItem(menuItem)
            }
        }

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "micu を終了", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Hotkey Handling

    private func handleHotkeyAction(_ action: HotkeyAction) {
        switch action {
        case .none:
            break
        case .startRecording(let mode):
            beginDictation(mode: mode)
        case .switchMode(let mode):
            activeDictationMode = mode
            if !isProcessing {
                hudController.updateRecordingMode(mode)
            }
        case .cancelRecording(let reason):
            activeDictationMode = .normal
            activeTargetAppPID = nil
            audioRecorder.cancel()
            updateStatusIcon(for: .idle)
            switch reason {
            case .chordedShortcut:
                hudController.update(phase: .idle)
            case .tooShort:
                hudController.update(phase: .idle)
            case .userCancelled:
                hudController.update(phase: .error("録音を中止しました"))
            }
        case .finishRecording(let mode):
            activeDictationMode = .normal
            finishDictation(mode: mode)
        }
    }

    private func beginDictation(mode: DictationMode) {
        if IsSecureEventInputEnabled() {
            activeDictationMode = .normal
            activeTargetAppPID = nil
            hotkeyMonitor.forceReset()
            hudController.update(phase: .error("パスワード入力欄では音声入力を利用できません"))
            return
        }

        if settingsWindow?.isVisible == true && settingsWindow?.isKeyWindow == true {
            activeDictationMode = .normal
            activeTargetAppPID = nil
            hotkeyMonitor.forceReset()
            return
        }

        guard !isProcessing else {
            activeDictationMode = .normal
            activeTargetAppPID = nil
            hotkeyMonitor.forceReset()
            hudController.update(phase: .error("前の入力を処理中です。少しお待ちください。"))
            return
        }

        guard KeychainStore.load() != nil else {
            activeDictationMode = .normal
            activeTargetAppPID = nil
            hotkeyMonitor.forceReset()
            hudController.update(phase: .error("先に設定画面から API キーを登録してください"))
            openSettingsWindow()
            return
        }

        let authStatus = AudioRecorder.authorizationStatus()
        if authStatus == .notDetermined {
            activeDictationMode = .normal
            activeTargetAppPID = nil
            hotkeyMonitor.forceReset()
            Task { @MainActor [weak self] in
                let granted = await AudioRecorder.requestPermission()
                self?.settingsModel?.refreshPermissions()
                if granted {
                    self?.hudController.update(phase: .done("マイクを許可しました。もう一度長押しで話せます"))
                } else {
                    self?.hudController.update(phase: .error("マイクの許可が必要です"))
                    self?.openSettingsWindow()
                }
            }
            return
        }

        if authStatus != .authorized {
            activeDictationMode = .normal
            activeTargetAppPID = nil
            hotkeyMonitor.forceReset()
            hudController.update(phase: .error("マイクの使用が許可されていません"))
            openSettingsWindow()
            return
        }

        activeDictationMode = mode
        activeTargetAppPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        hudController.update(phase: .recording(elapsed: 0, level: 0, mode: mode))
        do {
            try audioRecorder.startRecording()
            updateStatusIcon(for: .recording(elapsed: 0, level: 0, mode: mode))
        } catch {
            activeDictationMode = .normal
            activeTargetAppPID = nil
            hotkeyMonitor.forceReset()
            updateStatusIcon(for: .idle)
            hudController.update(phase: .error(error.localizedDescription))
        }
    }

    private func finishDictation(mode: DictationMode) {
        let targetPID = activeTargetAppPID
        activeTargetAppPID = nil
        guard !isProcessing else { return }

        guard let apiKey = KeychainStore.load() else {
            audioRecorder.cancel()
            updateStatusIcon(for: .idle)
            hudController.update(phase: .error("API キーが未設定です"))
            return
        }

        let audioData: Data
        do {
            audioData = try audioRecorder.stopAndReadData()
        } catch AudioRecorderError.silentAudio {
            updateStatusIcon(for: .idle)
            hudController.update(phase: .idle)
            return
        } catch {
            updateStatusIcon(for: .idle)
            hudController.update(phase: .error(error.localizedDescription))
            return
        }

        processAudioData(audioData, apiKey: apiKey, mode: mode, targetAppPID: targetPID)
    }

    private func processAudioData(_ audioData: Data, apiKey: String, mode: DictationMode, targetAppPID: pid_t?) {
        isProcessing = true
        failedAudioData = nil
        failedDictationMode = .normal
        let currentSettings = settings
        updateStatusIcon(for: .transcribing(mode: mode))
        hudController.update(phase: .transcribing(mode: mode))

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isProcessing = false
                self.updateStatusIcon(for: .idle)
            }

            var completedTranscribeUsage: TokenUsage?

            do {
                let entries = (try? self.dictionaryStore.loadEntries()) ?? []
                let customVocab = DictionaryStore.uniqueTerms(from: entries)
                let transcribeLanguageCodes = (mode == .english && currentSettings.languagePreset == .japanese)
                    ? LanguagePreset.japaneseAndEnglish.languageCodes
                    : currentSettings.languagePreset.languageCodes

                let transcribeResult = try await self.geminiClient.transcribeWithUsage(
                    audioData: audioData,
                    mimeType: "audio/m4a",
                    languageCodes: transcribeLanguageCodes,
                    customVocabulary: customVocab,
                    apiKey: apiKey
                )
                completedTranscribeUsage = transcribeResult.usage

                let trimmedRaw = transcribeResult.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedRaw.isEmpty else {
                    self.failedAudioData = nil
                    self.failedDictationMode = .normal
                    let silentRecord = UsageRecord(
                        transcribeModel: GeminiClient.transcribeModel,
                        transcribeUsage: transcribeResult.usage
                    )
                    self.recordUsageInBackground(silentRecord)
                    self.hudController.update(phase: .error("音声が聞き取れませんでした"))
                    return
                }

                // 1段階目テキストに対して自分の辞書の置換ルール（誤変換 => 正しい表記）を即座に適用
                var finalText = DictionaryStore.applyLocalReplacements(to: trimmedRaw, entries: entries)
                var recordedPolishModel: String?
                var recordedPolishUsage: TokenUsage?

                let resolvedPolishModel = currentSettings.polishModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? AppSettings.defaultPolishModel
                    : currentSettings.polishModel.trimmingCharacters(in: .whitespacesAndNewlines)

                if mode == .english {
                    self.updateStatusIcon(for: .polishing(mode: .english))
                    self.hudController.update(phase: .polishing(mode: .english))
                    let englishResult = try await self.geminiClient.polishWithUsage(
                        text: finalText,
                        entries: entries,
                        model: resolvedPolishModel,
                        apiKey: apiKey,
                        mode: .english
                    )
                    recordedPolishModel = resolvedPolishModel
                    recordedPolishUsage = englishResult.usage
                    finalText = DictionaryStore.applyLocalReplacements(to: englishResult.text, entries: entries)
                } else if currentSettings.enablePolish {
                    self.updateStatusIcon(for: .polishing(mode: .normal))
                    self.hudController.update(phase: .polishing(mode: .normal))
                    if let polishResult = try? await self.geminiClient.polishWithUsage(
                        text: finalText,
                        entries: entries,
                        model: resolvedPolishModel,
                        apiKey: apiKey,
                        mode: .normal
                    ) {
                        recordedPolishModel = resolvedPolishModel
                        recordedPolishUsage = polishResult.usage
                        if !polishResult.text.isEmpty {
                            finalText = DictionaryStore.applyLocalReplacements(to: polishResult.text, entries: entries)
                        }
                    }
                }

                self.failedAudioData = nil
                self.failedDictationMode = .normal

                let pasteResult = await PasteController.paste(
                    text: finalText,
                    restoreClipboard: currentSettings.restoreClipboard,
                    expectedFrontmostPID: targetAppPID
                )

                self.appendHistory(rawText: trimmedRaw, finalText: finalText)

                switch pasteResult {
                case .pasted:
                    self.hudController.update(phase: .done(mode == .english ? "英文を入力しました" : "入力しました"))
                case .copiedOnlyNoPermission:
                    self.hudController.update(phase: .error("クリップボードにコピーしました（自動入力には「デバイスの制御とデータへのアクセス」許可が必要です）"))
                case .copiedOnlySendFailed:
                    self.hudController.update(phase: .error("クリップボードにコピーしました（自動貼り付けに失敗したため Cmd+V で貼り付けてください）"))
                case .skippedSecureInput:
                    self.hudController.update(phase: .error("パスワード入力欄に切り替わったため入力を中止しました（メニューの履歴からコピーできます）"))
                case .skippedFocusChanged(let copiedToClipboard):
                    if copiedToClipboard {
                        self.hudController.update(phase: .error("別のアプリに切り替わったためクリップボードへコピーしました（Cmd+V で貼り付けできます）"))
                    } else {
                        self.hudController.update(phase: .error("別のアプリに切り替わったため入力を保留しました（メニューの履歴からコピーできます）"))
                    }
                }

                let record = UsageRecord(
                    transcribeModel: GeminiClient.transcribeModel,
                    transcribeUsage: transcribeResult.usage,
                    polishModel: recordedPolishModel,
                    polishUsage: recordedPolishUsage
                )
                self.recordUsageInBackground(record)
            } catch {
                if let transcribeUsage = completedTranscribeUsage {
                    let partialRecord = UsageRecord(
                        transcribeModel: GeminiClient.transcribeModel,
                        transcribeUsage: transcribeUsage
                    )
                    self.recordUsageInBackground(partialRecord)
                }
                self.failedAudioData = audioData
                self.failedDictationMode = mode
                self.hudController.update(phase: .error("\(error.localizedDescription)（メニューから再送信できます）"))
            }
        }
    }

    // MARK: - Helpers & Actions

    private func refreshTodaySummaryInBackground() {
        let store = usageStore
        Task {
            let today = await Task.detached(priority: .utility) {
                store.summary().today
            }.value
            self.cachedTodaySummary = today
        }
    }

    private func recordUsageInBackground(_ record: UsageRecord) {
        let store = usageStore
        Task {
            let today = await Task.detached(priority: .utility) { () -> UsageBucketSummary in
                try? store.record(record)
                return store.summary().today
            }.value
            self.cachedTodaySummary = today
            if settingsWindow?.isVisible == true {
                settingsModel?.reloadUsage()
            }
        }
    }

    private func appendHistory(rawText: String, finalText: String) {
        let item = HistoryItem(rawText: rawText, finalText: finalText)
        history.insert(item, at: 0)
        if history.count > 10 {
            history = Array(history.prefix(10))
        }
    }

    private func makePreview(_ text: String) -> String {
        let oneLine = text.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if oneLine.count <= 28 {
            return oneLine
        }
        return String(oneLine.prefix(28)) + "…"
    }

    private func updateStatusIcon(for phase: AppPhase) {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        switch phase {
        case .recording:
            symbolName = "waveform.circle.fill"
        case .transcribing, .polishing:
            symbolName = "sparkles"
        default:
            symbolName = "mic"
        }
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "micu") {
            image.isTemplate = true
            button.image = image
        }
    }

    private static let tokenFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f
    }()

    @objc private func retryFailedAudioAction() {
        guard !isProcessing, let audioData = failedAudioData else { return }
        guard let apiKey = KeychainStore.load() else {
            hudController.update(phase: .error("API キーが未設定です"))
            openSettingsWindow()
            return
        }
        let targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        processAudioData(audioData, apiKey: apiKey, mode: failedDictationMode, targetAppPID: targetPID)
    }

    @objc private func openSettingsAction() {
        openSettingsWindow(initialTab: .general)
    }

    @objc private func openUsageTabAction() {
        openSettingsWindow(initialTab: .usage)
    }

    @objc private func openDictionaryAction() {
        try? dictionaryStore.ensureDefaultFileExists()
        NSWorkspace.shared.open(dictionaryStore.fileURL)
    }

    @objc private func copyHistoryItem(_ sender: NSMenuItem) {
        let index = sender.tag
        guard history.indices.contains(index) else { return }
        let text = history[index].finalText
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        hudController.update(phase: .done("履歴をコピーしました"))
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    private func activateSettingsWindow(_ window: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak window] in
            guard let window, window.isVisible else { return }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func openSettingsWindow(initialTab: SettingsTab = .general) {
        if let existing = settingsWindow {
            settingsModel?.selectedTab = initialTab
            settingsModel?.refreshPermissions()
            settingsModel?.reloadDictionary()
            settingsModel?.reloadUsage()
            activateSettingsWindow(existing)
            return
        }

        let model = SettingsModel(
            settings: settings,
            dictionaryStore: dictionaryStore,
            usageStore: usageStore,
            geminiClient: geminiClient,
            initialTab: initialTab,
            onSettingsChanged: { [weak self] updated in
                guard let self else { return }
                self.settings = updated
                self.hotkeyMonitor.update(
                    triggerKey: updated.triggerKey,
                    minRecordingSeconds: updated.minRecordingSeconds
                )
            },
            onUsageReset: { [weak self] in
                self?.cachedTodaySummary = .empty
            }
        )
        self.settingsModel = model

        let hosting = NSHostingController(rootView: SettingsView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "micu 設定"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        self.settingsWindow = window
        activateSettingsWindow(window)
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) == settingsWindow {
            settingsModel?.handleWindowDidClose()
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
