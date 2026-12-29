#if os(iOS)
import SwiftUI
import ZD8Domain

/// スキャンメタ情報と Service 03 / 07 / 0A ごとの読取結果（部分 ECU 失敗含む）を表示するセクションです。
struct IOSDiagnosticTroubleCodeServiceStatusSection: View {
    /// 表示対象の読取済み DTC スナップショットです。
    let snapshot: DiagnosticTroubleCodeSnapshot

    /// 読取日時・プロトコルとサービス別読取状態行をグループ化セクションへ描画します。
    ///
    /// 責務: `NO DATA`・負応答 `7F`・タイムアウト・一部 ECU 失敗を隠蔽せずにサービス単位で提示します。
    var body: some View {
        Section(LocalizedStringKey("telemetry.dtc.section.services")) {
            metadataRow
            ForEach(DiagnosticTroubleCodePresentation.serviceOutcomeRows(from: snapshot)) { row in
                serviceRow(row)
            }
        }
    }

    /// 読取日時と接続プロトコル表記を並べるメタ情報行です。
    private var metadataRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack {
                Text(LocalizedStringKey("telemetry.dtc.meta.scanned_at"))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: DesignSpacingTokens.sm)
                Text(snapshot.scannedAt.formatted(date: .abbreviated, time: .standard))
                    .designNumericFont(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
            if let protocolLabel = snapshot.protocolLabel, !protocolLabel.isEmpty {
                HStack {
                    Text(LocalizedStringKey("telemetry.dtc.meta.protocol"))
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Spacer(minLength: DesignSpacingTokens.sm)
                    Text(protocolLabel)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
            }
        }
    }

    /// 1 サービス（03 / 07 / 0A）の状態行と、混在した一部 ECU 失敗明細を描画します。
    ///
    /// 責務: サービス番号・種別名・結果状態・部分 ECU 失敗詳細を分かりやすく整列させます。
    /// - Parameter row: サービス別表示行データ。
    /// - Returns: 1 サービス分の行ビュー。
    private func serviceRow(_ row: DiagnosticTroubleCodePresentation.ServiceOutcomeRow) -> some View {
        let toneColor = DiagnosticTroubleCodePresentation.color(for: row.tone)
        let partialFailures = snapshot.serviceOutcomes[row.kind]?.partialFailures ?? []
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                serviceNumberBadge(row.serviceNumberText)
                Text(LocalizedStringKey(row.kindTitleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: DesignSpacingTokens.xs)
                HStack(spacing: DesignSpacingTokens.xs) {
                    Image(systemName: DiagnosticTroubleCodePresentation.symbol(for: row.tone))
                        .foregroundStyle(toneColor)
                        .accessibilityHidden(true)
                    statusText(for: row)
                        .designNumericFont(DesignTypographyTokens.footnote.weight(.medium))
                        .foregroundStyle(toneColor)
                        .multilineTextAlignment(.trailing)
                }
            }
            if row.hasPartialFailures {
                partialFailureDetails(row: row, failures: partialFailures)
            }
        }
        .padding(.vertical, 2)
    }

    /// サービス番号（03 / 07 / 0A）を等幅表記で示す小バッジです。
    ///
    /// 責務: OBD-II サービス識別子をモノスペースバッジで統一表示します。
    /// - Parameter numberText: `"03"` / `"07"` / `"0A"`。
    /// - Returns: 等幅番号バッジ。
    private func serviceNumberBadge(_ numberText: String) -> some View {
        Text(numberText)
            .font(.system(.caption, design: .monospaced).weight(.bold))
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(.horizontal, DesignSpacingTokens.xs)
            .padding(.vertical, 2)
            .background(
                DesignColorTokens.backgroundSecondary,
                in: DesignRadiusTokens.shape(DesignRadiusTokens.sm)
            )
    }

    /// サービス読取結果の状態文言をローカライズキーから生成します。
    ///
    /// 責務: フォーマット引数（検出件数・NRC 16 進文字列）を含むキーを正しく補間して `Text` を返します。
    /// - Parameter row: サービス状態行データ。
    /// - Returns: ローカライズ済み状態 `Text`。
    private func statusText(for row: DiagnosticTroubleCodePresentation.ServiceOutcomeRow) -> Text {
        if row.statusKey == "telemetry.dtc.service.detected_count %lld" {
            return Text("telemetry.dtc.service.detected_count \(row.codeCount)")
        }
        if row.statusKey == "telemetry.dtc.service.negative_response %@", let arg = row.statusArgumentText {
            return Text("telemetry.dtc.service.negative_response \(arg)")
        }
        return Text(LocalizedStringKey(row.statusKey))
    }

    /// 正応答と混在して発生した一部 ECU の失敗明細を表示します。
    ///
    /// 責務: 部分失敗件数と個々の CAN ID・理由（`7F` NRC 等）を警告色で明示します。
    /// - Parameters:
    ///   - row: 対象のサービス行データ。
    ///   - failures: 失敗した ECU の一覧。
    /// - Returns: 部分 ECU 失敗明細ブロック。
    private func partialFailureDetails(
        row: DiagnosticTroubleCodePresentation.ServiceOutcomeRow,
        failures: [DiagnosticECUFailure]
    ) -> some View {
        let failureRows = DiagnosticTroubleCodePresentation.ecuFailureRows(from: failures)
        return VStack(alignment: .leading, spacing: 2) {
            Text("telemetry.dtc.service.partial_failure_count \(row.partialFailureCount)")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
            ForEach(Array(failureRows.enumerated()), id: \.offset) { _, failure in
                ecuFailureLine(failure)
            }
        }
        .padding(.leading, DesignSpacingTokens.sm)
    }

    /// 1 ECU 分の失敗詳細行を生成します。
    ///
    /// 責務: 送信元 CAN ID（判明時）と理由キー・NRC を 1 行に整形します。
    /// - Parameter failure: 表示用 ECU 失敗データ。
    /// - Returns: 1 ECU 分の警告行。
    private func ecuFailureLine(_ failure: DiagnosticTroubleCodePresentation.ECUFailureRow) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            if let canID = failure.canIDText {
                Text(canID)
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            ecuFailureReasonText(failure)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
        }
    }

    /// ECU 失敗理由のローカライズ文言を生成します。
    ///
    /// 責務: NRC 16 進引数を持つキーのみ補間フォーマットし、それ以外はキー直接参照で返します。
    /// - Parameter failure: 表示用 ECU 失敗データ。
    /// - Returns: ローカライズ済み理由 `Text`。
    private func ecuFailureReasonText(_ failure: DiagnosticTroubleCodePresentation.ECUFailureRow) -> Text {
        if failure.reasonKey == "telemetry.dtc.ecu_failure.negative_response %@", let nrc = failure.nrcHexText {
            return Text("telemetry.dtc.ecu_failure.negative_response \(nrc)")
        }
        return Text(LocalizedStringKey(failure.reasonKey))
    }
}
#endif
