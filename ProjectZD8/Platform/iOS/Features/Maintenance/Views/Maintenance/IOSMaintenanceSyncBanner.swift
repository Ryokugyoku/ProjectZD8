#if os(iOS)
import SwiftUI

/// 同期中・完了・失敗の状態を一覧の上部へ `DesignSurfaceStyle.contentCard` で表示します。
struct IOSMaintenanceSyncBanner: View {
    /// 表示する整備状態です。
    let state: MaintenanceState
    /// 再同期操作のコールバックです。
    let onRetry: () -> Void

    /// 同期失敗または同期中のときだけバナーを描画します。
    ///
    /// 責務: 状態の裏付けがあるときだけ同期状態とエラー再試行導線を表示します。
    @ViewBuilder
    var body: some View {
        switch MaintenancePresentationContent.statusBanner(for: state) {
        case let .error(key):
            errorBanner(key: key)
        case .syncing:
            syncingBanner
        case .synced, nil:
            EmptyView()
        }
    }

    /// 同期中バナーです。
    private var syncingBanner: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            ProgressView()
                .controlSize(.small)
            Text("maintenance.syncing")
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }

    /// 失敗バナーです。
    private func errorBanner(key: String) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.icloud.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("maintenance.sync.retry", action: onRetry)
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
        }
        .padding(DesignSpacingTokens.md)
        .background(DesignColorTokens.destructiveRed.opacity(0.08), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.35), lineWidth: 1)
        }
    }
}
#endif
