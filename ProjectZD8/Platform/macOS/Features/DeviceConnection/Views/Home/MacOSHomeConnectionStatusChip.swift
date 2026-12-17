#if os(macOS)
import SwiftUI

/// 統一接続ステータスを state 裏付け付きのカプセルチップとして描画します。
///
/// `isVerifiedConnected` が `true` の時のみグリーン点を表示し、それ以外の状態は色調に応じたシンボルで表示します。
struct MacOSHomeConnectionStatusChip: View {
    /// 表示する統一接続ステータスです。
    let status: HomeConnectionStatus
    /// アダプター名をステータス文言の前へ併記するかどうかです。
    var showsAdapterName: Bool = true

    /// 接続状態インジケータ、任意のアダプター名、ステータス文言を横に並べます。
    ///
    /// 責務: `HomeConnectionStatus` の状態と裏付けに応じたカプセルチップを描画します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            statusIndicator
            if showsAdapterName, let adapterName = status.adapterName {
                Text(verbatim: adapterName)
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
            }
            Text(LocalizedStringKey(status.statusKey))
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(
            DesignColorTokens.backgroundElevated,
            in: Capsule(style: DesignRadiusTokens.cornerStyle)
        )
        .overlay {
            Capsule(style: DesignRadiusTokens.cornerStyle)
                .strokeBorder(DesignColorTokens.separator, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }

    /// 応答受信の裏付け有無に応じてグリーン点または状態シンボルを返します。
    @ViewBuilder
    private var statusIndicator: some View {
        if status.isVerifiedConnected {
            Circle()
                .fill(DesignColorTokens.connectedGreen)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
        } else {
            Image(systemName: status.symbolName)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(status.tone.color)
                .accessibilityHidden(true)
        }
    }
}
#endif
