#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone のセッション詳細で、車両・日時・状態・識別情報を示す主ヘッダーです。
struct IOSConnectionSessionDetailHero: View {
    /// 表示対象の接続セッションです。車両名・開始日時・車種コード・ID を読みます。
    let session: ConnectionSession
    /// 取得元端末の表示文字列です。
    let acquisitionDeviceText: String
    /// セッション状態のローカライズキーです。
    let statusKey: String

    /// 見出し、車両名、日時、取得元端末、車種バッジ、セッション ID を描画します。
    ///
    /// 責務: 1件のセッションの識別情報を `.insetGrouped` 内の見出し行として描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                identity
                Spacer(minLength: 0)
                badges
            }
            Text("history.raw.subtitle")
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(session.id.rawValue.uuidString.uppercased())
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .textSelection(.enabled)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 状態バッジ、車両名、開始日時、取得元端末の列です。
    private var identity: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("history.raw.badge")
                    .font(DesignTypographyTokens.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                Text(LocalizedStringKey(statusKey))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, 2)
                    .background(statusColor.opacity(0.12), in: Capsule())
            }
            vehicleTitleText
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text(session.startedAt, format: .dateTime.year().month().day().hour().minute())
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            Label(acquisitionDeviceText, systemImage: "laptopcomputer.and.iphone")
                .font(DesignTypographyTokens.caption.weight(.medium))
                .foregroundStyle(DesignColorTokens.textSecondary)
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

    /// 車種バッジと Raw ログアイコンの列です。
    private var badges: some View {
        VStack(spacing: DesignSpacingTokens.sm) {
            if let modelCode = session.distanceSourceModelCode {
                VehicleModelBadge(modelCode: modelCode)
            }
            Image(systemName: "waveform.path.ecg.rectangle.fill")
                .font(.title.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: 52, height: 52)
                .background(
                    DesignColorTokens.accentCyan.opacity(0.12),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                )
        }
    }

    /// セッション状態に対応する意味色です。
    private var statusColor: Color {
        switch session.status {
        case .connected: DesignColorTokens.connectedGreen
        case .completed: DesignColorTokens.accentCyan
        case .interrupted: DesignColorTokens.warningPeakOrange
        }
    }
}
#endif
