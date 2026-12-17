#if os(macOS)
import SwiftUI

/// 車両別履歴の文脈と戻る操作を一体化した固定ヘッダーです。
struct MacOSConnectionHistoryVehicleSessionsHeader: View {
    /// 表示する車両別履歴集計です。見つからない場合は未関連付け表示を使用します。
    let group: ConnectionHistoryVehicleGroup?
    /// 車両別アーカイブへ戻る操作です。
    let back: () -> Void

    /// 幅に応じて横一列または 2 段の配置を選びます。
    ///
    /// 責務: 戻る操作、車両識別、履歴集計をヘッダーカードへ配置します。
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignSpacingTokens.lg) {
                backButton
                MacOSConnectionHistoryVehicleSessionsIdentity(group: group)
                Spacer(minLength: DesignSpacingTokens.md)
                MacOSConnectionHistoryVehicleSessionsSummary(group: group)
            }

            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                HStack(spacing: DesignSpacingTokens.md) {
                    backButton
                    MacOSConnectionHistoryVehicleSessionsIdentity(group: group)
                    Spacer(minLength: 0)
                }
                Rectangle()
                    .fill(DesignColorTokens.separatorSubtle)
                    .frame(height: 1)
                MacOSConnectionHistoryVehicleSessionsSummary(group: group)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .frame(maxWidth: MacOSConnectionHistoryMetrics.detailMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    /// ヘッダー内でアーカイブへ戻る操作です。
    private var backButton: some View {
        RoundedBackButton(
            accessibilityLabelKey: "history.navigation.back",
            identifier: "macos-history-vehicle-back",
            scale: 1.0,
            action: back
        )
    }
}
#endif
