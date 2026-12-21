#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS のセッション詳細で、車両情報と実測基本指標（日時・経過時間・距離・サンプル数）を示す主カードです。
struct MacOSConnectionSessionDetailHero: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示対象の接続セッションです。
    let session: ConnectionSession
    /// 取得元端末の表示文字列です。
    let acquisitionDeviceText: String
    /// セッションの現在状態のローカライズキーです。
    let statusKey: String

    /// 時間と距離の整形器です。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 車両識別、状態バッジ、4 項目基本指標をカード内に描画します。
    ///
    /// 責務: セッションの基本情報と距離 `nil` を `0 km` に潰さない未記録表現をカードへまとめます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            topRow
            Rectangle()
                .fill(DesignColorTokens.separatorSubtle)
                .frame(height: 1)
            basicMetricsGrid
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 車両名、取得端末、状態バッジ、セッション ID の上段行です。
    private var topRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            Image(systemName: "car.side.fill")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(
                    width: MacOSConnectionHistoryMetrics.heroIconSize,
                    height: MacOSConnectionHistoryMetrics.heroIconSize
                )
                .background(
                    DesignColorTokens.accentCyan.opacity(0.14),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("history.detail.vehicle")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                vehicleTitleText
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Label(acquisitionDeviceText, systemImage: "laptopcomputer.and.iphone")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            Spacer(minLength: DesignSpacingTokens.md)

            statusColumn
        }
    }

    /// 車種バッジ、ステータスバッジ、セッション ID の右列です。
    private var statusColumn: some View {
        VStack(alignment: .trailing, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                if let modelCode = session.distanceSourceModelCode {
                    VehicleModelBadge(modelCode: modelCode)
                }
                HStack(spacing: DesignSpacingTokens.xs) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(LocalizedStringKey(statusKey))
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, DesignSpacingTokens.xs)
                .background(
                    DesignColorTokens.backgroundSecondary,
                    in: Capsule(style: DesignRadiusTokens.cornerStyle)
                )
            }
            Text(session.id.rawValue.uuidString.uppercased())
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .textSelection(.enabled)
        }
    }

    /// 日時・経過時間・走行距離・記録サンプルの 4 項目グリッドです。
    private var basicMetricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 140), spacing: DesignSpacingTokens.md)],
            alignment: .leading,
            spacing: DesignSpacingTokens.md
        ) {
            metricItem(titleKey: "history.detail.datetime") {
                Text(session.startedAt, format: .dateTime.year().month().day().hour().minute())
            }
            metricItem(titleKey: "history.detail.elapsed") {
                Text(verbatim: measurementFormatter.durationText(measurementFormatter.sessionDuration(session)))
            }
            metricItem(titleKey: "history.detail.distance.obd", noteKey: "history.detail.distance.obd.source") {
                distanceValueText
                    .foregroundStyle(
                        session.recordedDistanceKilometers == nil
                            ? DesignColorTokens.textSecondary
                            : DesignColorTokens.textPrimary
                    )
            }
            metricItem(titleKey: "history.raw.records") {
                Text(verbatim: measurementFormatter.recordCountText(session.rawLogSummary.recordCount))
            }
        }
    }

    /// 車両名、または紐付け保留中の表示ラベルです。
    @ViewBuilder
    private var vehicleTitleText: some View {
        if let vehicleName = session.vehicle?.name {
            Text(verbatim: vehicleName)
        } else {
            Text("history.vehicle.pending")
        }
    }

    /// 走行距離が `nil` の場合に `0 km` にせず未記録文言を表示します。
    @ViewBuilder
    private var distanceValueText: some View {
        if let kilometers = session.recordedDistanceKilometers {
            Text(verbatim: measurementFormatter.distanceText(kilometers))
        } else {
            Text(verbatim: measurementFormatter.unrecordedDistanceText())
        }
    }

    /// ステータスに応じた表示色です。
    private var statusColor: Color {
        switch session.status {
        case .connected: DesignColorTokens.connectedGreen
        case .completed: DesignColorTokens.accentCyan
        case .interrupted: DesignColorTokens.warningPeakOrange
        }
    }

    /// 基本指標 1 項目を描画します。
    ///
    /// 責務: 見出しキーと値ビュー、任意の算出元補足を等幅数値フォント付きの縦並びレイアウトで描画します。
    private func metricItem<Value: View>(
        titleKey: LocalizedStringKey,
        noteKey: LocalizedStringKey? = nil,
        @ViewBuilder value: () -> Value
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titleKey)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            value()
                .designNumericFont(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let noteKey {
                Text(noteKey)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
