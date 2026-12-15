# RevTorque Insight Apple HIG UI刷新・既存不良根治・ログ分析強化 全体実装計画

## 1. 概要と運用スタンス

本計画は、ProjectZD8（**RevTorque Insight**）における以下の 3 つの取り組みを、品質を損なうことなく **「1 フェーズ = 1 別セッション = 1 ブランチ / 1 PR」** で段階的に完遂するためのマスター計画書です。

1. **Apple HIG（iOS 26 / macOS 26）への段階的 UI 刷新**:
   - Stitch で設計した全 16 画面モックを基準に、標準ナビゲーション（iOS `TabView` / `NavigationStack`、macOS `NavigationSplitView`）、`.insetGrouped` / `.grouped` の `List` / `Form`、コントロール層限定の Liquid Glass、および `Shared/DesignSystem/Tokens/` による統一トークン体系へ刷新する。
2. **既存オープン GitHub Issue（#38〜#45、全 8 件）の同時根治**:
   - 各 Feature の UI 刷新と同一または先行フェーズにて、同期競合・データ復活・編集状態破壊・BLE 常時通電サスペンド・Live Activity 不整合・BGTask 無限再予約などの根本原因を解消する。
3. **ログ分析画面の強化 ＋ Apple `FoundationModels`（オンデバイス LLM）連携**:
   - 単一セッションの可視化に加え、決定論的な数値逸脱観察・同一車両過去傾向比較（Domain）と、Apple のオンデバイス LLM（`FoundationModels` / `SystemLanguageModel.default`）による穏やかな観察サマリー（Data）の 2 層構造を導入する。

### 役割分担と自律進行ルール
- **ユーザー（お客様視点）**: 各フェーズまたはリリース後の実機利用を通じて、使い勝手・見た目・実車挙動のフィードバックを行う。
- **エージェント（開発・検証）**:
  - 実装・判断で分岐が生じた場合も、本計画書の確定方針・推奨案および `core-workflow` / `AGENTS.md` の品質基準に沿って自律的に設計・製造・テスト・品質検証を進める。
  - 各フェーズの開始時は、`core-workflow` 標準工程（①影響調査 → ②計画作成 → ③計画レビュー → ④合意 → ⑤製造 → ⑥レビュー → ⑦単体テスト網羅率 90% 近辺 → ⑧テスト品質監査 → ⑨SonarQube スキャン＆報告）を省略せずに実施する。
  - **常に `main` がビルド・テスト通過する状態** を維持し、`Documentation/MODULARIZATION_PLAN.md`（現在全コンテキスト「未着手」）の `Packages/` 型移動は本計画に混ぜず、`ProjectZD8/` 本体内で改修する。

### 最終成果物：各画面の詳細操作マニュアル
- 各 UI 刷新フェーズ（Phase 1, 3, 4, 5, 6, 7）の完了ごとに、[USER_OPERATION_MANUAL.md](file:///Users/Shared/GitHub/ProjectZD8/Documentation/USER_OPERATION_MANUAL.md) を段階的に作成・追記し、該当画面の「画面構成」「操作手順」「ステータス・警告の見方」「注意点」を整備する。
- Phase 7 完了時に全画面分を統合仕上げし、お客様向けの完成版詳細操作マニュアルとして提供する。

---

## 2. 確定済み設計方針

### 2.1 Stitch モック基準（全 16 画面）
- **Stitch プロジェクト**: `RevTorque Insight — Apple HIG (iOS & macOS 26)`（Project ID: `12163079398835975939`）
- **共通 Design System**: `assets/efcc7a46727c453d9d736b2e095007e8`（`DESIGN.md` ID: `5639576107296153500`）
- **デザイン原則**:
  - **Control Layer (Liquid Glass)**: iPhone 26 のフローティング 5 タブバー・ナビゲーションバーボタン・セグメントピッカー、macOS 26 の `NavigationSplitView` サイドバー・統合ツールバーなど操作層に限定して適用。
  - **Content Layer**: システムライト／ダーク両対応のクリーンなシステム背景と `1pt` 区切り線、`.insetGrouped` / `.grouped` `List` / `Form` を使用し、過剰なガラス装飾を避ける。
  - **カラー・タイポグラフィ**: アクセントカラーはシアン（Light `#007DA6` / Dark `#05C7E6`）、ピーク・注意喚起・期限アラートのみオレンジ（`#FF9500`）、接続中はシステムグリーン、破壊操作・エラーはシステムレッド。数値・時刻・距離・トルクは等幅数字（`.monospacedDigit()` / `tabular-nums`）で統一。

| # | 画面名 | iPhone 版（`MOBILE`）Screen ID | macOS 版（`DESKTOP`）Screen ID | 実装フェーズ |
| :--- | :--- | :--- | :--- | :--- |
| 1 | ログイン・ウェルカム | `7fbcf7c0afbe4e24bdf0aebea024b48c` | `0349f79c4abc459f80a1d842199c136f` | Phase 1 |
| 2 | 設定 | `ea39c17441f04498acdc4cb713be95b8` | `e8f521dd9b3347089b951017a7c89a9a` | Phase 1 |
| 3 | ホーム＆ライブテレメトリ | `954d13e16946462cbde3fdc426bbeca3` | `6c07b6d4048f40db9adc2b0e2096aa88` | Phase 3 |
| 4 | ガレージ・車両管理 | `07f8dce6dc2b4c388b0336b06d097f2d` | `f49ef8865929437eb2ccb44b683cd083` | Phase 4 |
| 5 | 整備記録・メンテナンス一覧 | `bc1a5e8741b140d78089671fe08d19e4` | `e73b23374fcf4403824ade50f7bf13c5` | Phase 5 |
| 6 | 整備記録エディタ | `bc07e6a568604eadb88cc345c8b5f705` | `502bc4fc664742f88c6ad60db30e2fea` | Phase 5 |
| 7 | 走行ログ履歴 | `c062fcf1c8944b7a8cc18b67ae0e1b83` | `7c569074e40e4bf2b3cf0f4013548a1f` | Phase 6 |
| 8 | 走行ログ分析 | `8332faa87527410fb274a97a6fa10675` | `15f93df3bbb548e1a784051ec5b43e32` | Phase 7 |

### 2.2 ログ分析 × Apple `FoundationModels` 設計方針（Phase 7）
既存の [VEHICLE_CHANGE_DETECTION_REQUIREMENTS.md](file:///Users/Shared/GitHub/ProjectZD8/Documentation/VEHICLE_CHANGE_DETECTION_REQUIREMENTS.md)（§2, §6：ヘルス割合・残存寿命・故障断定・修理処方の禁止）および [VEHICLE_CHANGE_DETECTION_ACQUISITION_AND_COLLECTION_PLAN.md](file:///Users/Shared/GitHub/ProjectZD8/Documentation/VEHICLE_CHANGE_DETECTION_ACQUISITION_AND_COLLECTION_PLAN.md)（§9：Prompt C MLX 学習は `no-go`）と矛盾しないよう、MLX 学習パイプラインには触れず **決定論的ロジック（Domain）＋ 自然言語要約（Data）の 2 層分離** とする。

```mermaid
flowchart LR
    Raw["デコード済み PID 時系列 + 同一車両の過去セッション集計"] --> L1["Layer 1: Domain 決定論的ポリシー<br/>(SessionTelemetryObservationPolicy / VehicleTelemetryTrendComparisonPolicy)"]
    L1 --> Fact["構造化ファクト<br/>(根拠数値・継続時間・過去中央値差・状態: observed / normal / insufficientData)"]
    Fact --> UI1["UI: 決定論的オブザベーションカード<br/>(再現性100%・常に表示)"]
    Fact --> Port["Application Port:<br/>SessionAnalysisNarrativePort"]
    Port --> L2["Layer 2: Data アダプター<br/>FoundationModels (SystemLanguageModel.default)"]
    L2 -->|"利用可能時 (@Generable 構造化出力)"| UI2["UI: オンデバイス AI 観察サマリー<br/>(穏やかな注意喚起・確認観点)"]
    L2 -->|"非対応 / オフ / 失敗時"| FB["UI: 明示フォールバック<br/>(未利用理由を表示、Layer 1 のみで完結)"]
```

- **Layer 1（Domain 純粋ロジック）**:
  - 単一セッションの明らかな値域逸脱観察（水温・油温・バッテリー電圧・燃調トリムなど基準が明確な項目について、単発スパイクを除外した継続逸脱を根拠数値付きで抽出）。
  - 同一 `VehicleID` の過去セッション統計比較（有効件数が閾値以上の場合のみ過去中央値・IQR/MAD との乖離を算出。不足時は `.insufficientData` を明示し、`0` 埋めや「異常なし」への握りつぶしを禁止）。
- **Layer 2（Data `FoundationModels` アダプター）**:
  - `SystemLanguageModel.default.availability` を事前確認し、`.available` 以外（Apple Intelligence 無効・非対応端末・準備中）は明示状態へ分岐。
  - `@Generable` 構造化出力で「入力ファクト以外の数値創作禁止」「故障・物理的劣化の断定禁止」「修理処方禁止」を制約。
  - **PII 厳格除外**: VIN、ナンバー、位置情報生座標、アカウント情報は LLM 入力に一切含めない。
  - **キャンセル・世代管理**: セッション切替・画面離脱・アカウント切替時に生成 `Task` を確実にキャンセルする。

### 2.3 Issue #41（車両データ永続化）の方針
- Phase 4 にて、車両データの GRDB テーブル追加（マイグレーション）および CloudKit 墓石管理を含めて根治する（Large レーン）。
- CloudKit のレコード種別・フィールド・クエリ条件を変更する場合は、`Documentation/CLOUDKIT_SCHEMA_DEPLOYMENT.md` を同一 PR で更新する。

---

## 3. 全体依存関係とフェーズ進捗チェックリスト

```mermaid
flowchart TD
    P0["Phase 0: 認証・設定同期根治 (#42) + DesignSystem トークン基盤"]
    P1["Phase 1: AppShell 標準化 + Login / Settings UI 刷新 (パイロット)"]
    P2A["Phase 2A: BLE 自動接続・Live Activity・セッション統合 (#38 #39 #40)"]
    P2B["Phase 2B: 位置情報・BGTask 排他・再予約ループ修正 (#45本体)"]
    P3["Phase 3: Home & LiveTelemetry UI 刷新 (#40 UI統合)"]
    P4["Phase 4: Garage 不具合修正 (#41) + UI 刷新"]
    P5["Phase 5: Maintenance 不具合修正 (#44) + UI 刷新"]
    P6["Phase 6: LogHistory & RoadRegulation 修正 (#43 #45残) + UI 刷新"]
    P7["Phase 7: LogAnalysis UI 刷新 + 観察エンジン & FoundationModels (#43残)"]

    P0 --> P1
    P0 --> P2A
    P2A --> P2B
    P1 --> P3
    P2A --> P3
    P1 --> P4
    P1 --> P5
    P1 --> P6
    P2B --> P6
    P6 --> P7
```

### 進捗チェックリスト（各セッション完了時に更新）
- [ ] **Phase 0**: 認証・アカウント境界・設定同期の根治（#42 本体）＋ DesignSystem トークン基盤
- [ ] **Phase 1**: AppShell 標準化 ＋ Login / Settings UI 刷新（#42 残、パイロット＋マニュアル初版）
- [ ] **Phase 2A**: BLE 自動接続・Live Activity・運転セッション統合（#38, #39, #40 基盤）
- [ ] **Phase 2B**: 位置情報記録・BGTask 後処理の排他制御と再予約ループ修正（#45 項目 1〜5）
- [ ] **Phase 3**: Home & LiveTelemetry UI 刷新（#40 UI 状態源統合＋マニュアル追記）
- [ ] **Phase 4**: Garage 不具合修正（#41）＋ UI 刷新（＋マニュアル追記）
- [ ] **Phase 5**: Maintenance 不具合修正（#44）＋ UI 刷新（＋マニュアル追記）
- [ ] **Phase 6**: LogHistory & RoadRegulation 不具合修正（#43 本体, #45 項目 6）＋ UI 刷新（＋マニュアル追記）
- [ ] **Phase 7**: LogAnalysis UI 刷新 ＋ 異常/傾向観察エンジン＆`FoundationModels` 連携（#43 残＋マニュアル完成）

---

## 4. 各フェーズ（別セッション）詳細仕様

### Phase 0: 認証・アカウント境界・設定同期の根治（#42）＋ DesignSystem トークン基盤
- **想定レーン**: Large（認証・アカウント削除境界・共通 UI 基盤新設）
- **所属ドメイン**: `Authentication`, `Settings`, `Shared`
- **前提フェーズ**: なし（最初に着手）
- **同時対応 GitHub Issue**: **#42**（本体）
  - リモート失効ログアウトが取得・記録停止より先に DB データを消去する順序バグの修正
  - `SessionLogAnalysisModel` のアカウントスコープ管理追加
  - `VehicleManagementModel` / `MaintenanceModel` のアカウント切替時タスク未キャンセル・状態残留の解消
  - アカウント非分離 `UserDefaults` 設定・DB レコード・メモリ状態のクリーンアップ漏れ修正
  - `UbiquitousKeyValueStoreAccountSettingsStore` のオフライン変更消失・同時変更競合対策
- **主な変更対象**:
  - `ProjectZD8/Shared/DesignSystem/Tokens/`（新規）：`DesignColorTokens.swift`, `DesignSpacingTokens.swift`, `DesignRadiusTokens.swift`, `DesignTypographyTokens.swift`, `DesignSurfaceStyle.swift`
  - `ProjectZD8/App/ProjectZD8App.swift`、`ProjectZD8/Application/Features/Authentication/`、`ProjectZD8/Application/Features/Settings/`、`ProjectZD8/Application/Features/Analysis/State/SessionLogAnalysisModel.swift`、`ProjectZD8/Application/Features/VehicleManagement/`、`ProjectZD8/Application/Features/Maintenance/`、`ProjectZD8/Data/Persistence/`
- **横断チェック注意点**:
  - 既存の `Shared/DesignSystem/Components/` や `Tools/CodeMetrics/baseline.json`（現在 `Shared/` は超過 0 件）に新規超過を作らない。
  - アカウント切替・ログアウト・削除時のタスクキャンセル・ドレイン順序を単体テストで必ず検証する。
- **完了条件**: #42 のデータ境界・順序修正に対する単体テスト（網羅率 90% 近辺）が通り、DesignSystem トークン型が iOS/macOS 双方から利用可能であること。

---

### Phase 1: AppShell 標準化 ＋ Login / Settings UI 刷新（パイロット）
- **想定レーン**: Large（iOS / macOS 両 AppShell 構造変更）
- **所属ドメイン**: `Cross-Cutting`（AppShell）, `Authentication`, `Settings`
- **前提フェーズ**: Phase 0
- **同時対応 GitHub Issue**: **#42** 残項目（`activateAuthenticatedSettingsScope()` の View `.onAppear` 依存解消と前面復帰時の再同期）
- **対応 Stitch 画面**:
  - Login: `7fbcf7c0afbe4e24bdf0aebea024b48c` (iOS) / `0349f79c4abc459f80a1d842199c136f` (macOS)
  - Settings: `ea39c17441f04498acdc4cb713be95b8` (iOS) / `e8f521dd9b3347089b951017a7c89a9a` (macOS)
- **主な変更対象**:
  - `ProjectZD8/Platform/iOS/AppShell/`（全タブの `NavigationStack` 統一、`IOSAppShellTabBar`、OS 26 `TabView` / Liquid Glass、`IOSDestinationView` の `safeAreaInset` 警告バナー配置整理）
  - `ProjectZD8/Platform/macOS/AppShell/`（`MacOSAppShellView` の `NavigationSplitView` 化、`MacOSSidebarView` の標準 `List(selection:)` 化、⌘1〜⌘5 と既存遷移制御の維持）
  - `ProjectZD8/Platform/{iOS,macOS}/Features/Authentication/`、`ProjectZD8/Platform/{iOS,macOS}/Features/Settings/`
  - `Documentation/USER_OPERATION_MANUAL.md`（新規作成：ログイン・基本ナビゲーション・設定画面の操作手順）
- **横断チェック注意点**:
  - `IOSAppShellUITests`（`ios-app-shell`, `ios-tab-bar`, `ios-tab-*`）および `MacOSAppShellUITests`（`macos-sidebar-*`）のアクセシビリティ識別子互換性を確認する。
  - `.environment(\.locale, ...)` が全シート・オーバーレイ（`IOSAccountDeletionFlowView` / `MacOSAccountDeletionFlowView` 等）へ確実に伝播することを確認する。
  - `Tools/CodeMetrics/baseline.json` の `MacOSSidebarView.swift`（`destinationButton#0`）、`IOSLoginMetrics.swift`（`resolve#0`）、`IOSSettingsPresentationModel.swift` / `MacOSSettingsPresentationModel.swift` の既存超過解消可否を確認し、解消した項目は `--update-baseline` で更新する。
  - `MacOSAppShellMetrics.scale` への依存を段階的に外せる構造（標準フォント／システム余白）へ移行する。
- **完了条件**: iOS / macOS ビルド・対象単体テスト通過、UI テスト識別子維持、`USER_OPERATION_MANUAL.md` 初版作成完了。

---

### Phase 2A: BLE 自動接続・Live Activity・運転セッション統合（#38, #39, #40）
- **想定レーン**: Large（デバイス通信・バックグラウンドライフサイクル・Feature 境界）
- **所属ドメイン**: `DeviceConnection`, `Logging`, `LiveTelemetry`
- **前提フェーズ**: Phase 0
- **同時対応 GitHub Issue**: **#38, #39, #40**（全基盤項目。UI 刷新は Phase 3 に分離）
  - **#38**: 常時通電環境での `Task.sleep` バックグラウンドサスペンド対策、常駐リンクと探索の統合（`retrieveConnectedPeripherals` / 常駐状態参照）、5 回連続失敗 `.terminal` からの復帰経路、`0100` タイムアウト後の `ATZ` 再初期化・プロンプト同期、状態滞留解消
  - **#39**: Live Activity の残留終了保証、バックグラウンド開始失敗時の再試行経路、`Activity.request` 前の競合・ホップ解消
  - **#40**: 手動/自動接続の車両照合・PID 判定統一、手動切断時の `heldAfterUserStop` 適用、未登録車両確認中の先行記録防止、Demo BLE アダプターの常駐リンク混入防止、開始/終了時刻・車両情報の単一状態源化、バックグラウンド起動（BLE 状態復元）時の非 `.onAppear` 配線、`Logging` ↔ `LiveTelemetry` の状態源統合
- **主な変更対象**:
  - `ProjectZD8/Data/Devices/BLELink/`、`ProjectZD8/Data/Devices/AppleCoreBluetoothAdapterDiscovery.swift`、`ProjectZD8/Data/Devices/SessionActivity/`
  - `ProjectZD8/Application/Features/DeviceConnection/`、`ProjectZD8/Application/Features/Logging/`、`ProjectZD8/Application/Features/LiveTelemetry/`
  - `ProjectZD8/App/Composition/IOSApplicationRoot.swift`、`ProjectZD8/App/Composition/ApplicationRootAssembly.swift`、`ProjectZD8/RecordingSessionLiveActivity/`
- **横断チェック注意点**:
  - `RecordingSessionLiveActivity/` は Platform 層相当（描画のみ・Data/デバイス直接アクセス禁止・1 ファイル 1 型・接頭辞 `RecordingSessionLiveActivity`）。
  - バックグラウンド起動時に View `.onAppear` 依存の初期化を残さない。
- **完了条件**: #38/#39/#40 の全原因に対する決定論的単体テスト（モック時計・モック BLE・モック ActivityKit）通過。

---

### Phase 2B: 位置情報記録・BGTask 後処理の排他制御と再予約ループ修正（#45 本体）
- **想定レーン**: Medium〜Large（バックグラウンド後処理・CloudKit 排他）
- **所属ドメイン**: `Logging`, `LogHistory`
- **前提フェーズ**: Phase 2A
- **同時対応 GitHub Issue**: **#45**（項目 1〜5。項目 6 の `RoadRegulation` は Phase 6 で実施）
  - 位置ストリーム自発終了時の `reevaluate()` 漏れ修正
  - アカウント削除中（`AccountDeletionAcquisitionDrain`）の軌跡送信・BGTask 予約すり抜け防止
  - `BGProcessingTask`・即時軌跡アップロード・`ConnectionHistoryModel` の同期/削除の排他直列化
  - サインアウト状態（`.deferredForUnavailableAccount`）での BGTask 無限再予約停止
  - 複数未終了セッション回復時の 2 件目以降自動アップロード黙殺の解消（キュー化）
- **主な変更対象**:
  - `ProjectZD8/Application/Features/Logging/`、`ProjectZD8/Application/Features/LogHistory/UseCases/RunPostSessionProcessingUseCase.swift`、`ProjectZD8/Application/Features/LogHistory/State/ConnectionHistoryModel.swift`
  - `ProjectZD8/App/Composition/AccountDeletionAcquisitionDrain.swift`、`ProjectZD8/App/Composition/IOSPostSessionProcessingComposition.swift`
  - `ProjectZD8/Data/Devices/Location/`、`ProjectZD8/Data/BackgroundTasks/`
- **完了条件**: 排他・キュー・再予約停止・削除ドレインに対する単体テスト（網羅率 90% 近辺）通過。

---

### Phase 3: Home & LiveTelemetry UI 刷新（#40 UI 仕上げ）
- **想定レーン**: Medium（表示層刷新・Phase 2A の統一状態源を接続）
- **所属ドメイン**: `DeviceConnection`, `LiveTelemetry`
- **前提フェーズ**: Phase 1, Phase 2A
- **同時対応 GitHub Issue**: **#40**（UI 側の状態源・接続/記録表示の整合仕上げ）
- **対応 Stitch 画面**: `954d13e16946462cbde3fdc426bbeca3` (iOS) / `6c07b6d4048f40db9adc2b0e2096aa88` (macOS)
- **主な変更対象**:
  - `ProjectZD8/Platform/{iOS,macOS}/Features/DeviceConnection/Views/Home/` および `Presentation/`
  - `ProjectZD8/Platform/{iOS,macOS}/Features/LiveTelemetry/Views/` および `Presentation/`
  - `Documentation/USER_OPERATION_MANUAL.md`（ホーム画面・アダプター接続・記録開始/停止・ライブテレメトリ表示を追記）
- **横断チェック注意点**:
  - iPhone ナビゲーションバー右の衝突・省略を防ぐため、ツールバー右は主要アクション（記録開始/停止）に絞り、接続ステータスは画面上部の車両＆接続バナーへ集約する。
  - `.insetGrouped` リストセクションと 2 列 KPI グリッドを単一スクロール構造で破綻なく統合し、数値は `.monospacedDigit()`、ピーク/注意値のみオレンジ強調する。
  - 「接続済み」等の表示は state の裏付けがある時のみ行う（`AGENTS.md`）。
- **完了条件**: iOS / macOS ビルド・Presentation/State 単体テスト通過、マニュアル追記完了。

---

### Phase 4: Garage（車両管理）不具合修正（#41）＋ UI 刷新
- **想定レーン**: Large（GRDB マイグレーション・CloudKit 墓石・他 Feature カスケード削除）
- **所属ドメイン**: `VehicleManagement`（カスケード連携：`Maintenance`, `LogHistory`, `LiveTelemetry`）
- **前提フェーズ**: Phase 1
- **同時対応 GitHub Issue**: **#41**（全 6 項目）
  - 接続中の未登録車両途中登録を Home・Live Activity・取得 PID へ即時反映
  - 車両登録/編集画面で写真選択時に入力中内容が全消去される不具合の解消（`.onChange(of: vehicle)` 無条件上書き撤廃）
  - `VehicleManagementState.phase == .failed` による iOS Home タブ乗っ取り・保存失敗時の編集内容消失解消
  - 車両データの GRDB 永続化＋CloudKit 墓石管理による削除復活防止（`ProjectZD8DatabaseMigrator.swift` 更新、必要時 `CLOUDKIT_SCHEMA_DEPLOYMENT.md` 更新）
  - 車両削除時の `MaintenanceRecord` / `VehiclePIDCapability` カスケード整合・孤立データ防止
- **対応 Stitch 画面**: `07f8dce6dc2b4c388b0336b06d097f2d` (iOS) / `f49ef8865929437eb2ccb44b683cd083` (macOS)
- **主な変更対象**:
  - `ProjectZD8/Domain/Entities/`, `ProjectZD8/Data/Persistence/GRDB/`, `ProjectZD8/Data/Persistence/CloudKit/`
  - `ProjectZD8/Application/Features/VehicleManagement/`
  - `ProjectZD8/Platform/{iOS,macOS}/Features/VehicleManagement/Views/`
  - `Documentation/USER_OPERATION_MANUAL.md`（ガレージ・車両登録/編集・PID 設定の操作手順を追記）
- **横断チェック注意点**:
  - `Tools/CodeMetrics/baseline.json` の既存超過 3 件（`IOSGarageView.swift` `vehicleCard#0`, `MacOSGarageView.swift` `vehicleCard#0`, `IOSVehicleRegistrationView.swift` `long_lines`）を分割解消し、`--update-baseline` を実行する。
- **完了条件**: #41 全項目の単体テスト（GRDB マイグレーション・墓石・カスケード・ドラフト保護）通過、iOS/macOS ビルド通過、マニュアル追記完了。

---

### Phase 5: Maintenance（整備記録）不具合修正（#44）＋ UI 刷新
- **想定レーン**: Large（CloudKit 楽観ロック・写真物理削除原子性・macOS ペイン構成整理）
- **所属ドメイン**: `Maintenance`
- **前提フェーズ**: Phase 1
- **同時対応 GitHub Issue**: **#44**（全 6 項目）
  - 編集中（カメラ / `PhotosPicker` 戻りを含む）に `scenePhase == .active` 自動同期が走り編集状態・エラー表示を破壊する問題の修正
  - macOS 2 ペイン UI での未保存編集即時消失の防止（確認ダイアログまたは分離編集モデル/シート化）
  - `CloudKitMaintenanceRemoteStore.saveRecords` の再フェッチによる楽観ロック無効化の修正
  - 写真物理削除のカタログ確定後実行（非原子性解消）および欠損写真の再アップロード対応
  - `MaintenanceDueStatusCalculator` の整備記録走行距離参照修正
- **対応 Stitch 画面**:
  - 一覧：`bc1a5e8741b140d78089671fe08d19e4` (iOS) / `e73b23374fcf4403824ade50f7bf13c5` (macOS)
  - エディタ：`bc07e6a568604eadb88cc345c8b5f705` (iOS) / `502bc4fc664742f88c6ad60db30e2fea` (macOS)
- **主な変更対象**:
  - `ProjectZD8/Application/Features/Maintenance/`、`ProjectZD8/Data/Persistence/`（CloudKit / 写真ストア）
  - `ProjectZD8/Platform/{iOS,macOS}/Features/Maintenance/Views/`
  - `Documentation/USER_OPERATION_MANUAL.md`（整備一覧・交換期限見方・整備記録エディタ・トルク/傷記録の手順を追記）
- **横断チェック注意点**:
  - `MacOSAppShellView` の `NavigationSplitView` と `MacOSMaintenanceView` 内部ペインの 2 重スプリット競合を解消し、3 カラム List-Detail として自然で十分な最小幅・ツールバー構成に整理する。
- **完了条件**: #44 全項目の単体テスト通過、iOS/macOS ビルド通過、マニュアル追記完了。

---

### Phase 6: LogHistory & RoadRegulation 不具合修正（#43, #45残）＋ UI 刷新
- **想定レーン**: Large（CloudKit 墓石・SQLite FK 整合・複数 Feature 連携）
- **所属ドメイン**: `LogHistory`, `RoadRegulation`
- **前提フェーズ**: Phase 1, Phase 2B
- **同時対応 GitHub Issue**: **#43**（項目 1, 2, 4, 6 およびナビ共通部分）・**#45**（項目 6：`RoadRegulation` キャンセル直後競合と規制データ更新通知）
  - 削除済みセッションが同期/アップロードで復活・再生成される問題の修正（墓石除外）
  - 取得証跡の FK 制約違反により Raw キャッシュ削除・3 日自動退避が失敗する問題の修正
  - `syncPhase == .failed` と Raw 削除エラー（`failureKey`）の UI 表示実装
  - 軌跡アップロード漏れ・後付け車両紐付けの伝播修正
  - `RoadRegulationSettingsModel.cancelImport()` の旧タスク完了待機と規制データ変更通知の発火
- **対応 Stitch 画面**: `c062fcf1c8944b7a8cc18b67ae0e1b83` (iOS) / `7c569074e40e4bf2b3cf0f4013548a1f` (macOS)
- **主な変更対象**:
  - `ProjectZD8/Application/Features/LogHistory/`, `ProjectZD8/Application/Features/RoadRegulation/`, `ProjectZD8/Data/Persistence/GRDB/`
  - `ProjectZD8/Platform/{iOS,macOS}/Features/LogHistory/Views/`, `ProjectZD8/Platform/{iOS,macOS}/Features/RoadRegulation/Views/`
  - `Documentation/USER_OPERATION_MANUAL.md`（走行ログ履歴・検索・車両紐付け・交通規制データ管理の手順を追記）
- **完了条件**: #43/#45 該当項目の単体テスト通過、iOS/macOS ビルド通過、マニュアル追記完了。

---

### Phase 7: LogAnalysis UI 刷新 ＋ 異常/傾向観察エンジン＆Apple `FoundationModels` 連携
- **想定レーン**: Large（Domain 新規ポリシー・`Data/Intelligence` 新設・複数 Feature 仕上げ）
- **所属ドメイン**: `Analysis`（`Domain`, `Application/Features/Analysis`, `Data/Intelligence`, `Platform/{iOS,macOS}/Features/Analysis`）
- **前提フェーズ**: Phase 6
- **同時対応 GitHub Issue**: **#43** 残項目（デコード途中失敗の握りつぶし修正・詳細/解析画面ナビとクリーンアップ統一）・**#45** 残項目（`MacOSSessionLogAnalysisView` の `.onDisappear` 欠落解消と規制データ更新後の自動再照合）
- **対応 Stitch 画面**: `8332faa87527410fb274a97a6fa10675` (iOS) / `15f93df3bbb548e1a784051ec5b43e32` (macOS)
- **主な変更対象**:
  - `ProjectZD8/Domain/Policies/Analysis/`（新規）：`SessionTelemetryObservation.swift`, `SessionTelemetryObservationPolicy.swift`, `VehicleTelemetryTrendComparisonPolicy.swift`
  - `ProjectZD8/Application/Features/Analysis/Ports/SessionAnalysisNarrativePort.swift`（新規）および `SessionLogAnalysisModel.swift` / `SessionLogAnalysisState.swift` 拡張
  - `ProjectZD8/Data/Intelligence/FoundationModelsSessionNarrativeGenerator.swift`（新規・`Data/Intelligence` 作成は事前計画レビューで構造確認）
  - `ProjectZD8/App/Composition/`（`IOSApplicationComposition.swift` / `MacOSApplicationComposition.swift` へポート注入配線）
  - `ProjectZD8/Platform/{iOS,macOS}/Features/Analysis/Views/`（地図・連動チャート・交通規制照合・決定論的オブザベーションカード・オンデバイス AI 観察サマリーカード）
  - `Documentation/USER_OPERATION_MANUAL.md`（ログ分析・グラフ/地図の見方・AI 観察サマリーの見方と注意事項・全章総点検を完了）
- **横断チェック注意点**:
  - Swift Charts は iOS で可読性を損なわないよう上下 2 段共有カーソルまたは正規化 2 軸構成を採用する。
  - デコード途中失敗を空グラフに潰さず、明示的エラー／部分失敗バナーとして表示する（#43）。
  - `FoundationModels` 非対応環境・Apple Intelligence オフ環境・単体テスト環境でもモックアダプターと実アダプター双方が安全にビルド・動作することを確認する。
- **完了条件**: Domain 観察ポリシーおよび `FoundationModels` アダプター（境界・PII 除外・キャンセル・非対応分岐）の単体テスト通過、iOS/macOS ビルド通過、全画面操作マニュアル完成。

---

## 5. 全フェーズ共通の品質ゲート・検証基準

各フェーズの完了報告前に以下をすべて実行し、結果を明記する（ローカルの成功を実機・実アダプター・CloudKit 本番の成功と混同せず、未確認領域は切り分ける）。

### 自動検証コマンド
```sh
# 1. macOS ビルド
xcodebuild -project ProjectZD8.xcodeproj -scheme ProjectZD8 -destination 'platform=macOS' build

# 2. 対象単体テスト（必ずラッパー形式＋-enableCodeCoverage NO、新規・変更コード網羅率 90% 近辺）
python3 Tools/XcodeTestRunner/run_xcodebuild.py --limit 600 --kill-pattern 'Build/Products/.*/RevTorque Insight' -- \
  xcodebuild -project ProjectZD8.xcodeproj -scheme ProjectZD8 -destination 'platform=macOS' -enableCodeCoverage NO test -only-testing:ProjectZD8Tests/<TargetTestClass>

# 3. iOS Simulator ビルド
xcodebuild -project ProjectZD8.xcodeproj -scheme ProjectZD8 -destination 'generic/platform=iOS Simulator' build

# 4. Swift 複雑さメトリクス（新規追跡前ファイルがある場合は git add -N の後に実行）
python3 Tools/CodeMetrics/check_swift_metrics.py --changed-since origin/main

# 5. ローカル SonarQube スキャン＆Quality Gate Pass（起動中かつ設定存在時）
```

### 実機・UI 目視確認項目（お客様フィードバック観点）
- **見た目・操作感**: iPhone / macOS でライト・ダーク両テーマ、Dynamic Type（文字サイズ拡大）、ウィンドウリサイズ時のレイアウト崩れがないか。
- **Phase 2A/2B 後**: 実車（OBDLink MX+ 常時通電環境）でイグニッション OFF→ON の自動接続・Live Activity 表示/消去・バックグラウンド位置記録と同期が機能するか。
- **Phase 7 後**: Apple Intelligence 対応端末での観察サマリー表示、および非対応端末でのフォールバック表示が自然で誤解を招かないか。
