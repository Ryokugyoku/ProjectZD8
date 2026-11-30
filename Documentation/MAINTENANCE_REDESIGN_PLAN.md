# 整備記録の再設計 計画

整備画面(Feature `Maintenance`)を、汎用の入力欄から「作業の型 × 部品」ごとに必要な項目だけを出す形へ作り直す計画。仕様・段階・各段階の依頼内容の正とする。想定利用者は個人の DIY(業務向けの重い証跡は任意で使う)。

## 1. 仕様

### 1.1 記録の単位
- **整備記録**: 1回の作業。日付・走行距離・実施者(自分/店名)・費用合計・メモ・写真・状態(完了/作業中)を持つ
- **作業明細**: 記録の中の1行。作業の型 × 部品 × その部品の入力項目
- 軽整備/重整備の2択は廃止する。記録の重さ(`MaintenanceKind`)は明細の作業の型から自動で決める
- 表題は明細から自動で付ける。手で変えた場合はその表題を保つ

### 1.2 作業の型
| 型 | 主な流れ | 型が足す入力 |
| --- | --- | --- |
| 定期交換 `periodicReplacement` | 消耗品を交換して終わり | 部品ごとの項目、次回目安(距離/期間) |
| 点検・調整 `inspection` | 見て測って判定する。調整・清掃もここ | 判定(良好/要注意/要交換)。「要交換」から交換の明細を作れる |
| 部品交換・修理 `partReplacement` | 不具合や予防で部品を替える | 理由(故障/予防/強化)、出どころ(純正新品/社外新品/リビルト/中古/自作)、外した部品の扱い(廃棄/保管/売却/コア返却) |
| ユニット載せ替え `unitSwap` | エンジン・ミッション等を丸ごと替える | 出どころ、型式、シリアル番号、ユニット側の走行距離、コア返却、移植した補機、慣らし運転の距離 |
| オーバーホール `overhaul` | 分解→計測→部品交換→組立→始動確認 | 段階ごとのチェック、作業中の保存、計測値、内部部品の明細、ネジ記録(任意) |
| 取付・カスタム `installation` | 社外品の取り付け・設定変更・加工 | 取付位置、設定値、元に戻すための純正部品メモ |
| 不具合対応 `troubleshooting` | 症状→原因→処置 | 症状、発生条件、原因の見立て。処置は他の型の明細へつなぐ |

重い型は `unitSwap` と `overhaul`。

### 1.3 領域ツリー(領域 > 部位 > 部品)
部品 ID は `<領域>.<部位>.<部品>`。各領域に部位・部品とも `other` の「その他」(`<領域>.other.other`)を置く。

| 領域 ID | 名前 | 部位と部品(ID は snake_case) |
| --- | --- | --- |
| `engine` | エンジン | `lubrication`(engine_oil, oil_filter, oil_pump)/`intake`(air_filter, throttle)/`ignition`(spark_plugs, ignition_coils)/`fuel`(fuel_filter, injectors, fuel_pump)/`cooling`(coolant, radiator, water_pump, thermostat, hoses)/`top_end`(cylinder_head, camshafts, valves, head_gasket)/`bottom_end`(crankshaft, connecting_rods, pistons_rings, bearings)/`timing_accessory`(timing_belt_chain, accessory_belt, alternator, tensioner)/`forced_induction`(turbocharger, intercooler)/`assembly`(engine) |
| `drivetrain` | 駆動系 | `clutch`(disc, cover, release_bearing, fluid)/`transmission`(fluid, unit)/`differential`(oil, lsd, unit)/`shafts`(drive_shafts, cv_boots, propeller_shaft) |
| `chassis` | 足回り | `wheels`(tires, wheels)/`suspension`(dampers_springs, arms, bushings, hub_bearings)/`alignment`(alignment) |
| `brakes` | ブレーキ | `friction`(brake_pads, rotors, shoes)/`hydraulics`(fluid, calipers, hoses) |
| `steering` | ステアリング | `gear`(rack, tie_rods)/`power_steering`(fluid) |
| `electrical` | 電装 | `power`(battery)/`lighting`(bulbs)/`control`(sensors, ecu)/`wiring`(fuses_wiring)/`accessories`(aftermarket_electronics) |
| `air_conditioning` | 空調 | `refrigerant`(refrigerant, compressor)/`cabin`(cabin_filter) |
| `exhaust` | 排気 | `system`(muffler, catalytic_converter, oxygen_sensors, gaskets) |
| `body` | ボディ・内装 | `exterior`(wipers, glass, panels_paint)/`interior`(interior)/`underbody`(rust_proofing) |
| `electrified` | 電動車(HV/EV) | `high_voltage`(battery)/`drive`(motor, inverter) |

ツリーと部品ごとの入力項目は、コードの分岐ではなくデータの表(カタログ)として定義する。

### 1.4 部品ごとの入力項目の例
| 部品 | 項目 |
| --- | --- |
| エンジンオイル | 粘度(0W-16〜15W-50 から選択)、規格(API/ACEA の自由入力)、量(L)、フィルター同時交換、次回目安 5,000km/6か月 |
| タイヤ | 位置(左前/右前/左後/右後/スペア、複数選択)、サイズ、製造週、残り溝(mm)、空気圧(kPa) |
| ブレーキパッド | 前/後、交換前の残量(mm)、ローター同時交換 |
| バッテリー | 型式(例 55B24L)、CCA、交換前の電圧(V) |
| クランクシャフト | ジャーナル径(mm)、振れ(mm)、研磨の有無とアンダーサイズ、メタルの選定 |

メーカー・製品名・品番はすべての部品に共通で付ける。

### 1.5 画面の流れ
- 一覧の上に「記録する」ボタンを1つ置く。シートで「傷・へこみを記録」「よく使う作業」(最近使ったもの+定番)「領域から選ぶ」「自由に記録」を出す
- 入力画面は共通欄(日付・走行距離・実施者・費用)を上にまとめ、明細ごとに部品と作業の型に合った欄だけを出す。走行距離は直近のログの終了時の値を狭いポート経由で初期値にする
- 保存ボタンは必須項目が揃うまで押せず、足りない項目をその場で示す。キャンセル(未保存がある時)と削除は確認する
- 一覧のカードは作業の要約・距離・費用を出す。上部に「メンテナンス状況」(部品ごとの前回からの距離/日数と次回目安。期限が近いものはオレンジ)
- 部品ごとの交換履歴を見られる
- iPhone の写真はカメラと写真ライブラリから追加でき、説明を付けて明細に紐づけられる

### 1.6 ネジ記録(オーバーホール時だけ・任意)
- 部位ごとに本数・規定トルク・締め付け順・段階締め(例 30N·m→90°)を入れ、組立時はチェックリストで1本ずつ✓する(位置は番号で自動採番)
- 分解時と組立時の本数が合わない時は警告する。✓は取り消せる。写真は一覧から選ぶ

### 1.7 外装の傷・損傷の記録
- Maintenance の中に「損傷の記録」として置き、一覧では整備記録と同じ時系列に別アイコンで並べる
- 写真を撮る → 車の上面図で場所をタップ → 種類を選ぶ → 保存、の3〜4タップで終える
- 項目: 写真(複数)、場所(図の領域)、種類(ドアパンチ/飛び石/擦り傷/へこみ/割れ/塗装はがれ/その他)、大きさ(小/中/大、任意で cm)、発見日時と場所(自由入力)、原因(当て逃げ/自損/不明など)、メモ
- 状態は未修理 → 修理予定 → 修理済み。修理は「部品交換・修理」の整備記録とつなぐ
- 未修理の傷を車の図に点で出す。写真の撮影時刻は後から変えない。位置情報は自動で付けない

### 1.8 既存データの移行
記録の JSON に版番号 `schemaVersion` を付ける。版番号のない旧形式は読み込み時に新形式へ変換する(対応表は §3.3)。旧データを1件も読めなくしない。

新しい形式は `kind` キーを書かない。古いアプリは新しい形式を読めず同期に失敗するが、古い形式で上書きして新しい項目を消すことはない(PR 説明に書く)。

## 2. 段階
すべて同じブランチ・1本の PR にまとめる。各段階の終わりでビルドと、その段階までのテストが通る状態にする。

| 段階 | 内容 | 前提 | 状態 |
| --- | --- | --- | --- |
| 1 | Domain: カタログの型、新しい記録モデル、旧形式からの移行。既存の画面と状態は暫定の最小変更でビルドを保つ | — | 完了 |
| 2 | カタログのデータ表(§1.3 の全部品と §1.4 の項目、作業の型ごとの項目、既定の次回目安)とローカライズ。詳細は §4 | 1 | 完了 |
| 3 | Application: 入口(よく使う作業・ツリー選択)、明細の入力状態、表題の自動生成、入力チェック、未保存の確認、部品別履歴、メンテナンス状況、走行距離の初期値。`MaintenanceModel` を責務ごとに分ける。詳細は §5 | 2 | 完了 |
| 4a | 両 OS の画面が使う Application の追加(入力欄の並べ方、入力値の変換、写真データの追加)。詳細は §6.1 | 3 | 完了 |
| 4 | iOS 画面(1画面1フォルダ、カメラ/写真ライブラリ対応)。詳細は §6.2・§6.3 | 4a | 完了(画面は実機で確認) |
| 5 | macOS 画面(1画面1フォルダ)。詳細は §6.2・§6.4 | 4a(4と並行) | 完了(画面は実機で確認) |
| 4b | 両 OS の画面に残った変換・判定を Application へ移し、文言キーを統一して3言語で入れる。詳細は §6.6 | 4・5 | 完了 |
| 6 | オーバーホールの段階とネジのチェックリスト(§1.6)。詳細は §8 | 6b | 完了(画面は実機で確認) |
| 6b | 外装の傷・損傷の記録(§1.7)。詳細は §7 | 4b | 完了(画面は実機で確認) |
| 7 | 写真を記録から分けて同期(CloudKit の種別を足すので `CLOUDKIT_SCHEMA_DEPLOYMENT.md` を更新し、本番スキーマへの反映が必要)。詳細は §9 | 4・5 | 完了(本番スキーマへの反映と実機での同期の確認が必要) |

段階3以降の依頼文は、前の段階が終わった時点のコードを見てこの文書に足す。

## 3. 段階1の詳細

### 3.1 Domain の型
すべて `nonisolated`、`Equatable, Codable, Sendable`(列挙は `String` の raw value と `CaseIterable`)。宣言に日本語 DocC。

**値(`Domain/ValueObjects/`)**
- `MaintenanceWorkType`: `periodicReplacement, inspection, partReplacement, unitSwap, overhaul, installation, troubleshooting`。`var isHeavy: Bool`(`unitSwap`・`overhaul` が真)
- `MaintenanceCatalogPartID`: `rawValue: String`。1つの文字列として符号化する。`Hashable`
- `MaintenanceFieldID`: `rawValue: String`。`Hashable` と `CodingKeyRepresentable` に準拠し、辞書のキーにした時に JSON のオブジェクトとして符号化される。共通の定数 `partName, productName, manufacturer, partNumber, specification, quantity, quantityUnit, legacyComponent, legacyOperation`(raw value は同名の snake_case: `part_name` など)
- `MaintenanceFieldValue`: 列挙 `text(String)`, `number(Double)`, `choice(String)`, `choices([String])`, `flag(Bool)`
- `MaintenanceInterval`: `kilometers: Double?`, `months: Int?`
- `MaintenancePerformer`: 列挙 `selfService`, `shop(name: String)`
- `MaintenanceRecordStatus`: `completed, inProgress`
- `MaintenanceKind`(既存): `light, heavy` のまま残す。記録の重さの派生値として使う

**カタログ(`Domain/Entities/`)**
- `MaintenanceFieldOption`: `id: String`, `localizationKey: String`
- `MaintenanceFieldKind`: 列挙 `text`, `number(unitSymbol: String?)`, `choice([MaintenanceFieldOption])`, `multiChoice([MaintenanceFieldOption])`, `flag`
- `MaintenanceFieldDefinition`: `id: MaintenanceFieldID`, `localizationKey: String`, `kind: MaintenanceFieldKind`, `isRequired: Bool`
- `MaintenanceCatalogPart`: `id: MaintenanceCatalogPartID`, `localizationKey: String`, `workTypes: [MaintenanceWorkType]`, `fields: [MaintenanceFieldDefinition]`, `defaultInterval: MaintenanceInterval?`
- `MaintenanceCatalogSection`: `id: String`, `localizationKey: String`, `parts: [MaintenanceCatalogPart]`
- `MaintenanceCatalogArea`: `id: String`, `localizationKey: String`, `sections: [MaintenanceCatalogSection]`
- `MaintenanceCatalog`: `areas: [MaintenanceCatalogArea]`、`var allParts: [MaintenanceCatalogPart]`(ツリー順)、`func part(for id: MaintenanceCatalogPartID) -> MaintenanceCatalogPart?`、`func workTypeFields(for type: MaintenanceWorkType) -> [MaintenanceFieldDefinition]`(初期化時に `[MaintenanceWorkType: [MaintenanceFieldDefinition]]` を受け取る)。カタログ型は `Codable` 不要
- `MaintenanceStandardCatalog`(`Domain/Policies/`): `static let catalog: MaintenanceCatalog`。段階1では空(`areas: []`)の仮置き。段階2でデータを入れる

**記録(`Domain/Entities/`)**
- `MaintenanceWorkItem`(置き換え): `id: UUID`, `workType`, `partID: MaintenanceCatalogPartID?`(nil は自由記録), `customPartName: String`, `fieldValues: [MaintenanceFieldID: MaintenanceFieldValue]`, `nextDue: MaintenanceInterval?`, `cost: Decimal?`, `notes: String`, `photoIDs: [UUID]`。既定値つきイニシャライザ
- `MaintenanceRecord`(置き換え): `id`, `vehicleID`, `title`, `isTitleCustomized: Bool`, `performedAt`, `odometerKilometers`, `performer`, `totalCost: Decimal?`, `notes`, `status`, `workItems`, `photos`, `fastenerGroups`(既存の型のまま), `createdAt`, `updatedAt`, `deletedAt`。`var kind: MaintenanceKind`(明細に `isHeavy` の型があるか `fastenerGroups` が空でなければ `heavy`)。保存項目としての `kind` は削除
- 符号化: `schemaVersion: 2` を必ず書き、`kind` は書かない。復号: `schemaVersion` がなければ旧形式として §3.3 で変換、2 なら通常、3 以上は `DecodingError.dataCorrupted`
- `MaintenanceComponent` と `MaintenanceOperation` は削除し、旧形式の復号専用の `MaintenanceLegacyComponent` / `MaintenanceLegacyOperation`(raw value は旧と同じ)と、`MaintenanceLegacyRecordV1` / `MaintenanceLegacyWorkItemV1`(`Decodable` のみ。キーは旧 `MaintenanceRecord` / `MaintenanceWorkItem` と同じ)を置く
- `MaintenanceFieldValue`・`MaintenancePerformer` など関連値つき列挙の JSON は Swift が自動で作る形(例 `{"text":{"_0":"x"}}`、`{"selfService":{}}`)を保存形式として固定する。ケース名と関連値のラベルを変える時は `schemaVersion` を上げて変換を足す
- 変換は `MaintenanceLegacyRecordConverter`(`Domain/Policies/`)の `static func convert(_ legacy: MaintenanceLegacyRecordV1) -> MaintenanceRecord`

### 3.2 既存コードの暫定対応(段階3〜5で作り直す前提の最小変更)
- `MaintenanceRecordRecord` の `kind` 列は `record.kind.rawValue`(派生値)を書く。DB のマイグレーションは不要
- `MaintenanceEditorDraft` は新しい記録の項目を写す。`createRequested(MaintenanceKind)` は、軽なら `periodicReplacement`、重なら `partReplacement` の空の明細を1件入れて始める
- 画面の明細欄は、作業の型の選択、部品の選択(`MaintenanceStandardCatalog.catalog.allParts` と「自由記録」)、共通欄(`partName`・`productName`・`manufacturer`・`specification`・`quantity`・`quantityUnit` を `fieldValues` へ)、メモにする
- 作業の型のローカライズキー `maintenance.work_type.<snake_case>` を足し、使わなくなった `maintenance.component.*` と `maintenance.operation.*` を消す
- 触ったファイルの複雑さの既存超過(`MaintenanceModel.send` の循環的複雑度21、`MaintenancePresentationText` の30、`MacOSMaintenanceView` の長い行1)をこの段階で解消し、`baseline.json` から外す

### 3.3 旧形式からの変換表
**部品**(`MaintenanceLegacyComponent` → 部品 ID)

| 旧 | 新 | 旧 | 新 |
| --- | --- | --- | --- |
| engineOil | engine.lubrication.engine_oil | driveline | drivetrain.other.other |
| oilFilter | engine.lubrication.oil_filter | suspension | chassis.other.other |
| airFilter | engine.intake.air_filter | steering | steering.other.other |
| tires | chassis.wheels.tires | brakingSystem | brakes.other.other |
| brakePads | brakes.friction.brake_pads | exhaust | exhaust.other.other |
| auxiliaryBattery | electrical.power.battery | fuelSystem | engine.other.other |
| wipers | body.exterior.wipers | coolingSystem | engine.other.other |
| coolant | engine.cooling.coolant | electrical | electrical.other.other |
| transmissionFluid | drivetrain.transmission.fluid | airConditioning | air_conditioning.other.other |
| differentialFluid | drivetrain.differential.oil | safetySystem | electrical.other.other |
| sparkPlugs | engine.ignition.spark_plugs | highVoltageBattery | electrified.high_voltage.battery |
| belts | engine.timing_accessory.accessory_belt | tractionMotor | electrified.drive.motor |
| bulbs | electrical.lighting.bulbs | bodyFrame | body.other.other |
| engineAssembly | engine.assembly.engine | other | なし(`partID = nil`、`customPartName` に旧 `partName`) |
| transmission | drivetrain.transmission.unit | | |

**作業の型**(旧 `operation`、旧 `kind`、旧 `component` から)
- `replacement`: 部品が `engineAssembly` か `transmission` なら `unitSwap`。それ以外は旧 `kind` が `light` なら `periodicReplacement`、`heavy` なら `partReplacement`
- `inspection`・`adjustment`・`cleaning` → `inspection`
- `diagnosis` → `troubleshooting`
- `repair` → `partReplacement`
- `overhaul` → `overhaul`
- `fabrication` → `installation`

**項目**
- 明細: 旧 `partName`・`productName`・`manufacturer`・`specification`・`unit` は、空でなければ同名の `fieldValues`(`unit` は `quantityUnit`)へ `.text` で入れる。`quantity` は nil でなければ `.number`。`legacyComponent`・`legacyOperation` に旧の raw value を `.choice` で必ず入れる。`notes`・明細の `id` はそのまま。`customPartName` は部品が `other` の時だけ旧 `partName`、それ以外は空文字(`other` の時も `partName` は上の規則どおり `fieldValues` に入れる)。`nextDue`・`cost` は nil、`photoIDs` は空
- 記録: `title` はそのまま、`isTitleCustomized = true`、`performer = .selfService`、`totalCost = nil`、`status = .completed`。写真・締結記録・日時・削除日時はそのまま

### 3.4 段階1の受け入れ条件
- §3.1 の型と §3.3 の変換が実装され、旧形式の JSON(1件の記録、および CloudKit が保存する記録の配列)を新形式として読める
- 新形式の符号化と復号で値が変わらない。符号化した JSON に `schemaVersion: 2` があり `kind` がない。`schemaVersion: 3` は復号に失敗する
- `fieldValues` は JSON のオブジェクトとして符号化される
- GRDB に旧形式の payload で保存された行を、リポジトリ経由で新形式として読める
- macOS と iOS Simulator のビルドが通り、整備関連と、整備の型を使う既存テストが通る
- `check_swift_metrics.py --changed-since origin/main` で error がなく、触ったファイルに warning が残らない

## 4. 段階2の詳細

### 4.1 Domain の追加
- `MaintenanceCatalog` に `commonFields: [MaintenanceFieldDefinition]`(全部品に共通の項目)を足す。イニシャライザの引数 `commonFields:` は既定値 `[]`
- `MaintenanceStandardCatalog.catalog` に §1.3 の全領域・全部位・全部品、共通項目、作業の型ごとの項目を入れる。データは領域ごとに1ファイル(`MaintenanceStandardCatalog<領域名>Area`、例 `MaintenanceStandardCatalogEngineArea`、`static let area: MaintenanceCatalogArea`)。作業の型の項目は `MaintenanceStandardWorkTypeFields`、共通の項目と複数部品で使う項目は `MaintenanceStandardFields` に置く(すべて `Domain/Policies/`)
- 複雑さチェックにデータ表の除外はないので、どのファイルも上限内(500行・関数20個・1行160文字)に収める

### 4.2 部品ごとの作業の型
部品を次の分類に当てはめ、分類の作業の型を `workTypes` にする(順序もこのとおり)。

| 分類 | 作業の型 | 当てはめる部品 |
| --- | --- | --- |
| 消耗品 | periodicReplacement, inspection, partReplacement | オイル・フルード・クーラント・冷媒、各フィルター、プラグ、ベルト類、タイヤ、ブレーキパッド・シュー・ローター、バッテリー(電装)、灯火、ワイパー、ホース、ガスケット、ブーツ、ブッシュ、クラッチディスク |
| 機能部品 | inspection, partReplacement, overhaul, installation, troubleshooting | ポンプ類、スロットル、イグニッションコイル、インジェクター、ラジエーター、サーモスタット、オルタネーター、テンショナー、インタークーラー、キャリパー、ラック、タイロッド、ダンパー・スプリング、アーム、ハブベアリング、ホイール、センサー、ECU、ヒューズ・配線、コンプレッサー、マフラー、触媒、O2センサー、ガラス、外装、内装、クラッチカバー、レリーズ、シャフト類、LSD |
| 内部部品 | inspection, partReplacement | ヘッド、カムシャフト、バルブ、ヘッドガスケット、クランクシャフト、コンロッド、ピストン・リング、メタル |
| ユニット | inspection, partReplacement, unitSwap, overhaul, troubleshooting | エンジン全体、トランスミッション本体、デフ本体、ターボ、高電圧バッテリー、モーター、インバーター |
| 作業 | inspection, periodicReplacement | アライメント、下回り防錆 |
| 取付品 | installation, inspection, partReplacement, troubleshooting | 後付け電装品 |
| その他 | 全7種 | 各領域の `other.other` |

### 4.3 項目
- **共通の項目**(`commonFields`): `manufacturer`(メーカー)・`product_name`(製品名)・`part_number`(品番)。すべて `text`、任意
- **作業の型の項目**(すべて任意):
  - partReplacement: `replacement_reason`(choice: failure/preventive/upgrade)、`part_source`(choice: genuine_new/aftermarket_new/rebuilt/used/handmade)、`removed_part_disposition`(choice: discarded/kept/sold/core_returned)
  - unitSwap: `part_source`、`unit_model_code`(text)、`serial_number`(text)、`unit_mileage`(number km)、`core_returned`(flag)、`transplanted_parts`(text)、`break_in_distance`(number km)
  - inspection: `inspection_verdict`(choice: good/caution/replace)
  - installation: `mount_position`(text)、`settings`(text)、`original_part_note`(text)
  - troubleshooting: `symptom`(text)、`occurrence_condition`(text)、`suspected_cause`(text)
  - periodicReplacement・overhaul: なし(overhaul は段階6で足す)
- **部品ごとの項目**: §1.4 の5部品は表のとおり(項目 ID は英語の snake_case、単位は `L`・`mm`・`kPa`・`V`・`A`・`km`)。ほかの部品は、DIY の記録で実際に書く値だけを0〜4個まで付ける(例: クーラントの量 L と濃度 %、プラグの熱価、ワイパーの長さ mm と前/後、ローターの厚さ mm)。付けない部品があってよい。必須(`isRequired`)はどの項目も false
- 項目 ID は、部品の項目・共通の項目・作業の型の項目の間で重ねない(同じ意味で複数部品に使う項目は同じ ID と定義を使う)。choice の選択肢は2個以上で、ID は部品内で重ねない

### 4.4 既定の次回目安
| 部品 | 距離 | 期間 |
| --- | --- | --- |
| engine.lubrication.engine_oil | 5,000km | 6か月 |
| engine.lubrication.oil_filter | 10,000km | 12か月 |
| engine.intake.air_filter | 20,000km | 24か月 |
| engine.ignition.spark_plugs | 20,000km | 24か月 |
| engine.cooling.coolant | 40,000km | 48か月 |
| engine.timing_accessory.timing_belt_chain | 100,000km | 120か月 |
| engine.timing_accessory.accessory_belt | 50,000km | 60か月 |
| drivetrain.clutch.fluid | — | 24か月 |
| drivetrain.transmission.fluid | 40,000km | 48か月 |
| drivetrain.differential.oil | 40,000km | 48か月 |
| chassis.wheels.tires | — | 48か月 |
| brakes.hydraulics.fluid | — | 24か月 |
| steering.power_steering.fluid | — | 48か月 |
| electrical.power.battery | — | 36か月 |
| air_conditioning.cabin.cabin_filter | 15,000km | 12か月 |
| body.exterior.wipers | — | 12か月 |

ほかの部品は `defaultInterval = nil`。

### 4.5 ローカライズ
キーは次の形で、ja・en・es の3言語をすべて `translated` で入れる。
- 領域 `maintenance.catalog.area.<領域>`、部位 `maintenance.catalog.section.<領域>.<部位>`、部品 `maintenance.catalog.part.<部品ID>`
- 項目 `maintenance.catalog.field.<項目ID>`、選択肢 `maintenance.catalog.option.<項目ID>.<選択肢ID>`

### 4.6 段階2の受け入れ条件
- 部品 ID の集合が §1.3 の表と完全に一致する(各領域の `other.other` を含む)
- 部品・部位・領域の ID が重ならず、部品 ID が `<所属する領域>.<所属する部位>.` で始まる
- §3.3 の変換表で使う部品 ID がすべてカタログにある
- 各部品の作業の型が §4.2 の分類どおり、共通の項目と作業の型の項目が §4.3 どおり、既定の次回目安が §4.4 どおり、§1.4 の5部品の項目がそろっている
- 項目 ID の重なりがなく、choice の選択肢が2個以上で重ならない
- カタログが使うすべてのローカライズキーが `Localizable.xcstrings` に3言語ある
- 暫定画面の部品選択に全部品が出る(段階1の画面がそのまま使う)
- macOS と iOS Simulator のビルド、整備関連のテスト、複雑さチェックが通る

## 5. 段階3の詳細
Application 層(`Application/Features/Maintenance/`)だけを作り直す。判定・計算は SwiftUI を import しない純粋型(`State/`)に置き、`MaintenanceModel` は副作用(保存・同期・写真・時刻)と Action の振り分けだけにする。画面は段階4・5で作り直すので、この段階ではビルドが通る最小の変更に留める。

### 5.1 入口
- `MaintenanceEntryRequest`(列挙): `shortcut(MaintenanceEntryShortcut)`、`part(MaintenanceCatalogPartID, MaintenanceWorkType)`、`freeform`。`MaintenanceAction.createRequested` の引数をこれに替え、`MaintenanceKind` での作成はやめる
- `MaintenanceEntryShortcut`: `id: String`、`localizationKey: String`(`maintenance.shortcut.<id>`)、`items: [MaintenanceEntryShortcut.Item]`(`partID`・`workType`)。定番は `MaintenanceEntryShortcuts.standard`(順に):

| id | 明細(すべて periodicReplacement) |
| --- | --- |
| oil_change | engine.lubrication.engine_oil |
| oil_and_filter | engine.lubrication.engine_oil, engine.lubrication.oil_filter |
| tires | chassis.wheels.tires |
| brake_pads | brakes.friction.brake_pads |
| battery | electrical.power.battery |
| wipers | body.exterior.wipers |
| coolant | engine.cooling.coolant |
| spark_plugs | engine.ignition.spark_plugs |
| air_filter | engine.intake.air_filter |
| brake_fluid | brakes.hydraulics.fluid |

- 最近の作業 `MaintenanceEntryShortcuts.recent(records:vehicleID:limit:)`: 指定車両の削除されていない記録を実施日時の新しい順に見て、`partID` が nil でない明細の (部品, 作業の型) を重ならないように最大 `limit` 件(画面は4件)。id は `recent.<部品ID>.<作業の型>`、`localizationKey` は部品の `localizationKey`
- 作成時の明細の初期値(`MaintenanceDraftFactory`): 部品があれば、同じ車両で同じ部品の一番新しい明細から `fieldValues`(`legacy_component`・`legacy_operation` を除く)を写す(「前回と同じ」)。`nextDue` は前回の明細の値、なければカタログの `defaultInterval`。自由記録は部品なしの明細1件(作業の型 partReplacement)
- 走行距離の初期値の規則(読み取り値 → 同じ車両の削除されていない記録の最大 → nil)は `MaintenanceDraftFactory.makeDraft` の中だけに置く。App が `VehicleManagementState.activityByVehicleID` の `latestOdometerKilometers` を `MaintenanceAction.odometerReadingsChanged([VehicleID: Double])` で送る(`vehiclesChanged` と同じ経路。新しいポートは作らない)。新規作成時は、その車両の読み取り値、なければ同じ車両の記録の最大の走行距離、どちらもなければ nil

### 5.2 入力の状態と保存
- `MaintenanceEditorDraft` から `kind` を消す(重さは記録の派生値)。`baseline`(編集開始時の内容)を持ち、`hasUnsavedChanges` を返す
- 明細の操作 Action: `workItemAdded(MaintenanceCatalogPartID?, MaintenanceWorkType)`、`workItemChanged(MaintenanceWorkItem)`(id で置き換え)、`workItemRemoved(UUID)`。記録の共通欄は従来どおり `draftChanged`
- 入力チェック `MaintenanceDraftValidator.issues(for:) -> [MaintenanceDraftIssue]`: `noWorkItems`、`missingPart(itemID)`(部品なしで `customPartName` が空白だけ)、`negativeOdometer`、`negativeCost`(記録の合計か明細の費用が負)。空なら保存できる。表題は必須にしない
- 保存: 問題があれば保存せず `state.draftIssues` に入れる。表題は `isTitleCustomized` が false なら空文字で保存する(表示は §5.3 の見出し)。締結記録は捨てずにそのまま保存する
- 確認: `MaintenancePendingConfirmation`(列挙 `discardChanges`、`delete(MaintenanceRecordID)`)を `state.pendingConfirmation` に置く。`editingCancelled` は未保存の変更があれば確認を出し、なければすぐ閉じる。`deleteRequested` は常に確認を出す。`confirmationAccepted` で実行、`confirmationDismissed` で取り消す
- 状態(`status`)の切り替えは `draftChanged` で行う。作業中の記録もチェックは同じ

### 5.3 一覧の表示
- 見出し `MaintenanceRecordHeadline.make(record:catalog:)`: 表題が手入力ならその表題(`customTitle`)。そうでなければ最初の明細の部品のローカライズキー(部品なしは `customPartName`)、作業の型のキー、残りの明細数。View が `maintenance.headline.more`(「ほか%lld件」)で組み立てる
- 絞り込み: `kindFilter` を `areaFilter: String?`(領域 ID)に替える。記録のどれかの明細の部品がその領域なら表示する
- 部品別履歴 `MaintenancePartHistory.entries(records:vehicleID:partID:)`: 指定車両・指定部品の明細を含む削除されていない記録を新しい順に、(記録 ID、実施日時、走行距離、作業の型、明細の `fieldValues`)で返す。Action `partHistoryRequested(MaintenanceCatalogPartID?)` で `state.historyPartID` を設定・解除する

### 5.4 メンテナンス状況
`MaintenanceDueStatusCalculator.statuses(records:vehicleID:catalog:currentOdometer:now:calendar:) -> [MaintenanceDueStatus]`
- 対象: 指定車両の削除されていない完了(`completed`)の記録にある、作業の型が periodicReplacement・partReplacement・unitSwap の明細。部品ごとに一番新しいものを使う
- 目安: 明細の `nextDue`、なければカタログの `defaultInterval`。どちらもなければ対象外
- 期限: 距離は前回の走行距離+目安の距離(前回の走行距離がなければ距離は使わない)、期間は前回の実施日時+目安の月数(`calendar` で計算)
- 残り: 距離は期限の距離−`currentOdometer`(`currentOdometer` が nil なら距離は使わない)、日数は期限日と `now` の日数差
- 段階 `MaintenanceDueLevel`: どちらかが0以下なら `overdue`、距離の残りが目安の距離の10%以下か日数の残りが30日以下なら `soon`、それ以外は `ok`。使える基準がない部品は対象外
- 並び: overdue → soon → ok、同じ段階では残り日数の少ない順(日数がないものは後)
- `MaintenanceDueStatus`: `partID`、`lastPerformedAt`、`lastOdometerKilometers`、`dueDate`、`dueOdometerKilometers`、`remainingKilometers`、`remainingDays`、`level`

### 5.5 ローカライズ
`maintenance.shortcut.<id>`、`maintenance.headline.more`、`maintenance.issue.<snake_case>`、`maintenance.confirm.discard.*`・`maintenance.confirm.delete.*`、`maintenance.due.<level>`、`maintenance.filter.area.all` を ja・en・es で足す。使わなくなったキー(`maintenance.kind.*` の作成ボタン用など)は、どこからも参照されなくなったものだけ消す

### 5.6 段階3の受け入れ条件
- §5.1〜§5.4 の純粋型があり、公開メソッドと計算プロパティの分岐・境界値がテストされている(10%・30日・0の境界、`currentOdometer` nil、前回の走行距離 nil、`nextDue` と既定値の優先、作業中・削除済みの除外、「前回と同じ」で legacy 項目を写さない、最近の作業の重なりと件数上限)
- `MaintenanceModel` の Action ごとの状態遷移がテストされている(作成・明細の追加/変更/削除・入力チェック付き保存・確認つきの取り消しと削除・走行距離の初期値・絞り込み・部品別履歴)
- `MaintenanceModel` と各ファイルが複雑さの上限内(500行・関数20個)。上限を超えるなら責務ごとの型に分ける
- macOS と iOS Simulator のビルド、整備関連の全テスト、複雑さチェックが通る

### 5.7 段階3の型の形(実装とテストが合わせる契約)
すべて `Application/Features/Maintenance/State/` に1ファイル1型で置く。`Equatable`、値型。
- `MaintenanceEntryShortcut { id: String; localizationKey: String; items: [Item] }`、`Item { partID: MaintenanceCatalogPartID; workType: MaintenanceWorkType }`
- `MaintenanceEntryShortcuts`(列挙): `static let standard: [MaintenanceEntryShortcut]`、`static func recent(records: [MaintenanceRecord], vehicleID: VehicleID, catalog: MaintenanceCatalog, limit: Int) -> [MaintenanceEntryShortcut]`
- `MaintenanceEntryRequest`(列挙): `shortcut(MaintenanceEntryShortcut)`、`part(MaintenanceCatalogPartID, MaintenanceWorkType)`、`freeform`
- `MaintenanceDraftFactory`(列挙): `static func makeDraft(request: MaintenanceEntryRequest, vehicleID: VehicleID, records: [MaintenanceRecord], catalog: MaintenanceCatalog, odometerReading: Double?, now: Date) -> MaintenanceEditorDraft`、`static func makeWorkItem(partID: MaintenanceCatalogPartID?, workType: MaintenanceWorkType, vehicleID: VehicleID, records: [MaintenanceRecord], catalog: MaintenanceCatalog) -> MaintenanceWorkItem`
- `MaintenanceEditorDraft`: 既存の項目から `kind` を除く。`init(vehicleID:now:)`、`init(record:)`、`var hasUnsavedChanges: Bool`、`func makeRecord(updatedAt: Date) -> MaintenanceRecord`(手入力でない表題は空文字)
- `MaintenanceDraftIssue`(列挙): `noWorkItems`、`missingPart(UUID)`、`negativeOdometer`、`negativeCost`。`MaintenanceDraftValidator`(列挙): `static func issues(for draft: MaintenanceEditorDraft) -> [MaintenanceDraftIssue]`(順序は noWorkItems・missingPart(明細の順)・negativeOdometer・negativeCost)
- `MaintenancePendingConfirmation`(列挙): `discardChanges`、`delete(MaintenanceRecordID)`
- `MaintenanceRecordHeadline { customTitle: String?; partLocalizationKey: String?; customPartName: String?; workTypeLocalizationKey: String?; additionalItemCount: Int }`、`static func make(record: MaintenanceRecord, catalog: MaintenanceCatalog) -> MaintenanceRecordHeadline`(手入力の表題がある時は `customTitle` だけ入れて他は nil・0。明細がない時は全部 nil・0)
- `MaintenancePartHistoryEntry { recordID; performedAt; odometerKilometers: Double?; workType; fieldValues }`、`MaintenancePartHistory`(列挙): `static func entries(records:vehicleID:partID:) -> [MaintenancePartHistoryEntry]`(1記録に同じ部品の明細が複数あれば明細ごとに1件)
- `MaintenanceDueLevel`(列挙 `overdue, soon, ok`)、`MaintenanceDueStatus`(§5.4 の項目)、`MaintenanceDueStatusCalculator`(列挙): §5.4 のシグネチャ
- `MaintenanceState` に足す: `odometerReadings: [VehicleID: Double]`、`areaFilter: String?`(`kindFilter` は削除)、`draftIssues: [MaintenanceDraftIssue]`、`pendingConfirmation: MaintenancePendingConfirmation?`、`historyPartID: MaintenanceCatalogPartID?`。計算プロパティ `visibleRecords`(車両と領域で絞る)、`recentShortcuts`(4件)、`dueStatuses`(選択車両、`now` は引数が要るので計算プロパティにせず `func dueStatuses(now: Date, calendar: Calendar) -> [MaintenanceDueStatus]`)、`partHistory`
- `MaintenanceAction` に足す/替える: `createRequested(MaintenanceEntryRequest)`、`odometerReadingsChanged([VehicleID: Double])`、`areaFilterChanged(String?)`(`kindFilterChanged` は削除)、`workItemAdded(MaintenanceCatalogPartID?, MaintenanceWorkType)`、`workItemChanged(MaintenanceWorkItem)`、`partHistoryRequested(MaintenanceCatalogPartID?)`、`confirmationAccepted`、`confirmationDismissed`
- `MaintenanceModel` の `init` に `catalog: MaintenanceCatalog = MaintenanceStandardCatalog.catalog` を足す(テストで小さなカタログを渡せるように)

## 6. 段階4a・4・5の詳細

### 6.1 段階4a: 両 OS の画面が使う Application の追加
`Application/Features/Maintenance/State/` に1ファイル1型で置く(Foundation だけを import)。
- `MaintenanceFieldGroupKind`(列挙): `part, workType, common, other`。`MaintenanceFieldGroup { kind; fields: [MaintenanceFieldDefinition] }`
- `MaintenanceWorkItemFieldLayout`(列挙): `static func groups(for item: MaintenanceWorkItem, catalog: MaintenanceCatalog) -> [MaintenanceFieldGroup]`
  - 並びは part(部品の `fields`)→ workType(`catalog.workTypeFields(for: item.workType)`)→ common(`catalog.commonFields`)→ other。中身のないグループは返さない
  - other: 明細の `fieldValues` にあるが前の3グループにない項目(旧形式から移した `part_name`・`specification`・`quantity`・`quantity_unit` など)。`legacy_component`・`legacy_operation` は除く。定義は値から作る: id はそのまま、`localizationKey` は `maintenance.catalog.field.<id>`、種類は `.number` の値なら `number(unitSymbol: nil)`、それ以外は `text`、`isRequired` は false。並びは id の昇順
- `MaintenanceFieldValueEditing`(列挙): 読み取り `text(_:) -> String`(`.text` 以外は空文字)、`number(_:) -> Double?`、`choice(_:) -> String?`、`choices(_:) -> [String]`、`flag(_:) -> Bool`(引数はすべて `MaintenanceFieldValue?`)。書き込み `textValue(_ text: String) -> MaintenanceFieldValue?`(空白だけなら nil、それ以外は入力のまま `.text`)、`numberValue(_: Double?)`、`choiceValue(_: String?)`、`choicesValue(_: [String])`(空なら nil、渡された順)、`flagValue(_: Bool)`(false は nil)。`static func updating(_ item: MaintenanceWorkItem, field: MaintenanceFieldID, value: MaintenanceFieldValue?) -> MaintenanceWorkItem`(nil は項目を消す)
- `MaintenanceWorkItemLabel { partLocalizationKey: String?; customPartName: String; workTypeLocalizationKey: String; availableWorkTypes: [MaintenanceWorkType] }`、`static func make(item:catalog:)`。`availableWorkTypes` は部品の `workTypes`、部品なしかカタログにない部品なら `MaintenanceWorkType.allCases`
- `MaintenanceFieldValueSummaryEntry { fieldID; fieldLocalizationKey; value: MaintenanceFieldValue; unitSymbol: String?; optionLocalizationKeys: [String] }`、`MaintenanceFieldValueSummary`(列挙): `static func entries(item:catalog:) -> [MaintenanceFieldValueSummaryEntry]`(`groups(for:catalog:)` の並びで、値のある項目だけ。choice/multiChoice は選択肢の `localizationKey` を、値の順に入れる。カタログにない選択肢 ID は除く)
- `MaintenanceAction.photoDataAdded(Data)`: 編集中の入力に写真を足す(`capturedAt` は `now()`)。空のデータは足さず `maintenance.error.photo`
- ローカライズ(ja・en・es): `maintenance.field_group.{part,work_type,common,other}`、まだなければ `maintenance.catalog.field.{part_name,specification,quantity,quantity_unit}`

### 6.2 両 OS 共通の画面の構成
`Platform/<OS>/Features/Maintenance/Views/` の下を、画面ごとのフォルダにする。画面ルートは配置・遷移・sheet/alert の接続・Action 送出だけ。部品 View は値と送出クロージャだけを受け取る。判定・文言の選択は §5・§6.1 の純粋型を使い、View に新しい判定を書かない。寸法は `<OS>MaintenanceMetrics`(`Platform/<OS>/Features/Maintenance/Presentation/`)に集める。

| フォルダ | 画面 | 中身 |
| --- | --- | --- |
| `Maintenance/` | 一覧(画面ルート `<OS>MaintenanceView`) | 車両の選択、「記録する」ボタン、メンテナンス状況(`dueStatuses`。各行は部品名・段階・残り距離/日数、押すと部品別履歴)、領域の絞り込み、記録のカード(見出し・日付・走行距離・費用・写真枚数・作業中の印)。空の時の案内。同期中・失敗の表示 |
| `MaintenanceEntry/` | 記録の始め方(sheet) | 「最近の作業」(`recentShortcuts`)、「定番の作業」、「領域から選ぶ」(領域 → 部位 → 部品 → 作業の型)、「自由に記録」。選ぶと `createRequested` を送って閉じる |
| `MaintenanceEditor/` | 入力 | 共通欄(日付・走行距離・実施者〔自分/店名〕・費用合計・作業中・表題〔任意。空なら自動〕・メモ)、明細ごとのカード(部品名、作業の型〔`availableWorkTypes`〕、§6.1 のグループごとの入力欄、次回目安〔距離/月〕、費用、メモ、写真の紐づけ、削除)、明細の追加(領域から部品を選ぶ/自由記録)、写真(説明つき)、締結記録(`hasHeavyWork` か既に締結記録がある時だけ。中身は今の UI を移すだけで、作り直しは段階6)、入力の問題(`draftIssues`)の表示。保存・取り消しはツールバー |
| `MaintenancePartHistory/` | 部品別履歴(sheet) | 日付・走行距離・作業の型・`MaintenanceFieldValueSummary` の値。閉じると `partHistoryRequested(nil)` |
| `Components/` | 複数画面で使う部品 | 領域 → 部位 → 部品 → 作業の型の選択(記録の始め方と明細の追加で使う)、1項目の入力欄(`MaintenanceFieldKind` ごと: text は TextField、number は数値欄+単位、choice は Picker、multiChoice は複数選択、flag は Toggle) |

- 確認(`pendingConfirmation`)は alert で出し、`titleKey` などのキーを使う
- 部品名・作業の型・項目名・選択肢はすべてカタログのローカライズキーで出す。見出しは既存の `<OS>MaintenanceRecordHeadlineText` を `Maintenance/` へ移して使う
- 各ファイルは250行程度まで(上限500行)。アクセス用の識別子は一覧のルートに `ios-maintenance` / `macos-maintenance` を保つ

### 6.3 段階4: iOS
- 一覧は `NavigationStack`。入力は `fullScreenCover` か `navigationDestination` で、`state.draft` があれば表示する
- 写真は `PhotosPicker`(写真ライブラリ)とカメラ(`UIImagePickerController` の `UIViewControllerRepresentable`、カメラが使えない端末ではボタンを出さない)。どちらも `photoDataAdded` を送る。`ProjectZD8/Info.plist` に `NSCameraUsageDescription` を足し、`Resources/Localization/InfoPlist.xcstrings` に ja・en・es の説明を入れる(「整備や傷の記録に写真を撮るため」)。ファイルからの追加は残さなくてよい
- 数値欄は `.decimalPad`。片手で押しやすいよう、「記録する」は画面下の大きなボタンにする

### 6.4 段階5: macOS
- 一覧は左に車両・メンテナンス状況・絞り込み・記録のリスト、右に入力(`state.draft` がある時)か「記録を選ぶか、記録する」の案内を置く2列
- 写真は今の `fileImporter`(`photoSelected(URL)`)を使う
- 記録の始め方と部品別履歴は sheet

### 6.5 受け入れ条件
- 4a: §6.1 の型とその分岐・境界(グループの並びと省略、other の作り方と除外、読み書きの nil の規則、`updating` で消える/置き換わる、`availableWorkTypes` の3通り、要約の値なし除外と選択肢キー)、`photoDataAdded` の成功と空データのテストが通る
- 4・5: §6.2 の構成どおりのフォルダとファイル。旧 `<OS>MaintenanceView.swift` の単一ファイルはなくなる。View に新しい判定を書いていない。macOS と iOS Simulator のビルド、整備関連の全テスト、複雑さチェックが通る。iOS はシミュレータで一覧・記録の始め方・入力・部品別履歴を開いた画面を撮って確かめる(実機の確認とは区別して報告する)

### 6.6 段階4b: 画面に残った変換・判定の移動と文言キーの統一
段階4・5で両 OS の View に同じ変換・判定が書かれたので、`Application/Features/Maintenance/State/` の純粋型へ移し、両 OS の View をそれに置き換える。

**型**(1ファイル1型、Foundation のみ)
- `MaintenanceIntervalEditing`(列挙): `static func interval(kilometers: Double?, months: Int?) -> MaintenanceInterval?`(両方 nil なら nil)
- `MaintenanceRecordEditing`(列挙): `isInProgress(_ status: MaintenanceRecordStatus) -> Bool`、`status(isInProgress: Bool) -> MaintenanceRecordStatus`、`isShop(_ performer: MaintenancePerformer) -> Bool`、`shopName(_ performer: MaintenancePerformer) -> String`(自分なら空文字)、`performer(isShop: Bool, shopName: String) -> MaintenancePerformer`(店で名前が空でも `.shop(name: "")` を返す。名前は入力のまま)
- `MaintenanceDueRemainingText { localizationKey: String; kilometers: Double?; days: Int? }`、`MaintenanceDueRemainingDescription`(列挙): `static func distance(for status: MaintenanceDueStatus) -> MaintenanceDueRemainingText?`(`remainingKilometers` が nil なら nil。0より大きければ `maintenance.due.remaining_distance`、0以下なら `maintenance.due.overdue_distance`。`kilometers` は絶対値)、`static func days(for status: MaintenanceDueStatus) -> MaintenanceDueRemainingText?`(同じ規則で `maintenance.due.remaining_days` / `maintenance.due.overdue_days`、`days` は絶対値)
- `MaintenanceFieldValueSummary` に `static func entries(partID: MaintenanceCatalogPartID?, workType: MaintenanceWorkType, fieldValues: [MaintenanceFieldID: MaintenanceFieldValue], catalog: MaintenanceCatalog) -> [MaintenanceFieldValueSummaryEntry]` を足し、既存の `entries(item:catalog:)` はこれを呼ぶ
- `MaintenancePartHistoryEntry` に `itemID: UUID` を足し、`Identifiable`(`id` は `"<記録ID>-<明細ID>"`)にする
- `MaintenanceDraftIssue` を `Identifiable` にする(`id`: `no_work_items`・`missing_part.<UUID>`・`negative_odometer`・`negative_cost`)
- メンテナンス状況の時刻: `MaintenanceState.dueStatuses(now:calendar:)` を、保存されたプロパティ `dueStatuses: [MaintenanceDueStatus]` に替える。`MaintenanceModel` は `init` で `calendar`(既定 `.current`)を受け取り、記録・走行距離・選択車両が変わるたびに注入された `now()` で計算し直す。View は `Date()` を呼ばない

**画面**: 両 OS の View を上の型に置き換える(入力の問題の `ForEach` は `id` で回す)。保存ボタンは `MaintenanceDraftValidator.issues(for:)` の結果で押せなくし、問題の表示も同じ結果を使う(`state.draftIssues` は保存時の防御として残す)

**文言キー**(両 OS で共通のキーを使い、ja・en・es を `translated` で入れる)

| キー | ja |
| --- | --- |
| maintenance.close | 閉じる |
| maintenance.entry.title | 記録する |
| maintenance.entry.recent | 最近の作業 |
| maintenance.entry.standard | 定番の作業 |
| maintenance.entry.by_area | 領域から選ぶ |
| maintenance.entry.freeform | 自由に記録 |
| maintenance.picker.title | 領域 |
| maintenance.picker.back | 戻る |
| maintenance.due.title | メンテナンス状況 |
| maintenance.due.remaining_distance | あと%@ |
| maintenance.due.overdue_distance | %@超過 |
| maintenance.due.remaining_days | あと%lld日 |
| maintenance.due.overdue_days | %lld日超過 |
| maintenance.status.in_progress | 作業中 |
| maintenance.field.in_progress | 作業中 |
| maintenance.field.status | 状態 |
| maintenance.field.performer | 実施者 |
| maintenance.performer.self | 自分 |
| maintenance.performer.shop | 店 |
| maintenance.field.shop_name | 店名 |
| maintenance.field.total_cost | 費用の合計 |
| maintenance.field.item_cost | この項目の費用 |
| maintenance.field.title_optional | 表題(任意。空なら自動) |
| maintenance.field.next_due | 次回目安 |
| maintenance.field.next_due_kilometers | 次回までの距離(km) |
| maintenance.field.next_due_months | 次回までの月数 |
| maintenance.field.linked_photos | 紐づける写真 |
| maintenance.field.choice.none | 未選択 |
| maintenance.photo.library | 写真ライブラリ |
| maintenance.photo.camera | カメラで撮る |
| maintenance.photo.caption | 写真の説明 |
| maintenance.photo.remove | 写真を削除 |
| maintenance.history.title | 部品別履歴 |
| maintenance.history.empty | この部品の記録はまだありません |

段階4・5で使った別名のキー(`maintenance.entry.area`、`maintenance.history.close`、`maintenance.field.cost`、`maintenance.photo.link`、`maintenance.field.title_hint`、`maintenance.unit.*`、`maintenance.due.days` など)は上の表のキーに置き換える。en・es は自然な訳を付ける。

**受け入れ条件**: 上の型の分岐と境界(0 と負、nil、店で名前が空、両方 nil)のテスト、`dueStatuses` が記録・走行距離・車両の変化で注入時刻により計算し直されることのテストが通る。両 OS の View に `Date()`・上の変換の重複・未定義の文言キーがない(View が使う `maintenance.` のキーがすべて `Localizable.xcstrings` にある)。macOS と iOS Simulator のビルド、整備関連の全テスト、複雑さチェックが通る

## 7. 段階6bの詳細: 外装の傷・損傷の記録

### 7.1 保存のしかた
新しい保存先・CloudKit の種別は作らない。`MaintenanceRecord` に任意の `damage: MaintenanceDamageReport?` を足し、これが nil でない記録を「損傷の記録」とする(同期・削除の墓石・一覧の時系列をそのまま使う)。`schemaVersion` は 2 のまま(新しい形式はまだ公開していない)。`damage` は `decodeIfPresent` で読み、nil なら書かない。損傷の記録は `workItems` を持たない(空)。

### 7.2 Domain の型(`Domain/ValueObjects/`・`Domain/Entities/`、1ファイル1型)
- `MaintenanceDamageLocation`(String の列挙、`CaseIterable`): `frontBumper, hood, roof, trunk, rearBumper, leftFrontFender, leftFrontDoor, leftRearDoor, leftRearFender, rightFrontFender, rightFrontDoor, rightRearDoor, rightRearFender, leftMirror, rightMirror, windshield, rearWindow, wheels`(raw value は snake_case)
- `MaintenanceDamageKind`: `doorDing, stoneChip, scratch, dent, crack, paintPeel, other`
- `MaintenanceDamageSize`: `small, medium, large`
- `MaintenanceDamageCause`: `hitAndRun, selfInflicted, unknown, other`
- `MaintenanceDamageStatus`: `unrepaired, repairScheduled, repaired`
- `MaintenanceDamageReport { locations: [MaintenanceDamageLocation]; kind: MaintenanceDamageKind?; size: MaintenanceDamageSize?; sizeCentimeters: Double?; discoveredPlace: String; cause: MaintenanceDamageCause?; status: MaintenanceDamageStatus; repairRecordID: MaintenanceRecordID? }`(既定: 空・nil・空文字・`unrepaired`)。発見日時は記録の `performedAt`、写真とメモは記録の `photos`・`notes` を使う
- `MaintenanceRecord`: `damage` を足し、`var isDamageReport: Bool { damage != nil }`。損傷の記録の `kind` は `light`

### 7.3 Application の型と規則(`Application/Features/Maintenance/State/`)
- `MaintenanceEntryRequest` に `damage` を足す。`MaintenanceDraftFactory` は `damage` なら明細なし・`damage = MaintenanceDamageReport()`・走行距離は通常どおりの初期値の入力を作る
- `MaintenanceEditorDraft` に `damage` を足し、`makeRecord` が写す。`var isDamageReport: Bool`
- 入力チェック: 損傷の記録では `noWorkItems`・`missingPart` を出さず、代わりに `MaintenanceDraftIssue.missingDamageLocation`(場所が空)・`missingDamageKind`(種類が nil)を出す(`id`: `missing_damage_location`・`missing_damage_kind`)。`negativeOdometer`・`negativeCost` は共通。並びは missingDamageLocation・missingDamageKind・negativeOdometer・negativeCost
- 損傷の記録は、メンテナンス状況(`MaintenanceDueStatusCalculator`)・部品別履歴・最近の作業・「前回と同じ」・走行距離の最大の計算には使わない(走行距離の最大には使ってよいが、今の規則どおり記録の走行距離として扱う)
- 絞り込み: 損傷の記録は、領域の絞り込みが nil か `body` の時に表示する
- 見出し `MaintenanceRecordHeadline`: 損傷の記録で手入力の表題がなければ、`damageKindLocalizationKey`(`maintenance.damage.kind.<snake_case>`、種類が nil なら nil)と `damageLocationLocalizationKeys`(`maintenance.damage.location.<snake_case>` を場所の順に)を返す(この2つのプロパティを足す。通常の記録では nil と空)
- `MaintenanceDamageOverview`(列挙): `static func unrepaired(records: [MaintenanceRecord], vehicleID: VehicleID) -> [MaintenanceDamageMarker]`。指定車両の削除されていない損傷の記録のうち、状態が `repaired` でないものの場所ごとの印。`MaintenanceDamageMarker { recordID; location; kind: MaintenanceDamageKind?; discoveredAt: Date }`(`Identifiable`、`id` は `"<記録ID>-<場所>"`)。並びは発見日時の新しい順、同じ記録では場所の順。`MaintenanceState` に計算プロパティ `unrepairedDamageMarkers`(選択車両)を足す
- 修理の記録の候補: `MaintenanceDamageRepairCandidates.records(records:vehicleID:excluding:)`: 指定車両の削除されていない損傷でない記録を新しい順に(編集中の記録 ID は除く)
- 車の図 `MaintenanceDamageDiagramLayout`(列挙): 上面図を幅1・高さ1の座標(左上が原点、車の前が上)で表す。`static let regions: [MaintenanceDamageDiagramRegion]`(`location` と `rect: MaintenanceDamageDiagramRect { x, y, width, height }`、全18か所、重ならない)、`static func location(at x: Double, y: Double) -> MaintenanceDamageLocation?`(領域の内側なら場所、外なら nil。境界は左・上を含み右・下を含まない)。配置は次の表のとおり

| 場所 | x | y | 幅 | 高さ |
| --- | --- | --- | --- | --- |
| frontBumper | 0.2 | 0.0 | 0.6 | 0.08 |
| hood | 0.25 | 0.08 | 0.5 | 0.2 |
| windshield | 0.25 | 0.28 | 0.5 | 0.07 |
| roof | 0.25 | 0.35 | 0.5 | 0.3 |
| rearWindow | 0.25 | 0.65 | 0.5 | 0.07 |
| trunk | 0.25 | 0.72 | 0.5 | 0.2 |
| rearBumper | 0.2 | 0.92 | 0.6 | 0.08 |
| leftMirror | 0.05 | 0.3 | 0.1 | 0.05 |
| rightMirror | 0.85 | 0.3 | 0.1 | 0.05 |
| leftFrontFender | 0.15 | 0.08 | 0.1 | 0.2 |
| leftFrontDoor | 0.15 | 0.35 | 0.1 | 0.15 |
| leftRearDoor | 0.15 | 0.5 | 0.1 | 0.15 |
| leftRearFender | 0.15 | 0.72 | 0.1 | 0.2 |
| rightFrontFender | 0.75 | 0.08 | 0.1 | 0.2 |
| rightFrontDoor | 0.75 | 0.35 | 0.1 | 0.15 |
| rightRearDoor | 0.75 | 0.5 | 0.1 | 0.15 |
| rightRearFender | 0.75 | 0.72 | 0.1 | 0.2 |
| wheels | 0.0 | 0.12 | 0.15 | 0.1 |

座標はすべて0.01単位なので、右端・下端は浮動小数点の足し算で求めず、0.01単位の整数として足してから100で割る(例 windshield の下端は `(28 + 7) / 100.0` で、roof の上端 0.35 と同じ値になる)。

(`wheels` は代表として左前の位置に置く。図の上では4輪を描いてよいが、タップで選べるのはこの領域)
- `MaintenanceDamageEditing`(列挙): `toggled(_ report: MaintenanceDamageReport, location:) -> MaintenanceDamageReport`(あれば外し、なければ末尾に足す)

### 7.4 画面(両 OS)
- 記録の始め方の先頭に「傷・へこみを記録」(`createRequested(.damage)`)
- 入力画面は `draft.isDamageReport` の時、明細の代わりに損傷の欄を出す。並びは 写真(iOS はカメラを大きく)→ 車の図(タップで場所を入り切り、選んだ場所は色で示す)→ 種類(チップ)→ 状態 → 詳細(大きさ・cm・発見場所・原因・修理の記録〔候補から選ぶ〕・メモ・日時・走行距離)。保存ボタンの可否は入力チェックの結果
- 一覧: 損傷の記録は別アイコン(`exclamationmark.triangle` 系、オレンジは使わず状態の色で示す)のカードで同じ時系列に並べる。選択車両に未修理の傷があれば、一覧の上に車の図と印(`unrepairedDamageMarkers`)の区画を出し、印を押すとその記録を開く
- 車の図は両 OS の `Components/` に `<OS>MaintenanceDamageDiagram` として置き、`MaintenanceDamageDiagramLayout` の座標で描く(判定は Layout を使い、View に座標の判定を書かない)

### 7.5 ローカライズ(ja・en・es)
`maintenance.entry.damage`(傷・へこみを記録)、`maintenance.damage.location.<snake_case>`、`maintenance.damage.kind.<snake_case>`、`maintenance.damage.size.<snake_case>`、`maintenance.damage.cause.<snake_case>`、`maintenance.damage.status.<snake_case>`、`maintenance.issue.missing_damage_location`、`maintenance.issue.missing_damage_kind`、画面の見出しなど画面で使うキー

### 7.6 受け入れ条件
- Domain: 損傷の記録の符号化と復号(damage なしの JSON は nil で読める、damage ありは往復で等しい、nil は書かない)
- Application: 7.3 の規則と境界(入力チェックの4種と並び、各計算から損傷の記録を除くこと、絞り込み、見出し、未修理の印の対象と並び、修理候補、図の判定の内側・外側・境界、全領域が重ならないこと、場所の入り切り)のテストが通る
- 画面: 7.4 の内容。View に新しい判定がない。両 OS のビルド、整備関連の全テスト、複雑さチェックが通る。View が使う `maintenance.` のキーがすべて xcstrings にある

## 8. 段階6の詳細: オーバーホールの段階とネジのチェックリスト

### 8.1 Domain(既存の項目は残し、足すだけ。旧形式からの変換は不要)
- `MaintenanceTighteningStep`(列挙、Codable): `torque(newtonMeters: Double)`、`angle(degrees: Double)`
- `MaintenanceFastenerGroup` に `specifiedSteps: [MaintenanceTighteningStep]`(既定 `[]`)と `tighteningOrder: String`(既定 `""`)を足す。既存の JSON(キーなし)を読めるよう `init(from:)` で `decodeIfPresent` を使う。`expectedCount` は「本数」として使う
- `MaintenanceOverhaulStage`(String の列挙、`CaseIterable`、この順): `disassembly, measurement, partReplacement, assembly, startupCheck`(raw value は snake_case)
- `MaintenanceOverhaulStageCheck { stage: MaintenanceOverhaulStage; completedAt: Date }`
- `MaintenanceRecord` に `overhaulStageChecks: [MaintenanceOverhaulStageCheck]`(既定 `[]`、`decodeIfPresent`、空なら書かない)

### 8.2 Application(`State/`、Foundation のみ)
- `MaintenanceFastenerChecklist`(列挙):
  - `resized(_ group:, boltCount: Int) -> MaintenanceFastenerGroup`: `expectedCount = boltCount`(0未満は0)。`installations` を `boltCount` 件にする。先頭から既存のものを内容ごと保ち、足りなければ `position` が `"#<番号>"`(1始まり)の新しいものを末尾に足し、多ければ末尾から捨てる
  - `toggled(_ group:, evidenceID: UUID, at date: Date) -> MaintenanceFastenerGroup`: その1本の `tightenedAt` が nil なら `date`、あれば nil
  - `photoToggled(_ group:, evidenceID: UUID, photoID: UUID) -> MaintenanceFastenerGroup`: その1本の `photoIDs` に無ければ末尾に足し、あれば外す
  - `status(of group:) -> MaintenanceFastenerGroupStatus { total: Int; checked: Int; removalShortage: Bool; countMismatch: Bool; isComplete: Bool }`。`total` は `installations.count`、`checked` は `tightenedAt` がある数。`removalShortage` は `expectedCount` があり `removedCount < expectedCount`。`countMismatch` は `removedCount > 0` かつ `removedCount != total`。`isComplete` は `total > 0` かつ `checked == total`
- `MaintenanceOverhaulProgress`(列挙): `toggled(_ checks: [MaintenanceOverhaulStageCheck], stage:, at date: Date) -> [MaintenanceOverhaulStageCheck]`(あれば外し、なければ足す。結果は `MaintenanceOverhaulStage.allCases` の順に並べる)、`summary(of checks:) -> MaintenanceOverhaulProgressSummary { completedCount: Int; totalCount: Int(5); nextStage: MaintenanceOverhaulStage? }`(`nextStage` は順に見て最初の未完了、全部済みなら nil)
- `MaintenanceEditorDraft` に `overhaulStageChecks` を足して `makeRecord` で写し、`var hasOverhaulWork: Bool`(明細に `overhaul` がある)を足す
- `MaintenanceAction`: `fastenerAdded`・`fastenerConfirmed`・`latestPhotoLinked` を消し、`fastenerGroupChanged(MaintenanceFastenerGroup)`(id で置き換え)、`fastenerCountChanged(UUID, Int)`(`resized`)、`fastenerToggled(UUID, UUID)`(`toggled`、時刻は注入した `now()`)、`fastenerPhotoToggled(UUID, UUID, UUID)`、`overhaulStageToggled(MaintenanceOverhaulStage)`(時刻は `now()`)を足す。`fastenerGroupAdded`・`fastenerGroupRemoved` は残す
- 表示用のキー(両 OS 共通): `MaintenanceOverhaulStage.localizationKey`(`maintenance.overhaul.stage.<snake_case>`)、`MaintenanceTighteningStep` の書式キー(`maintenance.fastener.step.torque`「%@ N·m」・`maintenance.fastener.step.angle`「%@°」)を返すプロパティ

### 8.3 画面(両 OS、`Views/MaintenanceEditor/` の締結記録の部品を作り直す)
- オーバーホールの段階: `draft.hasOverhaulWork` の時、5段階のチェック(完了日時つき)と「次は◯◯」の表示
- ネジ: `draft.hasHeavyWork` の時。部位ごとのカードに 名前・場所・本数(ステッパー → `fastenerCountChanged`)・回収本数・段階締めの指定(トルク/角度の行を足す・消す)・締め付け順・分解時のメモ、警告(`removalShortage`・`countMismatch`)、進み具合(`checked/total`)、番号つきのチェックリスト(押すと ✓ と時刻。1本ごとに実測トルク・工具・写真の紐づけを開ける)
- 文言は ja・en・es で足し、View が使う `maintenance.` のキーがすべて xcstrings にあることを確かめる

### 8.4 受け入れ条件
- Domain: 新しい項目のない既存の JSON(段階1の形・旧形式)を読める、往復で等しい、空の時は書かない
- Application: 8.2 の各規則と境界(本数を増やす・減らす・0・負、✓の入り切り、写真の入り切り、`status` の各フラグの境界、段階の入り切りと並び、`summary`)、モデルの Action(時刻は注入した値)のテストが通る
- 画面: 8.3。View に新しい判定がない。両 OS のビルド、整備関連の全テスト、複雑さチェックが通る

## 9. 段階7の詳細: 写真を記録から分けて同期

今は全記録を写真の画像ごと1つの JSON アセット(`MaintenanceCatalog`)で同期しており、写真が増えるほど毎回の同期が重くなる。写真の画像を1枚ずつ別の CloudKit レコードにし、カタログには写真の説明と ID だけを残す。端末内の DB(`maintenance_records.payload`)は今のまま画像を含めて保存する(端末内の分離は範囲外)。

### 9.1 Domain
- `MaintenancePhoto` の `data` が空の時は JSON に `data` を書かない。読む時に `data` が無ければ空の `Data` にする。`data` を含む既存の JSON はそのまま読める。
- `MaintenancePhoto.hasImageData`(`data` が空でない時 true)を足す。空は「画像をまだ取得できていない」を表す。

### 9.2 Application
ポート `Application/Features/Maintenance/Ports/MaintenancePhotoRemoteStore.swift`(`@MainActor`):

```swift
protocol MaintenancePhotoRemoteStore {
    /// ids のうち遠隔にある写真の ID を返す。
    func existingPhotoIDs(among ids: Set<UUID>, for accountIdentifier: String) async throws -> Set<UUID>
    /// 写真1枚の画像を遠隔へ保存する(同じ ID は上書き)。
    func uploadPhoto(_ photo: MaintenancePhoto, for accountIdentifier: String) async throws
    /// ids の画像を返す。遠隔に無い ID は結果に含めない(失敗にしない)。
    func photoData(for ids: Set<UUID>, accountIdentifier: String) async throws -> [UUID: Data]
    /// ids の写真を遠隔から消す。無い ID は成功として扱う。
    func deletePhotos(_ ids: Set<UUID>, for accountIdentifier: String) async throws
}
```

`SynchronizeMaintenanceRecordsUseCase.init(localRepository:remoteStore:photoStore:accountDeletionCheck:)`(`photoStore` は必須)。`execute` の手順:

1. 削除済みの印を確かめ、端末内とカタログを読み、今の `merge` で1つにする。
2. 削除済み(`deletedAt != nil`)の記録は `photos` を空にする。
3. 画像の手元の在りか: 端末内とカタログ(統合前)の全記録の写真のうち、`data` が空でないもの。同じ ID は端末内を優先する。
4. 「生きている写真」= 削除済みでない記録の写真。手元に画像が無い ID があれば、まとめて `photoData` で取り、得た画像で埋める。遠隔にも無い ID は `data` を空のまま残す(画面では「取得できていない」と出す)。
5. アップロード: 生きている写真のうち、画像があり、かつ統合前のカタログに「`data` が空の写真」として載っていなかった ID を候補にする(カタログに空で載っている写真は、アップロード済みとみなす)。候補があれば `existingPhotoIDs` で確かめ、遠隔に無いものだけ `uploadPhoto` する。
6. 削除: 統合前の端末内とカタログの全記録に出てくる写真 ID から、生きている写真の ID を除いたものがあれば `deletePhotos` する。
7. 端末内へ画像込みで `replaceAll`、カタログへ全写真の `data` を空にして `saveRecords` する。返り値は今と同じ。
- 写真が1枚も関わらない時は、ポートを1回も呼ばない。
- ポートが投げたら `execute` も投げ、手順7のどちらの保存もしない。
- 旧形式(カタログに画像が入っている)は、手順3で画像の在りかとして使い、手順5で1回だけアップロードされる。これで移行が済む。

### 9.3 Data
- `Data/Network/CloudKit/CloudKitMaintenancePhotoRemoteStore`(`MaintenancePhotoRemoteStore` を実装)。`init(recordStore: any CloudKitPrivateRecordStore, fileManager: FileManager = .default)`。
  - レコード種別 `MaintenancePhoto`。レコード名 `maintenance-photo-<アカウントの指紋>-<写真IDの小文字>`。フィールド `accountFingerprint`(String)、`photoID`(String、小文字)、`photoAsset`(Asset)。
  - 有無の確認は `desiredKeys: []` で1件ずつ取る。画像は `photoAsset` のファイルを読む。アップロードは一時ファイルに書いて上書き保存し、一時ファイルを消す。削除は `deleteRecordIfPresent`。
  - `deleteAllPhotos(for:)`: `accountFingerprint ==` のクエリで全件を取り、1件ずつ消す。
- アカウントの指紋(SHA-256 の小文字16進)は新しい型 `CloudKitAccountFingerprint` にまとめ、新しい店と `CloudKitMaintenanceRemoteStore` で使う(ほかのファイルは触らない)。
- `CloudKitMaintenanceRemoteStore.deleteAllMaintenanceData` は、写真を全部消してからカタログを消す。
- 両 OS の組み立てで `photoStore` を渡す。
- `Documentation/CLOUDKIT_SCHEMA_DEPLOYMENT.md` の表に `MaintenancePhoto` を足す(`accountFingerprint` は Queryable)。

### 9.4 画面
- 写真のサムネイル(両 OS の `*MaintenancePhotoThumbnail` と、画像を直接描く箇所すべて)は、`hasImageData` が false の時に画像の代わりに「写真をまだ取得できていません」(`maintenance.photo.unavailable`、ja・en・es)を出す。

### 9.5 受け入れ条件
- 9.1 の読み書きと旧形式の読み込み、9.2 の手順ごとの分岐(新しい写真のアップロード、取得、遠隔に無い写真、旧形式の移行、アップロード済みの省略、写真の削除、削除済みの記録、ポートの失敗、写真なし)、9.3 の店の振る舞い(レコード名・フィールド・有無・取得・削除・全削除)のテストが通る
- 両 OS のビルド、整備関連の全テスト、複雑さチェックが通る
- PR 説明に「本番スキーマへの反映が必要」と書く。反映前の TestFlight 版では、新しい写真を含む同期が失敗する
