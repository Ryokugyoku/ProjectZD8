#if os(iOS)
import SwiftUI

/// iOSでアカウント削除の警告、削除事項、実行状態を表示します。
struct IOSAccountDeletionFlowView: View {
    /// 親画面から引き継いだ現在のロケールです。
    @Environment(\.locale) private var locale

    /// Applicationが提供するアカウント削除の現在段階です。
    let phase: AccountDeletionPhase

    /// Applicationが保持する直近の削除失敗です。
    let failure: AccountDeletionFailure?

    /// アカウント削除画面の型付き操作をApplicationへ通知します。
    let send: (AuthenticationAction) -> Void

    /// 警告と削除事項を順番に提示するiOS専用モーダル境界を描画します。
    ///
    /// 責務: Applicationの削除段階をiOSの2段階確認画面へ表示します。
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(phase != .idle)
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
                if !isPresented, phase != .deleting {
                    send(.accountDeletionCancelled)
                }
            }
        )
    }

    /// 削除対象事項と最終削除操作を表示します。
    private var reviewSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xl) {
                    Image(systemName: "person.crop.circle.badge.xmark")
                        .font(.system(size: 46, weight: .semibold))
                        .foregroundStyle(DesignColorTokens.destructiveRed)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                        Text("account.delete.review.title")
                            .font(.title2.bold())
                            .foregroundStyle(DesignColorTokens.textPrimary)
                            .accessibilityIdentifier("ios-account-delete-review")
                        Text("account.delete.review.message")
                            .font(DesignTypographyTokens.body)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }

                    VStack(spacing: DesignSpacingTokens.md) {
                        deletionItem(symbol: "car.fill", key: "account.delete.item.driving_data")
                        deletionItem(symbol: "car.2.fill", key: "account.delete.item.vehicles")
                        deletionItem(symbol: "icloud.slash", key: "account.delete.item.shared_settings")
                        deletionItem(symbol: "cable.connector.slash", key: "account.delete.item.adapter")
                        deletionItem(symbol: "key.slash", key: "account.delete.item.credential")
                    }

                    if let failure {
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

                    Button(role: .destructive) {
                        send(.accountDeletionConfirmed)
                    } label: {
                        HStack(spacing: DesignSpacingTokens.sm) {
                            if phase == .deleting {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(phase == .failed ? "account.delete.retry" : "account.delete.confirm")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignColorTokens.destructiveRed)
                    .disabled(phase == .deleting)
                    .accessibilityIdentifier("ios-account-delete-confirm")
                }
                .padding(DesignSpacingTokens.xl)
            }
            .background(DesignColorTokens.backgroundGrouped)
            .navigationTitle("account.delete.navigation_title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("account.delete.cancel", role: .cancel) {
                        send(.accountDeletionCancelled)
                    }
                    .disabled(phase == .deleting)
                    .accessibilityIdentifier("ios-account-delete-cancel")
                }
            }
            .interactiveDismissDisabled(phase == .deleting)
        }
        .presentationDetents([.large])
    }

    /// 1件の削除対象をアイコン付きの説明行として描画します。
    ///
    /// 責務: 1件の削除事項をiOS確認画面で読み取れる行へ変換します。
    /// - Parameters:
    ///   - symbol: 削除対象を補助するSF Symbol名。
    ///   - key: 削除対象を説明するローカライズキー。
    /// - Returns: 削除対象1件のiOS表示。
    private func deletionItem(
        symbol: String,
        key: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .frame(width: 36, height: 36)
                .background(
                    DesignColorTokens.destructiveRed.opacity(0.09),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.button)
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
