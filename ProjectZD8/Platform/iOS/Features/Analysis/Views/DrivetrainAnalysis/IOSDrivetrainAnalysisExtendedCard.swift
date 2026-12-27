#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone 駆動・ミッション解析（#15）の Tier 1 拡張診断カード（トルコン・離散状態・ライン圧）です。
struct IOSDrivetrainAnalysisExtendedCard: View {
    /// 駆動・ミッション拡張診断の純粋プレゼンテーションモデルです。
    let presentation: DrivetrainExtendedAnalysisPresentation
    /// 算出根拠 `ⓘ` インスペクターを開くコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation, String) -> Void

    private let threeColumns = [
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
    ]

    /// Tier 1 拡張カードのいずれかが表示対象であるかを返します。
    private var hasVisibleTier1: Bool {
        presentation.torqueConverterSection.isVisible
            || !presentation.visibleDiscreteMetrics.isEmpty
            || presentation.linePressureSection.isVisible
    }

    /// 駆動・ミッション拡張診断カードを描画します（対象 0 件時は完全非表示）。
    ///
    /// 責務: Capability 対応・観測されたトルコン、離散 4 指標、ライン圧の各ブロックを整列表示します。
    var body: some View {
        if hasVisibleTier1 {
            VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
                Text(LocalizedStringKey(presentation.sectionTitleKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if presentation.torqueConverterSection.isVisible {
                    torqueConverterBlock(presentation.torqueConverterSection)
                }
                if !presentation.visibleDiscreteMetrics.isEmpty {
                    discreteMetricsBlock(presentation.visibleDiscreteMetrics)
                }
                if presentation.linePressureSection.isVisible {
                    linePressureBlock(presentation.linePressureSection)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(IOSAnalysisMetrics.cardPadding)
            .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
            .accessibilityIdentifier("ios-drivetrain-extended-card")
        }
    }

    /// トルコン速度比・スリップ回転差結合解析ブロックを描画します。
    ///
    /// 責務: 未観測・未結合時のグレーバッジ表示と速度比/スリップ回転差 KPI・`ⓘ` 導線を配置します。
    private func torqueConverterBlock(
        _ tc: DrivetrainExtendedAnalysisPresentation.TorqueConverterSection
    ) -> some View {
        tileContainer {
            blockHeader(
                code: nil,
                titleKey: tc.titleKey,
                revisionText: tc.definitionRevisionText,
                inspector: tc.inspector,
                inspectorID: "drivetrain-extended-torque-converter"
            )
            if let statusKey = tc.statusKey { statusBadge(statusKey) }
            subStatRow(
                labelKey: "analysis.phase4.drivetrain.torque_converter.speed_ratio",
                latest: tc.speedRatioLatestText,
                median: tc.speedRatioMedianText,
                p95: tc.speedRatioP95Text,
                max: tc.speedRatioMaxText
            )
            subStatRow(
                labelKey: "analysis.phase4.drivetrain.torque_converter.slip_rpm",
                latest: tc.slipLatestText,
                median: tc.slipMedianText,
                p95: tc.slipP95Text,
                max: tc.slipMaxText
            )
            blockFooter(
                sampleText: tc.sampleCountText,
                extraLabelKey: "analysis.phase4.drivetrain.torque_converter.tolerance",
                extraValue: tc.toleranceText,
                originKindKey: tc.originKindKey,
                samplingNote: tc.samplingNote
            )
        }
    }

    /// 離散状態カード群（ギア・シフト・クラッチ・ロックアップ）を描画します。
    ///
    /// 責務: 表示可能な離散状態カードの見出し・最新値・ON 集計・状態分布バーを配置します。
    private func discreteMetricsBlock(_ cards: [DrivetrainExtendedAnalysisPresentation.DiscreteMetricCard]) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(presentation.discreteStatesTitleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            ForEach(cards) { discreteMetricRow($0) }
        }
    }

    /// 単一の離散状態指標カードを描画します。
    ///
    /// 責務: 状態別サンプル分布・0/1 ON 集計・未観測グレーバッジ・`ⓘ` 導線を 1 タイルへ整理します。
    private func discreteMetricRow(_ card: DrivetrainExtendedAnalysisPresentation.DiscreteMetricCard) -> some View {
        tileContainer {
            blockHeader(
                code: card.formattedCode,
                titleKey: card.titleKey,
                revisionText: card.definitionRevisionText,
                inspector: card.inspector,
                inspectorID: "drivetrain-extended-\(card.id)"
            )
            if let statusKey = card.statusKey { statusBadge(statusKey) }
            LazyVGrid(columns: threeColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.phase4.dynamic_section.stat.latest",
                    valueText: card.latestStateText
                )
                if card.hasBinaryOnSummary {
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.phase4.drivetrain.discrete.on_ratio",
                        valueText: card.onRatioPercentText
                    )
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.phase4.drivetrain.discrete.on_transitions",
                        valueText: card.onTransitionCountText
                    )
                } else {
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.phase4.dynamic_section.stat.median",
                        valueText: card.medianText
                    )
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.phase4.dynamic_section.stat.samples",
                        valueText: card.sampleCountText
                    )
                }
            }
            ForEach(card.stateCounts) { discreteStateDistributionRow($0) }
            blockFooter(
                sampleText: card.sampleCountText,
                extraLabelKey: nil,
                extraValue: nil,
                originKindKey: card.originKindKey,
                samplingNote: card.samplingNote
            )
        }
    }

    /// 離散状態別の占有比率バー 1 行分を描画します。
    ///
    /// 責務: 状態ラベル・シアン進捗バー・百分率を等幅数値で整列します。
    private func discreteStateDistributionRow(_ row: DrivetrainExtendedAnalysisPresentation.DiscreteStateRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(verbatim: row.stateLabel)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: "\(row.ratioPercentText) (\(row.sampleCount))")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            ProgressView(value: min(max(row.ratio, 0), 1)).tint(DesignColorTokens.accentCyan)
        }
    }

    /// 連続値指標（トランスミッションライン圧）ブロックを描画します。
    ///
    /// 責務: 中央値・95%点・最大値（ピーク強調付き）および最小/最新・根拠メタ情報を表示します。
    private func linePressureBlock(_ lp: DrivetrainExtendedAnalysisPresentation.ContinuousMetricCard) -> some View {
        tileContainer {
            blockHeader(
                code: lp.formattedCode,
                titleKey: lp.titleKey,
                revisionText: lp.definitionRevisionText,
                inspector: lp.inspector,
                inspectorID: "drivetrain-extended-line-pressure"
            )
            if let statusKey = lp.statusKey { statusBadge(statusKey) }
            LazyVGrid(columns: threeColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.phase4.dynamic_section.stat.median",
                    valueText: lp.medianText
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.phase4.dynamic_section.stat.p95",
                    valueText: lp.p95Text
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.phase4.dynamic_section.stat.max",
                    valueText: lp.maxText,
                    badgeKey: lp.hasData ? "analysis.phase4.thermal.extended.peak" : nil,
                    badgeColor: DesignColorTokens.warningPeakOrange
                )
            }
            blockFooter(
                sampleText: lp.sampleCountText,
                extraLabelKey: "analysis.phase4.dynamic_section.stat.latest",
                extraValue: lp.latestText,
                originKindKey: lp.originKindKey,
                samplingNote: lp.samplingNote
            )
        }
    }

    /// 小見出し付き 3 列 KPI 行（最新 / 中央値 / 最大 + p95）を描画します。
    ///
    /// 責務: トルコン速度比とスリップ回転差の統計表示を共通レイアウトへ集約します。
    private func subStatRow(labelKey: String, latest: String, median: String, p95: String, max: String) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(labelKey))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: 0)
                Text(verbatim: "P95: \(p95)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            LazyVGrid(columns: threeColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.dynamic_section.stat.latest", valueText: latest)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: median)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.dynamic_section.stat.max", valueText: max)
            }
        }
    }

    /// 各サブブロック共通の角丸コンテナです。
    ///
    /// 責務: Elevated 背景とヘアライン境界線で拡張サブカードの視認性を統一します。
    private func tileContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) { content() }
            .padding(DesignSpacingTokens.sm)
            .background(DesignColorTokens.backgroundElevated, in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius))
            .overlay {
                DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius)
                    .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
            }
    }

    /// コードピル・見出し・改訂ピル・`ⓘ` ボタンを配置するブロックヘッダーです。
    ///
    /// 責務: 見出しの折り返しを抑え、定義リビジョンと 44pt インスペクターボタンを整列します。
    private func blockHeader(
        code: String?,
        titleKey: String,
        revisionText: String?,
        inspector: AnalysisCalculationInspectorPresentation?,
        inspectorID: String
    ) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            if let code { cyanCapsule(code) }
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let revisionText { cyanCapsule(revisionText) }
            if let inspector {
                Button { onInspect(inspector, inspectorID) } label: {
                    Image(systemName: "info.circle")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .frame(
                            minWidth: IOSAnalysisMetrics.inspectorButtonSize,
                            minHeight: IOSAnalysisMetrics.inspectorButtonSize
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.title")))
            }
        }
    }

    /// 等幅シアンカプセルバッジを描画します。
    ///
    /// 責務: OBD 要求コードおよび定義リビジョン番号をシアン薄 tint カプセルで表示します。
    private func cyanCapsule(_ text: String) -> some View {
        Text(verbatim: text)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .padding(.horizontal, DesignSpacingTokens.xs)
            .padding(.vertical, 2)
            .background(DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity), in: Capsule())
    }

    /// 未観測・未結合状態を示すグレー系カプセルバッジを描画します。
    ///
    /// 責務: オレンジを使わず落ち着いたグレー tint でデータ不足状態を明示します。
    private func statusBadge(_ key: String) -> some View {
        DesignStatusCapsuleBadge(
            titleKey: key,
            foregroundColor: DesignColorTokens.textSecondary,
            backgroundColor: DesignColorTokens.textSecondary.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
        )
    }

    /// サンプル数・補助値・由来・サンプリング注記のフッターを描画します。
    ///
    /// 責務: 実測サンプル数と補間限界注記を統一位置へ配置します。
    private func blockFooter(
        sampleText: String,
        extraLabelKey: String?,
        extraValue: String?,
        originKindKey: String?,
        samplingNote: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: sampleText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                if let extraLabelKey, let extraValue {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text(LocalizedStringKey(extraLabelKey))
                        Text(verbatim: extraValue).designNumericFont(DesignTypographyTokens.caption)
                    }
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                }
                Spacer(minLength: 0)
                if let originKindKey {
                    Text(LocalizedStringKey(originKindKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            if let samplingNote {
                Text(verbatim: samplingNote)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
#endif
