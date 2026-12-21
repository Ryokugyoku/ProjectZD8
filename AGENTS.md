# ProjectZD8 / RevTorque Insight プロジェクトルール

> **位置づけと優先順位**: グローバルルール（共通作業プロセス・日本語出力）を最上位の「正」とする。本ファイルは、本リポジトリ固有の技術スタック・アーキテクチャ・設計規約・検証基準を補完・具体化するものであり、グローバルルールと競合する場合はグローバルルールを優先してユーザーへ確認する。

## 概要

OBD アダプター経由で車両テレメトリを取得・記録・分析する SwiftUI アプリ（iOS + macOS。アプリ本体は単一のマルチプラットフォーム target `ProjectZD8`、ほかに Live Activity 用の拡張 target `RecordingSessionLiveActivity` とテスト target 2つ）。
製品名は **RevTorque Insight**。target・bundle ID・永続化パス等の技術識別子は `ProjectZD8` のまま維持する（改名する場合は事前に合意を得ること）。

## Build / Test / 検証基準

Xcode 26.4+（deployment target iOS/macOS 26.4）、scheme `ProjectZD8` のみ、GRDB.swift 7.x、XCTest。
filesystem-synchronized group を採用しているため、ファイル追加・移動に伴う `project.pbxproj` の手動編集は不要。

```sh
xcodebuild -project ProjectZD8.xcodeproj -scheme ProjectZD8 -destination 'platform=macOS' build
python3 Tools/XcodeTestRunner/run_xcodebuild.py --limit 600 --kill-pattern 'Build/Products/.*/RevTorque Insight' -- \
  xcodebuild -project ProjectZD8.xcodeproj -scheme ProjectZD8 -destination 'platform=macOS' -enableCodeCoverage NO test -only-testing:ProjectZD8Tests/<TestClass>
python3 Tools/XcodeTestRunner/measure_coverage.py --only-testing ProjectZD8Tests/<TestClass> --files ProjectZD8/<TargetFile>.swift
xcodebuild -project ProjectZD8.xcodeproj -scheme ProjectZD8 -destination 'generic/platform=iOS Simulator' build
PYTHONPATH=Tools/VehicleChangeDataQuality python3 -m unittest discover -s Tools/VehicleChangeDataQuality/Tests -v
ruby .github/testflight_build_publisher_test.rb
python3 Tools/CodeMetrics/check_swift_metrics.py --changed-since origin/main
python3 -m unittest discover -s Tools/CodeMetrics/Tests -v
python3 -m unittest discover -s Tools/XcodeTestRunner/Tests -v
python3 Tools/ArchitectureTests/check_architecture.py
python3 -m unittest discover -s Tools/ArchitectureTests/Tests -v
```

- **ローカル `xcodebuild test` の実行ルール**:
  - 必ず上記ラッパー形式（`Tools/XcodeTestRunner/` が1本ずつ・時間上限つきで実行。仕様は同 README）で、前面で1回ずつ呼ぶ。サブエージェントへ委譲する場合のプロンプトにもこの形式を明記する。
  - `-enableCodeCoverage NO` を外さない（外すとテスト後のカバレッジ回収で約80分停止する）。CI のカバレッジ設定は変えない。
  - ローカルで実測カバレッジを計測する場合は `xcodebuild test -enableCodeCoverage YES` を直接使わず、`python3 Tools/XcodeTestRunner/measure_coverage.py --only-testing ... --files ...`（2 段階分離方式: `build-for-testing` 時のみ計装有効、`test-without-building` 時は `-enableCodeCoverage NO` + `TEST_RUNNER_LLVM_PROFILE_FILE` 出力後に `llvm-profdata` / `llvm-cov` で集計）を使う。
  - `--limit`（秒）は対象を絞った実行で 600 が目安。実装を壊しての確認は対象クラスを絞る。終了コード 124（時間上限）・125（ロック待ち超過）は再試行せず報告する。
  - バックグラウンドで起動して `pgrep` で終了を待つループを作らない（自分のコマンド行に一致して回り続ける）。
- **複雑さチェック（`Tools/CodeMetrics/`）**:
  - 仕様は `Tools/CodeMetrics/README.md`（要 `pip install --user -r Tools/CodeMetrics/requirements.txt`）。CI も PR ごとに変更ファイルを検証する。
  - Swift ファイルを編集・追加した完了前検証では、`python3 Tools/CodeMetrics/check_swift_metrics.py --changed-since origin/main` を実行し、`error:` が 0 件であることおよび `warning:`（触ったファイルに残る既存の超過）を確認する。
  - `--changed-since` は未追跡の新規ファイルを含まないため、先に `git add -N <ファイル>` するか、対象ファイルパスを引数で直接渡して検証する。
  - 既存の超過は `Tools/CodeMetrics/baseline.json` で許容し、値が増えたらエラー。ベースラインは超過を解消した時だけ `--update-baseline` で更新する。
- **実行範囲と PR 記載**:
  - Swift の変更時は対象型の `-only-testing:ProjectZD8Tests/<TestClass>`（複数指定可）、`Tools/` 配下は変更したツールの Python `unittest` 全件、`.github/` は Ruby テストを実行する。PR 説明の「テスト」欄に実行コマンドと結果を記載する。
- **CI 構成**:
  - `tests.yml`: PR と `main` push で実行。macOS 単体テスト全件（`-only-testing:ProjectZD8Tests`、UI テストは署名なしで起動不可のため対象外）、複雑さチェック、Ruby・Python テストを実行（Xcode 26.6、`CODE_SIGNING_ALLOWED=NO`）。
  - `testflight.yml`: `main` で手動実行。iOS/macOS アーカイブ → TestFlight 配信。
- **未確認事項の切り分け**:
  - ローカルのビルド・単体テスト成功を、見た目・実機・実アダプター・CloudKit 本番・CI の成功として報告しない。未検証領域は明示する。
- **CloudKit 本番スキーマ反映**:
  - CloudKit のレコード種別・フィールド・クエリ条件を追加した変更は、`Documentation/CLOUDKIT_SCHEMA_DEPLOYMENT.md` の表を同じ PR で更新し、PR 説明に「本番スキーマへの反映が必要」と明記する。本番環境は種別を自動作成しないため、反映前の TestFlight 版ではその保存が必ず失敗する。

## アーキテクチャ

依存方向は `Platform → Application → Domain ← Data`。全依存は `App/Composition/{IOS,MacOS}ApplicationComposition.swift` で組み立てる。

| 層 | 置くもの | 禁止 |
| :--- | :--- | :--- |
| `App` | エントリ、DI | 業務ルール・画面レイアウト |
| `Domain` | Entities / ValueObjects / Policies / Repositories（契約）/ Errors | 他層・SwiftUI・GRDB・SwiftData の import |
| `Application/Features/<F>` | Actions / State / UseCases / Ports | 具象 Data アダプター・Platform・SwiftUI |
| `Data` | GRDB、CloudKit、OBD/Serial/Bluetooth、ファイル、Keychain 等 | Platform・View |
| `Platform/{iOS,macOS}` | AppShell、`Features/<F>/{Views,Presentation}` | Data・GRDB・SQL・デバイス API 直接アクセス |
| `Shared` | 複数オーナーが使う小部品のみ（`DesignSystem/Components`） | 機能ロジック |

- View は描画・UI 一時状態・型付き Action 送出のみ。Presentation が Action を Application 呼び出しへ変換する。
- iOS と macOS の画面は別ツリー・別型とし、共有 View 内の大きな `#if os()` 分岐は禁止する。同じロジックを両 OS にコピーせず、ロジックと汎用部品だけを共通化する。
- 副作用（時刻・ID・永続化・通信・デバイス）はポート経由で注入する。デバイス入力は use case 経由で永続化・表示・分析へ流し、Raw ログは派生分析結果と独立に保持する。
- 失敗（未接続・モデル不在・推論失敗等）を成功や空データに潰さない。「接続済み」等の表示は state の裏付けがある時だけ行う。
- Feature 間は具象型に依存しない。横断ワークフローは所有 Feature を1つ決め、Domain 型か狭いポートで連携する。
- `Helpers` / `Utils` / `Common` / 広い `Manager` は作らない。新 Feature やトップレベルディレクトリを作成する前にユーザーへ計画を提案・合意を得る。
- `RecordingSessionLiveActivity/`（Live Activity の拡張 target）は Platform 層と同じ扱いとし、描画だけを置いて業務ルール・Data・デバイスへ直接触れない。1ファイル1型で `RecordingSessionLiveActivity` を接頭辞にする。

## 段階的なモジュール化

業務のまとまり（コンテキスト）ごとに、ローカル Swift Package `Packages/` のモジュールへ少しずつ移す計画がある。進め方のルール・対応表・順番・状態は `Documentation/MODULARIZATION_PLAN.md` を正とする。状態が「未着手」のコンテキストの型は移さない。準備やモジュールへの移動に着手する時は、先に同文書の「進め方のルール」を読む。

## 画面の分割とフォルダ構成（単一責任）

型もファイルも「変更理由は1つ」で分け、View に判定・整形・文言選択を溜めない。新規画面と、分割・改修で手を入れる画面に適用する（既存画面は触る時に段階的に移行）。

- **1画面 = 1フォルダ**: 複数ファイルに分ける画面は `Platform/<OS>/Features/<F>/Views/<画面名>/`（OS 接頭辞と `View` 接尾辞を除いた名前。例: `Views/ConnectionHistory/`）。1ファイルで収まる画面は `Views/` 直下でよい。
- フォルダには画面ルート（`<OS接頭辞><画面名>View.swift`）とその画面専用の部品 View だけを置く。部品も1ファイル1型とし、画面名を接頭辞に持つ（例: `MacOSConnectionHistoryHeroCard.swift`）。
- 画面ルートは部品の配置・ナビゲーション・alert/sheet の接続・Action 送出だけを担う。部品 View は描画に必要な値と Action 送出クロージャだけを受け取る（画面全体の state を渡すのは複数項目を読む部品に限る）。
- 表示ロジックは SwiftUI を import しない純粋型へ分離する:
  - iOS / macOS 共通の判定・整形・文言キー・alert 内容: `Application/Features/<F>/State/`（ローカライズキーは `String` で返し、View 側で `LocalizedStringKey` に変換）。
  - 片方の OS のみの表示ロジック: `Platform/<OS>/Features/<F>/Presentation/`。
- 複数画面で使う部品の配置: 同一 Feature・同一 OS 内は `Views/Components/`、Feature / OS をまたぐ場合は機能知識を持たない汎用部品として `Shared/DesignSystem/Components/`。
- 目安: View ファイルは250行程度まで。超えたら分割を検討する。
- テスト: 分離した純粋型は公開メソッド・計算プロパティごとに分岐と境界値を網羅する。SwiftUI の `body` は対象外とし、判定を純粋型へ出して検証する。

## Feature 一覧（Application と Platform で同名）

- `Authentication`: Apple サインイン・資格復元・アクセスゲート
- `Settings`: アカウント設定と端末間同期（接続設定は除く）
- `DeviceConnection`: アダプター探索・接続・切断・接続設定
- `VehicleManagement`: 車両の識別・登録・プロフィール・画像・同期・選択
- `Maintenance`: 整備記録・写真・同期
- `LiveTelemetry`: リアルタイム表示
- `Logging`: 取得セッション開始・記録・終了
- `LogHistory`: 記録済みログ照会
- `Analysis`: 記録ログの分析実行と結果
- `RoadRegulation`: 交通規制データの取得・保存・検索と走行の突き合わせ

## コード規約

- **全コード共通の複雑さ上限**（`Tools/CodeMetrics/` が判定。詳細仕様は `Tools/CodeMetrics/README.md`）:
  - 1関数あたり: 循環的複雑度 10、認知的複雑度 15、制御構造のネスト 3段、80行（計算プロパティと SwiftUI の `body` を含む）
  - 1ファイルあたり: 関数 20個、500行、1行 160文字
- 宣言には日本語の `///` DocC を記述し、メソッドには `責務:` の一文を含める。
- 1ファイル1主要型、ファイル名 = 主要宣言名（例: `XxxUseCase`、`GRDBXxxRepository`、`XxxState` / `XxxAction`）。プラットフォーム固有型は `IOS` / `MacOS` 接頭辞を付ける。
- テストは本番パスをミラーする（`ProjectZD8/<path>/Foo.swift` → `ProjectZD8Tests/<path>/FooTests.swift`）。
- UI 文字列は `Resources/Localization/Localizable.xcstrings` に集約する。UI 寸法は `MacOSAppShellMetrics` / `IOSLoginMetrics` 等の Metrics 型に集約する。
- アクセント色はシアン。オレンジは警告・ピーク用の小さな強調のみに使用する。

## 設計・レビュー時の横断チェック基準

グローバルルール（計画作成・計画レビュー・製造後レビュー）を補完する本リポジトリ固有の重点確認観点。新規実装・改修時は以下を必ず確認する。

- **OS ライフサイクル・バックグラウンド制約**:
  - iOS バックグラウンド起動（BLE 状態復元・BGTask）時に View の `.onAppear` 依存で認証・設定・車両一覧・履歴の配線が抜けないか。
  - `Task.sleep` 待機中のバックグラウンドサスペンド、ActivityKit の前面制約、カメラ / PhotosPicker 戻り時の `scenePhase == .active` 発火による意図しない再同期が起きないか。
- **分散同期（CloudKit）・削除の原子性と整合性**:
  - 削除済み ID（墓石）を同期・アップロードの双方で必ず除外し、削除済みデータが復活しないか。
  - 関連バイナリ（写真・軌跡）の物理削除はカタログ／メタデータ確定後に行い、途中失敗でデータが永久消失しないか。
  - 保存失敗前にローカルキャッシュ（`UserDefaults` 等）を先行書き換えしないか。SQLite 外部キー制約（`ON DELETE CASCADE` 等）がローカルキャッシュ解放と矛盾しないか。
- **非同期タスク競合・編集保護・クリーンアップ**:
  - アカウント切替・ログアウト・リモート失効・キャンセル時に進行中タスクのキャンセル・世代管理・取得停止（ドレイン）が消去処理より先に完了するか。
  - 編集中の画面で `.onChange` や前面復帰同期により未保存ドラフトが上書き・消失しないか。エラー状態（`failureKey` / `syncPhase == .failed`）が UI に必ず表示され、無関係な画面（Home 等）を乗っ取らないか。
- **iOS / macOS 配線対称性とカスケード影響**:
  - `IOSApplicationRoot` と `ApplicationRootAssembly`、および iOS / macOS 各 View（`.onAppear` / `.onDisappear` / エラー表示 / 戻る遷移）の配線に意図しない欠落がないか。
  - 車両削除・セッション削除・アカウント削除・状態変更時に、他 Feature（`Maintenance` / `LogHistory` / `LiveTelemetry` / `Live Activity` / `VehiclePIDCapability` / `BGTask`）に孤立データや残留状態が生じないか。

## 見つけにくい場所

- **DB スキーマ / マイグレーション**: `Data/Persistence/GRDB/Database/ProjectZD8DatabaseMigrator.swift`（PID シード: `StandardOBDPIDSeed.swift`、`ZD8OBDPIDSeed.swift`）
- **代替 Repository**: `Unavailable*` Repository = DB 準備不可時に明示的失敗を返す代替、`Demo*` = デモモード用
- **ELM327 / トランスポート**: `Data/Devices/OBD/`。トランスポートは macOS `Data/Devices/Serial/`、iOS `Data/Devices/OBD/` と `Data/Devices/IOS*`
- **取得証跡**: Domain `ConnectionSessionAcquisition*` / GRDB `ConnectionSessionAcquisition*Record`

## 車両変化検知

- 仕様・計画ドキュメントは `Documentation/VEHICLE_CHANGE_DETECTION_*.md`（要件の正は `..._REQUIREMENTS.md`）。
- オフライン品質ツール `Tools/VehicleChangeDataQuality/` は Python 標準ライブラリのみで実装し、製品コード非依存を維持する。
- 「Prompt A〜F」は段階名（A = 実ログ監査、B = 特徴量/スコア仕様、C = macOS MLX spike、D = 回顧的モデル評価、E = 本番統合計画、F = 統合実施）。C 以降は no-go、解除条件は `..._ACQUISITION_AND_COLLECTION_PLAN.md` §9 を参照。
