#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone エンジン解析（#13）の Tier 1 拡張診断カード群（VVT・ノック・ラフネス・失火・燃圧/トルク）です。
struct IOSEngineAnalysisExtendedCard: View {
    /// エンジン拡張診断プレゼンテーションです。
    let presentation: EngineExtendedAnalysisPresentation
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// Capability 対応済みのエンジン拡張診断カード群を描画します。
    ///
    /// 責務: VVT・ノック、気筒別ラフネス・失火、燃圧・トルク・EGR の各カードを表示対象時のみ配置します。
    var body: some View {
        if presentation.vvtSection.isVisible || presentation.knockSection.isVisible {
            cardContainer(id: "ios-engine-vvt-knock-card", titleKey: presentation.vvtSection.titleKey) {
                if presentation.vvtSection.isVisible {
                    ForEach(presentation.vvtSection.visibleChannels) { vvtRow($0) }
                }
                if presentation.knockSection.isVisible {
                    ForEach(presentation.knockSection.visibleItems) { knockRow($0) }
                }
            }
        }
        if presentation.roughnessSection.isVisible || presentation.misfireSection.isVisible {
            cardContainer(id: "ios-engine-roughness-misfire-card", titleKey: presentation.roughnessMisfireSectionTitleKey) {
                if presentation.roughnessSection.isVisible {
                    roughnessBlock(presentation.roughnessSection)
                }
                if presentation.misfireSection.isVisible {
                    misfireBlock(presentation.misfireSection)
                }
            }
        }
        if presentation.fuelTorqueSection.isVisible {
            cardContainer(id: "ios-engine-fuel-torque-card", titleKey: presentation.fuelTorqueSection.titleKey) {
                ForEach(presentation.fuelTorqueSection.visibleMetrics) { fuelTorqueRow($0) }
            }
        }
    }

    /// VVT 単一チャネル行（実進角・目標角・偏差統計）です。
    private func vvtRow(_ row: EngineExtendedAnalysisPresentation.VVTChannelRow) -> some View {
        var items: [(String, String)] = [
            ("analysis.phase4.engine.vvt.actual", row.actualStats.medianText),
            ("analysis.phase4.engine.vvt.target", row.targetStats.medianText)
        ]
        if row.hasDeviation {
            items += [
                ("analysis.phase4.engine.vvt.mean_abs_deviation", row.deviationMeanAbsText),
                ("analysis.phase4.engine.vvt.p95_abs_deviation", row.deviationP95AbsText),
                ("analysis.phase4.engine.vvt.max_abs_deviation", row.deviationMaxAbsText),
                ("analysis.phase4.engine.vvt.paired_samples", "\(row.pairedSampleCount)")
            ]
        }
        return metricBlock(
            titleKey: row.titleKey, revision: row.definitionRevisionText, hasData: row.hasData,
            statusKey: row.statusKey, columns: 2, items: items, sampleCountText: row.sampleCountText,
            medianGapText: row.actualStats.medianGapText, samplingNote: row.samplingNote, inspector: row.primaryInspector
        )
    }

    /// ノック補正・遅角項目行です。
    private func knockRow(_ item: EngineExtendedAnalysisPresentation.KnockMetricItem) -> some View {
        let isRetardPeak = item.canonicalMetricKey == .knockRetard && item.hasObservedEvent
        let items: [(String, String)] = [
            ("analysis.phase4.dynamic_section.stat.median", item.stats.medianText),
            ("analysis.phase4.dynamic_section.stat.max", item.stats.maxText),
            ("analysis.phase4.dynamic_section.stat.latest", item.stats.latestText),
            ("analysis.phase4.engine.knock.nonzero_events", item.nonZeroSampleCountText)
        ]
        return metricBlock(
            titleKey: item.titleKey, revision: item.stats.definitionRevisionText, isPeak: isRetardPeak,
            hasData: item.hasData, statusKey: item.statusKey, columns: 2, items: items,
            sampleCountText: item.stats.sampleCountText, medianGapText: item.stats.medianGapText,
            samplingNote: item.stats.samplingNote, inspector: item.stats.inspector
        )
    }

    /// 気筒別ラフネス比較ブロックです。
    private func roughnessBlock(_ section: EngineExtendedAnalysisPresentation.CylinderRoughnessSection) -> some View {
        let peakText = section.peakCylinderNumber.map { "#\($0) (\(section.peakValueText))" } ?? "--"
        let summaryItems: [(String, String)] = [
            ("analysis.phase4.engine.roughness.peak_cylinder", peakText),
            ("analysis.phase4.engine.roughness.inter_cylinder_median_range", section.interCylinderMedianRangeText),
            ("analysis.phase4.engine.roughness.inter_cylinder_max_range", section.interCylinderMaximumRangeText)
        ]
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            itemHeader(titleKey: section.titleKey, revision: nil, inspector: section.summaryInspector)
            if section.hasData {
                metricGrid(columns: 2, items: summaryItems)
            }
            ForEach(section.visibleCylinders) { row in
                metricBlock(
                    titleKey: row.titleKey, revision: row.stats.definitionRevisionText, isPeak: row.isPeakCylinder,
                    hasData: row.hasData, statusKey: row.statusKey, columns: 3,
                    items: [
                        ("analysis.phase4.dynamic_section.stat.median", row.stats.medianText),
                        ("analysis.phase4.dynamic_section.stat.max", row.stats.maxText),
                        ("analysis.phase4.dynamic_section.stat.latest", row.stats.latestText)
                    ],
                    sampleCountText: row.stats.sampleCountText, medianGapText: row.stats.medianGapText,
                    samplingNote: row.stats.samplingNote, inspector: row.stats.inspector
                )
            }
        }
    }

    /// 気筒別失火カウンタ比較ブロックです。
    private func misfireBlock(_ section: EngineExtendedAnalysisPresentation.MisfireSection) -> some View {
        let occurredText = section.occurredCylinderNumbers.isEmpty
            ? "--"
            : section.occurredCylinderNumbers.map { "#\($0)" }.joined(separator: ", ")
        let summaryItems: [(String, String)] = [
            ("analysis.phase4.engine.misfire.total_increment", section.totalSessionIncrementText),
            ("analysis.phase4.engine.misfire.occurred_cylinders", occurredText)
        ]
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            itemHeader(titleKey: section.titleKey, revision: nil, inspector: section.summaryInspector)
            if section.hasData {
                metricGrid(columns: 2, items: summaryItems)
            }
            ForEach(section.visibleCylinders) { row in
                metricBlock(
                    titleKey: row.titleKey, revision: row.stats.definitionRevisionText, isPeak: row.hasMisfireOccurrence,
                    hasData: row.hasData, statusKey: row.statusKey, columns: 2,
                    items: [
                        ("analysis.phase4.engine.misfire.session_increment", row.sessionIncrementText),
                        ("analysis.phase4.dynamic_section.stat.latest", row.stats.latestText)
                    ],
                    sampleCountText: row.stats.sampleCountText, medianGapText: row.stats.medianGapText,
                    samplingNote: row.stats.samplingNote, inspector: row.stats.inspector
                )
            }
        }
    }

    /// 燃圧・トルク・燃料消費・EGR 単一指標行です。
    private func fuelTorqueRow(_ item: EngineExtendedAnalysisPresentation.FuelTorqueMetricItem) -> some View {
        let items: [(String, String)] = [
            ("analysis.phase4.dynamic_section.stat.min", item.stats.minText),
            ("analysis.phase4.dynamic_section.stat.median", item.stats.medianText),
            ("analysis.phase4.dynamic_section.stat.p95", item.stats.p95Text),
            ("analysis.phase4.dynamic_section.stat.max", item.stats.maxText),
            ("analysis.phase4.dynamic_section.stat.latest", item.stats.latestText)
        ]
        return metricBlock(
            titleKey: item.titleKey, revision: item.stats.definitionRevisionText, hasData: item.hasData,
            statusKey: item.statusKey, columns: 3, items: items, sampleCountText: item.stats.sampleCountText,
            medianGapText: item.stats.medianGapText, samplingNote: item.stats.samplingNote, inspector: item.stats.inspector
        )
    }

    /// 指標行の共通タイルを描画します。
    ///
    /// 責務: ヘッダー・未観測バッジ・数値グリッド・メタ情報フッターを統一構造でまとめます。
    private func metricBlock(
        titleKey: String,
        revision: String?,
        isPeak: Bool = false,
        hasData: Bool,
        statusKey: String?,
        columns: Int,
        items: [(String, String)],
        sampleCountText: String,
        medianGapText: String?,
        samplingNote: String?,
        inspector: AnalysisCalculationInspectorPresentation?
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            itemHeader(titleKey: titleKey, revision: revision, isPeak: isPeak, inspector: inspector)
            if !hasData {
                DesignStatusCapsuleBadge(
                    titleKey: statusKey ?? "analysis.phase4.badge.unobserved",
                    foregroundColor: DesignColorTokens.textSecondary,
                    backgroundColor: DesignColorTokens.textSecondary.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
                )
            }
            metricGrid(columns: columns, items: items)
            rowFooter(sampleCountText: sampleCountText, medianGapText: medianGapText, samplingNote: samplingNote)
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundElevated, in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius))
        .overlay {
            DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius)
                .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
    }

    /// 指定列数の指標タイルグリッドです。
    private func metricGrid(columns: Int, items: [(String, String)]) -> some View {
        let gridColumns = Array(repeating: GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing), count: columns)
        return LazyVGrid(columns: gridColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                DesignKeyValueMetricTile(titleKey: item.0, valueText: item.1)
            }
        }
    }

    /// カード外枠と見出しの共通コンテナです。
    private func cardContainer<Content: View>(
        id: String,
        titleKey: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier(id)
    }

    /// 項目見出し・ピーク強調ドット・改訂ピル・`ⓘ` ボタンの共通ヘッダーです。
    private func itemHeader(
        titleKey: String,
        revision: String?,
        isPeak: Bool = false,
        inspector: AnalysisCalculationInspectorPresentation?
    ) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            if isPeak {
                Circle()
                    .fill(DesignColorTokens.warningPeakOrange)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(isPeak ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let revision {
                Text(verbatim: revision)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .padding(.horizontal, DesignSpacingTokens.xs)
                    .padding(.vertical, 2)
                    .background(DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity), in: Capsule())
            }
            if let inspector {
                Button {
                    onInspect(inspector)
                } label: {
                    Image(systemName: "info.circle")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("analysis.inspector.title"))
            }
        }
    }

    /// サンプル数・中央間隔・補間限界注記の共通フッターです。
    private func rowFooter(sampleCountText: String, medianGapText: String?, samplingNote: String?) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: sampleCountText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                if let medianGapText {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text("analysis.phase4.dynamic_section.stat.median_gap")
                        Text(verbatim: medianGapText)
                            .designNumericFont(DesignTypographyTokens.caption)
                    }
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                }
                Spacer(minLength: 0)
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
