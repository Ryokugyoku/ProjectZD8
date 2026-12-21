#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone のセッション詳細で、iPhone と CloudKit の Raw ログ保管状態を順に表示します。
struct IOSConnectionSessionDetailStorageJourney: View {
    /// 現在端末の Raw ログ保管状態です。
    let localState: ConnectionSessionLocalRawState
    /// CloudKit への転送状態です。
    let cloudState: ConnectionSessionCloudSyncState

    /// iPhone・iCloud の2行を描画します。
    ///
    /// 責務: 2つの保管先の状態をアイコンと意味色付き状態バッジを持つ行として配置します。
    @ViewBuilder
    var body: some View {
        journeyRow(
            titleKey: "history.raw.storage.iphone",
            statusKey: localStateKey,
            systemImage: "iphone.gen3",
            color: localStateColor
        )
        journeyRow(
            titleKey: "history.raw.storage.cloud",
            statusKey: cloudStateKey,
            systemImage: "icloud.fill",
            color: cloudStateColor
        )
    }

    /// 1段階の保管先と状態を描画します。
    ///
    /// 責務: 1件の保管先状態をアイコンと状態バッジを持つ行へ変換します。
    /// - Parameters:
    ///   - titleKey: 保管先のローカライズキー。
    ///   - statusKey: 現在状態のローカライズキー。
    ///   - systemImage: 保管先を示す SF Symbol。
    ///   - color: 現在状態のアクセント色。
    /// - Returns: 保管先と状態バッジを含む表示行。
    private func journeyRow(
        titleKey: LocalizedStringKey,
        statusKey: LocalizedStringKey,
        systemImage: String,
        color: Color
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.12), in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
            Text(titleKey)
                .font(DesignTypographyTokens.subheadline.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Text(statusKey)
                .font(DesignTypographyTokens.caption.weight(.bold))
                .foregroundStyle(color)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, DesignSpacingTokens.xs)
                .background(color.opacity(0.12), in: Capsule())
        }
    }

    /// 現在端末の Raw 保管状態に対応するローカライズキーです。
    private var localStateKey: LocalizedStringKey {
        switch localState {
        case .empty: "history.raw.local.empty"
        case .available: "history.raw.local.available"
        case .removed: "history.raw.local.removed"
        }
    }

    /// 現在端末の Raw 保管状態に対応する色です。
    private var localStateColor: Color {
        switch localState {
        case .empty: DesignColorTokens.textSecondary
        case .available: DesignColorTokens.accentCyan
        case .removed: DesignColorTokens.textSecondary
        }
    }

    /// CloudKit 転送状態に対応するローカライズキーです。
    private var cloudStateKey: LocalizedStringKey {
        switch cloudState {
        case .notUploaded: "history.raw.cloud.not_uploaded"
        case .pending: "history.raw.cloud.pending"
        case .uploaded: "history.raw.cloud.uploaded"
        case .failed: "history.raw.cloud.failed"
        }
    }

    /// CloudKit 転送状態に対応する色です。
    private var cloudStateColor: Color {
        switch cloudState {
        case .notUploaded: DesignColorTokens.textSecondary
        case .pending: DesignColorTokens.warningPeakOrange
        case .uploaded: DesignColorTokens.connectedGreen
        case .failed: DesignColorTokens.destructiveRed
        }
    }
}
#endif
