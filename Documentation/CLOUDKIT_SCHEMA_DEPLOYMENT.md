# CloudKit スキーマの本番反映

TestFlight 版と App Store 版は CloudKit の**本番環境**を使う。本番環境では、レコード種別・フィールド・インデックスがアプリからの保存で自動作成されない。開発環境で動いていても、本番スキーマへ反映していない種別への保存は次のエラーで必ず失敗する。

```
"Invalid Arguments" (12/2006); server message = "Cannot create new type <種別> in production schema"
```

コンテナは `iCloud.Ryokugyoku.ProjectZD8`、データベースは原則 private（共通 PID マスタ配信用の `PIDMasterDefinition` のみ public）、ゾーンは既定ゾーン。

## いつ反映するか

次のどれかを含む変更を main へ入れたら、**TestFlight へ出す前に**本番スキーマへ反映する。

- レコード種別を足した。
- 既存の種別にフィールドを足した。
- クエリの条件や並び順に使うフィールドを足した(インデックスが要る)。

反映していない間は、その種別を使う機能が TestFlight 版で失敗する。削除済みの印(`AccountDeletionMarker`)が未反映だった時は、アカウント削除がクラウドのデータを消した後で止まり、ログアウトされなかった。

## コードが使うレコード種別

下の表はコード(`ProjectZD8/Data/Network/CloudKit/`)から書き起こしたもので、CloudKit Console の実際のスキーマと照合していない。種別・フィールドを変えたら同じ PR でこの表も更新する。

| レコード種別 | フィールド(型) | クエリ | 定義している型 |
| --- | --- | --- | --- |
| `ConnectionSessionRawLog` | `accountFingerprint`(String)、`sessionID`(String)、`manifestDigest`(String)、`payloadFormatVersion`(Int64: `2` または `3`)、`payloadAsset`(Asset) | `accountFingerprint ==` | `CloudKitConnectionSessionTransferRepository` |
| `ConnectionSessionMetadata` | `accountFingerprint`(String)、`sessionID`(String)、`manifestDigest`(String)、`payloadFormatVersion`(Int64: `2` または `3`)、`metadataData`(Bytes)、`endedAt`(Date/Time) | `accountFingerprint ==` | 同上 |
| `ConnectionSessionMacReceipt` | `accountFingerprint`(String)、`sessionID`(String)、`manifestDigest`(String)、`deviceID`(String)、`deviceName`(String)、`importedAt`(Date/Time) | `accountFingerprint ==` | 同上 |
| `ConnectionSessionDeletion` | `accountFingerprint`(String)、`sessionID`(String) | `accountFingerprint ==` | 同上 |
| `ConnectionSessionLocationTrack` | `accountFingerprint`(String)、`sessionID`(String)、`payloadFormatVersion`(Int64)、`manifestDigest`(String)、`sampleCount`(Int64)、`eventCount`(Int64)、`payloadAsset`(Asset) | `accountFingerprint ==` | `ConnectionSessionLocationTrackRecordMapper` |
| `ConnectionSessionDrivingEnvironment` | `accountFingerprint`(String)、`sessionID`(String)、`payloadFormatVersion`(Int64)、`manifestDigest`(String)、`fetchedAt`(Date/Time)、`payloadAsset`(Asset) | `accountFingerprint ==` | `DrivingEnvironmentSnapshotPayload` / `CloudKitDrivingEnvironmentSnapshotRepository` |
| `VehicleCatalog` | `catalogAsset`(Asset)、`updatedAt`(Date/Time) | なし(レコードIDで取得) | `CloudKitVehicleRemoteStore` |
| `MaintenancePhoto` | `accountFingerprint`(String)、`photoID`(String)、`photoAsset`(Asset) | `accountFingerprint ==` | `CloudKitMaintenancePhotoRemoteStore` |
| `MaintenanceCatalog` | `catalogAsset`(Asset)、`updatedAt`(Date/Time) | なし(レコードIDで取得) | `CloudKitMaintenanceRemoteStore` |
| `AccountDeletionMarker` | `deletedAt`(Date/Time) | なし(レコードIDで取得) | `CloudKitAccountDeletionMarkerStore` |

「クエリ」が `accountFingerprint ==` の種別は、`accountFingerprint` に Queryable インデックスが要る。インデックスは開発環境でも自動では作られないので、Console で足す。

※ **旧クライアント互換注意（`payloadFormatVersion` 2 / 3）**: 拡張 PID（16bit DID・送信ヘッダー・Service `0x22`）を含むセッションは `payloadFormatVersion = 3` で保存される。`payloadFormatVersion == 2` のみを読む旧バージョンアプリでは `v3` セッションは一覧同期・取得時にスキップされる（エラーにはならず非表示となる）。

### Public Database（共通 PID マスタ配信・コミュニティ投稿・信頼性報告）

`publicCloudDatabase`（既定ゾーン、iCloud 未サインイン端末からも読取可能）に以下のレコード種別を配置する。

- **`PIDMasterDefinition`**: クライアントアプリからは**読取専用**とし、レコード投入・昇格更新は管理ツール（`Tools/PIDMasterAdmin/` + `cktool` / CloudKit Console）経由で行う。
  - **Security Roles（必須設定）**: `_world` = **Read のみ**、`_icloud` = **Create / Write 不可**（一般ユーザーからの書込み・改ざんを構造的に禁止）。
  - **`recordName` 生成規則**: 8 列正規化 `definitionKey` の SHA-256 を用いた `pidm-<小文字16進SHA-256>`（上書き更新時の重複防止）。
  - **クエリ条件**: `vehicleModelCode == %@ AND revision > %lld`（`ORDER BY revision ASC`）。
- **`CommunityPIDSubmission`**: コミュニティ独自 PID 投稿候補（アプリ本体に `aps-environment` / `CKQuerySubscription` は持たず、管理 CLI で審査・昇格する）。
  - **Security Roles（必須設定）**: `_world` = **Read のみ**、`_icloud` = **Create のみ**（**`_creator` への Write / Delete は絶対付与しない**。Update / Delete は管理者ロールのみ）。
  - **`recordName` 生成規則**: `csub-<小文字UUID>`（先行作成スクワッティング防止。重複判定は `submissionDigest` クエリ＋管理 CLI 審査）。
  - **クエリ条件**: `vehicleModelCode == %@`、`reviewStatus == %@`（`ORDER BY submittedAt DESC`）、`submissionDigest == %@`。
- **`PIDReliabilityReport`**: 実車検証に基づく追記専用の信頼性報告。
  - **Security Roles（必須設定）**: `_world` = **Read のみ**、`_icloud` = **Create のみ**（追記専用、`_creator` Write / Delete 不可）。
  - **`recordName` 生成規則**: `prep-<小文字UUID>`（同一報告者からの再報告を追記で許可し、集計時に最新 `reportedAt` 1 件を採用）。
  - **クエリ条件**: `definitionKey == %@ AND reportedFormulaDigest == %@ AND reportedAt >= %@ AND reportedAt <= %@`（`ORDER BY reportedAt DESC`、上限 `now + 86_400` 秒［+24 時間スキュー許容］）。

| レコード種別 | フィールド(型) | 必須インデックス | 定義している型 |
| --- | --- | --- | --- |
| `PIDMasterDefinition` | `vehicleModelCode`(String)、`revision`(Int64)、`service`(Int64)、`pid`(Int64)、`header`(Int64)、`responseHeader`(Int64)、`canonicalMetricKey`(String)、`transmissionType`(String)、`modelYearFrom`(Int64)、`modelYearTo`(Int64)、`vinPrefix`(String)、`nameKey`(String)、`requiredByteCount`(Int64)、`formula`(String)、`unit`(String)、`minimumValue`(Double)、`maximumValue`(Double)、`priority`(Int64)、`pollingTier`(String)、`verificationStatus`(String)、`isDeprecated`(Int64)、`originKind`(String: `"officialAdmin"` または `"communityApproved"`)、`approvedFormulaDigest`(String)、`sourceURI`(String)、`summaryKey`(String)、`highValueKey`(String)、`lowValueKey`(String)、`correlationKey`(String) | `vehicleModelCode`: Queryable<br>`revision`: Queryable, Sortable | `CloudKitPublicPIDMasterStore` |
| `CommunityPIDSubmission` | `submissionID`(String)、`submissionDigest`(String)、`reporterFingerprint`(String)、`vehicleModelCode`(String)、`service`(Int64: `0x21`/`0x22`)、`pid`(Int64: `0x21` は `<= 255`)、`header`(Int64)、`responseHeader`(Int64)、`canonicalMetricKey`(String)、`category`(String)、`transmissionType`(String)、`modelYearFrom`(Int64)、`modelYearTo`(Int64)、`vinPrefix`(String)、`displayName`(String)、`notes`(String)、`requiredByteCount`(Int64)、`formula`(String)、`unit`(String)、`minimumValue`(Double)、`maximumValue`(Double)、`pollingTier`(String)、`sampleHexPayload`(Bytes)、`licenseAttestationVersion`(String)、`licenseAttestedAt`(Date/Time)、`reviewStatus`(String: クライアント送信時は `"pending"` 固定)、`promotedRevision`(Int64)、`approvedFormulaDigest`(String)、`submittedAt`(Date/Time) | `vehicleModelCode`: Queryable<br>`reviewStatus`: Queryable<br>`submittedAt`: Queryable, Sortable<br>`submissionDigest`: Queryable | `CloudKitCommunityPIDStore` |
| `PIDReliabilityReport` | `definitionKey`(String)、`vehicleModelCode`(String)、`reporterFingerprint`(String)、`reportedFormulaDigest`(String)、`reportOutcome`(String)、`hasReferenceMeterVerification`(Int64: `0` または `1`)、`observedSampleCount`(Int64)、`reportedAt`(Date/Time) | `definitionKey`: Queryable<br>`reportedFormulaDigest`: Queryable<br>`vehicleModelCode`: Queryable<br>`reportedAt`: Queryable, Sortable | `CloudKitCommunityPIDStore` |

## 反映の手順

1. 開発環境に種別を作る。Debug ビルドでその機能を1回動かせば、保存時に種別とフィールドが作られる。
2. [CloudKit Console](https://icloud.developer.apple.com/) でコンテナを開き、Development の Schema に種別・フィールド・必要なインデックス・Public DB の Security Roles（`_world` / `_icloud` / `_creator` Write・Delete 無効）があることを上の表と見比べる。
3. 「Deploy Schema Changes…」で差分を確かめ、本番へ反映する。
4. Production の Schema に種別があることを確かめる。
5. TestFlight 版でその機能を動かし、成功することを確かめる。

本番へ反映した種別とフィールドは削除できない。名前や型を変える時は、新しいフィールドを足す形にする。

## 反映漏れの確かめ方

TestFlight 版の macOS アプリを動かした Mac で、次のコマンドが本番スキーマに拒否された保存を返す。何も返らなければ、その時間内に拒否は起きていない。

```sh
/usr/bin/log show --last 1h --style compact --predicate 'process == "RevTorque Insight" AND subsystem == "com.apple.cloudkit" AND eventMessage CONTAINS "production schema"'
```

`log` は zsh の組み込みコマンドと名前が重なるので、`/usr/bin/log` と書く。

## スキーマ定義ファイル

リポジトリにスキーマ定義ファイル(`.ckdb`)は置いていない。Console の Schema 画面の「Export Schema」か、管理用トークンを保存した上での次のコマンドで書き出せる。

```sh
xcrun cktool export-schema --team-id Q6P6UR9XJG --container-id iCloud.Ryokugyoku.ProjectZD8 --environment production
```
