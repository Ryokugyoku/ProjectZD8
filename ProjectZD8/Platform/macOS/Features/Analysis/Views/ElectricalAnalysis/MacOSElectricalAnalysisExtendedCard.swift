#if os(macOS)
import SwiftUI

/// 電装・ヘルス系統（#17）の Tier 1 拡張診断（バッテリー電流/温度/SOC・オルタネーターデューティ・オドメータ推移）を表示するカードです。
struct MacOSElectricalAnalysisExtendedCard: View {
    /// 電装拡張診断の表示モデルです。
    let presentation: ElectricalExtendedAnalysisPresentation
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 電装・ヘルス拡張診断カードを描画します。
    ///
    /// 責務: 0 件指標を非表示に保ちつつ、観測済み拡張指標の統計値・中央間隔・オドメータ推移・`ⓘ` 根拠を整列表示します。
    var body: some View {
        if presentation.isVisible {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                headerRow
                if !visibleScalarItems.isEmpty {
                    scalarMetricsGrid
                }
                if presentation.odometerSection.isVisible {
                    odometerCard(presentation.odometerSection)
                }
            }
            .padding(MacOSAnalysisMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("macos-electrical-extended-card")
        }
    }

    /// カード見出し行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "battery.100.bolt")
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(presentation.sectionTitleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
    }

    /// 表示対象のスカラー拡張指標セクション配列です。
    private var visibleScalarItems: [ScalarCardItem] {
        [
            ScalarCardItem(id: "electrical-extended-battery-current", systemImage: "plusminus.circle", section: presentation.batteryCurrentSection),
            ScalarCardItem(id: "electrical-extended-battery-temperature", systemImage: "thermometer.medium", section: presentation.batteryTemperatureSection),
            ScalarCardItem(id: "electrical-extended-battery-soc", systemImage: "battery.75", section: presentation.batterySOCSection),
            ScalarCardItem(id: "electrical-extended-alternator-duty", systemImage: "bolt.circle", section: presentation.alternatorDutySection)
        ]
        .filter { $0.section.isVisible }
    }

    /// スカラー電装拡張指標のグリッドです。
    private var scalarMetricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 340), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
        ) {
            ForEach(visibleScalarItems) { item in
                scalarMetricPane(item)
            }
        }
    }

    /// 単一スカラー電装拡張指標のグループペインを構築します。
    ///
    /// 責務: 指標見出し・`ⓘ` ボタン・主要統計 5 値・中央間隔・サンプル数・補間限界注記を等幅数字で配置します。
    private func scalarMetricPane(_ item: ScalarCardItem) -> some View {
        let section = item.section
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
                Image(systemName: item.systemImage)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(section.titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: DesignSpacingTokens.xs)
                if let inspector = section.inspector {
                    MacOSElectricalAnalysisInspectorButton(inspector: inspector, id: item.id)
                }
            }
            scalarStatGrid(section)
            metricFooter(
                sampleCountText: section.sampleCountText,
                samplingNote: section.samplingNote
            )
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-\(item.id)-pane")
    }

    /// スカラー指標の統計 5 値と中央間隔を並べるグリッドです。
    ///
    /// 責務: 最新値（シアン強調）と最小・中央・p95・最大・中央間隔を欠測 `"--"` のまま等幅表示します。
    private func scalarStatGrid(_ section: ElectricalExtendedAnalysisPresentation.ScalarMetricSection) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 96), spacing: DesignSpacingTokens.sm)],
            spacing: DesignSpacingTokens.sm
        ) {
            statCell(
                titleKey: "analysis.phase4.dynamic_section.stat.latest",
                valueText: section.latestText,
                valueColor: DesignColorTokens.accentCyan
            )
            statCell(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: section.medianText)
            statCell(titleKey: "analysis.phase4.dynamic_section.stat.p95", valueText: section.p95Text)
            statCell(titleKey: "analysis.phase4.dynamic_section.stat.min", valueText: section.minText)
            statCell(titleKey: "analysis.phase4.dynamic_section.stat.max", valueText: section.maxText)
            statCell(titleKey: "analysis.phase4.dynamic_section.stat.median_gap", valueText: section.medianGapText)
        }
    }

    /// オドメータ記録範囲推移・増分距離ペインを構築します。
    ///
    /// 責務: 開始/終了/増分距離（単調減少・2 点未満時は `"--"`）・注記バッジ・観測期間・`ⓘ` 根拠を表示します。
    private func odometerCard(_ section: ElectricalExtendedAnalysisPresentation.OdometerSection) -> some View {
        let deltaColor = section.isMonotonicNonDecreasing && section.sampleCount >= 2
            ? DesignColorTokens.accentCyan
            : DesignColorTokens.textSecondary
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            odometerHeader(section)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150), spacing: DesignSpacingTokens.sm)],
                spacing: DesignSpacingTokens.sm
            ) {
                statCell(titleKey: "analysis.phase4.electrical.odometer.start", valueText: section.startKilometersText)
                statCell(titleKey: "analysis.phase4.electrical.odometer.end", valueText: section.endKilometersText)
                statCell(
                    titleKey: "analysis.phase4.electrical.odometer.delta",
                    valueText: section.deltaKilometersText,
                    valueColor: deltaColor
                )
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.median_gap", valueText: section.medianGapText)
            }
            HStack(spacing: DesignSpacingTokens.md) {
                metricFooter(sampleCountText: section.sampleCountText, samplingNote: section.samplingNote)
                Spacer(minLength: DesignSpacingTokens.sm)
                odometerPeriodLabel(section)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-electrical-extended-odometer-pane")
    }

    /// オドメータペインのヘッダー行を構築します。
    ///
    /// 責務: 見出し・単調減少/点数不足注記バッジ・`ⓘ` インスペクターボタンを配置します。
    private func odometerHeader(_ section: ElectricalExtendedAnalysisPresentation.OdometerSection) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(section.titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            if let noticeKey = section.noticeKey {
                let badgeColor = section.isMonotonicNonDecreasing
                    ? DesignColorTokens.textSecondary
                    : DesignColorTokens.warningPeakOrange
                DesignStatusCapsuleBadge(
                    titleKey: noticeKey,
                    foregroundColor: badgeColor,
                    backgroundColor: badgeColor.opacity(0.14)
                )
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            if let inspector = section.inspector {
                MacOSElectricalAnalysisInspectorButton(inspector: inspector, id: "electrical-extended-odometer")
            }
        }
    }

    /// オドメータの観測開始・終了時刻を表示します。
    ///
    /// 責務: 観測時刻範囲をロケール追従・等幅数字で表示します。
    @ViewBuilder
    private func odometerPeriodLabel(_ section: ElectricalExtendedAnalysisPresentation.OdometerSection) -> some View {
        if let first = section.firstObservedAt, let last = section.lastObservedAt {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(first, format: .dateTime.year().month().day().hour().minute().locale(locale))
                Text(verbatim: "–")
                Text(last, format: .dateTime.year().month().day().hour().minute().locale(locale))
            }
            .designNumericFont(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 単一指標セルを構築します。
    ///
    /// 責務: ローカライズ見出しと等幅数字の値を縦積みで表示します。
    private func statCell(
        titleKey: String,
        valueText: String,
        valueColor: Color = DesignColorTokens.textPrimary
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: valueText)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(valueColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// サンプル数と実測中央サンプリング間隔に基づく補間限界注記を表示します。
    ///
    /// 責務: 有効サンプル件数と補間限界注記を一貫した位置に表示します。
    private func metricFooter(sampleCountText: String, samplingNote: String?) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            DesignInlineReferenceRow(
                titleKey: "analysis.phase4.dynamic_section.stat.samples",
                valueText: sampleCountText
            )
            if let samplingNote, !samplingNote.isEmpty {
                Text(verbatim: samplingNote)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// スカラー電装拡張指標ペイン描画用の内部識別モデルです。
private struct ScalarCardItem: Identifiable {
    /// アクセシビリティおよび `ⓘ` ボタン用の一意識別子です。
    let id: String
    /// 見出し横に表示する SF Symbols 名です。
    let systemImage: String
    /// 対象指標の表示セクションモデルです。
    let section: ElectricalExtendedAnalysisPresentation.ScalarMetricSection
}
#endif
