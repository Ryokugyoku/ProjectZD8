#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 診断シートの右ペイン（選択コードの解説・客観的な点検目安・Service 02 フリーズフレーム詳細）です。
struct MacOSDiagnosticTroubleCodeDetailPane: View {
    /// 左ペインで選択された故障コードです。未選択時は `nil` です。
    let selectedCode: DiagnosticTroubleCode?
    /// 現在表示対象のスキャン結果スナップショットです。
    let snapshot: DiagnosticTroubleCodeSnapshot?

    /// 選択されたコードの詳細情報、または選択案内プロンプトを描画します。
    ///
    /// 責務: 選択中コードの日本語解説・メーカー固有注記・フリーズフレーム数値グリッドを表示します。
    var body: some View {
        Group {
            if let selectedCode {
                selectedCodeScrollContent(for: selectedCode)
            } else {
                emptySelectionView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignColorTokens.backgroundPrimary)
        .accessibilityIdentifier("macos-dtc-detail-pane")
    }

    /// 選択中コードのヘッダー・解説・フリーズフレームを縦に並べたスクロール領域です。
    ///
    /// 責務: コード詳細情報を読みやすい余白とカード階層で配置します。
    private func selectedCodeScrollContent(for code: DiagnosticTroubleCode) -> some View {
        let explanation = DiagnosticTroubleCodePresentation.explanation(for: code)
        return ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                headerCard(for: code)
                explanationSection(for: code, explanation: explanation)
                if let freezeFrame = snapshot?.freezeFrame {
                    MacOSDiagnosticTroubleCodeFreezeFrameSection(freezeFrame: freezeFrame)
                }
            }
            .padding(DesignSpacingTokens.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 選択コード番号・種別・メーカー固有バッジ・送信元 ECU をまとめたヘッダーカードです。
    ///
    /// 責務: 選択中の故障コードを視認性高く識別表示します。
    private func headerCard(for code: DiagnosticTroubleCode) -> some View {
        let toneColor = MacOSDiagnosticTroubleCodeTonePalette.color(
            for: DiagnosticTroubleCodePresentation.tone(for: code.kind)
        )
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.md) {
                Text(code.code)
                    .designNumericFont(DesignTypographyTokens.screenTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)

                DesignStatusCapsuleBadge(
                    titleKey: DiagnosticTroubleCodePresentation.kindTitleKey(for: code.kind),
                    foregroundColor: toneColor,
                    backgroundColor: toneColor.opacity(0.14),
                    horizontalPadding: DesignSpacingTokens.sm,
                    verticalPadding: DesignSpacingTokens.xs
                )

                if !code.isStandardSAEJ2012 {
                    DesignStatusCapsuleBadge(
                        titleKey: "telemetry.dtc.manufacturer_specific_badge",
                        foregroundColor: DesignColorTokens.warningPeakOrange,
                        backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14),
                        horizontalPadding: DesignSpacingTokens.sm,
                        verticalPadding: DesignSpacingTokens.xs
                    )
                }
                Spacer(minLength: 0)
            }

            headerMetadataRow(for: code)
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }

    /// 系統区分・送信元 ECU CAN ID・生バイトを表示する補助メタ情報行です。
    ///
    /// 責務: 等幅数字を用いて ECU ID や系統区分を整列表示します。
    private func headerMetadataRow(for code: DiagnosticTroubleCode) -> some View {
        HStack(spacing: DesignSpacingTokens.lg) {
            Text(code.system.rawValue)
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)

            if let ecuIDText = DiagnosticTroubleCodePresentation.ecuCanIDText(code.ecuCanID) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey("telemetry.dtc.meta.ecu_id"))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                    Text(ecuIDText)
                        .designNumericFont(DesignTypographyTokens.subheadline.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        }
    }

    /// 標準 DTC 辞書の解説と客観的な点検目安を表示するセクションです。
    ///
    /// 責務: メーカー固有・予約コードの場合は推測解説を行わない旨の注記を併せて表示します。
    private func explanationSection(
        for code: DiagnosticTroubleCode,
        explanation: DiagnosticTroubleCodeExplanation
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("telemetry.dtc.section.explanation"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            if !code.isStandardSAEJ2012 || explanation.isManufacturerSpecific {
                DesignStatusNoticeBox(
                    statusKey: DiagnosticTroubleCodePresentation.manufacturerSpecificNoticeKey,
                    isWarning: true,
                    statusAccessibilityIdentifier: "macos-dtc-manufacturer-specific-notice"
                )
            }

            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                Text(explanation.summaryText)
                    .font(DesignTypographyTokens.body.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                Text(explanation.inspectionHintText)
                    .font(DesignTypographyTokens.callout)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        }
    }

    /// コード未選択時の案内ビューです。
    private var emptySelectionView: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 36))
                .foregroundStyle(DesignColorTokens.textTertiary)
                .accessibilityHidden(true)

            Text(LocalizedStringKey("telemetry.dtc.detail.select_prompt"))
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .padding(DesignSpacingTokens.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
