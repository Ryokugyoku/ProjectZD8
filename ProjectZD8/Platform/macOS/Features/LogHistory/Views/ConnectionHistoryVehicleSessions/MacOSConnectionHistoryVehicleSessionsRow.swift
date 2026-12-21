#if os(macOS)
import SwiftUI
import ZD8Domain

/// 1 件の終了済みセッションを日時、取得元、保管状態、時間、走行距離、終了理由で示す一覧行です。
struct MacOSConnectionHistoryVehicleSessionsRow: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する終了済みセッションです。
    let session: ConnectionSession

    /// 取得元端末、終了理由、短縮 ID を整形します。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }
    /// 走行時間と走行距離を整形します。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 状態アイコン、日時、バッジ、終了理由、計測値、短縮 ID を描画します。
    ///
    /// 責務: 1 件の終了済みセッションを詳細画面へ遷移可能な一覧行へ配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            if session.status == .completed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .font(DesignTypographyTokens.cardTitle)
            } else {
                WarningTriangleIcon(size: MacOSConnectionHistoryMetrics.warningIconSize, color: DesignColorTokens.warningPeakOrange)
            }

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(session.startedAt, format: .dateTime.year().month().day().hour().minute())
                    .designNumericFont(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Label(textFormatter.acquisitionDeviceText(session), systemImage: "laptopcomputer.and.iphone")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                HStack(spacing: DesignSpacingTokens.sm) {
                    MacOSConnectionHistoryVehicleSessionsRawStatusBadge(
                        badge: ConnectionHistoryRawStatusBadge(cloudState: session.rawLogSummary.cloudState)
                    )
                    MacOSConnectionHistoryVehicleSessionsRawStatusBadge(
                        badge: ConnectionHistoryRawStatusBadge(localState: session.rawLogSummary.localState)
                    )
                }
            }
            .frame(minWidth: 190, alignment: .leading)

            Text(LocalizedStringKey(textFormatter.endReasonKey(session.endReason)))
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(session.status == .completed ? DesignColorTokens.textSecondary : DesignColorTokens.warningPeakOrange)

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Label(measurementFormatter.durationText(measurementFormatter.sessionDuration(session)), systemImage: "clock")
                Label(distanceText, systemImage: "road.lanes")
            }
            .designNumericFont(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)

            Text(textFormatter.shortID(session.id))
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)

            Image(systemName: "chevron.right")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textTertiary)
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }

    /// 距離が `nil` の場合に `0 km` にせず未記録表現を返します。
    private var distanceText: String {
        guard let kilometers = session.recordedDistanceKilometers else {
            return measurementFormatter.unrecordedDistanceText()
        }
        return measurementFormatter.distanceText(kilometers)
    }
}
#endif
