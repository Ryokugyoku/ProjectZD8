#if os(iOS)
import SwiftUI
import ZD8Domain

/// 1件の終了済みセッションを日時、時間、走行距離、終了理由で示す、詳細へ遷移する一覧行です。
struct IOSConnectionHistoryVehicleSessionsRow: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する終了済みセッションです。
    let session: ConnectionSession

    /// 取得元端末と終了理由を整形します。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }
    /// 走行時間と走行距離を整形します。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 状態アイコン、日時、終了理由、取得元、バッジ、計測値を描画します。
    ///
    /// 責務: 1件の終了済みセッションを日時、等幅数字の時間・走行距離、終了理由を持つ一覧行へ配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            if session.status == .completed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .font(.title3)
            } else {
                WarningTriangleIcon(size: 19)
            }
            details
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: DesignSpacingTokens.xs) {
                Label(
                    measurementFormatter.durationText(measurementFormatter.sessionDuration(session)),
                    systemImage: "clock"
                )
                Label(distanceText, systemImage: "road.lanes")
            }
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 距離の表示文字列です。未記録時は `"-"` を返します。
    private var distanceText: String {
        guard let kilometers = session.recordedDistanceKilometers else { return "-" }
        return measurementFormatter.distanceText(kilometers)
    }

    /// 日時、終了理由、取得元端末、保管状態バッジの並びです。
    private var details: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(session.startedAt, format: .dateTime.year().month().day().hour().minute())
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text(LocalizedStringKey(textFormatter.endReasonKey(session.endReason)))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(
                    session.status == .completed
                        ? DesignColorTokens.textSecondary
                        : DesignColorTokens.warningPeakOrange
                )
            Label(textFormatter.acquisitionDeviceText(session), systemImage: "laptopcomputer.and.iphone")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            HStack(spacing: DesignSpacingTokens.sm) {
                IOSConnectionHistoryVehicleSessionsRawStatusBadge(
                    badge: ConnectionHistoryRawStatusBadge(cloudState: session.rawLogSummary.cloudState)
                )
                IOSConnectionHistoryVehicleSessionsRawStatusBadge(
                    badge: ConnectionHistoryRawStatusBadge(localState: session.rawLogSummary.localState)
                )
            }
        }
    }
}
#endif
