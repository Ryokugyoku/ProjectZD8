# ArchitectureTests（静的アーキテクチャ検査）

`AGENTS.md` のアーキテクチャ依存ルールおよび `Documentation/MODULARIZATION_PLAN.md` の段階的モジュール化ルールを機械的に検証するツール。ローカルの完了前検証と CI（`.github/workflows/tests.yml` の `script-tests` ジョブ）から実行する。この文書を仕様の正とする。

- **実行環境**: Python 3.9 以上（**Python 標準ライブラリのみ**で動作し、外部パッケージ依存を持たない）
- **配置**: `Tools/ArchitectureTests/`（パッケージ `architecture_tests/`、CLI 入口 `check_architecture.py`、単体テスト `Tests/`）
- **独立性**: 製品コード（`ProjectZD8` / `Packages` / `RecordingSessionLiveActivity`）に一切依存しない。

---

## 1. ルール A: 層の `import` 禁止ルール

対象ディレクトリ配下の全 `.swift` ファイルを（`#if os(...)` 等の条件コンパイル分岐に関わらず静的に）走査し、所属層で禁止されたモジュールの `import` を検出する。

### 1.1 対象パスと適用層

| 対象パス（リポジトリ相対） | 適用層 | 備考 |
| :--- | :--- | :--- |
| `ProjectZD8/Domain/` | `Domain` | アプリ本体の共有ドメイン層 |
| `Packages/Sources/ZD8Domain/` | `Domain` | `Packages/Sources/ZD8*` より先に完全一致で `Domain` として判定する |
| `ProjectZD8/Application/` | `Application` | アプリ本体のユースケース・状態管理層 |
| `Packages/Sources/ZD8*`（`ZD8Domain` 以外） | `Application` | 移行済みコンテキストモジュール（`Packages/Tests/` は検査対象外） |
| `ProjectZD8/Data/` | `Data` | 永続化・通信・デバイスアダプタ層 |
| `ProjectZD8/Platform/` | `Platform` | iOS / macOS の View・Presentation・AppShell 層 |
| `RecordingSessionLiveActivity/` | `Platform` | `AGENTS.md` に準拠して Platform 層と同等に扱う |

### 1.2 層ごとの禁止モジュール

- **`Domain`（禁止リスト方式）**:
  - **UI / 永続化 / デバイス / 外部境界フレームワーク**:
    `SwiftUI`, `GRDB`, `SwiftData`, `SQLite3`, `UIKit`, `AppKit`, `CloudKit`, `CoreBluetooth`, `ActivityKit`, `BackgroundTasks`, `Charts`, `PhotosUI`, `Combine`, `WeatherKit`, `FoundationModels`, `IOBluetooth`, `IOKit`, `Security`, `AuthenticationServices`, `UserNotifications`, `CoreLocation`, `ImageIO`, `CryptoKit`
  - **他コンテキスト逆依存の禁止**:
    `Documentation/MODULARIZATION_PLAN.md` から読み取ったコンテキストモジュール（`ZD8Account`, `ZD8Vehicle`, `ZD8DrivingEnvironment`, `ZD8SessionReview`, `ZD8Acquisition`, `ZD8RoadRegulation`）および `ZD8Domain` 以外の `ZD8*` モジュールを禁止する。
- **`Application`**:
  - `SwiftUI`, `GRDB`, `SwiftData`, `SQLite3`, `UIKit`, `AppKit`, `CloudKit`, `CoreBluetooth`, `ActivityKit`, `BackgroundTasks`, `Charts`, `PhotosUI`, `IOBluetooth`, `IOKit`, `AuthenticationServices`, `UserNotifications`, `WeatherKit`, `FoundationModels`, `CoreLocation`, `ImageIO`
  - **設計上の境界根拠（`Combine` / `CryptoKit` / `Security` を禁止しない理由）**:
    `Domain` 層は純粋なドメインモデル・ポリシー層として `Combine`・`CryptoKit`・`Security` まで厳格に禁止している一方、`Application` 層はユースケースや非同期状態連携・認証関連（`Authentication`）等の協調を担うため、UI・永続化・ハードウェア/OS デバイス境界フレームワークのみを禁止対象とし、将来コンテキストモジュール内での利用余地を残している。
- **`Data`**:
  - `SwiftUI`, `AppKit`, `UIKit`, `Charts`, `PhotosUI`
- **`Platform`**:
  - `GRDB`, `SwiftData`, `SQLite3`

### 1.3 Swift `import` パーサー仕様

偽陽性・偽陰性を防ぐため、状態遷移型字句スキャナにより以下を正確に扱う。

- **スキップ対象**:
  - 単一行コメント `// ...`
  - ネスト可能なブロックコメント `/* /* ... */ */`（ブロックコメント直後の同一行 `import` も認識）
  - 通常文字列 `"..."`・複数行文字列 `"""..."""`・Raw 文字列 `#"..."#` / `##"""..."""##`（`#` の個数一致判定、および `\#(...)` 等の対応個数一致の文字列補間式を括弧バランス追跡でスキップ）
  - バッククォート識別子 `` `import` ``（キーワード `import` として扱わない）
- **抽出対象**:
  - 文境界（ファイル先頭・改行・`;`・`#if` / `#else` / `#elseif` / `#endif` 等のディレクティブ行後）に出現する修飾子列＋`import` 宣言。
  - 修飾子・属性（`@testable`, `@_exported`, `@preconcurrency`, `@_implementationOnly`, `@_spi(...)`, `public`, `internal`, `private`, `fileprivate`, `package`）は `import` との間に改行を挟んでも認識する。
  - 種別キーワード（`typealias`, `struct`, `class`, `enum`, `protocol`, `let`, `var`, `func`, `operator`）を含む宣言（例: `import struct Foo.Bar`）からルートモジュール名（`Foo`）と行番号を抽出する。
  - `func importData()`, `let \`import\` = 1`, `obj.import`, `import:` 等は除外する。

### 1.4 許可例外リストと陳腐化検知（`RULE_A_STALE_EXCEPTION`）

正当な OS 境界等のためやむを得ず禁止モジュールを `import` する場合のみ、理由付き `ImportException` として登録する。

- **登録済み例外**:
  - `ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift` — `UIKit`（`#if os(iOS)` で `UIApplication.shared.isIdleTimerDisabled` を制御するデバイス境界アダプタのため）
- **陳腐化検知**:
  - 登録済みファイルが存在しない、または対象ファイルから該当モジュールの `import` が削除された場合は、`RULE_A_STALE_EXCEPTION` として違反（終了コード `1`）を報告し、不要例外の放置を防ぐ。

---

## 2. ルール B: 移行済み領域への `.swift` 配置禁止ルール

`Documentation/MODULARIZATION_PLAN.md` を単一の正（Single Source of Truth）として読み込み、移行完了領域に `.swift` ファイルが存在しないことを検証する。

- **セクション境界制御**: `## 準備(一度だけ)` および `## コンテキストと移す順番` 見出しから次の `## ` 見出し手前までの最初のテーブルのみを解析し、`## 状態の意味` テーブルの誤読を防ぐ。
- **セル正規化**: 各セルの前後空白および Markdown 装飾（`**...**`, `__...__`, `` `...` ``）を除去したうえで完全一致判定する。
- **判定ルール**:
  1. `## 準備(一度だけ)` の手順 `0-3` が `完了` の場合、`ProjectZD8/Domain/` 配下に `.swift` ファイルが 1 件でも存在すれば `RULE_B_DOMAIN_NOT_EMPTY` とする。
  2. `## コンテキストと移す順番` で状態が `移行済み` または `完了` のコンテキストについて、`含む Feature` をカンマ分割した各 `<Feature>` の `ProjectZD8/Application/Features/<Feature>/` 配下に `.swift` ファイルが 1 件でも存在すれば `RULE_B_MIGRATED_FEATURE_NOT_EMPTY` とする（状態が `未着手` または `移行中` の場合は残存を許容する）。
- **フェイルセーフ**: 計画書不在、必須セクション・必須列欠落、テーブル破損、未知の状態値、または安全な識別子形式（`^[A-Za-z][A-Za-z0-9_]*$`）に反する Feature / モジュール名が検出された場合は、サイレント通過を禁止しエラー終了コード `1` を返す。

---

## 3. 入力・パス走査の安全性

- **ルート解決**: `check_architecture.py` の配置位置からリポジトリルートを解決する（テスト用途に限り環境変数 `ARCHITECTURE_TESTS_ROOT` で上書き可。実在ディレクトリでない場合は終了コード `1`）。
- **越境防止**: 走査するディレクトリおよび `.swift` ファイルは `resolve_inside` により `realpath` がルート配下にあるもののみ処理し、シンボリックリンクによるルート外参照を排除する。`.build` / `.swiftpm` / `.git` / `DerivedData` は走査から除外する。

---

## 4. コマンド・終了コード・カバレッジ確認

```sh
# リポジトリ全体のアーキテクチャ検査
python3 Tools/ArchitectureTests/check_architecture.py

# 詳細出力（検査ファイル数表示）および JSON 出力
python3 Tools/ArchitectureTests/check_architecture.py --verbose
python3 Tools/ArchitectureTests/check_architecture.py --format json

# 単体テスト実行
python3 -m unittest discover -s Tools/ArchitectureTests/Tests -v
```

- **終了コード**:
  - `0`: 違反 0 件で合格
  - `1`: アーキテクチャ違反検出、陳腐化例外検出、計画書パースエラー、または設定エラー
- **カバレッジ実測方針**:
  - ツール本体に外部依存を追加しない方針のため `requirements.txt` は設けない。
  - ローカル環境に `coverage` がある場合は `python3 -m coverage run --branch -m unittest discover -s Tools/ArchitectureTests/Tests && python3 -m coverage report -m --include="Tools/ArchitectureTests/architecture_tests/*"` により行網羅・分岐網羅を実測する。
  - `coverage` 未導入環境では一時仮想環境で `coverage` を実行するか、標準ライブラリ `trace`（`python3 -m trace --count`）による行網羅実測と単体テスト分岐観点マトリクス監査を組み合わせて確認する（`trace` 単体では分岐網羅は計測できない点に留意する）。
