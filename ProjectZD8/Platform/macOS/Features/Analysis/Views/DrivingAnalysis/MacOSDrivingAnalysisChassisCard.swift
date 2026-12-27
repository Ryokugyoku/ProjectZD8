#if os(macOS)
import SwiftUI

/// 走行・ドライビング系統（#16）の Tier 1 シャシー・運動ダイナミクス拡張診断カードです。
struct MacOSDrivingAnalysisChassisCard: View {
    /// シャシー・運動ダイナミクス拡張診断の表示モデルです。
    let presentation: DrivingExtendedAnalysisPresentation

    /// 指標セル用の最小幅確保グリッド定義です。
    private let statColumns = [GridItem(.adaptive(minimum: 112), spacing: DesignSpacingTokens.sm)]
    /// 2 列ペイン用のアダプティブグリッド定義です。
    private let paneColumns = [GridItem(.adaptive(minimum: 340), spacing: MacOSAnalysisMetrics.gridSpacing)]

    /// 車輪速以外のシャシー指標がいずれか表示対象かを示します。
    private var hasScalarOrKinematicsVisible: Bool {
        presentation.steeringSection.isVisible
            || presentation.brakeSwitchSection.isVisible
            || presentation.brakePressureSection.isVisible
            || presentation.lateralAccelerationSection.isVisible
            || presentation.longitudinalAccelerationSection.isVisible
            || presentation.yawRateSection.isVisible
    }

    /// シャシー拡張診断カードを描画します。
    ///
    /// 責務: データ 0 件項目を非表示に保ち、舵角・ブレーキ・4 輪車輪速・前後/横 G・ヨーレートを等幅数字と `ⓘ` 根拠で表示します。
    var body: some View {
        if presentation.isVisible {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                headerRow
                if hasScalarOrKinematicsVisible {
                    kinematicsGrid
                }
                if presentation.wheelSpeedsSection.isVisible {
                    wheelSpeedsPane(presentation.wheelSpeedsSection)
                }
            }
            .padding(MacOSAnalysisMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("macos-driving-chassis-card")
        }
    }

    /// カード見出し行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "steeringwheel")
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(presentation.sectionTitleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
    }

    /// 舵角・ブレーキ・前後/横 G・ヨーレートの 2 列グリッドです。
    private var kinematicsGrid: some View {
        LazyVGrid(columns: paneColumns, spacing: MacOSAnalysisMetrics.gridSpacing) {
            if presentation.steeringSection.isVisible {
                steeringPane(presentation.steeringSection)
            }
            if presentation.brakeSwitchSection.isVisible {
                brakeSwitchPane(presentation.brakeSwitchSection)
            }
            if presentation.brakePressureSection.isVisible {
                continuousPane(presentation.brakePressureSection, systemImage: "gauge.medium", id: "driving-chassis-brake-pressure")
            }
            if presentation.lateralAccelerationSection.isVisible {
                continuousPane(presentation.lateralAccelerationSection, systemImage: "arrow.left.and.right", id: "driving-chassis-lateral-g")
            }
            if presentation.longitudinalAccelerationSection.isVisible {
                continuousPane(presentation.longitudinalAccelerationSection, systemImage: "arrow.up.and.down", id: "driving-chassis-longitudinal-g")
            }
            if presentation.yawRateSection.isVisible {
                continuousPane(presentation.yawRateSection, systemImage: "rotate.3d", id: "driving-chassis-yaw-rate")
            }
        }
    }

    /// ステアリング舵角ペインを構築します。
    ///
    /// 責務: 最新/中央/95%点/左右最大/最大絶対角・サンプル数・`ⓘ` ボタンを表示します。
    private func steeringPane(_ section: DrivingExtendedAnalysisPresentation.SteeringSection) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            paneHeader(
                titleKey: section.titleKey, systemImage: "steeringwheel", unitText: section.unit,
                inspector: section.inspector, inspectorID: "driving-chassis-steering"
            )
            LazyVGrid(columns: statColumns, spacing: DesignSpacingTokens.sm) {
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.latest", valueText: section.latestAngleText, valueColor: DesignColorTokens.accentCyan)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: section.medianAngleText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.p95", valueText: section.p95AngleText)
                statCell(titleKey: "analysis.phase4.driving.chassis.steering.left_max", valueText: section.maxLeftAngleText)
                statCell(titleKey: "analysis.phase4.driving.chassis.steering.right_max", valueText: section.maxRightAngleText)
                statCell(titleKey: "analysis.phase4.driving.chassis.steering.abs_max", valueText: section.maxAbsoluteAngleText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.samples", valueText: section.sampleCountText, minWidth: 104)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-chassis-steering-pane")
    }

    /// ブレーキスイッチ作動回数・積算時間ペインを構築します。
    ///
    /// 責務: 「ブレーキ ON 回数」「サンプル数」等の列に最小幅を確保し、縦折り返しなしで統計表示します。
    private func brakeSwitchPane(_ section: DrivingExtendedAnalysisPresentation.BrakeSwitchSection) -> some View {
        let brakeColumns = [GridItem(.adaptive(minimum: 120), spacing: DesignSpacingTokens.sm)]
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            paneHeader(
                titleKey: section.titleKey, systemImage: "pedal.brake", unitText: nil,
                inspector: section.inspector, inspectorID: "driving-chassis-brake-switch"
            )
            LazyVGrid(columns: brakeColumns, spacing: DesignSpacingTokens.sm) {
                statCell(
                    titleKey: "analysis.phase4.driving.chassis.brake.on_events",
                    valueText: section.onEventCountText,
                    valueColor: DesignColorTokens.accentCyan,
                    minWidth: 116
                )
                statCell(titleKey: "analysis.phase4.driving.chassis.brake.on_ratio", valueText: section.onRatioPercentText, minWidth: 116)
                statCell(titleKey: "analysis.phase4.driving.chassis.brake.on_duration", valueText: section.onTotalDurationText, minWidth: 120)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.median_gap", valueText: section.medianGapText, minWidth: 104)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.samples", valueText: section.sampleCountText, minWidth: 104)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-chassis-brake-switch-pane")
    }

    /// 連続値シャシー指標（ブレーキ油圧・横 G・前後 G・ヨーレート・輪間速度差）ペインを構築します。
    ///
    /// 責務: 「ヨーレート」「サンプル数」見出しの最小幅を確保し、5 統計値・サンプル数・`ⓘ` 根拠を等幅表示します。
    private func continuousPane(
        _ section: DrivingExtendedAnalysisPresentation.ContinuousMetricSection,
        systemImage: String,
        id: String
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            paneHeader(
                titleKey: section.titleKey, systemImage: systemImage, unitText: section.unit,
                inspector: section.inspector, inspectorID: id
            )
            LazyVGrid(columns: statColumns, spacing: DesignSpacingTokens.sm) {
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.latest", valueText: section.latestText, valueColor: DesignColorTokens.accentCyan)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: section.medianText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.p95", valueText: section.p95Text)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.min", valueText: section.minText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.max", valueText: section.maxText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.samples", valueText: section.sampleCountText, minWidth: 104)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-\(id)-pane")
    }

    /// 4 輪車輪速 2×2 グリッドおよび左右/前後速度差ペインを構築します。
    ///
    /// 責務: 4 輪すべてで `"km/h"` 単位表記を統一表示し、欠測輪・未結合速度差は `"--"` / 非表示で安全に提示します。
    private func wheelSpeedsPane(_ section: DrivingExtendedAnalysisPresentation.WheelSpeedsSection) -> some View {
        let twoUpColumns = [
            GridItem(.flexible(minimum: 220), spacing: DesignSpacingTokens.sm),
            GridItem(.flexible(minimum: 220), spacing: DesignSpacingTokens.sm)
        ]
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Image(systemName: "circle.grid.cross")
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(section.titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                unitPill(section.unifiedUnit)
            }
            LazyVGrid(columns: twoUpColumns, spacing: DesignSpacingTokens.sm) {
                ForEach(section.corners) { corner in
                    wheelCornerCell(corner)
                }
            }
            if section.leftRightDifference.isVisible || section.frontRearDifference.isVisible {
                LazyVGrid(columns: paneColumns, spacing: DesignSpacingTokens.sm) {
                    if section.leftRightDifference.isVisible {
                        continuousPane(section.leftRightDifference, systemImage: "arrow.left.and.right.circle", id: "driving-chassis-wheel-lr-diff")
                    }
                    if section.frontRearDifference.isVisible {
                        continuousPane(section.frontRearDifference, systemImage: "arrow.up.and.down.circle", id: "driving-chassis-wheel-fr-diff")
                    }
                }
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-chassis-wheel-speeds-pane")
    }

    /// 4 輪車輪速の単一輪セルを構築します。
    ///
    /// 責務: 欠測時も全 4 セル共通の `"km/h"` 単位ピルと `"--"` 値を表示し、`ⓘ` 根拠を接続します。
    private func wheelCornerCell(_ corner: DrivingExtendedAnalysisPresentation.WheelSpeedCornerItem) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(corner.titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                unitPill(corner.unit)
                if !corner.hasData {
                    DesignStatusCapsuleBadge(
                        titleKey: "analysis.phase4.badge.unobserved",
                        foregroundColor: DesignColorTokens.textSecondary,
                        backgroundColor: DesignColorTokens.textSecondary.opacity(0.14)
                    )
                }
                Spacer(minLength: DesignSpacingTokens.xs)
                if let inspector = corner.inspector {
                    MacOSDrivingAnalysisInspectorButton(inspector: inspector, id: "driving-chassis-wheel-\(corner.id.rawValue)")
                }
            }
            LazyVGrid(columns: statColumns, spacing: DesignSpacingTokens.xs) {
                statCell(
                    titleKey: "analysis.phase4.dynamic_section.stat.latest",
                    valueText: corner.latestText,
                    valueColor: corner.hasData ? DesignColorTokens.accentCyan : DesignColorTokens.textPrimary
                )
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.median", valueText: corner.medianText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.p95", valueText: corner.p95Text)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.max", valueText: corner.maxText)
                statCell(titleKey: "analysis.phase4.dynamic_section.stat.samples", valueText: corner.sampleCountText, minWidth: 104)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundElevated, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-chassis-wheel-\(corner.id.rawValue)-cell")
    }

    /// シャシー指標ペイン共通のヘッダー行を構築します。
    ///
    /// 責務: アイコン・最小幅付き見出し・任意単位ピル・`ⓘ` ボタンを 1 行に配置します。
    private func paneHeader(
        titleKey: String, systemImage: String, unitText: String?,
        inspector: AnalysisCalculationInspectorPresentation?, inspectorID: String
    ) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            Image(systemName: systemImage)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(minWidth: 88, alignment: .leading)
            if let unitText, !unitText.isEmpty {
                unitPill(unitText)
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            if let inspector {
                MacOSDrivingAnalysisInspectorButton(inspector: inspector, id: inspectorID)
            }
        }
    }

    /// シアン基調の統一単位ピルを構築します。
    ///
    /// 責務: 単位文字列を等幅シアンカプセルで表示します。
    private func unitPill(_ unitText: String) -> some View {
        Text(verbatim: unitText)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .padding(.horizontal, DesignSpacingTokens.xs)
            .padding(.vertical, 2)
            .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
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
