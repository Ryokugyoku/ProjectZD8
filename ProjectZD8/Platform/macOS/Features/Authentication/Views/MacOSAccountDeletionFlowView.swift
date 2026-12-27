#if os(macOS)
import SwiftUI

/// macOSでアカウント削除の警告、削除事項、実行状態を表示します。
struct MacOSAccountDeletionFlowView: View {
    /// 親画面から引き継いだ現在のロケールです。
    @Environment(\.locale) private var locale

    /// Applicationが提供するアカウント削除の現在段階です。
    let phase: AccountDeletionPhase

    /// Applicationが保持する直近の削除失敗です。
    let failure: AccountDeletionFailure?

    /// アカウント削除画面の型付き操作をApplicationへ通知します。
    let send: (AuthenticationAction) -> Void

    /// macOSウインドウ内で警告と削除事項を順番に提示します。
    ///
    /// 責務: Applicationの削除段階をmacOSの2段階確認画面へ表示します。
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(AccountDeletionNavigationPolicy.isFlowActive(for: phase))
            .alert(
                "account.delete.warning.title",
                isPresented: warningBinding
            ) {
                Button("account.delete.cancel", role: .cancel) {
                    send(.accountDeletionCancelled)
                }
                Button("account.delete.next") {
                    send(.accountDeletionWarningConfirmed)
                }
            } message: {
                Text("account.delete.warning.message")
            }
            .sheet(isPresented: reviewBinding) {
                reviewSheet
                    .environment(\.locale, locale)
            }
    }

    /// 最初の警告段階だけをAlert表示へ結び付けます。
    private var warningBinding: Binding<Bool> {
        Binding(
            get: { phase == .warning },
            set: { _ in }
        )
    }

    /// 削除事項、実行中、失敗の各段階を同じSheet表示へ結び付けます。
    private var reviewBinding: Binding<Bool> {
        Binding(
            get: { phase == .reviewing || phase == .deleting || phase == .failed },
            set: { isPresented in
                if !isPresented, AccountDeletionNavigationPolicy.allowsReviewSheetDismiss(for: phase) {
                    send(.accountDeletionCancelled)
                }
            }
        )
    }

    /// 削除対象事項と最終削除操作をMac向けパネルとして表示します。
    private var reviewSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            reviewHeader
                .layoutPriority(1)
            Divider()
            ScrollView {
                reviewItemsSection
            }
            if let failure {
                failureBanner(failure)
                    .padding(.horizontal, DesignSpacingTokens.xl)
                    .padding(.vertical, DesignSpacingTokens.md)
                    .layoutPriority(1)
            }
            Divider()
            reviewFooter
                .layoutPriority(1)
        }
        .background(DesignColorTokens.backgroundPrimary)
        .frame(minWidth: 520, idealWidth: 600, minHeight: 420, idealHeight: 600)
        .interactiveDismissDisabled(!AccountDeletionNavigationPolicy.allowsReviewSheetDismiss(for: phase))
    }

    /// 確認シート上部の警告アイコンと見出し領域です。
    private var reviewHeader: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "person.crop.circle.badge.xmark")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .frame(width: 48, height: 48)
                .background(
                    DesignColorTokens.destructiveRed.opacity(0.09),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("account.delete.review.title")
                    .font(.title2.bold())
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .accessibilityIdentifier("macos-account-delete-review")
                Text("account.delete.review.message")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.xl)
    }

    /// 削除対象項目の一覧領域です。
    private var reviewItemsSection: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            deletionItem(symbol: "car.fill", key: "account.delete.item.driving_data")
            deletionItem(symbol: "car.2.fill", key: "account.delete.item.vehicles")
            deletionItem(symbol: "icloud.slash", key: "account.delete.item.shared_settings")
            deletionItem(symbol: "cable.connector.slash", key: "account.delete.item.adapter")
            deletionItem(symbol: "key.slash", key: "account.delete.item.credential")
        }
        .padding(DesignSpacingTokens.xl)
    }

    /// 削除失敗時にフッター直上へ固定表示するエラーバナーです。
    ///
    /// 責務: 小さいウインドウ高さでも失敗理由が見切れないよう、スクロール領域の外側へエラーメッセージを描画します。
    /// - Parameter failure: 表示対象の削除失敗情報。
    /// - Returns: エラーアイコンとローカライズ済み文言を備えた警告バナー。
    private func failureBanner(_ failure: AccountDeletionFailure) -> some View {
        Label(
            LocalizedStringKey(AccountDeletionFailureMessage.key(for: failure)),
            systemImage: "exclamationmark.triangle.fill"
        )
        .font(DesignTypographyTokens.footnote.weight(.semibold))
        .foregroundStyle(DesignColorTokens.destructiveRed)
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.destructiveRed.opacity(0.09),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
        )
    }

    /// キャンセルと最終削除ボタンを配置する下部フッターです。
    private var reviewFooter: some View {
        let allowsDismiss = AccountDeletionNavigationPolicy.allowsReviewSheetDismiss(for: phase)
        return HStack(spacing: DesignSpacingTokens.md) {
            Button("account.delete.cancel") {
                send(.accountDeletionCancelled)
            }
            .keyboardShortcut(.cancelAction)
            .disabled(!allowsDismiss)
            Spacer()
            Button(role: .destructive) {
                send(.accountDeletionConfirmed)
            } label: {
                HStack(spacing: DesignSpacingTokens.sm) {
                    if phase == .deleting {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(phase == .failed ? "account.delete.retry" : "account.delete.confirm")
                }
                .frame(minWidth: 150)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.destructiveRed)
            .disabled(!allowsDismiss)
            .accessibilityIdentifier("macos-account-delete-confirm")
        }
        .padding(DesignSpacingTokens.lg)
    }

    /// 1件の削除対象をアイコン付きの説明行として描画します。
    ///
    /// 責務: 1件の削除事項をmacOS確認画面で読み取れる行へ変換します。
    /// - Parameters:
    ///   - symbol: 削除対象を補助するSF Symbol名。
    ///   - key: 削除対象を説明するローカライズキー。
    /// - Returns: 削除対象1件のmacOS表示。
    private func deletionItem(
        symbol: String,
        key: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .frame(width: 34, height: 34)
                .background(
                    DesignColorTokens.destructiveRed.opacity(0.09),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                )
                .accessibilityHidden(true)
            Text(key)
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }
}
#endif
