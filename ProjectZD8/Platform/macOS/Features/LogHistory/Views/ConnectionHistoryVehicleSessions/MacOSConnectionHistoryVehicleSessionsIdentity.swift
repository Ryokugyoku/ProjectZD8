#if os(macOS)
import SwiftUI

/// 車両別履歴ヘッダーの車両識別表示です。
struct MacOSConnectionHistoryVehicleSessionsIdentity: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する車両別履歴集計です。見つからない場合は未関連付け表示を使用します。
    let group: ConnectionHistoryVehicleGroup?

    /// 車両名称と表示識別子を整形します。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }

    /// シンボル、見出し、名称、表示識別子を描画します。
    ///
    /// 責務: 1 件の車両グループを車両別履歴ヘッダー用の識別表示へ配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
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
                Text("history.archive.title")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                Text(textFormatter.vehicleGroupName(group?.vehicle))
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                if let identifier = textFormatter.vehicleIdentifier(group?.vehicle) {
                    Text(identifier)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                }
            }
        }
    }
}
#endif
