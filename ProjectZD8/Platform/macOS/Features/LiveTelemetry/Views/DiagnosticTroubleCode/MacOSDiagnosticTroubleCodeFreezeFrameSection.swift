#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 診断シート右ペインに表示する Service 02（フレーム 0）フリーズフレーム詳細セクションです。
///
/// 数値化済み計測値・単位・生 HEX を等幅数字でグリッド表示し、予算打切や未取得の注意文言を明示します。
struct MacOSDiagnosticTroubleCodeFreezeFrameSection: View {
    /// 表示対象のフリーズフレーム集約スナップショットです。
    let freezeFrame: FreezeFrameSnapshot

    /// 数値整形に使用する現在のロケールです。
    @Environment(\.locale) private var locale

    /// フリーズフレーム見出し・注意文言・数値グリッドを描画します。
    ///
    /// 責務: 計測値の有無および時間予算・通信異常フラグに応じた案内と 2 列計測値グリッドを表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("telemetry.dtc.section.freeze_frame"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            freezeFrameContent(freezeFrame)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-dtc-freeze-frame-section")
    }

    /// トリガーコード・注意通知・計測値グリッドを縦に並べます。
    ///
    /// 責務: トリガー DTC と各種注意ボックスを先頭に配置し、取得済み項目があれば 2 列グリッドを描画します。
    private func freezeFrameContent(_ freezeFrame: FreezeFrameSnapshot) -> some View {
        let rows = DiagnosticTroubleCodePresentation.freezeFrameRows(from: freezeFrame, locale: locale)
        let noticeKeys = DiagnosticTroubleCodePresentation.freezeFrameNoticeKeys(from: freezeFrame)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            if let triggerDTC = freezeFrame.triggerDTCCode {
                triggerDTCRow(triggerDTC)
            }

            ForEach(noticeKeys, id: \.self) { noticeKey in
                DesignStatusNoticeBox(statusKey: noticeKey, isWarning: true)
            }

            if rows.isEmpty {
                emptyCard
            } else {
                freezeFrameGrid(rows)
            }
        }
    }

    /// フリーズフレーム記録トリガー DTC（`02 02 00`）を表示する行です。
    ///
    /// 責務: トリガーとなった故障コードを等幅フォントで示します。
    private func triggerDTCRow(_ triggerDTC: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("telemetry.dtc.freeze_frame.trigger_dtc"))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(triggerDTC)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.standard))
    }

    /// フリーズフレーム計測値の 2 列グリッドです。
    ///
    /// 責務: 数値と単位・生 HEX を等幅数字で視認性高く並置します。
    private func freezeFrameGrid(_ rows: [DiagnosticTroubleCodePresentation.FreezeFrameRow]) -> some View {
        let columns = [
            GridItem(.flexible(minimum: 180), spacing: DesignSpacingTokens.md),
            GridItem(.flexible(minimum: 180), spacing: DesignSpacingTokens.md)
        ]
        return LazyVGrid(columns: columns, spacing: DesignSpacingTokens.md) {
            ForEach(rows) { row in
                freezeFrameCell(row)
            }
        }
    }

    /// フリーズフレーム計測値 1 件分のカードセルです。
    ///
    /// 責務: PID 名称・等幅計測値・単位・生 HEX バイトを 1 枚のカードとして描画します。
    private func freezeFrameCell(_ row: DiagnosticTroubleCodePresentation.FreezeFrameRow) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(row.nameKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(2)

            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(row.formattedValueText)
                    .designNumericFont(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if !row.unitText.isEmpty {
                    Text(row.unitText)
                        .font(DesignTypographyTokens.kpiUnit)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }

            if let rawHex = row.rawHexText {
                Text(rawHex)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
    }

    /// フリーズフレーム未取得・空時の案内カードです。
    private var emptyCard: some View {
        Text(LocalizedStringKey("telemetry.dtc.freeze_frame.empty"))
            .font(DesignTypographyTokens.callout)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }
}
#endif
