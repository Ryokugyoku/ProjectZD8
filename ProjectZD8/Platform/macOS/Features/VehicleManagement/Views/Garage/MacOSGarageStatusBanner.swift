#if os(macOS)
import SwiftUI

/// macOS ガレージ詳細ペイン上部にエラー・識別中・同期状態・未登録接続中の途中登録導線を表示します。
struct MacOSGarageStatusBanner: View {
    /// 現在の車両管理状態です。
    let state: VehicleManagementState
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// ステータスバナーおよび未登録接続中の途中登録案内カードを描画します。
    ///
    /// 責務: エラー（OBD 識別失敗時は再試行・取消操作付き）と途中登録導線を視認性高く提示します。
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

    /// ステータス種別ごとのバナーカードを構築します。
    ///
    /// 責務: エラー・識別中・接続準備・同期中をそれぞれの役割に応じた色と余白で表現します。
    /// - Parameter banner: 表示対象のステータス種別。
    /// - Returns: ステータスバナービュー。
    @ViewBuilder
    private func statusCard(for banner: GaragePresentationContent.StatusBanner) -> some View {
        switch banner {
        case let .error(key, diagnosticCode):
            errorBanner(key: key, diagnosticCode: diagnosticCode)
        case .identifying:
            identifyingBanner
        case let .readyToConnect(identifier):
            handoffBanner(identifier: identifier)
        case .loading:
            subtleBanner {
                HStack(spacing: DesignSpacingTokens.sm) {
                    ProgressView()
                        .controlSize(.small)
                    Text("garage.status.loading")
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        case .synced:
            EmptyView()
        }
    }

    /// システムレッドのエラーバナーを構築します。OBD 識別失敗時は再試行・取消操作も提供します。
    ///
    /// 責務: エラー内容・診断段階コードと必要な回復操作ボタンを 1 カードにまとめます。
    /// - Parameters:
    ///   - key: エラーメッセージのローカライズキー。
    ///   - diagnosticCode: 診断コード（ある場合）。
    /// - Returns: エラーバナービュー。
    private func errorBanner(key: String, diagnosticCode: String?) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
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
            if state.phase == .failed {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Button("garage.retry") {
                        send(.identificationRetryRequested)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignColorTokens.accentCyan)
                    Button("garage.cancel", role: .cancel) {
                        send(.registrationCancelled)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.destructiveRed.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.35), lineWidth: 1)
        }
    }

    /// シアン強調の車両識別中バナーです。
    private var identifyingBanner: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return HStack(spacing: DesignSpacingTokens.md) {
            ProgressView()
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
            VStack(alignment: .leading, spacing: 2) {
                Text("garage.connection.in_progress")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("garage.identification.loading_hint")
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
    /// 責務: 接続対象として確定した車両識別子と遷移中状態を表示します。
    /// - Parameter identifier: 接続対象車両の識別子。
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
    /// 責務: 接続中の未登録識別情報を引き継いだ登録画面への即時遷移ボタンを提供します。
    /// - Parameter banner: 未登録接続バナー情報。
    /// - Returns: 途中登録バナービュー。
    private func unregisteredConnectionCard(
        _ banner: GaragePresentationContent.UnregisteredConnectionBanner
    ) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.lg)
        return HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Image(systemName: "car.badge.gearshape.fill")
                        .foregroundStyle(DesignColorTokens.accentCyan)
                    Text("garage.unregistered_connection.title")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    if let identifier = banner.identifier {
                        Text(identifier)
                            .designNumericFont(DesignTypographyTokens.caption.monospaced())
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
                Text("garage.unregistered_connection.description")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: DesignSpacingTokens.md)
            Button {
                send(.unregisteredConnectionRegistrationRequested)
            } label: {
                Label("garage.unregistered_connection.action", systemImage: "plus.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-garage-register-connected")
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .overlay {
            shape.strokeBorder(DesignColorTokens.accentCyan.opacity(0.40), lineWidth: 1)
        }
    }

    /// 情報層の補助ステータスコンテナを構築します。
    ///
    /// 責務: `DesignSurfaceStyle.contentCard` に統一余白を適用して補助情報を包みます。
    /// - Parameter content: バナー内部に表示するビュー。
    /// - Returns: 補助バナービュー。
    private func subtleBanner<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }
}
#endif
