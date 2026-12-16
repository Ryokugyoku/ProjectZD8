# RevTorque Insight Apple HIG UI刷新・既存不良根治・ログ分析強化 全体実装計画

## 1. 概要と運用スタンス

本計画は、ProjectZD8（**RevTorque Insight**）における以下の 3 つの取り組みを、品質を損なうことなく **「1 フェーズ = 1 別セッション = 1 ブランチ / 1 PR」** で段階的に完遂するためのマスター計画書です。

1. **Apple HIG（iOS 26 / macOS 26）への段階的 UI 刷新**:
   - Stitch で設計した全 22 画面モック（基本 16 画面＋分析強化・総括 6 画面）を基準に、標準ナビゲーション（iOS `TabView` / `NavigationStack`、macOS `NavigationSplitView`）、`.insetGrouped` / `.grouped` の `List` / `Form`、コントロール層限定の Liquid Glass、および `Shared/DesignSystem/Tokens/` による統一トークン体系へ刷新する。
2. **既存オープン GitHub Issue（#38〜#45、全 8 件）の同時根治**:
   - 各 Feature の UI 刷新と同一または先行フェーズにて、同期競合・データ復活・編集状態破壊・BLE 常時通電サスペンド・Live Activity 不整合・BGTask 無限再予約などの根本原因を解消する。
3. **走行環境（WeatherKit・雨/向かい風）新設 ＋ ログ分析強化 ＋ Apple `FoundationModels` 連携**:
   - 単一セッションの走行ログ分析を盤石化した上で（Phase 7）、新規ドメイン `DrivingEnvironment` にて走行終了後の気象・降雨・進行方向に対する風向きを整備し（Phase 8）、最終的に 35+ PID 動的対応の車両コンディション総括とオンデバイス AI サマリーを導入する（Phase 9）。

### 役割分担と自律進行ルール
- **ユーザー（お客様視点）**: 各フェーズまたはリリース後の実機利用を通じて、使い勝手・見た目・実車挙動のフィードバックを行う。
- **エージェント（開発・検証）**:
  - 実装・判断で分岐が生じた場合も、本計画書の確定方針・推奨案および `core-workflow` / `AGENTS.md` の品質基準に沿って自律的に設計・製造・テスト・品質検証を進める。
  - 各フェーズの開始時は、`core-workflow` 標準工程（①影響調査 → ②計画作成 → ③計画レビュー → ④合意 → ⑤製造 → ⑥レビュー → ⑦単体テスト網羅率 90% 近辺 → ⑧テスト品質監査 → ⑨SonarQube スキャン＆報告）を省略せずに実施する。
  - **常に `main` がビルド・テスト通過する状態** を維持し、`Documentation/MODULARIZATION_PLAN.md`（現在全コンテキスト「未着手」）の `Packages/` 型移動は本計画に混ぜず、`ProjectZD8/` 本体内で改修する。

### 最終成果物：各画面の詳細操作マニュアル
- 各 UI 刷新フェーズ（Phase 1, 3, 4, 5, 6, 7, 8, 9）の完了ごとに、[USER_OPERATION_MANUAL.md](file:///Users/Shared/GitHub/ProjectZD8/Documentation/USER_OPERATION_MANUAL.md) を段階的に作成・追記し、該当画面の「画面構成」「操作手順」「ステータス・警告の見方」「注意点」を整備する。
- Phase 9 完了時に全画面分を統合仕上げし、お客様向けの完成版詳細操作マニュアルとして提供する。

---

## 2. 確定済み設計方針

### 2.1 Stitch モック基準（全 22 画面）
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
| 8 | 走行ログ分析（初版） | `8332faa87527410fb274a97a6fa10675` | `15f93df3bbb548e1a784051ec5b43e32` | Phase 7 |
| 9 | 走行ログ分析 v2（AI サマリー付き改修案） | `1b7e09a08957447a94dd6451fd95c20a` | `3d5841d62c034655a68548eefc3083ee` | Phase 9 |
| 10 | 車両コンディション・性能総括（初版） | `d4898819907b4c0e803918f3f2a0087d` | `cc4315ab9ce14cf2b6e04127021f98a8` | Phase 9（参考） |
| 11 | 車両コンディション・性能総括 v2（BRZ 35 PID 実データ版） | `2635bd5e050947f88154b3cfabd8e6f8` | `63c8caaeb1144d3290b3bce9c7afb7e5` | Phase 9 |

### 2.2 ログ分析強化・車両コンディション総括 × Apple `FoundationModels` 設計方針（Phase 9）
既存の [VEHICLE_CHANGE_DETECTION_REQUIREMENTS.md](file:///Users/Shared/GitHub/ProjectZD8/Documentation/VEHICLE_CHANGE_DETECTION_REQUIREMENTS.md)（§2, §6：ヘルス割合・残存寿命・故障断定・修理処方の禁止）および [VEHICLE_CHANGE_DETECTION_ACQUISITION_AND_COLLECTION_PLAN.md](file:///Users/Shared/GitHub/ProjectZD8/Documentation/VEHICLE_CHANGE_DETECTION_ACQUISITION_AND_COLLECTION_PLAN.md)（§9：Prompt C MLX 学習は `no-go`）と矛盾しないよう、MLX 学習パイプラインには触れず **決定論的ロジック（Domain）＋ 自然言語要約（Data）の 2 層分離** とする。

また、OBD-II で取得可能な PID は車種・アダプターごとに 10 項目未満〜100 項目以上までばらつきがあるため、固定パラメータ前提ではなく **「その走行・蓄積データで実際に取得できた PID の組み合わせに応じて動的編成（分析カバレッジを明示）」** する設計とし、画面間の役割分担（仕様逸脱防止ルール）を厳格に守る：
- **単一セッション「走行ログ分析（v2）」**: 既存のルート地図・連動グラフ・交通規制照合（Phase 7）＋ 走行環境の雨・向かい風／横風／追い風レイヤー（Phase 8）の上に、**「AI 性能サマリー（走行タイプ・分析カバレッジ・ワンタップ時刻ジャンプチップ）」** を追加し、サマリーから該当時刻の地図・グラフへ直行できるようにする。
- **別画面「車両コンディション・性能総括（v2）」**: 同一車両の複数セッション蓄積データ（＋直近整備イベント）を車両単位で横断総括する独立画面。iOS は 5 タブ構成を維持しつつガレージ／履歴から遷移し、macOS は `NavigationSplitView` の独立ビューまたはガレージ配下から開く構成とする。
  - **動的 5 系統折りたたみ設計（10 〜 100+ PID 対応）**: 実車 BRZ（ZD8）で確認した **35 PID（高頻度 4 PID＋詳細 31 PID）の 5 系統構造**（①熱マネジメント、②吸気・燃焼・点火、③ドライブトレイン・負荷・スロットル、④電源・環境、⑤診断・稼働履歴）を基準にしつつ、他車種でより多くの PID（ブースト圧、HV バッテリー、車種専用 PID 等）が取得できる場合でも UI が縦に間延びして破綻しないよう、各系統では **主要指標のみを上段表示し、残りの取得済み PID は折りたたみ（`DisclosureGroup` 等）で展開できる動的リスト** とし、系統ごとに「取得済み件数・カバレッジ」を明示する。
  - **環境データの役割分担（詰め込み防止）**: 総括画面には区間ごとの細かい雨・風向きグラフは配置せず、**上部の条件フィルタ（すべて / ドライ・穏やか / 雨天・強風含む）と 1〜2 行の環境サマリーのみ** に留め、純粋な車両側変化との切り分けに専念する。

```mermaid
flowchart LR
    Raw["デコード済み PID 時系列 + 同一車両の過去セッション集計 + 環境サマリー"] --> L1["Layer 1: Domain 決定論的ポリシー<br/>(動的5系統プロファイル・イベント抽出・過去統計比較)"]
    L1 --> Fact["構造化ファクト<br/>(取得済みPIDカバレッジ・根拠数値・イベント時刻・状態: observed/normal/insufficientData)"]
    Fact --> UI1["UI: 決定論的プロファイル＆注意カード<br/>(再現性100%・常に表示)"]
    Fact --> Port["Application Port:<br/>SessionAnalysisNarrativePort"]
    Port --> L2["Layer 2: Data アダプター<br/>FoundationModels (SystemLanguageModel.default)"]
    L2 -->|"利用可能時 (@Generable 構造化出力)"| UI2["UI: オンデバイス AI サマリー<br/>(穏やかな総評・イベントジャンプ・確認観点)"]
    L2 -->|"非対応 / オフ / 失敗時"| FB["UI: 明示フォールバック<br/>(未利用理由を表示、Layer 1 のみで完結)"]
```

- **Layer 1（Domain 純粋ロジック）**:
  - 取得済み PID の動的検出と 5 系統ごとのカバレッジ判定（未取得項目・系統は隠さず「未取得・データ不足」として透明表示）。
  - 単一セッションのイベント時刻（ピーク・最大負荷加速等）および継続逸脱を根拠数値付きで抽出。
  - 同一 `VehicleID` の過去セッション統計比較（有効件数が閾値以上の場合のみ過去中央値・IQR/MAD との乖離を算出。不足時は `.insufficientData` を明示し、`0` 埋めや「異常なし」への握りつぶしを禁止）。
- **Layer 2（Data `FoundationModels` アダプター）**:
  - `SystemLanguageModel.default.availability` を事前確認し、`.available` 以外（Apple Intelligence 無効・非対応端末・準備中）は明示状態へ分岐。
  - `@Generable` 構造化出力で「入力ファクト以外の数値創作禁止」「故障・物理的劣化の断定禁止」「修理処方禁止」を制約。
  - **PII 厳格除外**: VIN、ナンバー、位置情報生座標、アカウント情報は LLM 入力に一切含めない。
  - **キャンセル・世代管理**: セッション切替・画面離脱・アカウント切替時に生成 `Task` を確実にキャンセルする。

### 2.3 Issue #41（車両データ永続化）の方針
- Phase 4 にて、車両データの GRDB テーブル追加（マイグレーション）および CloudKit 墓石管理を含めて根治する（Large レーン）。
- CloudKit のレコード種別・フィールド・クエリ条件を変更する場合は、`Documentation/CLOUDKIT_SCHEMA_DEPLOYMENT.md` を同一 PR で更新する。

### 2.4 走行環境・気象スナップショット（新設ドメイン `DrivingEnvironment` / Phase 8）
- **新設ドメインの切り出し**: 既存の `RoadRegulation` と対になる独立コンテキストとして **`DrivingEnvironment`** を新設し、気象データ取得・DB/CloudKit 保存・GPS 進行方位に基づく風向き計算を `Analysis` から分離する（依存方向：`Platform → Application → Domain ← Data`）。
- **取得タイミング**: 走行中は通信せず、走行終了後のオンライン後処理（および未取得時の再試行）で 1 回だけ取得し GRDB（＋CloudKit）へ永続保存する（閲覧時の再通信は行わない）。
- **サンプリング粒度（距離ベース均等上限ルール）**:
  - **総距離 50 km 以下**: **開始地点 ＋ 5 km 移動ごと**（最大 10 点）。
  - **総距離 50 km 超**: 出発〜到着までを **全区間均等 10 分割** してサンプリング（後半区間の抜け防止）。
  - **渋滞・停車対策**: 時間トリガー（15 分ごと等）は使わず、1 セッション **最大 10 コール厳守**。同一エリア（約 5 km 格子）× 同時間帯はローカルキャッシュを再利用する。
- **算出指標と役割分担**:
  - WeatherKit から気温・湿度・気圧・天候・降水強度（mm/h）・風向・風速を取得し、GPS 区間進行方位（heading）との角度差から **向かい風／追い風成分・横風成分（m/s）** を Domain ポリシーで算出する。
  - OBD-II 外気温 PID（`0x46`）が取得できる車種は OBD 実測値を優先し、WeatherKit は湿度・降雨・風向・未取得車種の外気温補完に使う（局地雨は参考観測扱いとし、故障判定の直接根拠にしない）。
  - **画面反映**: 走行ログ分析の地図レイヤー（`環境（雨・風）` 切替・風向矢印表示）で区間詳細を見せ、コンディション総括では条件フィルタと要約行のみに留める。
- **コスト・制約**: Apple Developer Program 付属の無料枠（月 50 万コール）内で運用する。`SessionEnvironmentWeatherPort` 経由で注入し、Apple Weather 出典表示を必須とし、設定から自動取得の ON/OFF 切替を可能にする。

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
    P7["Phase 7: LogAnalysis 単一セッション修正 (#43残 #45残) + HIG UI 刷新"]
    P8["Phase 8: DrivingEnvironment 新設 (WeatherKit 均等10点・雨/向かい風 + 地図レイヤー)"]
    P9["Phase 9: コンディション総括 (35+ PID 動的5系統) + FoundationModels + マニュアル完成"]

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
    P2B --> P8
    P7 --> P8
    P8 --> P9
```

### 進捗チェックリスト（全 11 セッション・各完了時に更新）
- [x] **Phase 0**: 認証・アカウント境界・設定同期の根治（#42 本体）＋ DesignSystem トークン基盤
- [ ] **Phase 1**: AppShell 標準化 ＋ Login / Settings UI 刷新（#42 残、パイロット＋マニュアル初版）
- [ ] **Phase 2A**: BLE 自動接続・Live Activity・運転セッション統合（#38, #39, #40 基盤）
- [ ] **Phase 2B**: 位置情報記録・BGTask 後処理の排他制御と再予約ループ修正（#45 項目 1〜5）
- [ ] **Phase 3**: Home & LiveTelemetry UI 刷新（#40 UI 状態源統合＋マニュアル追記）
- [ ] **Phase 4**: Garage 不具合修正（#41）＋ UI 刷新（＋マニュアル追記）
- [ ] **Phase 5**: Maintenance 不具合修正（#44）＋ UI 刷新（＋マニュアル追記）
- [ ] **Phase 6**: LogHistory & RoadRegulation 不具合修正（#43 本体, #45 項目 6）＋ UI 刷新（＋マニュアル追記）
- [ ] **Phase 7**: LogAnalysis（単一セッション）修正（#43 残, #45 残）＋ Apple HIG UI 刷新（＋マニュアル追記）
- [ ] **Phase 8**: 新規ドメイン `DrivingEnvironment`（WeatherKit 距離ベース均等 10 点・雨/向かい風算出・地図環境レイヤー）（＋マニュアル追記）
- [ ] **Phase 9**: 車両コンディション・性能総括（35+ PID 動的 5 系統）＋ `FoundationModels` AI サマリー ＋ 全画面操作マニュアル完成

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

### Phase 7: LogAnalysis（単一セッション）不具合修正（#43残, #45残）＋ Apple HIG UI 刷新
- **想定レーン**: Large（`Analysis` 複数画面・ナビ/ライフサイクル整理・デコードエラー回復）
- **所属ドメイン**: `Analysis`
- **前提フェーズ**: Phase 6
- **同時対応 GitHub Issue**:
  - **#43** 残項目：デコード途中失敗の握りつぶし修正（空グラフに潰さず明示的エラー／部分失敗バナーを表示）、詳細/解析画面ナビとクリーンアップ統一
  - **#45** 残項目：`MacOSSessionLogAnalysisView` の `.onDisappear` 欠落解消と規制データ更新後の自動再照合
- **対応 Stitch 画面**: 走行ログ分析（初版）：`8332faa87527410fb274a97a6fa10675` (iOS) / `15f93df3bbb548e1a784051ec5b43e32` (macOS)
- **主な変更対象**:
  - `ProjectZD8/Application/Features/Analysis/`（デコード部分失敗状態・`RoadRegulation` 更新後の自動再照合）
  - `ProjectZD8/Platform/{iOS,macOS}/Features/Analysis/Views/`（iOS：`NavigationStack` プッシュ・Liquid Glass セグメント・カラーランプ地図＋上下 2 段または整理された連動チャート・交通規制照合、macOS：統合ツールバー・大画面地図＋チャート・右 Inspector ペイン＋`.onDisappear` 統一）
  - `Documentation/USER_OPERATION_MANUAL.md`（単一セッションの走行ログ分析・地図・グラフ・交通規制照合の見方を追記）
- **横断チェック注意点**:
  - 新ドメインや `FoundationModels` は本フェーズに混ぜず、単一セッション解析の安定化と HIG UI 刷新に専念する。
  - Swift Charts は iOS で可読性を損なわないよう上下 2 段共有カーソルまたは正規化 2 軸構成を採用する。
- **完了条件**: #43/#45 残項目の単体テスト通過、iOS/macOS ビルド通過、マニュアル追記完了。

---

### Phase 8: 新規ドメイン `DrivingEnvironment`（WeatherKit・雨/向かい風）＋ 地図環境レイヤー
- **想定レーン**: Large（新規 Feature / ドメイン新設、GRDB マイグレーション、CloudKit スキーマ拡張）
- **所属ドメイン**: `DrivingEnvironment`（新設。`Analysis` へは狭いポート経由で連携）
- **前提フェーズ**: Phase 2B, Phase 7
- **主な変更対象**:
  - `ProjectZD8/Domain/Entities/`・`Policies/`（新規：`DrivingEnvironmentSnapshot`, `DrivingEnvironmentWindProjectionPolicy` — GPS 進行方位 × 風向による向かい風／追い風・横風成分算出）
  - `ProjectZD8/Application/Features/DrivingEnvironment/`（新規：終了後/オンライン復帰時 1 回取得 UseCase、5 km ごと最大 10 点・50 km 超均等 10 分割サンプリング、`SessionEnvironmentWeatherPort`）
  - `ProjectZD8/Data/Weather/`（新規：WeatherKit アダプター、約 5 km 格子キャッシュ）および GRDB / CloudKit 永続化、`CLOUDKIT_SCHEMA_DEPLOYMENT.md` 更新
  - `ProjectZD8/Platform/{iOS,macOS}/Features/Analysis/Views/`（地図色分け/オーバーレイに `環境（雨・風）` レイヤー・風向矢印を追加）および `Settings`（WeatherKit 自動取得 ON/OFF・Apple Weather 出典表記）
  - `Documentation/USER_OPERATION_MANUAL.md`（走行ログ地図上の雨・向かい風/横風表示の見方と設定を追記）
- **横断チェック注意点（仕様逸脱防止）**:
  - 新 Feature 作成前に `core-workflow` の Large 計画レビュー（`architect`）＋ユーザー承認を必ず通す。
  - 走行中は通信しないこと、15 分などの時間トリガーを追加しないこと（距離ベース均等 10 点上限厳守）、OBD 外気温 `0x46` がある場合は実測優先とすること。
  - 取得失敗・オフライン・設定 OFF を「晴れ・無風」等に潰さず明示的に「気象データなし」として扱う。
- **完了条件**: サンプリング均等分割・風向投影計算・キャッシュ・非同期境界の単体テスト通過、iOS/macOS ビルド通過、マニュアル追記完了。

---

### Phase 9: 車両コンディション・性能総括（35+ PID 動的 5 系統）＋ `FoundationModels` AI 連携 ＋ マニュアル完成
- **想定レーン**: Large（Domain 集計/比較ポリシー、`Data/Intelligence` 新設、複数画面横断の総仕上げ）
- **所属ドメイン**: `Analysis`（`Domain`, `Application/Features/Analysis`, `Data/Intelligence`, `Platform/{iOS,macOS}/Features/Analysis`）
- **前提フェーズ**: Phase 8
- **対応 Stitch 画面**:
  - 走行ログ分析 v2（AI サマリー付き改修案）：`1b7e09a08957447a94dd6451fd95c20a` (iOS) / `3d5841d62c034655a68548eefc3083ee` (macOS)
  - 車両コンディション・性能総括（初版参考）：`d4898819907b4c0e803918f3f2a0087d` (iOS) / `cc4315ab9ce14cf2b6e04127021f98a8` (macOS)
  - 車両コンディション・性能総括 v2（BRZ 35 PID 実データ版）：`2635bd5e050947f88154b3cfabd8e6f8` (iOS) / `63c8caaeb1144d3290b3bce9c7afb7e5` (macOS)
- **主な変更対象**:
  - `ProjectZD8/Domain/Policies/Analysis/`（新規）：`SessionTelemetryObservation.swift`, `SessionTelemetryObservationPolicy.swift`, `VehicleTelemetryTrendComparisonPolicy.swift`, `VehiclePerformanceProfilePolicy.swift`（10〜100+ PID 動的 5 系統振り分け・中央値/p95/最大値・イベント時刻抽出・過去傾向比較）
  - `ProjectZD8/Application/Features/Analysis/Ports/SessionAnalysisNarrativePort.swift`（新規）および `SessionLogAnalysisModel` / 車両コンディション総括用 State・Model
  - `ProjectZD8/Data/Intelligence/FoundationModelsSessionNarrativeGenerator.swift`（新規・`SystemLanguageModel.default` + `@Generable` 構造化出力・PII 除外・キャンセル・非対応フォールバック）
  - `ProjectZD8/App/Composition/`（`IOSApplicationComposition.swift` / `MacOSApplicationComposition.swift` へポート注入）
  - `ProjectZD8/Platform/{iOS,macOS}/Features/Analysis/Views/`（単一セッション AI 性能サマリー＆時刻ジャンプ、および新規独立画面「車両コンディション・性能総括」：5 系統折りたたみテーブル・環境条件フィルタ・横断トレンドチャート）
  - `Documentation/USER_OPERATION_MANUAL.md`（AI 性能サマリー・車両コンディション総括の見方と注意事項、および全章総点検を完了）
- **横断チェック注意点（仕様逸脱防止）**:
  - コンディション総括画面に区間ごとの雨・風グラフを詰め込まず、条件フィルタ（すべて / ドライ・穏やか / 雨天・強風含む）＋要約行に限定する。
  - 車種ごとの取得 PID 数の増減（少量〜100+ 項目）に動的対応し、未取得系統の隠しや 0 埋めをしない。
  - `FoundationModels` 非対応環境・Apple Intelligence オフ環境・単体テスト環境でもモックアダプターと実アダプター双方が安全にビルド・動作することを確認する。
- **完了条件**: Domain 観察・比較ポリシーおよび `FoundationModels` アダプターの単体テスト通過、iOS/macOS ビルド通過、全画面操作マニュアル完成。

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
- **Phase 8 後**: 走行終了後の WeatherKit 取得（50 km 以下 5 km 刻み／50 km 超 均等 10 分割）と、走行ログ分析地図上の雨・向かい風/横風表示が自然か。
- **Phase 9 後**: Apple Intelligence 対応端末での観察サマリー・車両コンディション総括（35+ PID 動的 5 系統）表示、および非対応端末でのフォールバック表示が自然で誤解を招かないか。
