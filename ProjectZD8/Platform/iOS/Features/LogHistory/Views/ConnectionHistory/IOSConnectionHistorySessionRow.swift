#if os(iOS)
import SwiftUI
import ZD8Domain

/// 車両別履歴セクション内で1件の終了済みセッションの概要を示す行ビューです。
struct IOSConnectionHistorySessionRow: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示対象の終了済み接続セッションです。
    let session: ConnectionSession

    /// 走行時間と走行距離を整形します。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 状態アイコン、開始日時、所要時間・記録距離・Raw件数、停止要確認表示を描画します。
    ///
    /// 責務: 一覧の1行へ日時・時間・距離・サンプル数を等幅数字で配置し、未記録距離は `-` で示します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            statusIcon
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(session.startedAt, format: .dateTime.year().month().day().hour().minute())
                    .designNumericFont(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                Text(summaryLine)
                    .designNumericFont(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                if session.needsStopReview {
                    Text("history.detail.disposition.review")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.warningPeakOrange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 終了状態に応じた角丸アイコンです。
    private var statusIcon: some View {
        let isCompleted = session.status == .completed
        let tintColor = isCompleted ? DesignColorTokens.accentCyan : DesignColorTokens.warningPeakOrange
        let iconName = isCompleted ? "road.lanes" : "exclamationmark.triangle.fill"
        return Image(systemName: iconName)
            .font(.body.weight(.semibold))
            .foregroundStyle(tintColor)
            .frame(width: 40, height: 40)
            .background(tintColor.opacity(0.12), in: DesignRadiusTokens.shape(DesignRadiusTokens.md))
    }

    /// 所要時間・記録距離・Rawサンプル数を中黒で連結した1行要約です。
    private var summaryLine: String {
        let durationText = measurementFormatter.durationText(measurementFormatter.sessionDuration(session))
        let distanceText = session.recordedDistanceKilometers.map { measurementFormatter.distanceText($0) } ?? "-"
        let countText = measurementFormatter.recordCountText(session.rawLogSummary.recordCount)
        return "\(durationText) ・ \(distanceText) ・ \(countText)"
    }
}
#endif
