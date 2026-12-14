> 🇺🇸 **[English README](README_EN.md)** · 🇯🇵 日本語 (Default)

<p align="center">
  <img src="assets/micu-banner.svg" alt="micu — Fast Push-to-Talk Voice Dictation & English Mode for macOS" width="840">
</p>

<p align="center">
  <strong>押して話す → きれいに整う → カーソル位置へ自動入力</strong><br>
  外部パッケージ依存ゼロ・Swift 6 ネイティブの macOS 用高速音声入力メニューバーアプリ
</p>

<p align="center">
  <a href="https://github.com/TadFuji/micu/actions/workflows/ci.yml"><img src="https://github.com/TadFuji/micu/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/Swift-6.0-F05138.svg?logo=swift&logoColor=white" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000.svg?logo=apple&logoColor=white" alt="macOS 14.0+">
  <img src="https://img.shields.io/badge/Dependencies-0-10B981.svg" alt="Zero Dependencies">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT"></a>
</p>

<p align="center">
  <a href="#主な特徴">主な特徴</a> ·
  <a href="#hud-プレビュー">HUD プレビュー</a> ·
  <a href="#他方式との比較">比較</a> ·
  <a href="#実測フットプリントと速度">実測値</a> ·
  <a href="#クイックスタート">クイックスタート</a> ·
  <a href="#処理パイプライン">処理パイプライン</a> ·
  <a href="#設計とエンジニアリングの工夫">設計の工夫</a> ·
  <a href="docs/ARCHITECTURE.md">アーキテクチャ詳細</a> ·
  <a href="docs/DEVELOPMENT.md">開発ガイド</a>
</p>

---

**micu** は、Google の音声認識モデル **Gemini Transcribe 1**（`gemini-transcribe-1`）と純 Swift 6 のネイティブ設計を組み合わせた、Mac 向けの Push-to-Talk（押している間だけ録音する）音声入力アプリです。  
外部ライブラリを一切使わず、録音・無音判定・API 通信・ローカル辞書置換・クリップボード安全な自動貼り付け・トークン使用量集計までを軽量なメニューバー常駐アプリとして実装しています。

---

## 主な特徴

| 機能 | 概要 |
| --- | --- |
| **高速 1 段階音声入力** | 右 `Command` キー（変更可）を押している間だけ 16 kHz モノラル AAC で録音し、離すと `gemini-transcribe-1`（Smart モード）が文字起こし・フィラー除去・言い直し整理を 1 回の通信で完了してそのまま貼り付けます。 |
| **`Shift + 右 ⌘` 英語モード** | `Shift` を押しながら右 `Command` を押して話すと（または録音中に `Shift` を後から押しても）、日本語・英語・日英混在の発話を整理された自然な英文に整えて入力します。録音中は青い `EN` バッジのフローティング HUD に切り替わります。 |
| **外部依存ゼロ・Pure Swift 6** | Swift Package Manager の外部依存は 0 個。`MicuCore`（テスト可能なコアロジック）と `MicuApp`（macOS ホスト）に分離し、Swift 6 Strict Concurrency（`@MainActor` / `Sendable`）に準拠しています。 |
| **自分の辞書（最大 1,000 語）** | 固有名詞や「`誤変換 => 正しい表記`」のルールをテキストファイルまたは設定 UI で管理でき、アプリ再起動なしで即座に `custom_vocabulary` と Mac 内のローカル置換へ反映されます。 |
| **プライバシー＆安全設計** | 録音ファイルは `0700`/`0600` 権限で一時保存し、メモリ読込直後・中止時に即時削除します。API には `store: false` を送信し、API キーは Keychain に保存。さらにパスワード欄（`IsSecureEventInputEnabled()`）や通信中のアプリ切替時は自動貼り付けを停止し、秘匿属性データ（1Password 等）はクリップボード復元用スナップショットへ保存しません。 |
| **トークン使用量＆目安料金の集計** | 文字起こし・文章仕上げのトークン数（今日・今月・累計・直近 10 件）と目安料金を自動記録し、設定画面の「使用量」タブで確認できます。 |

---

## 操作早見表

| 操作 | 動作 | 補足 |
| --- | --- | --- |
| **右 `⌘` を長押し → 離す** | 通常モードで録音・自動入力 | 設定画面から「右 `Option`」「`Fn`（地球儀）」へ変更可能 |
| **`Shift` を押しながら右 `⌘` を長押し → 離す** | 英語モードで録音・英文入力 | 日本語で話しても整理された英文に整えて入力 |
| **右 `⌘` を長押し中に後から `Shift` を押す** | 録音を止めずに英語モードへ切替 | 押すタイミングを問わず切替可能（途中で `Shift` を離しても継続） |
| **録音中に `Esc` キー** | 録音を中止 | 録音音声は即時破棄 |
| **録音中に他キー（`⌘+C` 等）やクリック** | 録音を自動キャンセル | 通常のショートカット操作を邪魔しない設計 |
| **メニュー「前回の失敗した音声を再送信」** | 通信失敗時のリトライ | 通常／英語のモード状態ごと保持して再送信 |

---

## HUD プレビュー

<p align="center">
  <img src="assets/hud-preview.svg" alt="micu フローティング HUD の 4 つの状態（通常録音・英語モード・英文整理中・入力完了）" width="840">
</p>

最前面の非アクティブ `NSPanel`（`.ultraThinMaterial`）で表示されるフローティング HUD は、操作に応じて次の 4 状態へ滑らかに切り替わります。

- **通常録音**（赤ドット＋波形）: 右 `⌘` を押している間だけ録音し、離すと文字起こししてカーソル位置へ自動貼り付けします。
- **英語モード**（青ドット＋`EN` バッジ）: `Shift + 右 ⌘`（または録音中の `Shift` 押下）で切り替わり、日本語・英語・日英混在の発話を自然な英文へ整えて入力します。
- **整理中 / 完了**（スピナー → 緑チェック）: 英文整理の進捗、貼り付け完了、`Esc` や他キー操作による即座の中止を最小限の視認性で伝えます。

---

## 他方式との比較

| 比較項目 | `micu` (Swift 6 ネイティブ) | macOS 標準の音声入力 | Electron / クラウド型音声入力アプリ |
| --- | --- | --- | --- |
| **アプリサイズ・依存関係** | **実行バイナリ約 1.3 MB**（アイコン込み `.app` 約 2.7 MB）／外部依存 **0** | OS 内蔵（追加インストール不要） | 150〜400 MB 以上（ランタイム同梱が多い） |
| **自分の辞書・置換** | **最大 1,000 語**のローカル辞書（`誤変換 => 正しい表記` 非連鎖置換） | OS ユーザ辞書連携のみ（置換ルール非対応） | アプリ独自辞書（クラウド同期中心） |
| **`Shift + 右 ⌘` 英語モード** | **録音中の途中切替にも対応**（日本語→整理英文） | 入力言語の手動切替が必要（翻訳整理なし） | 専用モード切替や事前設定が必要なことが多い |
| **クリップボード・入力保護** | **1Password / 秘匿・一時型を復元対象から除外**、`IsSecureEventInputEnabled()` 自動抑止、`0700`/`0600` 即時削除、`store: false` | OS 管理（クリップボード非経由） | クリップボード保護・音声保持方針はアプリ依存 |
| **料金の透明性 (BYOK)** | **自身の Gemini API キー**（Keychain 保存）＋使用量・目安料金をローカル集計 | 無料 | 月額サブスクリプション課金が主流 |

---

## 実測フットプリントと速度

| 計測項目 | 実測値・仕様 | 備考 |
| --- | --- | --- |
| **Release 実行バイナリ / `.app` サイズ** | **実行バイナリ約 1.3 MB**（アイコン込み `.app` 約 2.7 MB） | `./scripts/build_app.sh` で生成される `dist/micu.app`（配布 zip 約 1.7 MB） |
| **外部 Swift Package 依存** | **0 個** | Apple 標準フレームワークのみで構成 |
| **録音音声データ量** | **約 20 KB / 5 秒** | 32 kbps / 16 kHz モノラル AAC（`-50 dB` 未満の無音は通信前破棄） |
| **オフライン単体テスト実行時間** | **0.05 秒未満（約 0.03 秒）** | `make test` / `MockTransport` 使用でネットワーク通信ゼロ |

---

## クイックスタート

### インストール方法（DMG インストーラー・初心者向け）

ソースからビルドせず、インストーラー（`micu.dmg`）ですぐに導入できます。

1. [**最新の `micu.dmg` を直接ダウンロード**](https://github.com/TadFuji/micu/releases/latest/download/micu.dmg) します（[配布ページ（Releases）はこちら](https://github.com/TadFuji/micu/releases/latest)）。
2. ダウンロードした `micu.dmg` をダブルクリックして開き、**`micu.app` を `Applications`（アプリケーション）フォルダへドラッグ＆ドロップ** します。
3. アプリケーションフォルダから `micu` を起動します。
   - **はじめて開くときの注意（ad-hoc 署名・Apple 公証なし）**: 初回だけ Mac に「開発元を確認できないため開けません」等が表示された場合は、Apple 公式手順に従い **左上のリンゴマーク →「システム設定」→「プライバシーとセキュリティ」→「このまま開く」** から許可してください。また、ad-hoc 署名版を新しいバージョンへ更新した際は、macOS の仕様上、アクセシビリティ権限と Keychain のアクセス確認を再設定する必要があります。

<details>
<summary>任意：ダウンロードファイルの整合性確認（SHA-256 検証）</summary>

[Releases ページ](https://github.com/TadFuji/micu/releases/latest) から `micu.dmg` と `micu.dmg.sha256` の両方をダウンロードし、以下で改ざんがないか検証できます。

```zsh
shasum -a 256 -c micu.dmg.sha256
```

</details>

### 動作環境
- **OS**: macOS 14.0（Sonoma）以降（DMG 版は Apple Silicon / Intel 両対応 Universal バイナリ）
- **ツールチェイン**: Xcode 16 / Swift 6.0 以降（ソースビルド時）
- **API キー**: Google AI Studio の Gemini API キー（`AQ.` / `AIza` に対応）

### ソースからビルドと起動

```bash
# 1. リポジトリを取得
git clone https://github.com/TadFuji/micu.git
cd micu

# 2. 単体テストを実行（ネットワーク不要・モック通信で完結）
make test

# 3. .app バンドルをビルド（出力先: dist/micu.app）
#   Apple Development 証明書がある場合（TCC 権限を安定維持できます）
make build

#   証明書がない環境・動作確認用（ad-hoc 署名でビルド）
make build-adhoc

# 4. セルフチェックと起動
make check
make run

# 5. その他の便利なターゲット（DMG インストーラー / カバレッジ計測 / アイコン再生成 / ZIP 配布）
make dmg
make coverage
make icon
make package
```

> **Tip**: ビルドの詳細は `make help` または [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) を参照してください。

### 初回セットアップ（アプリ起動後）
1. **API キーの登録**: 設定画面の **「基本設定」** タブで Gemini API キーを貼り付けて **「保存」→「接続テスト」** を押します（日常利用では学習に使われない有料枠のキーを推奨します）。
2. **2 つの権限を許可**: **「権限チェック」** タブから以下を許可します。
   - **マイクの使用許可**: 音声を録音するために必要です。
   - **デバイスの制御とデータへのアクセス**（アクセシビリティ）: 開いている他のアプリへ自動で `Cmd+V` 貼り付けを行うために必要です。
3. 入力したい場所をクリックして、**右 `Command` キーを押しながら話す**だけです（英文にしたいときは `Shift + 右 Command`）。

---

## 処理パイプライン

```mermaid
flowchart LR
    A["Hotkey Monitor<br/>(右 ⌘ / Shift + 右 ⌘)"] --> B["AudioRecorder<br/>(16kHz AAC, 0600, -50dB gate)"]
    B -->|"有音"| C["Gemini Transcribe 1<br/>(/v1beta/interactions, store:false)"]
    B -->|"無音・短すぎ"| Z["即座に破棄 (通信スキップ)"]
    C --> D["DictionaryStore<br/>(最長一致・非連鎖ローカル置換)"]
    D --> E{"英語モード or<br/>2段階整形 ON?"}
    E -->|"いいえ"| G["PasteController<br/>(秘匿データ除外 + Cmd+V + 復元)"]
    E -->|"はい"| F["Gemini GenerateContent<br/>(英文整理 / 仕上げ整形)"]
    F --> D2["DictionaryStore 再適用"]
    D2 --> G
    G --> H["UsageStore<br/>(トークン数・目安料金を記録)"]
```

---

## 設計とエンジニアリングの工夫

コーダー・開発者の方にも構造や設計意図が一目でわかるよう、コアロジック（`MicuCore`）と macOS ホスト層（`MicuApp`）を明確に分離しています。

| コンポーネント | 実装ファイル | 注目ポイント |
| --- | --- | --- |
| **左右独立修飾キー状態マシン** | [HotkeyStateMachine.swift](Sources/MicuCore/HotkeyStateMachine.swift) / [GlobalHotkeyMonitor.swift](Sources/MicuApp/GlobalHotkeyMonitor.swift) | 左右の `Command`/`Option` を IOKit デバイス依存マスク（`0x0008`/`0x0010` 等）で識別。スリープ・画面ロック監視や `IsSecureEventInputEnabled()` によるパスワード欄自動抑止を実装。 |
| **クリップボード安全な自動入力** | [PasteController.swift](Sources/MicuApp/PasteController.swift) | 貼り付け直前に `IsSecureEventInputEnabled()` と最前面アプリ変化を再確認。復元用スナップショット取得時は `ConcealedType` / `TransientType` / `AutoGeneratedType` / 1Password / `promise` 型 / 5 MB 超をメモリへ保存せず除外し、`CGEventSource(.privateState)` で `Cmd+V` 送出後、`changeCount` 一致時のみ元内容を復元。 |
| **最長一致・非連鎖の辞書エンジン** | [DictionaryStore.swift](Sources/MicuCore/DictionaryStore.swift) | 先頭文字でバケット分け＋エイリアス長降順ソート＋単一パス走査により、置換後の文字列を再置換（連鎖置換）しない設計。ファイルの `mtime`・サイズ・更新世代によるキャッシュも内蔵。 |
| **破損耐性のある使用量ストア** | [UsageStore.swift](Sources/MicuCore/UsageStore.swift) | `NSLock` と `.atomic` 書き込みで保護。JSON 破損時はタイムスタンプ付きバックアップを保存したうえで配列要素単位のサルベージを行い、アプリ停止を防ぎます。 |
| **プライバシーと通信最適化** | [AudioRecorder.swift](Sources/MicuApp/AudioRecorder.swift) / [GeminiClient.swift](Sources/MicuCore/GeminiClient.swift) | `0700` ディレクトリ＋`0600` 一時ファイル、起動時の孤立ファイル掃除、`-50 dB` 無音ゲート、HTTP/3 対応（`assumesHTTP3Capable`）、`withoutEscapingSlashes` による Base64 肥大化防止、モデル別の `thinkingLevel` 最適化を実装。 |

詳細は [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) をご覧ください。

---

## 自分の辞書の書き方

設定画面の **「自分の辞書」** タブ、または `~/Library/Application Support/micu/dictionary.txt` で最大 **1,000 語** まで登録できます（`#` 行と空行は無視されます）。  
登録した単語は文字起こし精度向上のため `custom_vocabulary`（最大 1,000 語）として、また 2 段階整形・英語モード時は置換ルールを含む優先最大 300 件が Google Gemini API へ送信されます。機密語句は登録しないようご注意ください。

```text
# 1行に1つ単語を書く
micu
SwiftUI
山田太郎

# よく誤変換される言葉は「誤変換 => 正しい表記」と書けます
みく => micu
じぇみに => Gemini
```

---

## 構築の経緯と試行錯誤（How it was built / Iterations）

このプロジェクトは、日々の音声入力で実際に使いながら以下の課題を順に解決して作り上げています。

- **使用した環境・モデル**: macOS（Swift 6.0 / AppKit / SwiftUI / AVFoundation / ApplicationServices / Security）、文字起こしに `gemini-transcribe-1`、仕上げ・英文整理に既定 `gemini-3.5-flash-lite` を採用。
- **試行錯誤と改善の履歴（Iterations）**:
  1. **2 段階常時実行から「高速 1 段階（Plan A）」への転換**: 当初は文字起こし＋LLM 整形を毎回 2 回直列実行していましたが、実用上の体感を速めるため `gemini-transcribe-1`（Smart モード）の 1 段階入力＋無音カット＋32 kbps AAC 16 kHz 化＋ローカル辞書即時置換を基本とし、2 段階目は任意オプション化しました。
  2. **ad-hoc 署名での TCC 権限リセット問題**: ad-hoc 署名では再ビルドのたびに macOS の「アクセシビリティ」権限が外れやすいため、`scripts/build_app.sh` で `Apple Development` 証明書＋Hardened Runtime 署名を既定にし、CI や証明書の無い環境向けに `--adhoc` を明示分離しました。
  3. **設定画面での `Cmd+V` 効かない問題とライフサイクル強化**: `LSUIElement` のメニューバーアプリでは標準の編集メニューがないとテキスト欄で `Cmd+V` が機能しないため、`setupMainMenu()` を追加。あわせて Keychain ACL 保護、クリップボード秘匿型除外、録音ファイル権限保護、JSON 破損サルベージをまとめて堅牢化しました。
  4. **英語モードでの「`Command` 先押し → `Shift` 後押し」問題**: 当初はショートカット誤爆を防ぐため録音開始 `0.15` 秒以内の `Shift` のみ英語モードへ切り替えていましたが、実際のタイピング癖で少し遅れて `Shift` を押すと録音が停止してしまうことが判明。時間制限を撤廃し、録音中ならいつでも `Shift` で英語モードへ切り替えられるよう改良しました（文字キーやクリックでのキャンセルは維持）。

---

## 制限事項・注意点（Notes / Limitations）

- **macOS 14.0 以降専用**: Swift 6 / macOS 14+ の API（`Task.sleep(for:)`, `.ultraThinMaterial` 等）を前提としています。
- **アクセシビリティ権限が必要**: 他アプリへの自動貼り付けには macOS の「デバイスの制御とデータへのアクセス」許可が必要です。未許可時はクリップボードへのコピーまで行い、HUD で案内します。
- **API 料金と使用量集計の範囲**: 音声認識と英文整理には Google Gemini API へのインターネット接続とご自身の API キーが必要です。`UsageStore` は直近 **5,000 件** までをローカル保存し、内蔵単価表にないカスタムモデルでは目安料金が `$0.0000` と表示されます。
- **クリップボードと入力タイミング**: 通信中に別アプリへ移動した場合は誤貼り付けを防ぐため自動入力せずクリップボード保存（または秘匿データ保護のため保留）へ切り替わります。また、すでにクリップボードに 1Password 等の秘匿データが入っている状態で通常貼り付けを行うと、安全のため復元用スナップショットには保存されず上書きされます。
- **無保証の範囲**: 本ツールは個人・開発者向けのオープンソースツールであり、API 障害や OS アップデートによる挙動変化に対して特定用途の完全性を保証するものではありません。

---

## 依存関係（Dependencies）

**外部パッケージ（SPM / CocoaPods / Carthage）の依存はありません（0 個）。**  
macOS 標準フレームワーク（`Foundation`, `AppKit`, `SwiftUI`, `AVFoundation`, `Carbon.HIToolbox`, `ApplicationServices`, `Security`）のみで構成されています。

| 連携先 / コンポーネント | 用途 | 認証・データ扱い | リファレンス |
| --- | --- | --- | --- |
| Google Gemini API (`v1beta/interactions`) | 音声文字起こし（`gemini-transcribe-1`） | `x-goog-api-key` ヘッダ / `store: false` | [Google AI for Developers](https://ai.google.dev/) |
| Google Gemini API (`v1beta/models/...:generateContent`) | 任意 2 段階整形・英語モード英文整理 | `x-goog-api-key` ヘッダ | [Google AI for Developers](https://ai.google.dev/) |

---

## ドキュメント・コントリビュート

- [README_EN.md](README_EN.md) — 英語版ドキュメント
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — モジュール構成・状態遷移図・セキュリティ/プライバシー設計
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) — 開発手順・署名方法・トラブルシューティング
- [CHANGELOG.md](CHANGELOG.md) — 変更履歴
- [CONTRIBUTING.md](CONTRIBUTING.md) — コントリビュートガイドライン
- [SECURITY.md](SECURITY.md) — セキュリティ方針と脆弱性報告

---

## 第三者表記（Third-party Notices）

- **Google / Gemini** は Google LLC の商標です。本リポジトリは非公式のクライアント実装であり、Google LLC の公式製品ではありません。
- **Apple / macOS / Swift / SwiftUI** は Apple Inc. の商標です。

## ライセンス（License）

[MIT License](LICENSE) © 2026 TadFuji
