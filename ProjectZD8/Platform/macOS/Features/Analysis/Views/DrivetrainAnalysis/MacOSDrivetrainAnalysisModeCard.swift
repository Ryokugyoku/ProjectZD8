#if os(macOS)
import SwiftUI
import ZD8Domain

/// トランスミッション種別判定（有段/CVT/自動）、分類根拠、手動設定要約を表示するカードです。
struct MacOSDrivetrainAnalysisModeCard: View {
    /// 判定モードおよび手動設定状態の表示モデルです。
    let section: DrivetrainAnalysisPresentation.TransmissionModeSection
    /// 解析対象セッション件数です。
    let sessionCount: Int
    /// 設定編集シートを開くアクションです。
    let onEditProfile: () -> Void
    /// 保存失敗バナーを閉じるアクションです。
    let onDismissFailure: () -> Void

    /// カード本体を描画します。
    ///
    /// 責務: 適用中のトランスミッション種別・判定根拠・設定済みプロフィール・編集導線を整理表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if let failureKey = section.preferencesFailureKey {
                failureBanner(failureKey)
            }
            summaryGrid
            if hasConfiguredProfileDetails {
                configuredProfileStrip
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-mode-card")
    }

    /// 見出し・分類ステータスバッジ・編集ボタン・`ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.drivetrain.mode.card_title"))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                HStack(spacing: DesignSpacingTokens.xs) {
                    DesignStatusCapsuleBadge(
                        titleKey: section.effectiveKindKey,
                        systemImage: "gearshape.2",
                        foregroundColor: DesignColorTokens.accentCyan,
                        backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                    )
                    DesignStatusCapsuleBadge(
                        titleKey: section.classificationStatusKey,
                        foregroundColor: classificationBadgeColor,
                        backgroundColor: classificationBadgeColor.opacity(0.14)
                    )
                }
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            HStack(spacing: DesignSpacingTokens.xs) {
                if section.isSavingPreferences {
                    ProgressView()
                        .controlSize(.small)
                }
                Button(action: onEditProfile) {
                    Label(LocalizedStringKey("analysis.drivetrain.mode.edit_button"), systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
                .disabled(section.isSavingPreferences)
                .accessibilityIdentifier("macos-drivetrain-edit-profile")

                MacOSDrivetrainAnalysisInspectorButton(
                    inspector: section.inspector,
                    id: "drivetrain-mode"
                )
            }
        }
    }

    /// 選択モード・適用種別・有効走行時間・対象セッションの指標グリッドです。
    private var summaryGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 165), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
        ) {
            localizedMetricTile(
                titleKey: "analysis.drivetrain.mode.requested_label",
                valueKey: section.requestedModeKey
            )
            localizedMetricTile(
                titleKey: "analysis.drivetrain.mode.effective_label",
                valueKey: section.effectiveKindKey
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.mode.valid_duration_label",
                valueText: "\(section.validDrivingDurationText) (\(section.validDrivingWindowCount))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.mode.sessions_label",
                valueText: "\(sessionCount)"
            )
        }
    }

    /// 手動設定済みのギア比・ファイナル比・タイヤ外周長をまとめる補足帯です。
    private var configuredProfileStrip: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.drivetrain.mode.configured_summary_title"))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            HStack(spacing: DesignSpacingTokens.lg) {
                if let finalDrive = section.configuredFinalDriveText {
                    DesignInlineReferenceRow(
                        titleKey: "analysis.drivetrain.profile.final_drive",
                        valueText: finalDrive
                    )
                }
                if let tire = section.configuredTireCircumferenceText {
                    DesignInlineReferenceRow(
                        titleKey: "analysis.drivetrain.profile.tire_circumference",
                        valueText: tire
                    )
                }
                if let ratios = section.configuredGearRatiosText {
                    DesignInlineReferenceRow(
                        titleKey: "analysis.drivetrain.profile.gear_ratios",
                        valueText: ratios
                    )
                }
            }
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 保存失敗時のエラーバナーです。
    ///
    /// 責務: 永続化失敗エラーキーを非破壊で表示し、ユーザーが閉じられるようにします。
    private func failureBanner(_ failureKey: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(failureKey))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Button(action: onDismissFailure) {
                Image(systemName: "xmark")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey("common.close")))
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.destructiveRed.opacity(0.12), in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// ローカライズキーを値として表示するメトリックタイルを生成します。
    ///
    /// 責務: `String(localized:)` を呼ばず `LocalizedStringKey` 経由で選択モードや種別名を表示します。
    private func localizedMetricTile(titleKey: String, valueKey: String) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(LocalizedStringKey(valueKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
    }

    /// 判定ステータスに応じたバッジアクセントカラーを返します。
    private var classificationBadgeColor: Color {
        if section.requestedMode != .auto {
            return DesignColorTokens.accentCyan
        }
        return section.isClassificationConfident ? DesignColorTokens.connectedGreen : DesignColorTokens.warningPeakOrange
    }

    /// 手動設定済みの詳細項目が 1 つ以上存在するかを示します。
    private var hasConfiguredProfileDetails: Bool {
        section.configuredFinalDriveText != nil
            || section.configuredTireCircumferenceText != nil
            || section.configuredGearRatiosText != nil
    }
}
#endif
