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
| 3 | Application: 入口(よく使う作業・ツリー選択)、明細の入力状態、表題の自動生成、入力チェック、未保存の確認、部品別履歴、メンテナンス状況、走行距離の初期値ポート。`MaintenanceModel` を責務ごとに分ける | 2 | 未着手 |
| 4 | iOS 画面(1画面1フォルダ、カメラ/写真ライブラリ対応) | 3 | 未着手 |
| 5 | macOS 画面(1画面1フォルダ) | 3(4と並行) | 未着手 |
| 6 | オーバーホールの段階とネジのチェックリスト(§1.6) | 3 | 未着手 |
| 6b | 外装の傷・損傷の記録(§1.7) | 3 | 未着手 |
| 7 | 写真を記録から分けて同期(CloudKit の種別を足す場合は `CLOUDKIT_SCHEMA_DEPLOYMENT.md` を更新し、本番スキーマへの反映が必要) | 4・5 | 未着手 |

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
