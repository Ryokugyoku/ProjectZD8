#if os(macOS)
import SwiftUI

/// macOS 2 ペインの左一覧に並べる 1 件分の終了済みセッション行です。
struct MacOSConnectionHistorySessionRow: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する終了済み接続セッションです。
    let session: ConnectionSession
    /// 右詳細ペインで現在選択中かどうかを示します。
    let isSelected: Bool
    /// 行選択時に呼ばれる操作です。
    let onSelect: () -> Void

    /// セッション表示文字列の整形器です。
    private let textFormatter = ConnectionHistorySessionTextFormatter()
    /// 時間と距離の整形器です。
    private let measurementFormatter = ConnectionHistoryMeasurementFormatter()

    /// 日時、車両名／短縮 ID、時間・距離・サンプル数、要確認状態を描画します。
    ///
    /// 責務: 左ペインの 1 セッションを選択ハイライトと等幅数値付きで行表示します。
    var body: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
                iconBox
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    headerLine
                    Text(primaryTitleText)
                        .font(DesignTypographyTokens.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                    metricsLine
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? DesignColorTokens.accentCyan.opacity(0.14) : Color.clear,
                in: shape
            )
            .overlay {
                if isSelected {
                    shape.strokeBorder(DesignColorTokens.accentCyan.opacity(0.35), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("macos-history-sidebar-session-\(session.id.rawValue.uuidString)")
    }

    /// 左端のルートアイコン枠です。
    private var iconBox: some View {
        let boxShape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return Image(systemName: session.needsStopReview ? "exclamationmark.triangle.fill" : "point.topleft.down.to.point.bottomright.curvepath")
            .font(DesignTypographyTokens.subheadline.weight(.medium))
            .foregroundStyle(iconForegroundColor)
            .frame(width: MacOSConnectionHistoryMetrics.rowIconSize, height: MacOSConnectionHistoryMetrics.rowIconSize)
            .background(iconBackgroundColor, in: boxShape)
            .padding(.top, 2)
            .accessibilityHidden(true)
    }

    /// 開始日時と状態アイコンを並べる最上段です。
    private var headerLine: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(session.startedAt, format: .dateTime.year().month().day().hour().minute())
                .designNumericFont(DesignTypographyTokens.caption.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
                .lineLimit(1)
            Spacer(minLength: DesignSpacingTokens.xs)
            if session.status == .interrupted {
                Circle()
                    .fill(DesignColorTokens.warningPeakOrange)
                    .frame(width: 7, height: 7)
                    .accessibilityLabel(Text("history.status.interrupted"))
            }
        }
    }

    /// 時間・距離・サンプル数を等幅数字で 1 行にまとめます。
    private var metricsLine: some View {
        let duration = measurementFormatter.durationText(measurementFormatter.sessionDuration(session))
        let distance = distanceLabelText
        let samples = session.rawLogSummary.recordCount.formatted()
        return Text(verbatim: "\(duration) ・ \(distance) ・ \(samples)")
            .designNumericFont(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .lineLimit(1)
    }

    /// 行の主見出し文字列です（終了理由または車両識別・短縮 ID を表示します）。
    private var primaryTitleText: String {
        if let reason = session.endReason {
            return String(localized: String.LocalizationValue(textFormatter.endReasonKey(reason)), locale: locale)
        }
        return textFormatter.vehicleName(session)
    }

    /// 距離が `nil` の場合に `0 km` にせず未記録表現を返します。
    private var distanceLabelText: String {
        guard let kilometers = session.recordedDistanceKilometers else {
            return String(localized: "history.distance.unrecorded", locale: locale)
        }
        return measurementFormatter.distanceText(kilometers)
    }

    /// アイコンの文字色です。
    private var iconForegroundColor: Color {
        if session.needsStopReview {
            return DesignColorTokens.warningPeakOrange
        }
        return isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary
    }

    /// アイコン枠の背景色です。
    private var iconBackgroundColor: Color {
        if session.needsStopReview {
            return DesignColorTokens.warningPeakOrange.opacity(0.14)
        }
        return isSelected ? DesignColorTokens.accentCyan.opacity(0.16) : DesignColorTokens.backgroundSecondary
    }
}
#endif
