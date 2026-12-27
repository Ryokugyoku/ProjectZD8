#if os(macOS)
import SwiftUI

/// 駆動・ミッション系統（#15）の Tier 1 拡張診断（トルコン速度比・離散状態分布・ライン圧）を表示するカードです。
struct MacOSDrivetrainAnalysisExtendedCard: View {
    /// 駆動・ミッション拡張診断の表示モデルです。
    let presentation: DrivetrainExtendedAnalysisPresentation

    /// 指標セル用の最小幅確保グリッド定義です。
    private let statColumns = [GridItem(.adaptive(minimum: 112), spacing: DesignSpacingTokens.sm)]
    /// 離散状態ペイン用の 2 列アダプティブグリッド定義です。
    private let paneColumns = [GridItem(.adaptive(minimum: 340), spacing: MacOSAnalysisMetrics.gridSpacing)]

    /// Tier 1 拡張指標のいずれかが表示対象であるかを返します。
    private var hasVisibleTier1Content: Bool {
        presentation.torqueConverterSection.isVisible
            || !presentation.visibleDiscreteMetrics.isEmpty
            || presentation.linePressureSection.isVisible
    }

    /// 駆動系 Tier 1 拡張診断カードを描画します。
    ///
    /// 責務: トルコン結合解析・離散 4 指標分布・ライン圧を Capability 駆動かつ等幅数字で整列表示します。
    var body: some View {
        if hasVisibleTier1Content {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                headerRow
                if presentation.torqueConverterSection.isVisible {
                    torqueConverterPane(presentation.torqueConverterSection)
                }
                if !presentation.visibleDiscreteMetrics.isEmpty {
                    discreteMetricsSection(presentation.visibleDiscreteMetrics)
                }
                if presentation.linePressureSection.isVisible {
                    linePressurePane(presentation.linePressureSection)
                }
            }
            .padding(MacOSAnalysisMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("macos-drivetrain-extended-card")
        }
    }

    /// カード見出し行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "gearshape.arrow.triangle.2.circlepath")
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(presentation.sectionTitleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
    }

    /// トルコン速度比・スリップ回転差の結合診断ペインを構築します。
    ///
    /// 責務: 速度比・スリップ統計、結合許容窓、未観測/未結合バッジ、定義メタデータと `ⓘ` 根拠を表示します。
    private func torqueConverterPane(_ section: DrivetrainExtendedAnalysisPresentation.TorqueConverterSection) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            paneHeader(
                titleKey: section.titleKey, formattedCode: nil, revisionText: section.definitionRevisionText,
                statusKey: section.statusKey, inspector: section.inspector, inspectorID: "drivetrain-extended-torque-converter"
            )
            torqueConverterSeriesBlock(
                subtitleKey: "analysis.phase4.drivetrain.torque_converter.speed_ratio",
                latestText: section.speedRatioLatestText, medianText: section.speedRatioMedianText,
                p95Text: section.speedRatioP95Text, minText: section.speedRatioMinText, maxText: section.speedRatioMaxText
            )
            torqueConverterSeriesBlock(
                subtitleKey: "analysis.phase4.drivetrain.torque_converter.slip_rpm",
                latestText: section.slipLatestText, medianText: section.slipMedianText,
                p95Text: section.slipP95Text, minText: section.slipMinText, maxText: section.slipMaxText
            )
            LazyVGrid(columns: statColumns, spacing: DesignSpacingTokens.sm) {
                statCell(titleKey: "analysis.phase4.drivetrain.torque_converter.joined_pairs", valueText: section.sampleCountText, minWidth: 112)
                statCell(titleKey: "analysis.phase4.drivetrain.torque_converter.tolerance", valueText: section.toleranceText, minWidth: 112)
            }
            paneFooter(originKindKey: section.originKindKey, samplingNote: section.samplingNote)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-extended-torque-converter-pane")
    }

    /// トルコン速度比またはスリップ回転差 5 統計値のサブブロックを構築します。
    ///
    /// 責務: 最新値（シアン強調）と中央・95%点・最小・最大を等幅数字グリッドで配置します。
    private func torqueConverterSeriesBlock(
        subtitleKey: String, latestText: String, medianText: String, p95Text: String, minText: String, maxText: String
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(subtitleKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            LazyVGrid(columns: statColumns, spacing: DesignSpacingTokens.sm) {
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.latest", valueText: latestText, valueColor: DesignColorTokens.accentCyan)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: medianText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.p95", valueText: p95Text)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.min", valueText: minText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.max", valueText: maxText)
            }
        }
    }

    /// ギア・シフト・クラッチ・ロックアップ離散指標群のセクションを構築します。
    ///
    /// 責務: 表示可能な離散状態カード群を 2 列アダプティブグリッドで配置します。
    private func discreteMetricsSection(_ cards: [DrivetrainExtendedAnalysisPresentation.DiscreteMetricCard]) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(presentation.discreteStatesTitleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            LazyVGrid(columns: paneColumns, spacing: MacOSAnalysisMetrics.gridSpacing) {
                ForEach(cards) { card in
                    discreteMetricPane(card)
                }
            }
        }
    }

    /// 単一の離散状態拡張指標ペインを構築します。
    ///
    /// 責務: 最新/中央/最小/最大値・サンプル数・0/1 ON 集計・状態別分布バー・`ⓘ` 根拠を表示します。
    private func discreteMetricPane(_ card: DrivetrainExtendedAnalysisPresentation.DiscreteMetricCard) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            paneHeader(
                titleKey: card.titleKey, formattedCode: card.formattedCode, revisionText: card.definitionRevisionText,
                statusKey: card.statusKey, inspector: card.inspector, inspectorID: "drivetrain-extended-\(card.id)"
            )
            LazyVGrid(columns: statColumns, spacing: DesignSpacingTokens.sm) {
                statCell(
                    titleKey: "analysis.phase4.dynamic_section.stat.latest",
                    valueText: card.latestStateText,
                    valueColor: card.hasData ? DesignColorTokens.accentCyan : DesignColorTokens.textPrimary
                )
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: card.medianText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.min", valueText: card.minText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.max", valueText: card.maxText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.samples", valueText: card.sampleCountText, minWidth: 104)
                if card.hasBinaryOnSummary {
                    statCell(titleKey: "analysis.phase4.drivetrain.discrete.on_ratio", valueText: card.onRatioPercentText, minWidth: 104)
                    statCell(titleKey: "analysis.phase4.drivetrain.discrete.on_transitions", valueText: card.onTransitionCountText, minWidth: 112)
                }
            }
            if !card.stateCounts.isEmpty {
                discreteDistributionList(card.stateCounts)
            }
            paneFooter(originKindKey: card.originKindKey, samplingNote: card.samplingNote)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-extended-\(card.id)-pane")
    }

    /// 離散状態別の占有比率バー一覧を構築します。
    ///
    /// 責務: 各状態ラベル・シアン進捗バー・件数および百分率を等幅数字で整列表示します。
    private func discreteDistributionList(_ rows: [DrivetrainExtendedAnalysisPresentation.DiscreteStateRow]) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            ForEach(rows) { row in
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(verbatim: row.stateLabel)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .frame(minWidth: 72, alignment: .leading)
                    ProgressView(value: min(max(row.ratio, 0), 1))
                        .tint(DesignColorTokens.accentCyan)
                    Text(verbatim: "\(row.sampleCount) (\(row.ratioPercentText))")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .frame(minWidth: 88, alignment: .trailing)
                }
            }
        }
    }

    /// トランスミッションライン圧の連続値ペインを構築します。
    ///
    /// 責務: 統計 5 値・サンプル数・PID コード・改訂ピル・未観測バッジ・`ⓘ` 根拠を表示します。
    private func linePressurePane(_ section: DrivetrainExtendedAnalysisPresentation.ContinuousMetricCard) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            paneHeader(
                titleKey: section.titleKey, formattedCode: section.formattedCode, revisionText: section.definitionRevisionText,
                statusKey: section.statusKey, inspector: section.inspector, inspectorID: "drivetrain-extended-line-pressure"
            )
            LazyVGrid(columns: statColumns, spacing: DesignSpacingTokens.sm) {
                statCell(
                    titleKey: "analysis.phase4.dynamic_section.stat.latest",
                    valueText: section.latestText,
                    valueColor: section.hasData ? DesignColorTokens.accentCyan : DesignColorTokens.textPrimary
                )
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: section.medianText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.p95", valueText: section.p95Text)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.min", valueText: section.minText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.max", valueText: section.maxText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.samples", valueText: section.sampleCountText, minWidth: 104)
            }
            paneFooter(originKindKey: section.originKindKey, samplingNote: section.samplingNote)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-extended-line-pressure-pane")
    }

    /// 拡張ペイン共通のヘッダー行を構築します。
    ///
    /// 責務: 見出し・実測 PID コード・シアン改訂ピル・未観測グレーバッジ・`ⓘ` ボタンを配置します。
    private func paneHeader(
        titleKey: String, formattedCode: String?, revisionText: String?, statusKey: String?,
        inspector: AnalysisCalculationInspectorPresentation?, inspectorID: String
    ) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            if let formattedCode, !formattedCode.isEmpty {
                capsuleBadge(formattedCode, foreground: DesignColorTokens.textSecondary, background: DesignColorTokens.backgroundSecondary)
            }
            if let revisionText {
                capsuleBadge(revisionText, foreground: DesignColorTokens.accentCyan, background: DesignColorTokens.accentCyan.opacity(0.14))
            }
            if let statusKey {
                DesignStatusCapsuleBadge(
                    titleKey: statusKey,
                    foregroundColor: DesignColorTokens.textSecondary,
                    backgroundColor: DesignColorTokens.textSecondary.opacity(0.14)
                )
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            if let inspector {
                MacOSDrivetrainAnalysisInspectorButton(inspector: inspector, id: inspectorID)
            }
        }
    }

    /// 等幅数字のカプセルラベルを生成します。
    ///
    /// 責務: 実在 PID コードや定義改訂番号を等幅カプセルとして装飾します。
    private func capsuleBadge(_ text: String, foreground: Color, background: Color) -> some View {
        Text(verbatim: text)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, DesignSpacingTokens.xs)
            .padding(.vertical, 2)
            .background(background, in: Capsule())
    }

    /// 定義由来とサンプリング間隔注記のフッターを構築します。
    ///
    /// 責務: 由来ラベルおよび補間限界注記が非空の場合のみ補助情報行を表示します。
    @ViewBuilder
    private func paneFooter(originKindKey: String?, samplingNote: String?) -> some View {
        if originKindKey != nil || !(samplingNote ?? "").isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                if let originKindKey {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text(LocalizedStringKey("analysis.phase4.dynamic_section.origin.label")).foregroundStyle(DesignColorTokens.textSecondary)
                        Text(LocalizedStringKey(originKindKey)).foregroundStyle(DesignColorTokens.textPrimary)
                    }
                    .font(DesignTypographyTokens.caption)
                }
                if let samplingNote, !samplingNote.isEmpty {
                    Text(verbatim: samplingNote)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 単一指標セルを構築します。
    ///
    /// 責務: 見出しの縦折り返しを防ぐ最小幅を保証しつつ、ローカライズ見出しと等幅数字を縦積み表示します。
    private func statCell(
        titleKey: String, valueText: String, valueColor: Color = DesignColorTokens.textPrimary, minWidth: CGFloat = 96
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
            Text(verbatim: valueText)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(valueColor)
        }
        .frame(minWidth: minWidth, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
#endif
