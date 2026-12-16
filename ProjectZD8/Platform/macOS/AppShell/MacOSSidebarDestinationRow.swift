#if os(macOS)
import SwiftUI

/// macOSサイドバーの1件の遷移先行を描画します。
struct MacOSSidebarDestinationRow: View {
    /// この行が表すプレゼンテーション専用の遷移先です。
    let destination: MacOSSidebarDestination

    /// この行が現在選択中かどうかです。
    let isSelected: Bool

    /// ポインターがこの行の上に重なっているかどうかです。
    let isHovered: Bool

    /// 正常終了しなかった接続履歴の件数です。
    let interruptedHistoryCount: Int

    /// 行の選択時にAppShellの選択状態を更新するクロージャです。
    let onSelect: () -> Void

    /// 遷移先のアイコン、タイトル、補助表示を含む標準サイドバー行を提供します。
    ///
    /// 責務: 1件の遷移先を描画し、UIテスト互換の識別子と選択操作を維持します。
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: DesignSpacingTokens.md) {
                iconBadge
                titleColumn
                Spacer(minLength: DesignSpacingTokens.xs)
                trailingAccessory
            }
            .padding(.vertical, DesignSpacingTokens.xs)
            .padding(.horizontal, DesignSpacingTokens.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(destination.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("macos-sidebar-\(destination.rawValue)")
    }

    /// 遷移先を表すシンボルバッジです。
    private var iconBadge: some View {
        ZStack {
            DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                .fill(iconBackgroundColor)

            Image(systemName: destination.systemImage)
                .font(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(iconForegroundColor)
        }
        .frame(width: 32, height: 32)
    }

    /// 遷移先のタイトルと補足説明を縦に並べた列です。
    private var titleColumn: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(destination.title)
                .font(DesignTypographyTokens.body.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)

            Text(destination.subtitle)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
        }
    }

    /// 行右端に警告バッジまたはショートカット表記を表示します。
    @ViewBuilder
    private var trailingAccessory: some View {
        if destination == .history, interruptedHistoryCount > 0 {
            historyWarningBadge
        } else {
            Text(destination.shortcutLabel)
                .font(DesignTypographyTokens.caption.weight(.medium))
                .foregroundStyle(DesignColorTokens.textTertiary)
                .opacity(isHovered || isSelected ? 1 : 0)
        }
    }

    /// 正常終了しなかった履歴件数をサイドバー上の注意表示として描画します。
    private var historyWarningBadge: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            WarningTriangleIcon(size: 10, color: DesignColorTokens.warningPeakOrange)
            Text("\(interruptedHistoryCount)")
        }
        .font(DesignTypographyTokens.caption.weight(.bold))
        .foregroundStyle(DesignColorTokens.warningPeakOrange)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(
            DesignColorTokens.warningPeakOrange.opacity(0.12),
            in: Capsule(style: DesignRadiusTokens.cornerStyle)
        )
        .accessibilityLabel(Text("history.warning.interrupted"))
        .accessibilityValue(Text(interruptedHistoryCount, format: .number))
    }

    /// 選択状態とホバー状態に応じたアイコン背景色です。
    private var iconBackgroundColor: Color {
        if isSelected {
            return DesignColorTokens.accentCyan
        }
        return DesignColorTokens.textPrimary.opacity(isHovered ? 0.10 : 0.06)
    }

    /// 選択状態に応じたアイコン前景色です。
    private var iconForegroundColor: Color {
        isSelected ? Color.white : DesignColorTokens.textPrimary.opacity(0.85)
    }
}
#endif
