// SPDX-License-Identifier: MIT

import AppKit
import AVFoundation
import SwiftUI
import MicuCore

enum SettingsTab: Hashable {
    case general
    case dictionary
    case usage
    case permissions
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var selectedTab: SettingsTab
    @Published var settings: AppSettings
    @Published var apiKeyInput: String
    @Published var revealAPIKey: Bool = false
    @Published var apiKeyStatusMessage: String = ""
    @Published var apiKeyStatusIsError: Bool = false
    @Published var isTestingConnection: Bool = false

    @Published var dictionaryRawText: String = ""
    @Published var quickTermInput: String = ""
    @Published var dictionaryEntryCount: Int = 0
    @Published var dictionaryStatusMessage: String = ""

    @Published var usageSummary: UsageDashboardSummary = .empty
    @Published var usageStatusMessage: String = ""

    @Published var micAuthorized: Bool = false
    @Published var accessibilityAuthorized: Bool = false
    @Published var keychainLoadFailed: Bool = false

    private let dictionaryStore: DictionaryStore
    private let usageStore: UsageStore
    private let geminiClient: GeminiClient
    private let onSettingsChanged: (AppSettings) -> Void
    private let onUsageReset: (() -> Void)?

    init(
        settings: AppSettings,
        dictionaryStore: DictionaryStore,
        usageStore: UsageStore,
        geminiClient: GeminiClient,
        initialTab: SettingsTab = .general,
        onSettingsChanged: @escaping (AppSettings) -> Void,
        onUsageReset: (() -> Void)? = nil
    ) {
        self.selectedTab = initialTab
        self.settings = settings
        self.apiKeyInput = KeychainStore.load() ?? ""
        self.keychainLoadFailed = KeychainStore.lastLoadFailed
        self.dictionaryStore = dictionaryStore
        self.usageStore = usageStore
        self.geminiClient = geminiClient
        self.onSettingsChanged = onSettingsChanged
        self.onUsageReset = onUsageReset

        reloadDictionary()
        reloadUsage()
        refreshPermissions()
    }

    func applySettingsChange() {
        settings.save()
        onSettingsChanged(settings)
    }

    func pasteAPIKeyFromClipboard() {
        let pasteboard = NSPasteboard.general
        let candidate = pasteboard.string(forType: .string)
            ?? (pasteboard.readObjects(forClasses: [NSString.self])?.first as? String)
        guard let raw = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            apiKeyStatusIsError = true
            apiKeyStatusMessage = "クリップボードにテキストが見つかりませんでした。キーをコピーしてから押してください。"
            return
        }
        apiKeyInput = raw
        apiKeyStatusIsError = false
        apiKeyStatusMessage = "クリップボードから貼り付けました。「保存」または「接続テスト」を押してください。"
    }

    func saveAPIKey() {
        guard !isTestingConnection else { return }
        let trimmed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try KeychainStore.save(apiKey: trimmed)
            keychainLoadFailed = false
            apiKeyInput = trimmed
            apiKeyStatusIsError = false
            apiKeyStatusMessage = trimmed.isEmpty
                ? "保存されていた API キーを削除しました。"
                : "API キーを Mac のキーチェーンに安全に保存しました。"
        } catch {
            apiKeyStatusIsError = true
            apiKeyStatusMessage = error.localizedDescription
        }
    }

    func testAPIKeyConnection() {
        guard !isTestingConnection else { return }
        let candidate = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else {
            apiKeyStatusIsError = true
            apiKeyStatusMessage = "先に Gemini API キーを入力してください。"
            return
        }

        isTestingConnection = true
        apiKeyStatusIsError = false
        apiKeyStatusMessage = "Google AI Studio に接続して確認しています..."

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isTestingConnection = false }
            do {
                try await self.geminiClient.verifyAPIKey(candidate)
                let current = self.apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                guard current == candidate else {
                    self.apiKeyStatusIsError = false
                    self.apiKeyStatusMessage = "接続には成功しましたが、入力値が変更されたため保存をスキップしました。"
                    return
                }
                try KeychainStore.save(apiKey: candidate)
                self.keychainLoadFailed = false
                self.apiKeyInput = candidate
                self.apiKeyStatusIsError = false
                self.apiKeyStatusMessage = "接続に成功し、API キーを保存しました！Gemini Transcribe 1 を利用できます。"
            } catch {
                self.apiKeyStatusIsError = true
                self.apiKeyStatusMessage = error.localizedDescription
            }
        }
    }

    func handleWindowDidClose() {
        revealAPIKey = false
        apiKeyInput = KeychainStore.load() ?? ""
        keychainLoadFailed = KeychainStore.lastLoadFailed
    }

    func reloadDictionary() {
        do {
            let text = try dictionaryStore.readRawText()
            dictionaryRawText = text
            dictionaryEntryCount = DictionaryStore.parse(text: text).count
        } catch {
            dictionaryStatusMessage = "辞書の読み込みに失敗しました: \(error.localizedDescription)"
        }
    }

    func saveDictionary() {
        do {
            try dictionaryStore.saveRawText(dictionaryRawText)
            let count = DictionaryStore.parse(text: dictionaryRawText).count
            dictionaryEntryCount = count
            dictionaryStatusMessage = "辞書を保存しました（\(count) / \(DictionaryStore.maxTerms) 語）。"
        } catch {
            dictionaryStatusMessage = "辞書の保存に失敗しました: \(error.localizedDescription)"
        }
    }

    func addQuickTerm() {
        let trimmed = quickTermInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            // 下部エディタ上の未保存編集が上書きで消えないよう先に反映する
            try dictionaryStore.saveRawText(dictionaryRawText)
            let added = try dictionaryStore.appendTerm(trimmed)
            reloadDictionary()
            if added {
                quickTermInput = ""
                dictionaryStatusMessage = "「\(trimmed)」を辞書に追加しました。"
            } else {
                dictionaryStatusMessage = "すでに登録済みか、上限（\(DictionaryStore.maxTerms) 語）に達しています。"
            }
        } catch {
            dictionaryStatusMessage = "追加に失敗しました: \(error.localizedDescription)"
        }
    }

    func openDictionaryFile() {
        try? dictionaryStore.ensureDefaultFileExists()
        NSWorkspace.shared.open(dictionaryStore.fileURL)
    }

    func revealDictionaryInFinder() {
        try? dictionaryStore.ensureDefaultFileExists()
        NSWorkspace.shared.activateFileViewerSelecting([dictionaryStore.fileURL])
    }

    var dictionaryFilePath: String {
        dictionaryStore.fileURL.path
    }

    func reloadUsage() {
        usageSummary = usageStore.summary()
    }

    func resetUsage() {
        do {
            try usageStore.reset()
            usageSummary = .empty
            onUsageReset?()
            usageStatusMessage = "使用量の記録をリセットしました。"
        } catch {
            usageStatusMessage = "リセットに失敗しました: \(error.localizedDescription)"
        }
    }

    func refreshPermissions() {
        micAuthorized = AudioRecorder.authorizationStatus() == .authorized
        accessibilityAuthorized = PasteController.isAccessibilityTrusted()
        keychainLoadFailed = KeychainStore.lastLoadFailed
    }

    func requestMicrophonePermission() {
        let status = AudioRecorder.authorizationStatus()
        if status == .notDetermined {
            Task { @MainActor [weak self] in
                _ = await AudioRecorder.requestPermission()
                self?.refreshPermissions()
            }
        } else {
            openPrivacySettings(anchor: "Privacy_Microphone")
        }
    }

    func requestAccessibilityPermission() {
        PasteController.requestAccessibilityPrompt()
        openPrivacySettings(anchor: "Privacy_Accessibility")
    }

    private func openPrivacySettings(anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var showingResetAlert = false

    var body: some View {
        TabView(selection: $model.selectedTab) {
            generalTab
                .tag(SettingsTab.general)
                .tabItem {
                    Label("基本設定", systemImage: "slider.horizontal.3")
                }

            dictionaryTab
                .tag(SettingsTab.dictionary)
                .tabItem {
                    Label("自分の辞書", systemImage: "book.closed")
                }

            usageTab
                .tag(SettingsTab.usage)
                .tabItem {
                    Label("使用量", systemImage: "chart.bar")
                }

            permissionsTab
                .tag(SettingsTab.permissions)
                .tabItem {
                    Label("権限チェック", systemImage: "lock.shield")
                }
        }
        .padding(18)
        .frame(width: 580, height: 550)
        .onAppear {
            model.refreshPermissions()
            model.reloadUsage()
        }
    }

    private var generalTab: some View {
        Form {
            Section("Gemini API キー（Google AI Studio）") {
                HStack(spacing: 8) {
                    Group {
                        if model.revealAPIKey {
                            TextField("", text: $model.apiKeyInput, prompt: Text("Gemini API キーを入力（AQ. や AIza で始まります）"))
                        } else {
                            SecureField("", text: $model.apiKeyInput, prompt: Text("Gemini API キーを入力（AQ. や AIza で始まります）"))
                        }
                    }
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)
                    .disabled(model.isTestingConnection)

                    Button {
                        model.revealAPIKey.toggle()
                    } label: {
                        Image(systemName: model.revealAPIKey ? "eye.slash" : "eye")
                    }
                    .help(model.revealAPIKey ? "API キーを隠す" : "API キーを表示")
                    .disabled(model.isTestingConnection)
                }

                HStack(spacing: 8) {
                    Button("クリップボードから貼り付け") {
                        model.pasteAPIKeyFromClipboard()
                    }
                    .disabled(model.isTestingConnection)
                    Spacer()
                    Button("保存") {
                        model.saveAPIKey()
                    }
                    .disabled(model.isTestingConnection)
                    Button(model.isTestingConnection ? "確認中..." : "接続テスト") {
                        model.testAPIKeyConnection()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isTestingConnection)
                }

                if model.keychainLoadFailed {
                    Text("キーチェーンへのアクセスが許可されていないため既存の API キーを読み込めませんでした（署名更新後などは「接続テスト」または「保存」で再登録してください）。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if !model.apiKeyStatusMessage.isEmpty {
                    Text(model.apiKeyStatusMessage)
                        .font(.caption)
                        .foregroundStyle(model.apiKeyStatusIsError ? .red : .green)
                }

                HStack {
                    Text("日常利用では、学習に使われない「有料枠」のキーを推奨します。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let url = URL(string: "https://aistudio.google.com/apikey") {
                        Link("キーを取得", destination: url)
                            .font(.caption)
                    }
                }
            }

            Section("操作と言語") {
                Picker("録音キー", selection: $model.settings.triggerKey) {
                    ForEach(TriggerKey.allCases) { key in
                        Text(key.displayName).tag(key)
                    }
                }
                .onChange(of: model.settings.triggerKey) { _, _ in
                    model.applySettingsChange()
                }

                Picker("話す言語", selection: $model.settings.languagePreset) {
                    ForEach(LanguagePreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .onChange(of: model.settings.languagePreset) { _, _ in
                    model.applySettingsChange()
                }

                Text("英語モード: Shift + \(model.settings.triggerKey.shortName) を押しながら話すと、整理された英文にして入力します。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("文章の仕上げと貼り付け") {
                Toggle("2段階目のしっかり整形を使う（少し時間がかかります）", isOn: $model.settings.enablePolish)
                    .onChange(of: model.settings.enablePolish) { _, _ in
                        model.applySettingsChange()
                    }

                if model.settings.enablePolish {
                    HStack {
                        Text("仕上げ用モデル")
                        TextField("gemini-3.5-flash-lite", text: $model.settings.polishModel)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                model.applySettingsChange()
                            }
                            .onChange(of: model.settings.polishModel) { _, _ in
                                model.applySettingsChange()
                            }
                    }
                }

                Text("英語モード（Shift + \(model.settings.triggerKey.shortName)）では、上の設定に関わらず仕上げ用モデル（\(model.settings.polishModel.isEmpty ? AppSettings.defaultPolishModel : model.settings.polishModel)）で整理された英文を生成します。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("自動入力のあと、元のクリップボード内容を戻す", isOn: $model.settings.restoreClipboard)
                    .onChange(of: model.settings.restoreClipboard) { _, _ in
                        model.applySettingsChange()
                    }
            }
        }
        .formStyle(.grouped)
    }

    private var dictionaryTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("登録語数: \(model.dictionaryEntryCount) / \(DictionaryStore.maxTerms) 語")
                    .font(.headline)
                Spacer()
                Button("エディタで開く") {
                    model.openDictionaryFile()
                }
                Button("Finder で表示") {
                    model.revealDictionaryInFinder()
                }
            }

            HStack(spacing: 8) {
                TextField("単語を追加（例: micu または 誤変換 => 正しい表記）", text: $model.quickTermInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        model.addQuickTerm()
                    }
                Button("追加") {
                    model.addQuickTerm()
                }
                .disabled(model.quickTermInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            TextEditor(text: $model.dictionaryRawText)
                .font(.system(.body, design: .monospaced))
                .padding(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                )

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("保存先: \(model.dictionaryFilePath)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !model.dictionaryStatusMessage.isEmpty {
                        Text(model.dictionaryStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.blue)
                    }
                }
                Spacer()
                Button("再読込") {
                    model.reloadDictionary()
                }
                Button("変更を保存") {
                    model.saveDictionary()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var usageTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                usageCard(title: "今日", bucket: model.usageSummary.today)
                usageCard(title: "今月", bucket: model.usageSummary.thisMonth)
                usageCard(title: "累計", bucket: model.usageSummary.allTime)
            }

            GroupBox("累計の内訳") {
                VStack(alignment: .leading, spacing: 6) {
                    let all = model.usageSummary.allTime
                    HStack {
                        Text("文字起こし（gemini-transcribe-1）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("入力 \(formatNumber(all.transcribeUsage.inputTokens)) / 出力 \(formatNumber(all.transcribeUsage.outputTokens + all.transcribeUsage.thoughtTokens)) トークン")
                            .font(.caption.monospacedDigit())
                    }
                    HStack {
                        Text("文章仕上げ・英文整理（\(model.settings.polishModel) など）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("入力 \(formatNumber(all.polishUsage.inputTokens)) / 出力 \(formatNumber(all.polishUsage.outputTokens + all.polishUsage.thoughtTokens)) トークン")
                            .font(.caption.monospacedDigit())
                    }
                }
                .padding(4)
            }

            Text("直近の利用履歴（新しい順・最大10件）")
                .font(.headline)

            if model.usageSummary.recentRecords.isEmpty {
                GroupBox {
                    Text("まだ記録がありません。\(model.settings.triggerKey.shortName) キーを押して音声入力すると、ここにトークン数が自動で記録されます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
            } else {
                List(model.usageSummary.recentRecords) { record in
                    HStack {
                        Text(formatTimestamp(record.timestamp))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 86, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("合計 \(formatNumber(record.totalTokens)) トークン")
                                .font(.callout.weight(.medium).monospacedDigit())
                            Text(detailLine(for: record))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if record.estimatedCostUSD > 0 {
                            Text(formatCostUSD(record.estimatedCostUSD))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("※ API 応答のトークン数をこの Mac 内に集計しています。目安料金は有料枠の標準単価からの概算です。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if !model.usageStatusMessage.isEmpty {
                        Text(model.usageStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.blue)
                    }
                }
                Spacer()
                Button("更新") {
                    model.reloadUsage()
                }
                Button("記録をリセット", role: .destructive) {
                    showingResetAlert = true
                }
                .disabled(model.usageSummary.allTime.requestCount == 0)
            }
        }
        .alert("使用量の記録をリセットしますか？", isPresented: $showingResetAlert) {
            Button("リセット", role: .destructive) {
                model.resetUsage()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この Mac に保存されたトークン集計履歴がすべて 0 に戻ります。")
        }
    }

    private func usageCard(title: String, bucket: UsageBucketSummary) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(formatNumber(bucket.totalTokens))")
                    .font(.title2.weight(.bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text("トークン（\(bucket.requestCount)回）")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("目安 \(formatCostUSD(bucket.estimatedCostUSD))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }

    private func detailLine(for record: UsageRecord) -> String {
        let transcribeStr = "文字起こし: \(formatNumber(record.transcribeUsage.totalTokens))"
        if let polishUsage = record.polishUsage {
            return "\(transcribeStr) / 仕上げ: \(formatNumber(polishUsage.totalTokens))"
        }
        return transcribeStr
    }

    private func formatNumber(_ value: Int) -> String {
        Self.decimalFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private func formatCostUSD(_ usd: Double) -> String {
        String(format: "$%.4f", usd)
    }

    private func formatTimestamp(_ date: Date) -> String {
        Self.historyDateFormatter.string(from: date)
    }

    private static let decimalFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f
    }()

    private static let historyDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm"
        return f
    }()

    private var permissionsTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("音声録音とカーソル位置への自動入力のため、Mac の 2 つの権限が必要です。")
                .font(.callout)
                .foregroundStyle(.secondary)

            GroupBox {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: model.micAuthorized ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(model.micAuthorized ? .green : .orange)
                            Text("1. マイクの使用許可")
                                .font(.headline)
                        }
                        Text(model.micAuthorized ? "許可されています" : "未許可です（音声を録音するために必要です）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(model.micAuthorized ? "設定を開く" : "許可を求める") {
                        model.requestMicrophonePermission()
                    }
                }
                .padding(6)
            }

            GroupBox {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: model.accessibilityAuthorized ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(model.accessibilityAuthorized ? .green : .orange)
                            Text("2. デバイスの制御とデータへのアクセス")
                                .font(.headline)
                        }
                        Text(model.accessibilityAuthorized
                             ? "許可されています"
                             : "未許可です（他のアプリへ文字を自動で貼り付けるために必要です）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !model.accessibilityAuthorized {
                            Text("「システム設定」→「プライバシーとセキュリティ」→「デバイスの制御とデータへのアクセス」でオンにしてください。すでにオンの場合は「−」で一度削除し、「＋」から追加し直してください。")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    Button("システム設定を開く") {
                        model.requestAccessibilityPermission()
                    }
                }
                .padding(6)
            }

            HStack {
                Spacer()
                Button("最新の状態に更新") {
                    model.refreshPermissions()
                }
            }

            Spacer()
        }
        .padding(.top, 8)
        .task {
            while !Task.isCancelled {
                model.refreshPermissions()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }
}
