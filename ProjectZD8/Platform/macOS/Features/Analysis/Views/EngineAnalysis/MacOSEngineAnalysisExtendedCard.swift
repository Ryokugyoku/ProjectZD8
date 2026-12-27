#if os(macOS)
import SwiftUI

/// macOS エンジン解析画面（#13）の Tier 1 拡張診断カード群です。
///
/// VVT 追従・ノック・気筒別ラフネス・失火・燃圧/トルク/燃料消費率/EGR を
/// Capability 駆動および安全表現（未観測 `"--"`・シアン基調・右上 `ⓘ`）で描画します。
struct MacOSEngineAnalysisExtendedCard: View {
    /// エンジン拡張診断の純粋プレゼンテーションモデルです。
    let presentation: EngineExtendedAnalysisPresentation

    /// 表示可能な拡張診断セクション（VVT/ノック・ラフネス/失火・燃圧/トルク）のみを描画します。
    ///
    /// 責務: 全セクション非表示時は何も描画せず、対象セクションのみをカード配置します。
    var body: some View {
        if hasAnyTier1Section {
            VStack(alignment: .leading, spacing: MacOSAnalysisMetrics.sectionSpacing) {
                if presentation.vvtSection.isVisible || presentation.knockSection.isVisible {
                    vvtAndKnockCard
                }
                if presentation.roughnessSection.isVisible || presentation.misfireSection.isVisible {
                    roughnessAndMisfireCard
                }
                if presentation.fuelTorqueSection.isVisible {
                    fuelTorqueCard
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("macos-engine-extended-card")
        }
    }

    /// Tier 1 拡張セクションが 1 件以上表示対象かを示します。
    private var hasAnyTier1Section: Bool {
        presentation.vvtSection.isVisible || presentation.knockSection.isVisible
            || presentation.roughnessSection.isVisible || presentation.misfireSection.isVisible
            || presentation.fuelTorqueSection.isVisible
    }

    /// VVT 目標/実角偏差およびノック補正・遅角カードです。
    private var vvtAndKnockCard: some View {
        let headerInspector = presentation.vvtSection.visibleChannels.compactMap(\.primaryInspector).first
            ?? presentation.knockSection.visibleItems.compactMap(\.stats.inspector).first
        return extendedCardContainer(
            titleKey: presentation.vvtSection.titleKey,
            systemImage: "waveform.path.ecg",
            inspector: headerInspector,
            inspectorID: "engine-vvt-knock-header"
        ) {
            if presentation.vvtSection.isVisible {
                LazyVGrid(columns: twoColumnGrid, spacing: DesignSpacingTokens.sm) {
                    ForEach(presentation.vvtSection.visibleChannels) { row in
                        vvtChannelTile(row)
                    }
                }
            }
            if presentation.knockSection.isVisible {
                LazyVGrid(columns: twoColumnGrid, spacing: DesignSpacingTokens.sm) {
                    ForEach(presentation.knockSection.visibleItems) { item in
                        knockItemTile(item)
                    }
                }
            }
        }
    }

    /// 気筒別ラフネス・失火カウンタカードです。
    private var roughnessAndMisfireCard: some View {
        let headerInspector = presentation.roughnessSection.summaryInspector
            ?? presentation.misfireSection.summaryInspector
            ?? presentation.roughnessSection.visibleCylinders.compactMap(\.stats.inspector).first
        return extendedCardContainer(
            titleKey: presentation.roughnessMisfireSectionTitleKey,
            systemImage: "cylinder.split.1x2",
            inspector: headerInspector,
            inspectorID: "engine-roughness-misfire-header"
        ) {
            if presentation.roughnessSection.isVisible {
                roughnessGroup
            }
            if presentation.misfireSection.isVisible {
                misfireGroup
            }
        }
    }

    /// 気筒別ラフネスのサマリーと各気筒グリッドです。
    private var roughnessGroup: some View {
        let r = presentation.roughnessSection
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey(r.titleKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                if let peak = r.peakCylinderNumber {
                    summaryPill("analysis.phase4.engine.roughness.peak_cylinder", "#\(peak) (\(r.peakValueText))", DesignColorTokens.accentCyan)
                }
                summaryPill("analysis.phase4.engine.roughness.inter_cylinder_median_range", r.interCylinderMedianRangeText, DesignColorTokens.textSecondary)
            }
            LazyVGrid(columns: twoColumnGrid, spacing: DesignSpacingTokens.sm) {
                ForEach(r.visibleCylinders) { row in
                    statsTile(
                        titleKey: row.titleKey, statusKey: row.statusKey, revisionText: row.stats.definitionRevisionText,
                        stats: row.stats, inspector: row.stats.inspector, inspectorID: "engine-roughness-\(row.id)",
                        highlightPeak: row.isPeakCylinder
                    )
                }
            }
        }
    }

    /// 気筒別失火カウンタのサマリーと各気筒グリッドです。
    private var misfireGroup: some View {
        let m = presentation.misfireSection
        let occurredText = m.occurredCylinderNumbers.isEmpty ? "--" : m.occurredCylinderNumbers.map { "#\($0)" }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey(m.titleKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                summaryPill(
                    "analysis.phase4.engine.misfire.total_increment",
                    m.totalSessionIncrementText,
                    m.occurredCylinderNumbers.isEmpty ? DesignColorTokens.accentCyan : DesignColorTokens.warningPeakOrange
                )
                summaryPill("analysis.phase4.engine.misfire.occurred_cylinders", occurredText, DesignColorTokens.textSecondary)
            }
            LazyVGrid(columns: twoColumnGrid, spacing: DesignSpacingTokens.sm) {
                ForEach(m.visibleCylinders) { row in misfireRowTile(row) }
            }
        }
    }

    /// 燃圧・トルク・燃料消費率・EGR カードです。
    private var fuelTorqueCard: some View {
        let metrics = presentation.fuelTorqueSection.visibleMetrics
        return extendedCardContainer(
            titleKey: presentation.fuelTorqueSection.titleKey,
            systemImage: "fuelpump",
            inspector: metrics.compactMap(\.stats.inspector).first,
            inspectorID: "engine-fuel-torque-header"
        ) {
            LazyVGrid(columns: twoColumnGrid, spacing: DesignSpacingTokens.sm) {
                ForEach(metrics) { item in
                    statsTile(
                        titleKey: item.titleKey, statusKey: item.statusKey, revisionText: item.stats.definitionRevisionText,
                        stats: item.stats, inspector: item.stats.inspector, inspectorID: "engine-fuel-\(item.id)"
                    )
                }
            }
        }
    }

    /// VVT チャネル 1 件分のタイルを描画します。
    ///
    /// 責務: 実進角・目標角・結合偏差・未観測バッジ・`ⓘ` 根拠をタイル表示します。
    private func vvtChannelTile(_ row: EngineExtendedAnalysisPresentation.VVTChannelRow) -> some View {
        let footer = row.hasDeviation ? "\(row.sampleCountText) / paired \(row.pairedSampleCount)" : row.sampleCountText
        return EngineExtendedTileShell(
            titleKey: row.titleKey, statusKey: row.statusKey, revisionText: row.definitionRevisionText,
            footerText: footer, medianGapText: row.actualStats.medianGapText ?? row.targetStats.medianGapText,
            samplingNote: row.samplingNote, inspector: row.primaryInspector, inspectorID: "engine-vvt-\(row.id)"
        ) {
            miniValue("analysis.phase4.engine.vvt.actual", value: row.actualStats.medianText)
            miniValue("analysis.phase4.engine.vvt.target", value: row.targetStats.medianText)
            miniValue("analysis.phase4.engine.vvt.mean_abs_deviation", value: row.deviationMeanAbsText, accent: row.hasDeviation ? .cyan : .primary)
            miniValue("analysis.phase4.engine.vvt.max_abs_deviation", value: row.deviationMaxAbsText)
        }
    }

    /// ノック指標 1 件分のタイルを描画します。
    ///
    /// 責務: ノック補正・遅角の統計値と非ゼロ観測件数をタイル表示します。
    private func knockItemTile(_ item: EngineExtendedAnalysisPresentation.KnockMetricItem) -> some View {
        EngineExtendedTileShell(
            titleKey: item.titleKey, statusKey: item.statusKey, revisionText: item.stats.definitionRevisionText,
            footerText: item.stats.sampleCountText, medianGapText: item.stats.medianGapText,
            samplingNote: item.stats.samplingNote, inspector: item.stats.inspector, inspectorID: "engine-knock-\(item.id)"
        ) {
            miniValue("analysis.phase4.dynamic_section.stat.median", value: item.stats.medianText)
            miniValue("analysis.phase4.dynamic_section.stat.p95", value: item.stats.p95Text)
            miniValue("analysis.phase4.dynamic_section.stat.max", value: item.stats.maxText, accent: item.hasObservedEvent ? .orange : .primary)
            miniValue("analysis.phase4.engine.knock.nonzero_events", value: item.nonZeroSampleCountText)
        }
    }

    /// 気筒別失火カウンタ 1 気筒分のタイルを描画します。
    ///
    /// 責務: 期間内増分・最小/最大/最新値と発生気筒強調をタイル表示します。
    private func misfireRowTile(_ row: EngineExtendedAnalysisPresentation.CylinderMisfireRow) -> some View {
        EngineExtendedTileShell(
            titleKey: row.titleKey, statusKey: row.statusKey, revisionText: row.stats.definitionRevisionText,
            footerText: row.stats.sampleCountText, medianGapText: row.stats.medianGapText,
            samplingNote: row.stats.samplingNote, inspector: row.stats.inspector, inspectorID: "engine-misfire-\(row.id)"
        ) {
            miniValue(
                "analysis.phase4.engine.misfire.session_increment",
                value: row.sessionIncrementText,
                accent: row.hasMisfireOccurrence ? .orange : .primary
            )
            miniValue("analysis.phase4.dynamic_section.stat.min", value: row.stats.minText)
            miniValue("analysis.phase4.dynamic_section.stat.max", value: row.stats.maxText)
            miniValue("analysis.phase4.dynamic_section.stat.latest", value: row.stats.latestText)
        }
    }

    /// `MetricStats` を使用する共通タイルを構築します。
    ///
    /// 責務: 中央値・95%点・最大・最新値とサンプル数を共通タイルへ整形します。
    private func statsTile(
        titleKey: String, statusKey: String?, revisionText: String?,
        stats: EngineExtendedAnalysisPresentation.MetricStats,
        inspector: AnalysisCalculationInspectorPresentation?, inspectorID: String, highlightPeak: Bool = false
    ) -> some View {
        EngineExtendedTileShell(
            titleKey: titleKey, statusKey: statusKey, revisionText: revisionText,
            footerText: stats.sampleCountText, medianGapText: stats.medianGapText,
            samplingNote: stats.samplingNote, inspector: inspector, inspectorID: inspectorID
        ) {
            miniValue("analysis.phase4.dynamic_section.stat.median", value: stats.medianText)
            miniValue("analysis.phase4.dynamic_section.stat.p95", value: stats.p95Text)
            miniValue("analysis.phase4.dynamic_section.stat.max", value: stats.maxText, accent: highlightPeak ? .cyan : .primary)
            miniValue("analysis.phase4.dynamic_section.stat.latest", value: stats.latestText)
        }
    }

    /// 拡張セクション共通カードコンテナを構築します。
    ///
    /// 責務: ヘッダー・右上 `ⓘ`・カード背景と余白を統一適用します。
    private func extendedCardContainer<Content: View>(
        titleKey: String, systemImage: String, inspector: AnalysisCalculationInspectorPresentation?,
        inspectorID: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Label(LocalizedStringKey(titleKey), systemImage: systemImage)
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                if let inspector { EngineExtendedInspectorButton(inspector: inspector, id: inspectorID) }
            }
            content()
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }

    /// サマリーバー用の値ピルを構築します。
    ///
    /// 責務: 指標名と等幅値のカプセルピルを生成します。
    private func summaryPill(_ titleKey: String, _ valueText: String, _ accentColor: Color) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey)).font(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: valueText).designNumericFont(DesignTypographyTokens.caption.weight(.semibold)).foregroundStyle(accentColor)
        }
        .padding(.horizontal, DesignSpacingTokens.sm).padding(.vertical, 2)
        .background(DesignColorTokens.backgroundGrouped, in: Capsule())
    }

    /// タイル内小指標の強調色種別です。
    private enum ValueAccent { case primary, cyan, orange }

    /// タイル内の小指標ラベル＋等幅値ペアを構築します。
    ///
    /// 責務: 項目ラベルと等幅数字の値セルを縦並びで生成します。
    private func miniValue(_ labelKey: String, value: String, accent: ValueAccent = .primary) -> some View {
        let color: Color = switch accent {
        case .primary: DesignColorTokens.textPrimary
        case .cyan: DesignColorTokens.accentCyan
        case .orange: DesignColorTokens.warningPeakOrange
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(labelKey)).font(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textSecondary).lineLimit(1)
            Text(verbatim: value).designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold)).foregroundStyle(color).lineLimit(1)
        }
    }

    /// 2 列適応グリッド定義です。
    private var twoColumnGrid: [GridItem] { [GridItem(.adaptive(minimum: 380), spacing: DesignSpacingTokens.sm)] }
}

/// エンジン拡張タイルの共通外枠です。
private struct EngineExtendedTileShell<Content: View>: View {
    let titleKey: String
    let statusKey: String?
    let revisionText: String?
    let footerText: String
    let medianGapText: String?
    let samplingNote: String?
    let inspector: AnalysisCalculationInspectorPresentation?
    let inspectorID: String
    @ViewBuilder let valuesContent: () -> Content

    /// 見出し・未観測バッジ・改訂ピル・値行・サンプル数・中央間隔・補間注記を描画します。
    ///
    /// 責務: タイル外観と右上 `ⓘ` 配置およびサンプリング情報表示を一貫させます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary).lineLimit(1)
                if let statusKey {
                    DesignStatusCapsuleBadge(
                        titleKey: statusKey,
                        foregroundColor: DesignColorTokens.textSecondary,
                        backgroundColor: DesignColorTokens.backgroundElevated
                    )
                }
                if let revisionText {
                    Text(verbatim: revisionText)
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .padding(.horizontal, DesignSpacingTokens.xs).padding(.vertical, 1)
                        .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
                }
                Spacer(minLength: 0)
                if let inspector { EngineExtendedInspectorButton(inspector: inspector, id: inspectorID) }
            }
            HStack(spacing: DesignSpacingTokens.md) { valuesContent() }
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: footerText).designNumericFont(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textTertiary)
                if let medianGapText {
                    Text(verbatim: "• \(medianGapText)").designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
                Spacer(minLength: 0)
            }
            if let samplingNote, !samplingNote.isEmpty {
                Text(verbatim: samplingNote).font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }
}

/// エンジン拡張カード・タイル共通の算出根拠 `ⓘ` ボタンです。
private struct EngineExtendedInspectorButton: View {
    let inspector: AnalysisCalculationInspectorPresentation
    let id: String
    @State private var isPresented = false

    /// `ⓘ` ボタン押下時に計算根拠ポップオーバーを表示します。
    ///
    /// 責務: 算出根拠 `ⓘ` インスペクターの開閉を提供します。
    var body: some View {
        Button { isPresented.toggle() } label: {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(width: MacOSAnalysisMetrics.inspectorButtonSize, height: MacOSAnalysisMetrics.inspectorButtonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .accessibilityIdentifier("macos-engine-inspector-\(id)")
        .popover(isPresented: $isPresented, arrowEdge: .trailing) {
            DesignCalculationInspectorPopover(
                item: MacOSAnalysisInspectorAdapter.makeItem(from: inspector, id: id),
                onClose: { isPresented = false }
            )
        }
    }
}
#endif
