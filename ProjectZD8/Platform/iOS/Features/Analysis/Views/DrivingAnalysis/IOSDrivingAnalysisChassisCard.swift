#if os(iOS)
import SwiftUI

/// iPhone 走行・ドライビング解析（#16）の Tier 1 シャシー拡張診断カード（#30 ベース案：3 列 KPI ＋ 4 輪 2×2）です。
struct IOSDrivingAnalysisChassisCard: View {
    /// シャシー・運動ダイナミクス拡張診断の純粋プレゼンテーションモデルです。
    let presentation: DrivingExtendedAnalysisPresentation
    /// 算出根拠 `ⓘ` インスペクターを開くコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation, String) -> Void

    private let threeColumns = [
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
    ]

    private let twoColumns = [
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
    ]

    /// 全体右上 `ⓘ` ボタンで開く代表インスペクターと識別子です。
    private var primaryInspectorEntry: (inspector: AnalysisCalculationInspectorPresentation, id: String)? {
        let candidates: [(AnalysisCalculationInspectorPresentation?, String)] = [
            (presentation.steeringSection.inspector, "driving-chassis-steering"),
            (presentation.brakeSwitchSection.inspector, "driving-chassis-brake-switch"),
            (presentation.brakePressureSection.inspector, "driving-chassis-brake-pressure"),
            (presentation.wheelSpeedsSection.frontLeft.inspector, "driving-chassis-wheel-fl"),
            (presentation.lateralAccelerationSection.inspector, "driving-chassis-lateral-g"),
            (presentation.longitudinalAccelerationSection.inspector, "driving-chassis-longitudinal-g"),
            (presentation.yawRateSection.inspector, "driving-chassis-yaw-rate")
        ]
        for (inspector, id) in candidates {
            if let inspector { return (inspector, id) }
        }
        return nil
    }

    /// 横 G・前後 G・ヨーレートのいずれかが表示可能かを返します。
    private var hasDynamicsSummary: Bool {
        presentation.lateralAccelerationSection.isVisible
            || presentation.longitudinalAccelerationSection.isVisible
            || presentation.yawRateSection.isVisible
    }

    /// シャシー・運動ダイナミクス観察カードを描画します（全指標 0 件時は完全非表示）。
    ///
    /// 責務: 操舵角・ブレーキ・G/ヨーレートの 3 列 KPI と 4 輪車輪速 2×2 グリッド（全 4 セル単位統一）を配置します。
    var body: some View {
        if presentation.isVisible {
            VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
                cardHeader
                if presentation.steeringSection.isVisible { steeringBlock(presentation.steeringSection) }
                if presentation.brakeSwitchSection.isVisible { brakeSwitchBlock(presentation.brakeSwitchSection) }
                if presentation.brakePressureSection.isVisible {
                    continuousMetricBlock(presentation.brakePressureSection, id: "driving-chassis-brake-pressure")
                }
                if hasDynamicsSummary { dynamicsSummaryGrid }
                if presentation.wheelSpeedsSection.isVisible { wheelSpeedsBlock(presentation.wheelSpeedsSection) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(IOSAnalysisMetrics.cardPadding)
            .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
            .accessibilityIdentifier("ios-driving-chassis-card")
        }
    }

    /// カード最上段の見出しと代表 `ⓘ` ボタンです。
    private var cardHeader: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(presentation.sectionTitleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let entry = primaryInspectorEntry { inspectButton(entry.inspector, id: entry.id) }
        }
    }

    /// ステアリング舵角の 3 列 KPI ブロックです。
    ///
    /// 責務: 左右最大舵角・最大絶対舵角の 3 列 KPI とサンプル数を表示します。
    private func steeringBlock(_ steering: DrivingExtendedAnalysisPresentation.SteeringSection) -> some View {
        tileContainer {
            subHeader(titleKey: steering.titleKey, sampleText: "n = \(steering.sampleCountText)", inspector: steering.inspector, id: "driving-chassis-steering")
            LazyVGrid(columns: threeColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.driving.chassis.steering.left_max", valueText: steering.maxLeftAngleText)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.driving.chassis.steering.right_max", valueText: steering.maxRightAngleText)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.driving.chassis.steering.abs_max", valueText: steering.maxAbsoluteAngleText)
            }
        }
    }

    /// ブレーキスイッチ作動の 3 列 KPI ブロックです。
    ///
    /// 責務: ON 回数・ON 割合・ON 積算時間の 3 列 KPI を表示します。
    private func brakeSwitchBlock(_ brake: DrivingExtendedAnalysisPresentation.BrakeSwitchSection) -> some View {
        tileContainer {
            subHeader(titleKey: brake.titleKey, sampleText: "n = \(brake.sampleCountText)", inspector: brake.inspector, id: "driving-chassis-brake-switch")
            LazyVGrid(columns: threeColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.driving.chassis.brake.on_events", valueText: brake.onEventCountText)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.driving.chassis.brake.on_ratio", valueText: brake.onRatioPercentText)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.driving.chassis.brake.on_duration", valueText: brake.onTotalDurationText)
            }
        }
    }

    /// 横 G・前後 G・ヨーレートを 3 列 KPI グリッドで表示します。
    private var dynamicsSummaryGrid: some View {
        LazyVGrid(columns: threeColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
            if presentation.lateralAccelerationSection.isVisible {
                dynamicsTile(presentation.lateralAccelerationSection, id: "driving-chassis-lateral-g")
            }
            if presentation.longitudinalAccelerationSection.isVisible {
                dynamicsTile(presentation.longitudinalAccelerationSection, id: "driving-chassis-longitudinal-g")
            }
            if presentation.yawRateSection.isVisible {
                dynamicsTile(presentation.yawRateSection, id: "driving-chassis-yaw-rate")
            }
        }
    }

    /// 単一の運動ダイナミクス KPI タイルを描画します。
    ///
    /// 責務: 見出し・個別 `ⓘ`・最大値・P95 補足を 3 列レイアウト向けにコンパクト表示します。
    private func dynamicsTile(_ section: DrivingExtendedAnalysisPresentation.ContinuousMetricSection, id: String) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: 2) {
                Text(LocalizedStringKey(section.titleKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if let inspector = section.inspector { compactInspectButton(inspector, id: id) }
            }
            Text(verbatim: section.maxText)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(verbatim: "P95: \(section.p95Text)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundElevated, in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius))
        .overlay {
            DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius)
                .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
    }

    /// 4 輪車輪速 2×2 グリッドおよび左右/前後輪速度差ブロックを描画します。
    ///
    /// 責務: 全 4 セルで単位表記（`km/h`）を統一し、欠測輪を `"--"` として明確に区別します。
    private func wheelSpeedsBlock(_ wheelSpeeds: DrivingExtendedAnalysisPresentation.WheelSpeedsSection) -> some View {
        tileContainer {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(wheelSpeeds.titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text(verbatim: wheelSpeeds.unifiedUnit)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .padding(.horizontal, DesignSpacingTokens.xs)
                    .padding(.vertical, 2)
                    .background(DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity), in: Capsule())
            }
            LazyVGrid(columns: twoColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
                ForEach(wheelSpeeds.corners) { wheelCornerCell($0) }
            }
            if wheelSpeeds.leftRightDifference.isVisible {
                continuousMetricBlock(wheelSpeeds.leftRightDifference, id: "driving-chassis-wheel-lr-diff")
            }
            if wheelSpeeds.frontRearDifference.isVisible {
                continuousMetricBlock(wheelSpeeds.frontRearDifference, id: "driving-chassis-wheel-fr-diff")
            }
        }
    }

    /// 4 輪車輪速の単一輪セルを描画します（単位表記統一・欠測 `"--"`）。
    ///
    /// 責務: 見出し・統一単位 `km/h`・中央値・P95/最大・`ⓘ` を 4 輪共通構造で整列します。
    private func wheelCornerCell(_ corner: DrivingExtendedAnalysisPresentation.WheelSpeedCornerItem) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(corner.titleKey))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text(verbatim: corner.unit)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                if let inspector = corner.inspector {
                    compactInspectButton(inspector, id: "driving-chassis-wheel-\(corner.id.rawValue)")
                }
            }
            Text(verbatim: corner.hasData ? corner.medianText : "--")
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(corner.hasData ? DesignColorTokens.textPrimary : DesignColorTokens.textTertiary)
            Text(verbatim: "P95: \(corner.p95Text) / Max: \(corner.maxText)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 連続値セクション（ブレーキ油圧・輪間速度差）の 3 列 KPI ブロックです。
    ///
    /// 責務: 中央値・P95・最大値とサンプル数・`ⓘ` ボタンを整理して表示します。
    private func continuousMetricBlock(_ section: DrivingExtendedAnalysisPresentation.ContinuousMetricSection, id: String) -> some View {
        tileContainer {
            subHeader(titleKey: section.titleKey, sampleText: "n = \(section.sampleCountText)", inspector: section.inspector, id: id)
            LazyVGrid(columns: threeColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: section.medianText)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.dynamic_section.stat.p95", valueText: section.p95Text)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.dynamic_section.stat.max", valueText: section.maxText)
            }
        }
    }

    /// サブブロックのヘッダー行（見出し・サンプル数・`ⓘ`）を描画します。
    ///
    /// 責務: 指標見出し・件数表示・インスペクターボタンを 1 行へ整列します。
    private func subHeader(titleKey: String, sampleText: String, inspector: AnalysisCalculationInspectorPresentation?, id: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text(verbatim: sampleText)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
            if let inspector { compactInspectButton(inspector, id: id) }
        }
    }

    /// 各サブブロック共通の角丸コンテナを描画します。
    ///
    /// 責務: Elevated 背景とヘアライン境界線でカード内の階層を整理します。
    private func tileContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) { content() }
            .padding(DesignSpacingTokens.sm)
            .background(DesignColorTokens.backgroundElevated, in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius))
            .overlay {
                DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius)
                    .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
            }
    }

    /// 標準 44pt タップ領域の算出根拠 `ⓘ` ボタンを描画します。
    ///
    /// 責務: カード右上の主要インスペクターボタンへ十分なタップ領域を確保します。
    private func inspectButton(_ inspector: AnalysisCalculationInspectorPresentation, id: String) -> some View {
        Button { onInspect(inspector, id) } label: {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.title")))
    }

    /// サブタイル向けの最小 44pt タップ領域を備えた小型 `ⓘ` ボタンを描画します。
    ///
    /// 責務: 小型 KPI タイルの視覚サイズを維持しつつ 44×44pt 以上のタップ領域を確保します。
    private func compactInspectButton(_ inspector: AnalysisCalculationInspectorPresentation, id: String) -> some View {
        Button { onInspect(inspector, id) } label: {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.title")))
    }
}
#endif
