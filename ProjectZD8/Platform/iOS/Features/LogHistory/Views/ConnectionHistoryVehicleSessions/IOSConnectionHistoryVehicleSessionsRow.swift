#if os(iOS)
import SwiftUI
import ZD8Domain

/// 1件のセッションを日時、時間、走行距離、終了理由で示す一覧行です。
struct IOSConnectionHistoryVehicleSessionsRow: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する接続セッションです。
    let session: ConnectionSession
    /// 複数選択モードが有効かどうかを示します。
    var isSelectionMode: Bool = false
    /// この行が選択されているかどうかを示します。
    var isSelected: Bool = false

    /// 選択対象にできる終了済みセッションかどうかを返します。
    private var isSelectable: Bool {
        session.status != .connected && session.endedAt != nil
    }

    /// 取得元端末と終了理由を整形します。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }
    /// 走行時間と走行距離を整形します。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 選択インジケータ、状態アイコン、日時、終了理由、取得元、バッジ、計測値を描画します。
    ///
    /// 責務: 1件のセッションを日時、等幅数字の時間・走行距離、終了理由と選択状態を持つ一覧行へ配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            if isSelectionMode {
                selectionIndicator
            }
            statusIcon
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
        .opacity(isSelectionMode && !isSelectable ? 0.55 : 1)
        .accessibilityValue(accessibilitySelectionValue)
    }

    /// 複数選択モード時に表示する選択状態インジケータです。
    private var selectionIndicator: some View {
        Group {
            if isSelectable {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textTertiary)
                    .font(.title3)
            } else {
                Image(systemName: "minus.circle")
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .font(.title3)
            }
        }
        .frame(minWidth: 28, minHeight: 44)
        .accessibilityHidden(true)
    }

    /// セッションの終了・接続状態に応じたステータスアイコンです。
    @ViewBuilder
    private var statusIcon: some View {
        switch session.status {
        case .connected:
            Image(systemName: "antenna.radiowaves.left.and.right")
                .foregroundStyle(DesignColorTokens.connectedGreen)
                .font(.title3)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(DesignColorTokens.accentCyan)
                .font(.title3)
        case .interrupted:
            WarningTriangleIcon(size: 19)
        }
    }

    /// VoiceOver 向けの選択状態または接続中状態の読み上げ値です。
    private var accessibilitySelectionValue: Text {
        guard isSelectionMode else { return Text("") }
        if !isSelectable {
            return Text("history.status.connected")
        }
        return Text(isSelected ? "history.batch.a11y.selected" : "history.batch.a11y.unselected")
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
