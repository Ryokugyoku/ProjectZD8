#if os(iOS)
import SwiftUI
import ZD8Domain

/// 駆動・ミッション解析のトランスミッション種別判定・手動設定概要・保存エラー表示カードです。
struct IOSDrivetrainAnalysisModeCard: View {
    /// 判定モードおよび手動設定状態の表示データです。
    let section: DrivetrainAnalysisPresentation.TransmissionModeSection
    /// 解析対象セッション件数です。
    let sessionCount: Int
    /// ギア比/CVT 設定シートを開くコールバックです。
    let onOpenSettings: () -> Void
    /// 保存失敗バナーを閉じるコールバックです。
    let onDismissError: () -> Void
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// 種別判定サマリー・手動設定値・保存失敗バナーを描画します。
    ///
    /// 責務: 適用種別と根拠ステータス、有効走行ウィンドウ統計、設定編集導線を整理して表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            statusRow
            metricsGrid
            if hasConfiguredDetails {
                configuredDetailsSection
            }
            if let failureKey = section.preferencesFailureKey {
                failureBanner(key: failureKey)
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-drivetrain-mode-card")
    }

    /// タイトル・設定編集ボタン・算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: "gearshape.2.fill")
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey("analysis.drivetrain.mode.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Button(action: onOpenSettings) {
                Label(
                    LocalizedStringKey("analysis.drivetrain.mode.edit_button"),
                    systemImage: "slider.horizontal.3"
                )
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, DesignSpacingTokens.xs)
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-drivetrain-open-profile-button")

            inspectorButton
        }
    }

    /// 右上の算出根拠 `ⓘ` ボタンです。
    private var inspectorButton: some View {
        Button(action: onOpenInspector) {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.subheadline)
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

    /// 適用種別バッジと判定根拠ステータス行です。
    private var statusRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                DesignStatusCapsuleBadge(
                    titleKey: section.effectiveKindKey,
                    systemImage: section.effectiveKind == .cvt ? "arrow.triangle.swap" : "point.topleft.down.curvedto.point.bottomright.up",
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                )
                DesignStatusCapsuleBadge(
                    titleKey: section.requestedModeKey,
                    foregroundColor: DesignColorTokens.textSecondary,
                    backgroundColor: DesignColorTokens.backgroundGrouped
                )
            }
            Text(LocalizedStringKey(section.classificationStatusKey))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(
                    section.isClassificationConfident
                        ? DesignColorTokens.textSecondary
                        : DesignColorTokens.warningPeakOrange
                )
        }
    }

    /// 解析セッション数・有効走行ウィンドウ・計測時間の指標タイルです。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.mode.sessions",
                valueText: "\(sessionCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.mode.valid_duration",
                valueText: "\(section.validDrivingDurationText) (\(section.validDrivingWindowCount))"
            )
        }
    }

    /// 手動設定済みのギア比・ファイナル比・タイヤ外周長の有無を判定します。
    private var hasConfiguredDetails: Bool {
        section.configuredGearRatiosText != nil
            || section.configuredFinalDriveText != nil
            || section.configuredTireCircumferenceText != nil
    }

    /// 手動設定値サマリーセクションです。
    private var configuredDetailsSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Divider().overlay(DesignColorTokens.separatorSubtle)
            if let ratios = section.configuredGearRatiosText {
                detailLine(titleKey: "analysis.drivetrain.profile.gear_ratios", value: ratios)
            }
            if let finalDrive = section.configuredFinalDriveText {
                detailLine(titleKey: "analysis.drivetrain.profile.final_drive", value: finalDrive)
            }
            if let tire = section.configuredTireCircumferenceText {
                detailLine(titleKey: "analysis.drivetrain.profile.tire_circumference", value: tire)
            }
        }
    }

    /// 1 行の設定項目ラベルと値を表示します。
    ///
    /// 責務: ローカライズ見出しと等幅数値文字列を左右整列させます。
    private func detailLine(titleKey: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: 0)
            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    /// 設定保存失敗バナーです。
    ///
    /// 責務: 失敗理由を表示し、ユーザー操作で非表示にできるようにします。
    private func failureBanner(key: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.destructiveRed)
            Spacer(minLength: 0)
            Button(action: onDismissError) {
                Image(systemName: "xmark")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey("common.close")))
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.destructiveRed.opacity(0.1),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
    }
}
#endif
