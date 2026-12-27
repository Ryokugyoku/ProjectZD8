#if os(iOS)
import SwiftUI

/// 電装・ヘルス系統（#17）の Tier 1 拡張診断（バッテリー充放電・温度・SOC・オルタネーター・オドメータ推移）カードです。
struct IOSElectricalAnalysisExtendedCard: View {
    /// スカラー拡張指標の識別済み表示エントリです。
    private struct ScalarEntry: Identifiable {
        /// `ⓘ` シート識別子です。
        let id: String
        /// 表示対象のスカラー指標セクションです。
        let section: ElectricalExtendedAnalysisPresentation.ScalarMetricSection
    }

    /// 電装拡張診断の純粋プレゼンテーションモデルです。
    let presentation: ElectricalExtendedAnalysisPresentation
    /// 算出根拠 `ⓘ` インスペクターを開くコールバックです。
    let onOpenInspector: (AnalysisCalculationInspectorPresentation, String) -> Void

    /// 日時表記フォーマット用の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 表示対象（1 件以上観測済み）のスカラー電装拡張指標一覧です。
    private var visibleScalarEntries: [ScalarEntry] {
        [
            ScalarEntry(id: "electrical-extended-battery-current", section: presentation.batteryCurrentSection),
            ScalarEntry(id: "electrical-extended-battery-temperature", section: presentation.batteryTemperatureSection),
            ScalarEntry(id: "electrical-extended-battery-soc", section: presentation.batterySOCSection),
            ScalarEntry(id: "electrical-extended-alternator-duty", section: presentation.alternatorDutySection)
        ].filter { $0.section.isVisible }
    }

    /// 観測済み電装拡張指標群を描画します。
    ///
    /// 責務: 0 件指標を非表示に保ち、観測済み指標の統計値・オドメータ推移・`ⓘ` 根拠導線を表示します。
    var body: some View {
        if presentation.isVisible {
            VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
                headerRow
                ForEach(visibleScalarEntries) { entry in
                    scalarSectionBlock(id: entry.id, section: entry.section)
                }
                if presentation.odometerSection.isVisible {
                    odometerSectionBlock(presentation.odometerSection)
                }
            }
            .padding(IOSAnalysisMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
            .accessibilityIdentifier("ios-electrical-extended-card")
        }
    }

    /// カード見出しと観測済み指標数バッジの上段行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Image(systemName: "battery.100.bolt")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(presentation.sectionTitleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            Spacer(minLength: DesignSpacingTokens.xs)
            cyanCountPill("\(presentation.observedMetricCount)/5")
        }
    }

    /// スカラー電装指標（充放電電流・温度・SOC・オルタネーターデューティ）1 項目分のブロックを構築します。
    ///
    /// 責務: 指標見出し・サンプル数・`ⓘ` ボタン・6 統計タイル・実測間隔補間注記を整列します。
    private func scalarSectionBlock(id: String, section: ElectricalExtendedAnalysisPresentation.ScalarMetricSection) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            sectionHeader(
                titleKey: section.titleKey, sampleCountText: section.sampleCountText,
                inspector: section.inspector, inspectorID: id
            )
            LazyVGrid(columns: gridColumns(count: 3), spacing: IOSAnalysisMetrics.gridSpacing) {
                metricTile(titleKey: "analysis.phase4.dynamic_section.stat.latest", valueText: section.latestText, isHighlighted: true)
                metricTile(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: section.medianText)
                metricTile(titleKey: "analysis.phase4.dynamic_section.stat.p95", valueText: section.p95Text)
                metricTile(titleKey: "analysis.phase4.dynamic_section.stat.min", valueText: section.minText)
                metricTile(titleKey: "analysis.phase4.dynamic_section.stat.max", valueText: section.maxText)
                metricTile(titleKey: "analysis.phase4.dynamic_section.stat.median_gap", valueText: section.medianGapText)
            }
            samplingNoteText(section.samplingNote)
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// オドメータ記録推移・増分距離ブロックを構築します。
    ///
    /// 責務: 開始/終了/増分距離（単調減少時は `"--"`）・中央間隔・観測期間・客観注記・`ⓘ` ボタンを描画します。
    private func odometerSectionBlock(_ section: ElectricalExtendedAnalysisPresentation.OdometerSection) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            sectionHeader(
                titleKey: section.titleKey, sampleCountText: section.sampleCountText,
                inspector: section.inspector, inspectorID: "electrical-extended-odometer"
            )
            LazyVGrid(columns: gridColumns(count: 2), spacing: IOSAnalysisMetrics.gridSpacing) {
                metricTile(titleKey: "analysis.phase4.electrical.odometer.start", valueText: section.startKilometersText)
                metricTile(titleKey: "analysis.phase4.electrical.odometer.end", valueText: section.endKilometersText)
                metricTile(
                    titleKey: "analysis.phase4.electrical.odometer.delta",
                    valueText: section.deltaKilometersText,
                    isHighlighted: section.isMonotonicNonDecreasing && section.sampleCount >= 2
                )
                metricTile(titleKey: "analysis.phase4.dynamic_section.stat.median_gap", valueText: section.medianGapText)
            }
            if let noticeKey = section.noticeKey {
                odometerNoticeBadge(noticeKey: noticeKey, isMonotonic: section.isMonotonicNonDecreasing)
            }
            odometerObservedPeriodRow(section)
            samplingNoteText(section.samplingNote)
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// サブ指標共通の見出し・サンプル数ピル・算出根拠 `ⓘ` ボタン行です。
    ///
    /// 責務: 見出し折り返しを抑えつつ `n = XX` 等幅表示と 44pt 以上タップ領域の `ⓘ` ボタンを配置します。
    private func sectionHeader(
        titleKey: String, sampleCountText: String,
        inspector: AnalysisCalculationInspectorPresentation?, inspectorID: String
    ) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            Spacer(minLength: DesignSpacingTokens.xs)
            cyanCountPill("n = \(sampleCountText)")
            if let inspector {
                Button {
                    onOpenInspector(inspector, inspectorID)
                } label: {
                    Image(systemName: "info.circle")
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.title")))
            }
        }
    }

    /// 見出し折り返し防止・等幅数字を備えた数値指標タイルです。
    ///
    /// 責務: 1 行ラベルと欠測 `"--"` 対応の等幅数値を階層背景カード内に配置します。
    private func metricTile(titleKey: String, valueText: String, isHighlighted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(verbatim: valueText)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(isHighlighted ? DesignColorTokens.accentCyan : DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundElevated, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
    }

    /// 等幅数字・シアン基調の件数カプセルピルです。
    ///
    /// 責務: 見出し横の指標件数やサンプル数を 1 行等幅で表示します。
    private func cyanCountPill(_ text: String) -> some View {
        Text(verbatim: text)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(DesignColorTokens.accentCyan)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 2)
            .background(DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity), in: Capsule())
    }

    /// 指定列数の等幅グリッド定義を返します。
    ///
    /// 責務: スカラー 3 列・オドメータ 2 列の `GridItem` 配列を共通生成します。
    private func gridColumns(count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing), count: count)
    }

    /// オドメータ観測期間の開始〜終了日時行です。
    ///
    /// 責務: 開始・終了観測時刻が存在する場合にロケール準拠の等幅日時を表示します。
    @ViewBuilder
    private func odometerObservedPeriodRow(_ section: ElectricalExtendedAnalysisPresentation.OdometerSection) -> some View {
        if let firstObservedAt = section.firstObservedAt, let lastObservedAt = section.lastObservedAt {
            let style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
            HStack(spacing: DesignSpacingTokens.xs) {
                Image(systemName: "clock")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
                Text(verbatim: "\(firstObservedAt.formatted(style)) → \(lastObservedAt.formatted(style))")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .monospacedDigit()
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// オドメータ増分非算出理由の客観注記バッジです。
    ///
    /// 責務: 単調減少検知時はオレンジ警告、データ不足時は既存未観測キーを用いて安全に表示します。
    private func odometerNoticeBadge(noticeKey: String, isMonotonic: Bool) -> some View {
        let resolvedKey = isMonotonic ? "analysis.phase4.badge.unobserved" : noticeKey
        let tint = isMonotonic ? DesignColorTokens.textSecondary : DesignColorTokens.warningPeakOrange
        return DesignStatusCapsuleBadge(
            titleKey: resolvedKey,
            systemImage: isMonotonic ? "info.circle" : "exclamationmark.triangle",
            foregroundColor: tint,
            backgroundColor: tint.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
        )
    }

    /// 実測中央サンプリング間隔の補間限界注記行です。
    ///
    /// 責務: 空白以外の補間限界注記が存在する場合のみ 2 行以上でも切れずに表示します。
    @ViewBuilder
    private func samplingNoteText(_ note: String?) -> some View {
        if let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(verbatim: note)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
