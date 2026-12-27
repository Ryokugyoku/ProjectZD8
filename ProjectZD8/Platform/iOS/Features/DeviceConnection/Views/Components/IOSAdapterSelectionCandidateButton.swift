#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhoneのアダプター選択リストで1件のBluetooth候補を行ボタンとして描画します。
struct IOSAdapterSelectionCandidateButton: View {
    /// 表示対象のBluetooth候補です。
    let adapter: DiscoveredAdapter

    /// 候補が選択されたことを通知するクロージャです。
    let select: () -> Void

    /// 名称・接続方式バッジ・システム識別子を持つ選択ボタンを提供します。
    ///
    /// 責務: 1件のBluetooth候補を44pt以上のタップ領域とVoiceOver情報付きの行として描画します。
    var body: some View {
        Button(action: select) {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(DesignTypographyTokens.body.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(width: Metrics.iconFrameSize, height: Metrics.iconFrameSize)
                    .background(
                        DesignColorTokens.accentCyan.opacity(Metrics.iconFillOpacity),
                        in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    HStack(spacing: DesignSpacingTokens.sm) {
                        Text(adapter.displayName)
                            .font(DesignTypographyTokens.cardTitle)
                            .foregroundStyle(DesignColorTokens.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        DesignStatusCapsuleBadge(
                            titleKey: HomeConnectionStatus.transportBadgeKey(for: adapter.connectionTransport),
                            foregroundColor: DesignColorTokens.textSecondary,
                            backgroundColor: DesignColorTokens.backgroundSecondary,
                            horizontalPadding: DesignSpacingTokens.sm
                        )
                    }

                    Text(adapter.systemIdentifier)
                        .font(DesignTypographyTokens.caption.monospaced())
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: DesignSpacingTokens.xs)

                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, DesignSpacingTokens.xs)
            .frame(maxWidth: .infinity, minHeight: Metrics.rowMinHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(adapter.displayName))
        .accessibilityValue(
            Text(LocalizedStringKey(HomeConnectionStatus.transportBadgeKey(for: adapter.connectionTransport)))
        )
        .accessibilityHint(Text("ios.settings.adapter.selector.inspect_hint"))
        .accessibilityIdentifier("ios-adapter-candidate-\(adapter.id)")
    }
}

/// `IOSAdapterSelectionCandidateButton` 固有のレイアウト基準寸法です。
private enum Metrics {
    /// 候補行の最小タップ高さ（pt）です。
    static let rowMinHeight: CGFloat = 44
    /// 候補行先頭のアイコン枠サイズ（pt）です。
    static let iconFrameSize: CGFloat = 40
    /// 候補アイコン背景の不透明度です。
    static let iconFillOpacity: Double = 0.12
}
#endif
