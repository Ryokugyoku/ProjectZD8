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
| 11 | 車両コンディション総括 v2 | `2635bd5e050947f88154b3cfabd8e6f8` | `63c8caaeb1144d3290b3bce9c7afb7e5` | Phase 9 予定 |
