#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 診断シートの左ペイン上部に Service 03 / 07 / 0A の読取状態と一部 ECU 失敗を表示します。
///
/// `NO DATA`・負応答 `7F`・通信エラーを「異常なし（0 件）」へ丸め込まず、サービス単位で明示します。
struct MacOSDiagnosticTroubleCodeServiceStatusSection: View {
    /// 表示対象のスキャン結果スナップショットです。
    let snapshot: DiagnosticTroubleCodeSnapshot

    /// サービス別読取結果の一覧を描画します。
    ///
    /// 責務: セクション見出しと 03 / 07 / 0A 各サービス行・部分 ECU 失敗行を縦に並べます。
    var body: some View {
        let rows = DiagnosticTroubleCodePresentation.serviceOutcomeRows(from: snapshot)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("telemetry.dtc.section.services"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            VStack(spacing: DesignSpacingTokens.xs) {
                ForEach(rows) { row in
                    serviceCard(for: row)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-dtc-service-status-section")
    }

    /// 1 サービス分の状態カードと、混在する一部 ECU 失敗の詳細を構築します。
    ///
    /// 責務: サービス番号・種別名・結果テキスト・部分失敗警告を 1 枚のカードにまとめます。
    private func serviceCard(for row: DiagnosticTroubleCodePresentation.ServiceOutcomeRow) -> some View {
        let toneColor = MacOSDiagnosticTroubleCodeTonePalette.color(for: row.tone)
        let partialFailures = snapshot.serviceOutcomes[row.kind]?.partialFailures ?? []
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                serviceCodeBadge(numberText: row.serviceNumberText, color: toneColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(row.kindTitleKey))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    statusText(for: row)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(statusTextColor(for: row.tone))
                }
                Spacer(minLength: 0)
                Image(systemName: MacOSDiagnosticTroubleCodeTonePalette.symbolName(for: row.tone))
                    .foregroundStyle(toneColor)
                    .accessibilityHidden(true)
            }

            if !partialFailures.isEmpty {
                partialFailureList(count: row.partialFailureCount, failures: partialFailures)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("macos-dtc-service-row-\(row.serviceNumberText)")
    }

    /// サービス番号（`03` / `07` / `0A`）を等幅数字で示すカプセルバッジです。
    ///
    /// 責務: サービス識別番号を種別カラー背景つきで明瞭に表示します。
    private func serviceCodeBadge(numberText: String, color: Color) -> some View {
        Text(numberText)
            .designNumericFont(DesignTypographyTokens.caption.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, DesignSpacingTokens.xs)
            .background(color.opacity(0.14), in: DesignRadiusTokens.shape(DesignRadiusTokens.sm))
    }

    /// サービスの読取状態テキストを `LocalizedStringKey` 経由で生成します。
    ///
    /// 責務: `String(localized:)` を呼ばず、書式引数を含む状態キーを SwiftUI の `LocalizedStringKey` で描画します。
    @ViewBuilder
    private func statusText(for row: DiagnosticTroubleCodePresentation.ServiceOutcomeRow) -> some View {
        switch row.statusKey {
        case "telemetry.dtc.service.detected_count %lld":
            Text("telemetry.dtc.service.detected_count \(row.codeCount)")
                .monospacedDigit()
        case "telemetry.dtc.service.partial_failure_count %lld":
            Text("telemetry.dtc.service.partial_failure_count \(row.partialFailureCount)")
                .monospacedDigit()
        case "telemetry.dtc.service.negative_response %@":
            Text("telemetry.dtc.service.negative_response \(row.statusArgumentText ?? "")")
        default:
            Text(LocalizedStringKey(row.statusKey))
        }
    }

    /// 状態トーンに応じた補助文字色を返します。
    ///
    /// 責務: 警告時はオレンジ系で注意を促し、それ以外は第 2 階層テキスト色を使用します。
    private func statusTextColor(for tone: DiagnosticTroubleCodePresentation.ServiceTone) -> Color {
        if case .warning = tone {
            return DesignColorTokens.warningPeakOrange
        }
        return DesignColorTokens.textSecondary
    }

    /// 複数 ECU 応答内で発生した一部 ECU の失敗明細を描画します。
    ///
    /// 責務: 正応答コードと同時に記録された一部 ECU の否定応答・破損・拒否を隠さず表示します。
    private func partialFailureList(count: Int, failures: [DiagnosticECUFailure]) -> some View {
        let ecuRows = DiagnosticTroubleCodePresentation.ecuFailureRows(from: failures)
        return VStack(alignment: .leading, spacing: 2) {
            Text("telemetry.dtc.service.partial_failure_count \(count)")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .monospacedDigit()

            ForEach(Array(ecuRows.enumerated()), id: \.offset) { _, ecuRow in
                ecuFailureLine(ecuRow)
            }
        }
        .padding(.top, DesignSpacingTokens.xs)
        .padding(.leading, DesignSpacingTokens.xs)
    }

    /// 1 台分の ECU 部分失敗行を描画します。
    ///
    /// 責務: CAN ID（判明時）と否定応答コード等の失敗理由を横並びで表示します。
    private func ecuFailureLine(_ ecuRow: DiagnosticTroubleCodePresentation.ECUFailureRow) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            if let canIDText = ecuRow.canIDText {
                Text(canIDText)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if let nrcHex = ecuRow.nrcHexText {
                Text("telemetry.dtc.ecu_failure.negative_response \(nrcHex)")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                Text(LocalizedStringKey(ecuRow.reasonKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }
}
#endif
