#if os(iOS)
import SwiftUI
import ZD8Domain

/// タップ展開した故障コード（DTC）の日本語解説・点検目安・Service 02 フリーズフレーム詳細を表示する部品です。
struct IOSDiagnosticTroubleCodeDetailView: View {
    /// 詳細を表示する対象の故障コードです。
    let code: DiagnosticTroubleCode
    /// スナップショットに付属する Service 02 フリーズフレームです（未取得時は `nil`）。
    let freezeFrame: FreezeFrameSnapshot?

    /// 数値フォーマットに適用する現在のロケールです。
    @Environment(\.locale) private var locale

    /// 日本語解説・メーカー固有注記・フリーズフレーム計測値を縦に並べて描画します。
    ///
    /// 責務: オフライン標準辞書解説、メーカー固有非推測注記、Service 02 計測値を等幅数値付きで提示します。
    var body: some View {
        let explanation = DiagnosticTroubleCodePresentation.explanation(for: code)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            explanationBlock(explanation)
            if explanation.isManufacturerSpecific {
                DesignStatusNoticeBox(
                    statusKey: DiagnosticTroubleCodePresentation.manufacturerSpecificNoticeKey,
                    isWarning: true,
                    statusAccessibilityIdentifier: "ios-dtc-manufacturer-notice-\(code.code)"
                )
            }
            if let freezeFrame {
                freezeFrameBlock(freezeFrame)
            }
        }
        .padding(.top, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
    }

    /// 故障コードの概要解説と客観的点検目安を描画します。
    ///
    /// 責務: `StandardDTCDictionary` から解決した解説テキストを見出し付きで表示します。
    /// - Parameter explanation: 解決済みの解説情報。
    /// - Returns: 解説および点検目安ブロック。
    private func explanationBlock(_ explanation: DiagnosticTroubleCodeExplanation) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("telemetry.dtc.section.explanation"))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(explanation.summaryText)
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(explanation.inspectionHintText)
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Service 02（フレーム 0）のトリガーコード、注意メッセージ、計測値一覧を描画します。
    ///
    /// 責務: 取得時間打切りや一部未取得の警告を隠蔽せず、数値化済みフリーズフレームを整列表示します。
    /// - Parameter freezeFrame: 数値化済みフリーズフレーム集約。
    /// - Returns: フリーズフレーム詳細ブロック。
    private func freezeFrameBlock(_ freezeFrame: FreezeFrameSnapshot) -> some View {
        let rows = DiagnosticTroubleCodePresentation.freezeFrameRows(from: freezeFrame, locale: locale)
        let noticeKeys = DiagnosticTroubleCodePresentation.freezeFrameNoticeKeys(from: freezeFrame)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Divider()
            Text(LocalizedStringKey("telemetry.dtc.section.freeze_frame"))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            if let triggerCode = freezeFrame.triggerDTCCode {
                triggerDTCRow(triggerCode)
            }
            ForEach(noticeKeys, id: \.self) { noticeKey in
                DesignStatusNoticeBox(statusKey: noticeKey, isWarning: true)
            }
            freezeFrameRowsList(rows)
        }
    }

    /// フリーズフレームの記録トリガー DTC 行を描画します。
    ///
    /// 責務: `02 02 00` で返却されたトリガーコードを等幅フォントで表示します。
    /// - Parameter triggerCode: トリガーとなった故障コード文字列。
    /// - Returns: トリガーコード表示行。
    private func triggerDTCRow(_ triggerCode: String) -> some View {
        HStack {
            Text(LocalizedStringKey("telemetry.dtc.freeze_frame.trigger_dtc"))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: DesignSpacingTokens.sm)
            Text(triggerCode)
                .font(.system(.footnote, design: .monospaced).weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
    }

    /// フリーズフレームの数値行一覧または空状態文言を描画します。
    ///
    /// 責務: 計測値が存在する場合は等幅数値・単位・HEX を並べ、空時は明示文言を表示します。
    /// - Parameter rows: 整形済みのフリーズフレーム行一覧。
    /// - Returns: 計測値リストまたは空状態テキスト。
    @ViewBuilder
    private func freezeFrameRowsList(_ rows: [DiagnosticTroubleCodePresentation.FreezeFrameRow]) -> some View {
        if rows.isEmpty {
            Text(LocalizedStringKey("telemetry.dtc.freeze_frame.empty"))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
        } else {
            VStack(spacing: DesignSpacingTokens.xs) {
                ForEach(rows) { row in
                    freezeFrameMetricRow(row)
                }
            }
            .padding(DesignSpacingTokens.sm)
            .background(DesignColorTokens.backgroundSecondary, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        }
    }

    /// 1 件のフリーズフレーム PID 計測値行を描画します。
    ///
    /// 責務: PID 名称・等幅数値・単位・16 進生バイト表記を 1 行に整理して表示します。
    /// - Parameter row: 表示対象のフリーズフレーム計測行。
    /// - Returns: 1 PID 分の計測行ビュー。
    private func freezeFrameMetricRow(_ row: DiagnosticTroubleCodePresentation.FreezeFrameRow) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(row.nameKey))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if let rawHex = row.rawHexText {
                    Text(rawHex)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(row.formattedValueText)
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if !row.unitText.isEmpty {
                    Text(row.unitText)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        }
    }
}
#endif
