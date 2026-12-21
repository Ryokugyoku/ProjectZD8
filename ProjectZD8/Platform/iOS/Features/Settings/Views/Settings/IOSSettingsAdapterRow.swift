#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOS設定画面で1件のアダプタースロットの役割と選択状態を行として描画します。
struct IOSSettingsAdapterRow: View {
    /// 行が表すアダプタースロットです。
    let slot: AdapterConnectionRole

    /// スロットの説明（選択済みの名前、または未選択の文言キー）です。
    let description: AdapterSlotSettingsDescription

    /// スロットの接続方式バッジおよび常駐リンク状態・停止理由です。
    var status: AdapterSlotSettingsStatus = .empty

    /// 行が押されたことを通知するクロージャです。
    let select: () -> Void

    /// 実接続を装わず選択導線を提供するアダプター行を提供します。
    ///
    /// 責務: 1件のアダプタースロットを役割と選択導線を持つ `.insetGrouped` 行として描画します。
    var body: some View {
        Button(action: select) {
            HStack(spacing: DesignSpacingTokens.md) {
                IOSSettingsIconBadge(
                    systemImage: slot.systemImage,
                    backgroundColor: isPrimary ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary
                )

                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    titleLine
                    descriptionText
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let statusKey = status.statusKey {
                        statusLine(key: statusKey)
                    }
                }

                Spacer(minLength: DesignSpacingTokens.xs)

                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DesignSpacingTokens.lg)
            .padding(.vertical, DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, minHeight: IOSSettingsMetrics.rowMinHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("settings.adapter.select"))
        .accessibilityIdentifier("ios-settings-adapter-\(slot.rawValue)")
    }

    /// プライマリーかどうかです。強調色の切り替えに使います。
    private var isPrimary: Bool { slot == .primary }

    /// スロット名と役割・接続方式バッジの行です。
    private var titleLine: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(slot.title)
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)

            Text(slot.badge)
                .font(.system(size: IOSSettingsMetrics.adapterBadgeFontSize, weight: .bold))
                .foregroundStyle(isPrimary ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, 2)
                .background(
                    isPrimary ? DesignColorTokens.accentCyan.opacity(0.14) : DesignColorTokens.backgroundSecondary,
                    in: Capsule()
                )

            if let transportBadgeKey = status.transportBadgeKey {
                Text(LocalizedStringKey(transportBadgeKey))
                    .font(.system(size: IOSSettingsMetrics.adapterBadgeFontSize, weight: .semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, 2)
                    .background(DesignColorTokens.backgroundSecondary, in: Capsule())
            }
        }
    }

    /// プライマリー行の常駐リンク状態・停止理由・Classic 手動専用注記です。
    ///
    /// 責務: 状態キーと記号を意味的色調で描画します。
    private func statusLine(key: String) -> some View {
        Label {
            Text(LocalizedStringKey(key))
        } icon: {
            Image(systemName: status.statusSymbol ?? "info.circle")
        }
        .font(DesignTypographyTokens.caption)
        .foregroundStyle(status.statusTone.color)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// スロットの説明の文言です。アダプター名はそのまま、未選択は文言キーとして描画します。
    private var descriptionText: Text {
        switch description {
        case let .adapterName(name): Text(verbatim: name)
        case let .localizationKey(key): Text(LocalizedStringKey(key))
        }
    }
}
#endif
