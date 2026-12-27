#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の 5 系統解析画面（#13〜#17）下部で共有する Tier 2 汎用動的指標テーブルカードです。
///
/// 検証済みかつ公式／コミュニティ承認済みの残余指標のみを等幅数字の横幅テーブルとして描画し、
/// 0 件時（`presentation.isVisible == false`）は何も描画しません。
struct MacOSAnalysisDynamicMetricsCard: View {
    /// Tier 2 汎用動的セクションの純粋表示モデルです。
    let presentation: AnalysisDynamicCategoryPresentation
    /// UI テスト用のアクセシビリティ識別子です。
    let accessibilityIdentifier: String
    /// 右上および各行の `ⓘ` ボタン押下時に計算根拠を起動するクロージャです（`nil` 時は内蔵ポップオーバーを使用）。
    let onOpenInspector: ((AnalysisCalculationInspectorPresentation) -> Void)?
    /// タイル ID ごとの補間限界注記マップです。
    private let samplingNotesByTileID: [String: String]

    /// テーブル行の選択状態（ヘッダー右上 `ⓘ` 押下時の対象解決用）です。
    @State private var selectedTileID: String?

    /// Tier 2 汎用動的指標カードを生成します。
    ///
    /// 責務: `AnalysisDynamicCategoryPresentation` の実在データとインスペクター起動クロージャを保持します。
    init(
        presentation: AnalysisDynamicCategoryPresentation,
        accessibilityIdentifier: String = "macos-analysis-dynamic-metrics-card",
        onOpenInspector: ((AnalysisCalculationInspectorPresentation) -> Void)? = nil,
        samplingNotesByTileID: [String: String] = [:]
    ) {
        self.presentation = presentation
        self.accessibilityIdentifier = accessibilityIdentifier
        self.onOpenInspector = onOpenInspector
        self.samplingNotesByTileID = samplingNotesByTileID
    }

    /// エンジン解析の Tier 2 動的セクションから共通テーブルカードを生成します。
    ///
    /// 責務: Tier 1 除外済みエンジン動的指標を共通表示モデルと補間限界注記マップへ変換します。
    init(
        engineSection: EngineExtendedAnalysisPresentation.DynamicMetricsSection,
        accessibilityIdentifier: String = "macos-engine-dynamic-metrics-card",
        onOpenInspector: ((AnalysisCalculationInspectorPresentation) -> Void)? = nil
    ) {
        var notes: [String: String] = [:]
        let tiles = engineSection.items.map { item in
            let s = item.stats
            if let note = s.samplingNote, !note.isEmpty { notes[item.id] = note }
            return Self.makeTile(
                id: item.id, code: item.formattedCode, titleKey: item.titleKey, unit: item.unit,
                sampleCount: s.sampleCount, sampleCountText: s.sampleCountText,
                values: (s.minText, s.medianText, s.p95Text, s.maxText, s.latestText),
                medianGapText: s.medianGapText, originKindKey: s.originKindKey, revisionLabel: s.definitionRevisionText,
                inspector: s.inspector ?? Self.emptyInspector(titleKey: item.titleKey, sampleCount: s.sampleCount)
            )
        }
        self.init(
            presentation: Self.makePresentation(
                category: .engine, titleKey: engineSection.titleKey, isVisible: engineSection.isVisible, tiles: tiles,
                excludedExperimental: engineSection.excludedExperimentalOrLocalCount, excludedUnclassified: engineSection.excludedUnclassifiedCount
            ),
            accessibilityIdentifier: accessibilityIdentifier,
            onOpenInspector: onOpenInspector,
            samplingNotesByTileID: notes
        )
    }

    /// 熱マネジメント解析の Tier 2 動的セクションから共通テーブルカードを生成します。
    ///
    /// 責務: Tier 1・AT 油温除外済みの熱マネジメント動的指標を共通表示モデルと補間限界注記マップへ変換します。
    init(
        thermalSection: ThermalExtendedAnalysisPresentation.DynamicMetricsSection,
        accessibilityIdentifier: String = "macos-thermal-dynamic-metrics-card",
        onOpenInspector: ((AnalysisCalculationInspectorPresentation) -> Void)? = nil
    ) {
        var notes: [String: String] = [:]
        let tiles = thermalSection.items.map { item in
            if let note = item.samplingNote, !note.isEmpty { notes[item.id] = note }
            return Self.makeTile(
                id: item.id, code: item.formattedCode, titleKey: item.titleKey, unit: item.unit,
                sampleCount: item.sampleCount, sampleCountText: item.sampleCountText,
                values: (item.minText, item.medianText, item.p95Text, item.maxText, item.latestText),
                medianGapText: item.medianGapText, originKindKey: item.originKindKey, revisionLabel: item.definitionRevisionText,
                inspector: item.inspector
            )
        }
        self.init(
            presentation: Self.makePresentation(
                category: .thermalManagement, titleKey: thermalSection.titleKey, isVisible: thermalSection.isVisible, tiles: tiles,
                excludedExperimental: thermalSection.excludedExperimentalOrLocalCount, excludedUnclassified: thermalSection.excludedUnclassifiedCount
            ),
            accessibilityIdentifier: accessibilityIdentifier,
            onOpenInspector: onOpenInspector,
            samplingNotesByTileID: notes
        )
    }

    /// 0 件時は何も描画せず、1 件以上存在する場合のみ下部横幅テーブルカードを描画します。
    ///
    /// 責務: Tier 2 動的指標のヘッダーと統計テーブルを等幅数字で整列表示します。
    var body: some View {
        if presentation.isVisible, !presentation.tiles.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                headerRow
                metricsTable
            }
            .padding(MacOSAnalysisMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(accessibilityIdentifier)
        }
    }

    /// カード見出し・件数ピル・右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Label(LocalizedStringKey(presentation.sectionTitleKey), systemImage: "square.grid.2x2")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(LocalizedStringKey(presentation.sectionSubtitleKey))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            Text(verbatim: "\(presentation.tiles.count)")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .padding(.horizontal, DesignSpacingTokens.sm).padding(.vertical, 2)
                .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
            if let primaryTile {
                DynamicMetricInspectorButton(inspector: primaryTile.inspector, id: "header-\(primaryTile.id)", onOpenInspector: onOpenInspector)
            }
        }
    }

    /// `Grid` / `GridRow` によりヘッダーと全行の列幅を同期した横幅テーブル本体です。
    private var metricsTable: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .trailing, horizontalSpacing: DesignSpacingTokens.sm, verticalSpacing: 0) {
                tableHeaderRow
                Divider().overlay(DesignColorTokens.separatorSubtle)
                ForEach(presentation.tiles) { tile in
                    metricRow(tile)
                    if tile.id != presentation.tiles.last?.id {
                        Divider().overlay(DesignColorTokens.separatorSubtle)
                    }
                }
            }
            .padding(.horizontal, DesignSpacingTokens.sm)
            .frame(minWidth: 880, alignment: .leading)
        }
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// テーブル列見出し行です（「サンプル数」列は最小幅確保・折り返し禁止）。
    private var tableHeaderRow: some View {
        GridRow {
            Text(verbatim: "PID")
                .font(DesignTypographyTokens.caption.weight(.semibold)).foregroundStyle(DesignColorTokens.textSecondary)
                .gridColumnAlignment(.leading).frame(minWidth: 96, alignment: .leading)
            Text(verbatim: "")
                .gridColumnAlignment(.leading).frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
            numericHeader("analysis.phase4.dynamic_section.stat.latest", minWidth: 74)
            numericHeader("analysis.phase4.dynamic_section.stat.median", minWidth: 74)
            numericHeader("analysis.phase4.dynamic_section.stat.p95", minWidth: 74)
            numericHeader("analysis.phase4.dynamic_section.stat.min", minWidth: 72)
            numericHeader("analysis.phase4.dynamic_section.stat.max", minWidth: 72)
            numericHeader("analysis.phase4.dynamic_section.stat.samples", minWidth: 92)
            numericHeader("analysis.phase4.dynamic_section.stat.median_gap", minWidth: 84)
            Color.clear.frame(width: MacOSAnalysisMetrics.inspectorButtonSize, height: 1).gridColumnAlignment(.center)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 指標 1 件分の `GridRow` を描画します。
    ///
    /// 責務: 実在する `MetricTile` のコード・名称・由来/改訂/補間注記・統計 5 値・サンプル数・中央間隔・`ⓘ` を表示します。
    private func metricRow(_ tile: AnalysisDynamicCategoryPresentation.MetricTile) -> some View {
        GridRow {
            Text(verbatim: tile.hexCode)
                .font(.system(.caption, design: .monospaced).weight(.semibold)).monospacedDigit()
                .foregroundStyle(DesignColorTokens.accentCyan).lineLimit(1)
                .gridColumnAlignment(.leading).frame(minWidth: 96, alignment: .leading)
            tileNameColumn(tile)
                .gridColumnAlignment(.leading).frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
            numericCell(tile.latestText, minWidth: 74, emphasized: true)
            numericCell(tile.medianText, minWidth: 74)
            numericCell(tile.p95Text, minWidth: 74)
            numericCell(tile.minText, minWidth: 72)
            numericCell(tile.maxText, minWidth: 72)
            numericCell(tile.sampleCountText, minWidth: 92)
            numericCell(tile.medianGapText, minWidth: 84)
            DynamicMetricInspectorButton(inspector: tile.inspector, id: "row-\(tile.id)", onOpenInspector: onOpenInspector)
                .gridColumnAlignment(.center)
        }
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(selectedTileID == tile.id ? DesignColorTokens.accentCyan.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { selectedTileID = tile.id }
    }

    /// 指標名・改訂ピル・定義由来・補間限界注記を束ねる左列ビューを構築します。
    ///
    /// 責務: 指標名称に加え改訂番号・由来・実測中央間隔注記を整列表示します。
    private func tileNameColumn(_ tile: AnalysisDynamicCategoryPresentation.MetricTile) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(tile.displayNameKey))
                .font(DesignTypographyTokens.subheadline.weight(.medium)).foregroundStyle(DesignColorTokens.textPrimary).lineLimit(2)
            tileMetadataRow(tile)
            if let note = samplingNote(for: tile) {
                Text(verbatim: note)
                    .font(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 改訂番号ピルと定義由来ラベルのメタデータ行です。
    ///
    /// 責務: 適用定義の改訂番号シアンピルと由来区分ラベルを横並びに配置します。
    @ViewBuilder
    private func tileMetadataRow(_ tile: AnalysisDynamicCategoryPresentation.MetricTile) -> some View {
        if tile.revisionLabel != nil || tile.originKindKey != nil {
            HStack(spacing: DesignSpacingTokens.xs) {
                if let revision = tile.revisionLabel {
                    Text(verbatim: revision).designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .padding(.horizontal, DesignSpacingTokens.xs).padding(.vertical, 1)
                        .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
                }
                if let originKey = tile.originKindKey {
                    Text(LocalizedStringKey(originKey)).font(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textTertiary).lineLimit(1)
                }
            }
        }
    }

    /// タイルに対応する補間限界注記を解決します。
    ///
    /// 責務: 系統固有注記マップを優先し、未指定時はインスペクターのサンプリング間隔限界を抽出します。
    private func samplingNote(for tile: AnalysisDynamicCategoryPresentation.MetricTile) -> String? {
        if let mapped = samplingNotesByTileID[tile.id], !mapped.isEmpty { return mapped }
        return tile.inspector.limitations.first { $0.contains("サンプリング間隔") }
    }

    /// 右寄せ等幅のテーブル見出しセルを構築します。
    ///
    /// 責務: 列見出しの折り返しを防ぎつつ最小幅を確保します。
    private func numericHeader(_ titleKey: String, minWidth: CGFloat) -> some View {
        Text(LocalizedStringKey(titleKey)).font(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.textSecondary).lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .gridColumnAlignment(.trailing).frame(minWidth: minWidth, alignment: .trailing)
    }

    /// 右寄せ等幅数字のテーブル値セルを構築します。
    ///
    /// 責務: 欠測・数値表記を等幅数字で 1 行整列します。
    private func numericCell(_ text: String, minWidth: CGFloat, emphasized: Bool = false) -> some View {
        Text(verbatim: text)
            .designNumericFont(emphasized ? DesignTypographyTokens.caption.weight(.semibold) : DesignTypographyTokens.caption)
            .foregroundStyle(emphasized ? DesignColorTokens.textPrimary : DesignColorTokens.textSecondary)
            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .gridColumnAlignment(.trailing).frame(minWidth: minWidth, alignment: .trailing)
    }

    /// ヘッダー右上 `ⓘ` 押下時に参照する対象タイルです。
    private var primaryTile: AnalysisDynamicCategoryPresentation.MetricTile? {
        if let selectedTileID, let matched = presentation.tiles.first(where: { $0.id == selectedTileID }) { return matched }
        return presentation.tiles.first
    }

    /// 共通タイル変換ヘルパーです。
    ///
    /// 責務: 各系統 `DynamicMetricItem` を `AnalysisDynamicCategoryPresentation.MetricTile` へ正規化します。
    private static func makeTile(
        id: String, code: String, titleKey: String, unit: String, sampleCount: Int, sampleCountText: String,
        values: (min: String, median: String, p95: String, max: String, latest: String),
        medianGapText: String?, originKindKey: String?, revisionLabel: String?,
        inspector: AnalysisCalculationInspectorPresentation
    ) -> AnalysisDynamicCategoryPresentation.MetricTile {
        AnalysisDynamicCategoryPresentation.MetricTile(
            id: id, hexCode: code, displayNameKey: titleKey, unit: unit, sampleCount: sampleCount,
            sampleCountText: sampleCountText, minText: values.min, medianText: values.median, p95Text: values.p95,
            maxText: values.max, latestText: values.latest, medianGapText: medianGapText ?? "--",
            originKindKey: originKindKey, revisionLabel: revisionLabel, inspector: inspector
        )
    }

    /// 共通プレゼンテーション組み立てヘルパーです。
    ///
    /// 責務: 変換済みタイル群から `AnalysisDynamicCategoryPresentation` を構築します。
    private static func makePresentation(
        category: OBDPIDCategory, titleKey: String, isVisible: Bool,
        tiles: [AnalysisDynamicCategoryPresentation.MetricTile],
        excludedExperimental: Int, excludedUnclassified: Int
    ) -> AnalysisDynamicCategoryPresentation {
        AnalysisDynamicCategoryPresentation(
            category: category, sectionTitleKey: titleKey,
            sectionSubtitleKey: AnalysisDynamicCategoryPresentation.defaultSectionSubtitleKey,
            isVisible: isVisible && !tiles.isEmpty, tiles: tiles,
            excludedExperimentalOrLocalCount: excludedExperimental,
            excludedUnclassifiedCount: excludedUnclassified
        )
    }

    /// インスペクター欠落時のフォールバック表示モデルを生成します。
    ///
    /// 責務: 万一統計側のインスペクターが `nil` の場合でも空要素で安全に初期化します。
    private static func emptyInspector(titleKey: String, sampleCount: Int) -> AnalysisCalculationInspectorPresentation {
        AnalysisCalculationInspectorPresentation(
            titleKey: titleKey, pidItems: [], weatherMetricKeys: [], extractionConditions: [],
            formulaExpression: "", referenceThresholds: [], sampleCount: sampleCount,
            sampleCountText: sampleCount > 0 ? "n = \(sampleCount)" : "--", limitations: []
        )
    }
}

/// Tier 2 テーブル右上・各行に配置する計算根拠 `ⓘ` ボタンです。
private struct DynamicMetricInspectorButton: View {
    let inspector: AnalysisCalculationInspectorPresentation
    let id: String
    let onOpenInspector: ((AnalysisCalculationInspectorPresentation) -> Void)?
    @State private var isPresented = false

    /// `ⓘ` ボタンと内蔵ポップオーバーを描画します。
    ///
    /// 責務: クロージャ指定時は外部へ委譲し、未指定時は内蔵ポップオーバーを開きます。
    var body: some View {
        Button {
            if let onOpenInspector { onOpenInspector(inspector) } else { isPresented.toggle() }
        } label: {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(width: MacOSAnalysisMetrics.inspectorButtonSize, height: MacOSAnalysisMetrics.inspectorButtonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .accessibilityIdentifier("macos-dynamic-inspector-\(id)")
        .popover(isPresented: $isPresented, arrowEdge: .trailing) {
            DesignCalculationInspectorPopover(item: MacOSAnalysisInspectorAdapter.makeItem(from: inspector, id: id), onClose: { isPresented = false })
        }
    }
}
#endif
