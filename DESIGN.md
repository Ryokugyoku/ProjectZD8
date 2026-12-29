# Design System: RevTorque Insight — Apple HIG (iOS 26 & macOS 26)

> **位置づけ**: 本ドキュメントはグローバルルール `ui-design-gate` に基づく **RevTorque Insight** の統一デザイン指針書です。Stitch 共通 Design System（`assets/efcc7a46727c453d9d736b2e095007e8` / `DESIGN.md` ID: `5639576107296153500`）および [`Documentation/HIG_REDESIGN_AND_ISSUE_FIX_PLAN.md`](Documentation/HIG_REDESIGN_AND_ISSUE_FIX_PLAN.md) の確定方針を正本として集約しています。

---

## 1. コンセプト＆トーン
- **サービスの目的**: OBD-II アダプター経由で車両テレメトリ・走行ログ・整備記録・交通規制照合を扱う、自動車オーナーおよびスポーツ走行ドライバー向けの計測・分析アプリケーション。
- **世界観キーワード**: 精密・透明・ネイティブ・実直な計器美（Engineering Reliability & Native Apple Control）。
- **避けたい NG 表現**:
  - 過剰なネオン／サイバーパンク／ゲーム風ゲージの乱立。
  - 情報層（リスト・カード・テーブル）への不要な透過ガラス（Liquid Glass）乱用による可読性低下。
  - 未確定・未計測の値（距離 `nil`、未取得 PID 等）を `0` や「異常なし」として見せかける誤誘導表現。

## 2. 遊び心・デザイン性の温度感（Lv.1〜5）
- **Lv.2（ストイック機能美ベース ＋ 精密な計器アクセント）**:
  Apple 標準のプラットフォーム秩序（`.insetGrouped` / `NavigationSplitView` / Liquid Glass コントロール）を徹底した上で、シアンとオレンジの限定アクセント・等幅数字による計器らしさでプロフェッショナルな道具感を演出する。

## 3. ベース指針の選定
- **Apple Human Interface Guidelines（iOS 26 / macOS 26）**
  - **選定理由**: iPhone（5 タブ＋`NavigationStack`＋`.insetGrouped`）と macOS（`NavigationSplitView`＋2〜3 ペイン List-Detail＋`.grouped`）のマルチプラットフォームにおいて、OS 標準の操作感・アクセシビリティ（Dynamic Type / VoiceOver）・Liquid Glass コントロール層分離と最も高い親和性を保つため。

## 4. ビジュアルの「フック（主役要素）」
1. **Control Layer と Content Layer の厳格な二層分離**: 操作クローム（タブバー・ツールバー・ナビゲーションボタン・セグメントピッカー）のみに Liquid Glass を適用し、コンテンツ層はシステム背景と `1pt` ヘアライン区切り線で明瞭に整える。
2. **計器視認性を支える等幅数字と限定アクセント**: すべてのテレメトリ・時刻・距離・経過時間・件数に `.monospacedDigit()`（`tabular-nums`）を強制し、注意／ピーク／未紐付けのみにオレンジ（`#FF9500`）を限定配置する。

## 5. カラー＆テーマ（`Shared/DesignSystem/Tokens/DesignColorTokens.swift`）
ライト・ダーク両テーマ（システム連動）に対応する：
- **Primary Accent（シアン）**: Light `#007DA6` / Dark `#05C7E6`（主要アクション、選択状態、進捗、同期強調）
- **Warning / Peak（オレンジ）**: `#FF9500`（ピーク閾値、期限アラート、未紐付けセッション警告、同期失敗警告、停止要確認のみ）
- **Connected / Healthy（システムグリーン）**: `#34C759`（OBD アダプター接続済み・取得完了・検証済み）
- **Destructive / Error（システムレッド）**: `#FF3B30`（削除操作・致命的エラー・保存失敗）
- **Surface / Background / Separator**:
  - iOS Grouped Background（`#F2F2F7` / Dark System）、Elevated Card（`#FFFFFF` / Dark Secondary Grouped）
  - macOS Native Window / Split Surface、1pt 区切り線（`separator`）
  - テキスト階層：`textPrimary` / `textSecondary` / `textTertiary`

## 6. タイポグラフィ（`Shared/DesignSystem/Tokens/DesignTypographyTokens.swift`）
- **フォントファミリー**: システム標準（SF Pro ＋ ヒラギノ角ゴ）＋英語技術単位（`RPM`, `km/h`, `°C`, `kPa`, `V`, `Nm`）。
- **スケール**: Apple 標準ダイナミックタイプ準拠（Large Title 34pt / Title2 22pt / Body 17pt / Subheadline 15pt / Footnote 13pt / Caption 11pt）。
- **数値精度**: `.designNumericFont()` / `.monospacedDigit()` を全数値指標・日時・距離・時間へ必須適用。

## 7. レイアウト・形状・モーション（`DesignSpacingTokens.swift` / `DesignRadiusTokens.swift` / `DesignSurfaceStyle.swift`）
- **余白密度**: `space-xs (4pt)` / `space-sm (8pt)` / `space-md (12pt)` / `space-lg (16pt)` / `space-xl (24pt)`。
- **角丸**: Grouped カード・リスト `12pt〜16pt`（`.continuous`）、ボタン・バッジ `10pt〜12pt` またはカプセル（`9999px`）。
- **モーション**: OS 標準遷移と控えめな状態変化のみを使用し、`prefers-reduced-motion`（`accessibilityReduceMotion`）を尊重する。

## 8. 対象デバイス＆品質基準
- **対象デバイス**: iPhone（iOS 26+ 縦画面・片手操作・5 タブ構成）、Mac（macOS 26+ `NavigationSplitView`＋2〜3 カラム・ウィンドウリサイズ対応）。
- **品質・アクセシビリティ基準**:
  - WCAG AA コントラスト比確保、Dynamic Type 拡大時のレイアウト非崩落。
  - UI テスト識別子（`ios-*` / `macos-*`）互換維持。
  - アプリ内 `.environment(\.locale)` 変更への完全追従（View 内 `String(localized:)` 直呼び禁止）。

## 9. Stitch 連携記録
- **Stitch Project**: `RevTorque Insight — Apple HIG (iOS & macOS 26)`（Project ID: `12163079398835975939`）
- **Stitch Design System**: `assets/efcc7a46727c453d9d736b2e095007e8`（`DESIGN.md` ID: `5639576107296153500`）
- **合意済み Screen ID 一覧**:

| # | 画面名 | iPhone (`MOBILE`) | macOS (`DESKTOP`) | 状態 |
| :--- | :--- | :--- | :--- | :--- |
| 1 | ログイン・ウェルカム | `7fbcf7c0afbe4e24bdf0aebea024b48c` | `0349f79c4abc459f80a1d842199c136f` | Phase 1 実装済 |
| 2 | 設定 | `ea39c17441f04498acdc4cb713be95b8` | `e8f521dd9b3347089b951017a7c89a9a` | Phase 1 実装済 |
| 3 | ホーム＆ライブテレメトリ | `954d13e16946462cbde3fdc426bbeca3` | `6c07b6d4048f40db9adc2b0e2096aa88` | Phase 3 実装済 |
| 4 | ガレージ・車両管理 | `07f8dce6dc2b4c388b0336b06d097f2d` | `f49ef8865929437eb2ccb44b683cd083` | Phase 4 実装済 |
| 5 | 整備記録・メンテナンス一覧 | `bc1a5e8741b140d78089671fe08d19e4` | `e73b23374fcf4403824ade50f7bf13c5` | Phase 5 実装済 |
| 6 | 整備記録エディタ | `bc07e6a568604eadb88cc345c8b5f705` | `502bc4fc664742f88c6ad60db30e2fea` | Phase 5 実装済 |
| 7 | 走行ログ履歴 | `c062fcf1c8944b7a8cc18b67ae0e1b83` | `7c569074e40e4bf2b3cf0f4013548a1f` | Phase 6 実装済 |
| 8 | 走行ログ分析（初版） | `8332faa87527410fb274a97a6fa10675` | `15f93df3bbb548e1a784051ec5b43e32` | Phase 7 予定 |
| 9 | 走行ログ分析 v2（AI サマリー付） | `1b7e09a08957447a94dd6451fd95c20a` | `3d5841d62c034655a68548eefc3083ee` | Phase 9 予定 |
| 10 | 車両コンディション総括（初版参考） | `d4898819907b4c0e803918f3f2a0087d` | `cc4315ab9ce14cf2b6e04127021f98a8` | Phase 9 参考 |
| 11 | 車両コンディション総括 v2（旧案） | `2635bd5e050947f88154b3cfabd8e6f8` | `63c8caaeb1144d3290b3bce9c7afb7e5` | 下記 12〜17 へ刷新合意 |
| 12 | 全体解析ハブ（車両解析・王道 Bento） | `e5cc15c3f2da4e1d9d5a12d9af76e464` | `514953ff747c4480881a64d6ed2ed49e` | 合意済（実装予定） |
| 13 | エンジン解析（Telemetry Workstation） | `ebf882ce5092452d8b19aa74c1199eab` | `98f821773e1a4b3cac4663947604f386` | 合意済（実装予定） |
| 14 | 熱マネジメント解析（Telemetry Workstation） | `407b47b5019d4bb89f4d4540b87f8683` | `4fc6b0a7bb034163a58c8fb2ede73451` | 合意済（実装予定） |
| 15 | 駆動・ミッション解析（Telemetry Workstation） | `b8d356c7a2624f9aae05c512102a8fd5` | `f05d468eaa50440f98ed3713240a83c6` | 合意済（実装予定） |
| 16 | 走行・ドライビング解析（Telemetry Workstation） | `d457cc54f5934bcdabea62dced873fd5` | `d0425b6a0e5842209424730a2ab60f78` | 合意済（実装予定） |
| 17 | 電装・ヘルス解析（Telemetry Workstation） | `7e9d27a42e344a3aa5ae0fb10ef6b006` | `d74d0e18dcaa444facf14b95b2dcf7c3` | 合意済（実装予定） |
| 18 | ガレージ一覧・詳細（法定検査期限警告付・Issue #53） | `10a8055b1e0c4b5b87e5e093773b35db` | `bbe405559be4478bacf487ebf3904396` | Issue #53 実装済 |
| 19 | 車両エディタ（型式・検査期限・補完/OCR 入口・Issue #53） | `0ff1572805514a9a8819eabd5e200852` | `ec276bea2bca4243b5fb2767e9c64fc0` | Issue #53 実装済 |
| 20 | 車両諸元自動補完＆RAG/OCR シート（Issue #53） | `3d50e6eaacc94b0bb2b984b27f08cf0a` | `30f2fe480bd94875b12e87be84766c03` | Issue #53 実装済 |
| 21 | 確認・差分プレビュー画面（Issue #53） | `6ed5080cefb74591a693b408983c660a` | `07c1851602a84a7082e1b64405b6f273` | Issue #53 実装済 |
| 22 | Safari 補助連携（手動貼付抽出・Issue #53） | `222a8894945d41518f740467c79cf018` | `9d3e98bedba24fc585acd43cc26bc053` | Issue #53 実装済 |
| 23 | 未登録 OBD 識別→既存未紐づけ車両マージ選択（Issue #53） | `6e931053330e460d88ebc28ddb307d46` | `8ec57eced6224900bd675f561a9d4da9` | Issue #53 実装済 |
| 24 | 車両 PID 設定シート（5 系統・重複切替・負荷・再探索・Phase 3 PR-B） | `139f4a4d91684c4c8fe96cedb708d40b` | `28f5bf29fb9c44b9af446abbf8a34fcc` | 合意済（Phase 3 PR-B 予定） |
| 25 | セッション詳細・取得負荷＆実測レート振り返りカード（Phase 3 PR-C） | `9f2e2f2eab3b4b4981040c8cbdbed5de` | `59e8faaf076e454dbc03865f7947951d` | 合意済（Phase 3 PR-C 予定） |
| 26 | Live Activity 記録終了状態・負荷振り返り 1 行注意（Phase 3 PR-C） | `4c3717f1504d4a6fa8bafac993d774b7` | `—`（iOS 専用） | 合意済（Phase 3 PR-C 予定） |
| 27 | 解析 `ⓘ` 算出根拠（定義リビジョン）＆実験的 PID 確認（Phase 3 PR-D） | `c845de25ed1e499b820f750bd24c709b` | `8cf0300eb76d4f77a1a4b832a2af4478` | 合意済（Phase 3 PR-D 予定） |
| 28 | 独自PID探索・数式ラボ（Issue #56 Phase 2.5・案A 王道 Apple HIG クリーン） | `7b044fbea24248c2ab8141cd355e8d57` | `59ac5d844d8b426ba72fe42a639b2d30` | 合意済（Issue #56 予定） |
| 29 | コミュニティPID投稿・信頼性報告（Issue #56 Phase 2.5） | `b741d0eaf9e94273804ec4e906bb97e4` | `b2f9ec92de574887a48079cd6fb14b7a` | 合意済（Issue #56 予定） |
| 30 | シャシー・駆動拡張診断＆動的指標（Issue #57 Phase 4・ベース案） | `9fa21571358a4680a3eb6892afd967c1` | `515c20b2d6e4458c97318fe7fe6cf854` | 合意済（Issue #57 予定） |
| 31 | エンジン・電装 拡張診断カード（Issue #57 Phase 4） | `8370b8cf7e1443bcb53f043afb180443` | `17208978886e4c79b0dc764a9dec5d67` | 合意済（Issue #57 予定） |
| 32 | 単一セッション解析・3表現モードチャート（Issue #57 Phase 4） | `815be250419b42c7bfd40e4a15231508` | `b7553e1623994b108cb12c8e11d1c40d` | 合意済（Issue #57 予定） |
| 33 | アダプター選択・接続詳細モーダル（案1: ネイティブ HIG グループド・Issue #80） | `f8b18f32a67a41138d8bbeafbb1b4c80` | `58883a033f774430b2103cde8c7a6400` | 合意済（Issue #80） |
| 34 | 初回記録開始方法選択＆走行ルート（GPS）案内統合シート（案1・Issue #100） | `20b129b1468742b6b3ffffea41215e77` | `—`（iOS 専用） | 合意済（Issue #100 実装予定） |
| 35 | 故障コード（DTC）単発読取＆フリーズフレーム詳細シート（案1・Issue #120） | `b6684e544d5743c1aed4dec1808c70cb` | `9ec143b69de3434d999981e7b80f30d9` | 合意済（Issue #120 実装中） |

### 解析画面刷新の確定 UI ルール（#12〜#17 共通）
- **グラフ描画**: ネイティブ **Swift Charts（iOS 26 / macOS 26）＋ SwiftUI `Canvas`** を採用（`WKWebView` は不使用）。
- **算出根拠の透明性**: 全解析カード右上に `ⓘ`（算出根拠インスペクター）を標準配置し、使用 PID・気象データ・抽出条件・算出式（等幅フォント）・実測サンプル数・限界/未考慮事項を公開する。
- **Capability 駆動の自動最適化**: 車両で未取得の PID（例：BRZ 実機で未取得の AT 油温等）は空欄表示せず、該当拡張カードを非表示とする。エンジン型式未入力時は型式チップを非表示とする。
- **整備部品の厳密なドメイン分離**: 各詳細画面では自領域に属する整備部品のみを表示し、無関係な部品（例：エンジン解析への AT オイル表示）を混在させない。

### 車両諸元自動補完・法定検査期限・OBD マージの確定 UI ルール（#18〜#23 共通 / Issue #53）
- **採用方向性**: **案A（王道 Apple HIG クリーン）** — `.insetGrouped` / `NavigationSplitView` / ネイティブシート構成を維持し、Liquid Glass は操作クロームのみに限定する。
- **法定検査期限の 3 段階配色**: 60日以内予告はシアン（`#007DA6` / Dark `#05C7E6`）、30日以内警告はオレンジ（`#FF9500`）、期限超過は赤（`#FF3B30`）で表示し、満了日・残日数は等幅数字（`tabular-nums`）で表記する。
- **NHTSA vPIC 照会の明示操作限定**: VIN を米国 NHTSA vPIC へ送信する導線は非 PII 車種検索（辞書・Wikidata/Wikipedia）から視覚的に分離し、ユーザーの明示ボタン操作時のみ送信することを注記する。
- **確認・差分プレビューの安全設計**: 「AI 推測（要確認）」オレンジバッジ、出典 URL、PII 混入確認注意バナーを標準表示し、既存入力値がある項目は誤上書き防止のため初期未選択とする（反映先は編集中ドラフトのみ）。
- **Safari 補助連携と OCR の OS 差・非自動取得原則**: iOS は `SFSafariViewController` ＋コピーした URL/テキスト貼付バー、macOS は既定ブラウザ起動＋URL/テキスト貼付シートとし、URL/DOM の自動取得は行わない（HTTPS 限定・`robots.txt` 遵守を明記）。macOS 書類 OCR は画像・PDF ファイル専用（カメラ権限非追加）とする。
- **段階露出・実装時微調整**: PR2 時点では PR3 範囲（Safari 補助連携・自動 RAG）の未実装導線を非表示とする。iOS #18 の下部タブバー表記・サブタイトル省略、および iOS #23 の重複「キャンセル」ボタンは SwiftUI 実装時に整理する。

### Phase 3（拡張 PID 5 系統統一・重複切替・負荷振り返り・定義リビジョン）の確定 UI ルール（#24〜#27 共通）
- **車両 PID 設定シート（#24 / PR-B）**:
  - **採用方向性**: iOS は **案1（王道 Apple HIG `.insetGrouped`）**、macOS は上部負荷サマリーバー＋5 系統サイドバー構成を採用する。
  - **上部負荷インジケータと誤誘導防止**: 総有効件数・高頻度（`.high`）件数・裏収集中の実験 PID 件数内訳の**実数のみ**を等幅数字（`.monospacedDigit()`）で表示する（モック上の「20 Hz」等の未計測推定値は実装時に非表示）。目安超過時（初期推奨：`.high >= 8` または総有効 `>= 25`）のみオレンジ（`#FF9500`）の控えめ注意を表示する。
  - **同一 `CanonicalMetricKey` の重複グループ化＆手動切替**: 標準側にシアン（`#007DA6` / Dark `#05C7E6`）「推奨」バッジを付与し、2 候補はネイティブセグメントで切替、3 候補以上になった場合はメニューピッカー／ラジオ行へフォールバックする。
  - **手動再探索＆実験的 PID トグル**: 「対応 PID を再探索」シアンボタンは走行記録中（`isConnectionActive == true`）に無効化して停止後実行の案内を表示し、未接続等の失敗はシート内インラインバナーに留める（Home タブ乗っ取り禁止）。「実験的／検証 PID を表示」トグル（iCloud KVS 同期・裏収集とは完全独立）ON 時のみオレンジ `experimental` バッジ付き行を表示する。
- **セッション詳細の取得負荷・実測レート振り返りカード（#25 / PR-C）**:
  - **採用方向性**: iOS は **案2（テレメトリ・ワークステーション形式）**、macOS は 4 カラム横並び KPI 構成を採用する。
  - **誤報防止 4 条件ガード＆未計測時の扱い**: 主指標（実測高頻度レート Hz・平均周回時間 秒）と副指標（有効計測時間・完了バッチ数）を等幅数字で表示し、4 条件（有効時間 `>= 180` 秒・完了バッチ `>= 10`・レート低下・拡張 PID または多項目寄与）がすべて成立した時のみ主指標へのオレンジ強調・注意ボックス・シアン「車両 PID 設定を見直す」導線を表示する。負荷要約が `nil`（未計測・別端末同期・`.high` 対象 0 件等）のセッションでは `0` や「正常」に潰さず非表示とする。
- **Live Activity 終了状態の負荷振り返り 1 行注意表示（#26 / PR-C・iOS 専用）**:
  - ロック画面終了カード下部および Dynamic Island expanded bottom に、ヘアライン区切りの**控えめな 1 行オレンジ注意表示**のみを配置する（条件未成立時は非表示）。ローカル通知（`UNUserNotificationCenter`）は使用しない。
- **解析 `ⓘ` インスペクター＆実験的 PID 確認表示（#27 / PR-D）**:
  - 算出根拠 `ⓘ` インスペクターへ **適用定義リビジョン（等幅シアンピル）**・実採用 PID（16 進 DID / CAN ヘッダー）・採用ソース・実測サンプル数・算出式（等幅コード枠）を標準表示する。
  - `showsExperimentalPIDs == true` 時のみ表示される「実験的 PID（検証用）」セクション（iOS は単一セッション解析本文下部、macOS はチャート下部の折りたたみテーブル）に、オレンジ `experimental` バッジ・暫定生値（`raw`）・16 進バイト列（`HEX`、等幅）および「統計・注目イベント・AI サマリー・ハブ集計から除外」の注記を表示する。
- **共通実装規約**: すべての新規文言は `Localizable.xcstrings`（`ja` / `en` / `es` 3 言語）キー経由で `.environment(\.locale)` に追従させ、ライト／ダーク両対応・Liquid Glass 二層分離を厳守する。

### 独自PID探索・コミュニティ共有の確定 UI ルール（#28〜#29 共通 / Issue #56）
- **採用方向性**: Screen #28 iOS は **案A（王道 Apple HIG クリーン）** を採用し、`.insetGrouped` のゆったり余白・片手操作性重視・数式ラボ折りたたみカードで構成する。macOS は `NavigationSplitView` による左ペイン探索リスト＋右ペイン数式エディタ構成を採用する。
- **`experimental` 警告バナー**: 画面上部にオレンジ（`#FF9500`）の警告バナーを常時配置し、「実験的データの収集対象であり、通常の統計・AI要約・全体解析ハブから除外される」旨を明示する。
- **データ元バッジ 3 種の識別**: 管理者公式・コミュニティ承認済み・端末独自の 3 種のデータ元バッジを明確に識別表示する。
- **コミュニティ投稿・削除時の法務/プライバシー保護（#29）**: 投稿確認シートに必須同意チェック（`OBDb` 等の外部 DB からの JSON・固有 ID・説明文のコピー転載禁止）を配置する。また、アカウント削除時は公開済み匿名技術データを維持しつつ、端末内の個人・アカウント紐付けを完全消去する旨を注記する。
- **エラー・排他制御のインライン完結**: 接続・実行排他ブロックや数式・入力のバリデーション失敗などのエラー表示はすべて専用画面内のインライン表示に留め、無関係な画面（Home 等）を乗っ取らない。

### Phase 4（拡張 PID カテゴリ別診断カード・動的指標・3 表現モードチャート）の確定 UI ルール（#30〜#32 共通 / Issue #57）
- **採用方向性**:
  - Screen #30（シャシー・駆動拡張診断＆動的指標）の iOS は **ベース案（バランス型：3 列 KPI ＋ 4 輪 2×2 グリッド）** を採用する。
  - macOS は `NavigationSplitView` ＋ 2×2 Tier 1 グリッド ＋ 下部横幅 Tier 2 テーブル ＋ 右側 `280pt` `ⓘ` インスペクター構成を採用する。
- **2 層表示構成（Tier 1 / Tier 2）と除外境界**:
  - **Tier 1（専門診断カード）**: 各系統固有の診断カード（#13 エンジン：VVT/ラフネス/失火/ノック、#14 熱：触媒/MT・デフ/IC/DPF/ファン、#15 駆動：タービン速度比/AT 油温正本、#16 走行：舵角/ブレーキ/4 輪車輪速、#17 電装：バッテリー充放電・温度・SOC/オドメータ）を表示する。
  - **Tier 2（汎用動的セクション）**: `OBDPIDCategoryResolver.resolveOptional(...)` で分類された `verified` かつ `originKind != .localCustom` の残余指標のみを表示し、未分類（`nil`）・`experimental`・`.localCustom` および Tier 1 消費済みキー（#14 に対する `.atFluidTemperature` / 旧 `0x21/0x17` 含む）を除外して二重表示を防ぐ。
- **未観測・データ不足の非 0 表現と安全表現ルール**:
  - Capability 対応済みでも対象期間内の有効サンプルが 0 件の項目は `0` や「正常」「異常なし」に潰さず、グレーバッジ「期間内データ不足（未観測）」＋`--` で明示する。
  - 全カード右上に `ⓘ`（定義リビジョン `rev.x` シアンピル・配信元・抽出条件・実測中央間隔の限界注記）を標準配置し、`SessionAnalysisSafetyValidator` 禁止表現（健康度%、残存寿命、故障断定、修理処方）を一切使用しない。
- **単一セッション解析・3 表現モードチャート（#32）**:
  - `.continuousWaveformWithGapBreaks`: 高頻度連続波形はオーバーシュートのない線形折れ線とし、通信空白区間（`> max(medianGap * 3.5, 10.0)` 秒）で線を完全切断＋薄いグレー帯「未計測区間」を表示する。
  - `.discreteBinaryBand`: `unit == "state"`（ブレーキスイッチ等）は斜め補間を禁止し、ON/OFF 水平矩形ステップ帯で描画する。
  - `.sparseStepOrPoints`: 実効レート `< 0.15 Hz` の低頻度指標（AT 油温・オドメータ等）はスプライン補間を禁止し、実測 `PointMark` ドット＋控えめなガイド線と周期ピル（「実測中央間隔 41.0 s」等）で表示する。
- **SwiftUI 実装時の確定微調整事項**:
  1. iOS 下部タブ選択状態はモック #30/#31 の「整備」ハイライトではなく、実導線の **「履歴」タブ選択状態** を維持する。
  2. iOS ヘッダーサブタイトルや「その他の取得済み指標（自動参加）」の途中折り返しは簡潔ラベル・余白調整で解消する。
  3. macOS #30 の「ON 回数」「ヨーレート」「サンプル数」列には最小幅を確保して縦折り返しを解消し、4 輪車輪速の単位表記は全 4 セルで統一する。
  4. macOS #30 のダミー表示コード（`22 102A` / `22 102B` / `22 1030`）は実装へ流用せず、実在する `OBDPIDDefinition` / `CanonicalMetricKey` の値のみを表示する。
  5. macOS #32 の同期カーソル縦破線はプロット領域内のみへクリップし、見出し・バッジへの被りを防ぐ。
  6. macOS #32 の「低頻度実測点プロット」バッジにはオレンジを使用せずグレーまたはシアン薄 tint へ統一し、オレンジ（`#FF9500`）は最高値ドット・ノック遅角ピーク等のピーク強調のみに限定する。

### 初回記録開始方法選択＆走行ルート（GPS）案内統合シートの確定 UI ルール（#34 / Issue #100・iOS 専用）
- **採用方向性**: **案1（左揃えヒーロー ＋ セクション見出し分離 ＋ 分離カード）** を採用し、既存の左揃えヒーロー見出しを継承しつつ「車両検知時の記録開始（必須 2 択）」と「走行ルート（オプション）（任意 GPS 設定）」をセクション見出しで明確に分離する。
- **シート閉鎖不可維持**: `.interactiveDismissDisabled(true)` を維持する（モック上のグラバー線は実装時に非表示）。2 択ボタン押下で選択完了・閉鎖し、GPS トグルは任意設定とする。
- **GPS 状態通知ボックスの再利用**: 設定画面と共通の `DesignStatusNoticeBox`（`DesignColorTokens.backgroundSecondary` 背景・警告時オレンジアイコン・設定アプリリンクはシアン）を統合し、使用中のみ許可警告・概略位置注意・設定アプリ遷移を既存ロジックのまま提供する。

### 故障コード（DTC）単発読取・フリーズフレーム詳細シートの確定 UI ルール（#35 / Issue #120）
- **採用方向性**: **案1（王道 Apple HIG・単発読取専用）** を採用し、iOS は `.insetGrouped` リストによるタップ展開式詳細表示、macOS はネイティブ List-Detail インスペクター構成（左ペイン：サービス状態・DTC 一覧／右ペイン：解説・フリーズフレーム詳細）とする。
- **読み取り専用方針（Service 04 非搭載）**: 安全方針により DTC 消去機能（OBD-II Service 04）は一切搭載せず、読み取り・確認のみを提供する。ライブ接続中（デモ含む・切断処理中を除く）のみ起動ボタンを表示する。
- **種別ごとの色分け規約**: 確定 DTC（Service 03）は赤（`#FF3B30`）、保留 DTC（Service 07）はオレンジ（`#FF9500`）、永続 DTC（Service 0A）はグレー（`#8E8E93`）でバッジ・ステータスを統一する。
- **計器数値と再読取中表示**: DTC 件数・CAN ID・フリーズフレーム計測値にはすべて等幅数字（`.monospacedDigit()`）を適用する。再読取時は前回スキャン結果を保持したまま上部インライン進捗とキャンセル導線を表示する。
- **非隠蔽・部分異常表現と安全基準**: `NO DATA`・負応答（`7F`）・通信エラー・一部サービス/一部 ECU の部分失敗を「異常なし（0 件）」へ丸め込まず、サービス別ステータスおよびインライン警告として明示表示する。解説・点検目安・確定 0 件文言・常時表示する免責注記はすべて `SessionAnalysisSafetyValidator`（禁止表現 0 件）に準拠する。
