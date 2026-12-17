#if os(iOS)
import SwiftUI

/// ガレージ一覧上部にエラー・識別中・同期状態・未登録接続中の途中登録導線を表示します。
struct IOSGarageStatusBanner: View {
    /// 現在の車両管理状態です。
    let state: VehicleManagementState
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 優先順位に従ったステータスバナーと、未登録接続中の途中登録案内を描画します。
    ///
    /// 責務: 一覧同期・削除・PID 設定のエラーや未登録接続中の途中登録導線を非破壊に提示します。
    @ViewBuilder
    var body: some View {
        let statusBanner = GaragePresentationContent.statusBanner(for: state)
        let unregisteredBanner = GaragePresentationContent.unregisteredConnectionBanner(for: state)
        if statusBanner != nil || unregisteredBanner != nil {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                if let statusBanner {
                    statusCard(for: statusBanner)
                }
                if let unregisteredBanner {
                    unregisteredConnectionCard(unregisteredBanner)
                }
            }
        }
    }

    /// 解決されたステータスバナー種別ごとのカードを描画します。
    ///
    /// 責務: エラー（赤）、識別中／接続準備（シアン）、読込・同期（補助色）を視覚階層に沿って表示します。
    /// - Parameter banner: 表示対象のステータス種別。
    /// - Returns: ステータスバナービュー。
    @ViewBuilder
    private func statusCard(for banner: GaragePresentationContent.StatusBanner) -> some View {
        switch banner {
        case let .error(key, diagnosticCode):
            errorBanner(key: key, diagnosticCode: diagnosticCode)
        case .identifying:
            accentProgressBanner(
                titleKey: "garage.connection.in_progress",
                subtitleKey: "garage.identification.loading_hint"
            )
        case let .readyToConnect(identifier):
            handoffBanner(identifier: identifier)
        case .loading:
            subtleBanner {
                HStack(spacing: DesignSpacingTokens.md) {
                    ProgressView()
                        .controlSize(.small)
                    Text("garage.status.loading")
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        case .synced:
            subtleBanner {
                Label("garage.synced", systemImage: "icloud.and.arrow.down")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// システムレッドのエラーバナーを構築します。
    ///
    /// 責務: 同期・削除・PID 設定エラーと診断コードを視認性高く表示します。
    /// - Parameters:
    ///   - key: エラー内容のローカライズキー。
    ///   - diagnosticCode: 診断コード（ある場合）。
    /// - Returns: エラーバナービュー。
    private func errorBanner(key: String, diagnosticCode: String?) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Label(LocalizedStringKey(key), systemImage: "exclamationmark.triangle.fill")
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.destructiveRed)
            if let diagnosticCode {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text("garage.identification.failure_stage")
                    Text(diagnosticCode)
                        .designNumericFont(DesignTypographyTokens.caption.monospaced())
                }
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.destructiveRed.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.35), lineWidth: 1)
        }
    }

    /// シアン強調の進行中バナーを構築します。
    ///
    /// 責務: 車両識別中の処理進行を明示します。
    /// - Parameters:
    ///   - titleKey: 主見出しのローカライズキー。
    ///   - subtitleKey: 補足文言のローカライズキー。
    /// - Returns: 進行中バナービュー。
    private func accentProgressBanner(
        titleKey: LocalizedStringKey,
        subtitleKey: LocalizedStringKey
    ) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return HStack(spacing: DesignSpacingTokens.md) {
            ProgressView()
                .tint(DesignColorTokens.accentCyan)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(titleKey)
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(subtitleKey)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .overlay {
            shape.strokeBorder(DesignColorTokens.accentCyan.opacity(0.45), lineWidth: 1)
        }
    }

    /// 接続開始ハンドオフバナーを構築します。
    ///
    /// 責務: 識別完了後の接続開始待ち状態と対象識別子を表示します。
    /// - Parameter identifier: 対象車両の識別子。
    /// - Returns: ハンドオフバナービュー。
    private func handoffBanner(identifier: String) -> some View {
        subtleBanner {
            HStack(spacing: DesignSpacingTokens.sm) {
                Label("garage.connection.handoff", systemImage: "antenna.radiowaves.left.and.right")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                Spacer(minLength: DesignSpacingTokens.sm)
                Text(identifier)
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 未登録車両として接続中に途中登録を提案するバナーを構築します。
    ///
    /// 責務: 接続中の未登録識別情報を引き継いだ登録画面への即時遷移導線を提供します。
    /// - Parameter banner: 未登録接続バナー情報。
    /// - Returns: 途中登録バナービュー。
    private func unregisteredConnectionCard(
        _ banner: GaragePresentationContent.UnregisteredConnectionBanner
    ) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.lg)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: "car.badge.gearshape.fill")
                    .foregroundStyle(DesignColorTokens.accentCyan)
                Text("garage.unregistered_connection.title")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                if let identifier = banner.identifier {
                    Text(identifier)
                        .designNumericFont(DesignTypographyTokens.caption.monospaced())
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            Text("garage.unregistered_connection.description")
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Button {
                send(.unregisteredConnectionRegistrationRequested)
            } label: {
                Label("garage.unregistered_connection.action", systemImage: "plus.circle.fill")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-garage-register-connected")
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .overlay {
            shape.strokeBorder(DesignColorTokens.accentCyan.opacity(0.40), lineWidth: 1)
        }
    }

    /// 情報層の補助ステータスコンテナを構築します。
    ///
    /// 責務: `DesignSurfaceStyle.contentCard` に統一された余白と幅設定を適用します。
    /// - Parameter content: バナー内部に表示するビュー。
    /// - Returns: 統一スタイルの補助バナー。
    private func subtleBanner<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }
}
#endif
