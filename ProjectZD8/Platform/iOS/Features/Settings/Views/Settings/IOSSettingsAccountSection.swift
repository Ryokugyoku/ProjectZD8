#if os(iOS)
import SwiftUI

/// iOS設定画面の「アカウント」セクション（Apple ID連携状態・アカウント削除導線）を描画します。
struct IOSSettingsAccountSection: View {
    /// アカウント削除開始が求められたことを通知するクロージャです。
    let requestAccountDeletion: () -> Void

    /// 「アカウント」セクションの連携状態と削除導線を提供します。
    ///
    /// 責務: Apple ID 連携済み表示と、取り消せないアカウント削除操作の入口を描画します。
    var body: some View {
        Section {
            appleIDStatusRow
            accountDeletionRow
        } header: {
            Text("settings.section.account")
        }
    }

    /// Apple ID 連携状態を示す行です。PII最小化方針によりメールアドレスや通常サインアウトは配置しません。
    private var appleIDStatusRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            IOSSettingsIconBadge(
                systemImage: "person.crop.circle.fill",
                backgroundColor: DesignColorTokens.textPrimary,
                foregroundColor: DesignColorTokens.backgroundElevated
            )

            VStack(alignment: .leading, spacing: 2) {
                Text("settings.account.apple_id.title")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("settings.account.apple_id.description")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            HStack(spacing: DesignSpacingTokens.xs) {
                Circle()
                    .fill(DesignColorTokens.connectedGreen)
                    .frame(width: IOSSettingsMetrics.statusDotSize, height: IOSSettingsMetrics.statusDotSize)
                    .accessibilityHidden(true)

                Text("settings.account.apple_id.linked")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.connectedGreen)
            }
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, DesignSpacingTokens.xs)
            .background(DesignColorTokens.connectedGreen.opacity(0.14), in: Capsule())
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// アカウント削除フローを開始する行です。
    private var accountDeletionRow: some View {
        Button(role: .destructive, action: requestAccountDeletion) {
            HStack(spacing: DesignSpacingTokens.md) {
                IOSSettingsIconBadge(
                    systemImage: "trash.fill",
                    backgroundColor: DesignColorTokens.destructiveRed.opacity(0.14),
                    foregroundColor: DesignColorTokens.destructiveRed
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("account.delete.start")
                        .font(DesignTypographyTokens.body.weight(.medium))
                        .foregroundStyle(DesignColorTokens.destructiveRed)
                    Text("account.delete.card.description")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, DesignSpacingTokens.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ios-account-delete-start")
    }
}
#endif
