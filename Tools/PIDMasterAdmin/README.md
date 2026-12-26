# PID Master Admin CLI（`Tools/PIDMasterAdmin/`）

ProjectZD8 / RevTorque Insight の CloudKit Public DB（コンテナ: `iCloud.Ryokugyoku.ProjectZD8`）に投稿されたコミュニティ PID 候補（`CommunityPIDSubmission`）と信頼性報告（`PIDReliabilityReport`）を審査・検証し、公式マスタ（`PIDMasterDefinition`）へ昇格するための管理者向け CLI ツールです。

Python 標準ライブラリのみで構成され、製品ターゲット（`ProjectZD8` / `ZD8Domain`）へ直接依存しません。

## 設計方針（A2・SF-1）

- **通知・管理者機能のアプリ本体除外（A2）**:
  - アプリ本体（`ProjectZD8`）には Push 通知 Entitlement（`aps-environment`）、`UIBackgroundModes: remote-notification`、`CKQuerySubscription` 登録コード、およびアプリ内管理者トグルを一切持たせません。
  - 管理者による審査・承認・公式マスタ昇格は、本 CLI（`Tools/PIDMasterAdmin/` + `xcrun cktool`）および CloudKit Console に一本化します。
- **検証ロジックの一元化（SF-1）**:
  - 数式安全性評価・`CanonicalMetricCatalog` 契約・信頼性スコア算出（`PIDReliabilityScoringPolicy`）・昇格適格性判定（`PIDPromotionEligibilityPolicy`）を Python へ二重実装しません。
  - `Tools/PIDMasterAdmin/Verifier` の Swift 検証ランナーを subprocess JSON I/O で呼び出し、`ZD8Domain` の正本ポリシーを直接実行して判定します。

## 管理者トークンの非コミット保管ルール

CloudKit トークンをリポジトリ内へコミット・配置することは禁止です。以下のいずれかの非コミット経路で供給してください。

1. **既定ファイルパス（推奨）**:
   ```sh
   mkdir -p ~/.config/projectzd8
   chmod 700 ~/.config/projectzd8
   # CloudKit Console / cktool save-token で取得したトークンを保存
   chmod 600 ~/.config/projectzd8/cktool.token
   ```
2. **明示パス指定**: `--token-file /path/outside/repo/cktool.token`
3. **環境変数**: `CLOUDKIT_USER_TOKEN` または `CLOUDKIT_MANAGEMENT_TOKEN`

CLI は `xcrun cktool` 起動時に `--token` コマンドライン引数を使わず、子プロセス環境変数 `CLOUDKIT_USER_TOKEN` 経由で渡します（プロセス一覧への露出防止）。

## 前提準備（Swift 検証ランナーのビルド）

```sh
swift build --package-path Tools/PIDMasterAdmin/Verifier -c release
```

任意のビルド済み実行ファイルを使う場合は `--verifier-bin /path/to/PIDMasterVerifier` を指定します。

## 審査 → 昇格手順

### 1. 審査待ち投稿の一覧・異常検知・禁止パターン確認（`review`）

```sh
python3 Tools/PIDMasterAdmin/pid_master_admin.py \
  --environment production \
  review --status pending --with-verifier
```

`review` は以下を検査します:
- **NS-5 禁止外部参照・生コマンド・制御文字検査**: `github.com/obdb`、`raw.githubusercontent.com/obdb`、`obdb.org`、`\bobdb\b` 等の単語境界／ドメイン正規表現、ELM327/STN 生コマンド（`ATZ`/`ATSH`/`ATCRA`/`STPX` 等）、および制御文字を検出します（`"AT"` 車種表記や `"at 3000rpm"` 等への誤検知を回避）。
- **MF-2 / C-5 異常検知警告**:
  - `future_timestamp_skew`: `reportedAt > now + 24h`（集計除外対象）の未来日時報告を警告。
  - `same_reporter_burst`: 同一 `reporterFingerprint` の 60 分以内 3 件以上の連続投稿を警告。
  - `coordinated_fingerprint_burst`: 10 分以内の 5 指紋以上の集中投稿（Sybil 疑い）を警告。
  - `non_success_reference_meter_claim`: `successValid` 以外での参照器確認フラグを警告。

### 2. 単一投稿の適格性検証（`verify`）

```sh
python3 Tools/PIDMasterAdmin/pid_master_admin.py \
  --environment production \
  verify --submission-record-name csub-xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
```

ローカル JSON を使ったオフライン検証も可能です:

```sh
python3 Tools/PIDMasterAdmin/pid_master_admin.py \
  verify \
  --submission-file /path/to/submission.json \
  --reports-file /path/to/reports.json \
  --verifier-bin /path/to/PIDMasterVerifier
```

適格（`eligible == true` かつ禁止違反なし）であれば終了コード `0`、不適格時は `2` を返します。

### 3. 公式マスタへの 2 ステップ昇格（`promote`）

```sh
python3 Tools/PIDMasterAdmin/pid_master_admin.py \
  --environment production \
  promote \
  --submission-record-name csub-xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx \
  --revision 12
```

- 異常検知警告が存在する場合は安全のため中断します。内容を精査した上で昇格する場合は `--acknowledge-warnings` を付与してください。
- 昇格処理は以下の**非原子 2 ステップ**で順番に実行されます:
  1. **Step 1**: `PIDMasterDefinition` へ `originKind = "communityApproved"`、`verificationStatus = "verified"`、`approvedFormulaDigest` を設定して `pidm-<SHA256>` を upsert。
  2. **Step 2**: `CommunityPIDSubmission` の `reviewStatus = "approved"`、`promotedRevision`、`approvedFormulaDigest` を更新。

## 2 ステップ途中失敗時の冪等リカバリ手順（SF-1）

Step 1 成功後にネットワーク障害やツール制約等で Step 2 が失敗した場合（終了コード `3`、`completed: false`）、以下のように安全にリカバリできます。

1. **Step 1 が既に完了していることの把握**:
   - `PIDMasterDefinition` 側には `pidm-<SHA256>`（同一 `vehicleModelCode`・`revision`・`approvedFormulaDigest`）が既に存在するため、クライアント端末は正しい公式定義を受信可能な状態です。
2. **Step 2 の反映（必要な場合）**:
   - 現行 `xcrun cktool` に `update-record` サブコマンドがない場合は、出力された `recoveryHint` に従い CloudKit Console で対象 `CommunityPIDSubmission`（`csub-...`）の `reviewStatus = "approved"`、`promotedRevision`、`approvedFormulaDigest` を更新します。
3. **同一コマンドの再実行による冪等整合確認**:
   - 同じ `promote --submission-record-name ... --revision ...` コマンドをそのまま再実行します。
   - **Step 1** は既存の同一 `recordName`・`approvedFormulaDigest`・`revision` を検知して `skipped_existing` として安全に通過し、重複レコードを作りません。
   - **Step 2** は目標状態への更新完了を確認して `skipped_already_approved` を返し、`completed: true`（終了コード `0`）で収束します。

## テスト実行

```sh
python3 -m unittest discover -s Tools/PIDMasterAdmin/Tests -v
```
