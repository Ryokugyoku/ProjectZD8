#if os(macOS)
import SwiftUI

/// macOS設定画面の「アカウント」セクション（Apple ID連携状態・アカウント削除導線）を描画します。
struct MacOSSettingsAccountSection: View {
    /// アカウントアイコン枠の一辺（pt）です。
    private static let avatarSize: CGFloat = 36

    /// ステータス表示の小さなインジケータドットの直径（pt）です。
    private static let statusDotSize: CGFloat = 6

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
            Image(systemName: "person.crop.circle.fill")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(width: Self.avatarSize, height: Self.avatarSize)
                .background(DesignColorTokens.backgroundSecondary, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text("settings.account.apple_id.title")
                        .font(DesignTypographyTokens.body.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)

                    HStack(spacing: DesignSpacingTokens.xs) {
                        Circle()
                            .fill(DesignColorTokens.connectedGreen)
                            .frame(width: Self.statusDotSize, height: Self.statusDotSize)
                            .accessibilityHidden(true)

                        Text("settings.account.apple_id.linked")
                            .font(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.connectedGreen)
                    }
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, 2)
                    .background(DesignColorTokens.connectedGreen.opacity(0.14), in: Capsule())
                }

                Text("settings.account.apple_id.description")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            Spacer(minLength: 0)
        }
    }

    /// アカウント削除フローを開始する行です。
    private var accountDeletionRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("account.delete.card.title")
                    .font(DesignTypographyTokens.body.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("account.delete.card.description")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            Button("account.delete.start", role: .destructive, action: requestAccountDeletion)
                .buttonStyle(.bordered)
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityIdentifier("macos-account-delete-start")
        }
    }
}
#endif
