#if os(macOS)
import SwiftUI
import ZD8Domain

/// 1 件の終了済みセッションを日時、取得元、保管状態、時間、走行距離、終了理由で示す一覧行です。
struct MacOSConnectionHistoryVehicleSessionsRow: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する終了済みセッションです。
    let session: ConnectionSession
    /// 複数選択モードが有効かどうかです。
    var isSelectionMode: Bool = false
    /// この行が現在選択状態にあるかどうかです。
    var isSelected: Bool = false
    /// 記録中などで選択対象外となる行かどうかです。
    var isSelectionDisabled: Bool = false

    /// 取得元端末、終了理由、短縮 ID を整形します。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }
    /// 走行時間と走行距離を整形します。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 状態アイコン、選択インジケータ、日時、バッジ、終了理由、計測値、短縮 ID を描画します。
    ///
    /// 責務: 1 件の終了済みセッションを詳細画面へ遷移可能または複数選択可能な一覧行へ配置します。
    var body: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        HStack(spacing: DesignSpacingTokens.md) {
            if isSelectionMode {
                selectionIndicator
            }
            statusIcon
            sessionMetadataColumn
            endReasonText
            Spacer()
            metricsColumn
            Text(textFormatter.shortID(session.id))
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
            if !isSelectionMode {
                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .overlay {
            if isSelectionMode && isSelected {
                shape.fill(DesignColorTokens.accentCyan.opacity(0.08))
                    .overlay {
                        shape.strokeBorder(DesignColorTokens.accentCyan, lineWidth: 1.5)
                    }
            }
        }
        .opacity(isSelectionMode && isSelectionDisabled ? 0.55 : 1.0)
        .accessibilityValue(
            isSelectionMode
                ? Text(LocalizedStringKey(isSelected ? "history.batch.a11y.selected" : "history.batch.a11y.unselected"))
                : Text(verbatim: "")
        )
    }

    /// 複数選択モード時のチェックボックス風インジケータです。
    @ViewBuilder
    private var selectionIndicator: some View {
        if isSelectionDisabled {
            Image(systemName: "circle.slash")
                .foregroundStyle(DesignColorTokens.textTertiary)
                .font(DesignTypographyTokens.cardTitle)
                .accessibilityHidden(true)
        } else {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textTertiary)
                .font(DesignTypographyTokens.cardTitle)
                .accessibilityHidden(true)
        }
    }

    /// セッションの完了／中断状態を示す先頭アイコンです。
    @ViewBuilder
    private var statusIcon: some View {
        if session.status == .completed {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(DesignColorTokens.accentCyan)
                .font(DesignTypographyTokens.cardTitle)
        } else {
            WarningTriangleIcon(
                size: MacOSConnectionHistoryMetrics.warningIconSize,
                color: DesignColorTokens.warningPeakOrange
            )
        }
    }

    /// 日時、取得元端末、iCloud/ローカル保管状態バッジをまとめた列です。
    private var sessionMetadataColumn: some View {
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
    }

    /// セッション終了理由の表示です。
    private var endReasonText: some View {
        Text(LocalizedStringKey(textFormatter.endReasonKey(session.endReason)))
            .font(DesignTypographyTokens.footnote.weight(.semibold))
            .foregroundStyle(
                session.status == .completed
                    ? DesignColorTokens.textSecondary
                    : DesignColorTokens.warningPeakOrange
            )
    }

    /// 走行時間と距離の指標列です。
    private var metricsColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Label(
                measurementFormatter.durationText(measurementFormatter.sessionDuration(session)),
                systemImage: "clock"
            )
            Label(distanceText, systemImage: "road.lanes")
        }
        .designNumericFont(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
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
