import Observation
import ZD8Domain

/// 認証状態の変化と前面復帰を監視し、各機能へのアカウントスコープ配布・解除・再同期・ローカル設定リセットを一括制御します。
///
/// 画面(`.onAppear`)の生成や表示を待たずに App 起動時から `withObservationTracking` で認証状態を監視するため、
/// バックグラウンド起動・状態復元・アカウント削除・遠隔失効のどの経路でも停止からスコープ解除まで漏れなく反映します。
@MainActor
final class AccountScopeDriver {
    /// プラットフォーム非依存でアカウントスコープ操作を受け取るターゲット束です。
    @MainActor
    struct Targets {
        /// 認証終了理由に応じて進行中のテレメトリ取得を停止させる処理です。
        let endLiveTelemetry: @MainActor (ConnectionSessionEndReason) -> Void

        /// サインイン済みアカウントの識別子を各機能へ配布する処理です。
        let activateAccount: @MainActor (String) -> Void

        /// 全機能のアカウントスコープを解除して同期・保存・自動アップロードを止める処理です。
        let detachAccount: @MainActor () -> Void

        /// サインアウト確定時に端末ローカル設定および設定プレゼンテーション状態を初期化する処理です。
        let resetLocalStateOnSignOut: @MainActor () -> Void

        /// 前面復帰時にアクティブなアカウントのデータを再同期する処理です。
        let refreshActiveAccount: @MainActor () -> Void
    }

    /// 認証状態を保持するモデルです。
    private let authentication: AuthenticationSessionModel

    /// スコープ操作を反映するターゲット束です。
    private let targets: Targets

    /// 認証段階の変化から取得終了理由を決めるポリシーです。
    private let acquisitionEndPolicy = AuthenticationAcquisitionEndPolicy()

    /// 監視を既に開始済みであれば `true` です。重複起動を防ぎます。
    private var isLaunched = false

    /// 直近に反映済みの認証段階です。初期反映前は `nil` です。
    private var lastPhase: AuthenticationPhase?

    /// 現在アクティブ化されているAppleユーザー識別子です。未アクティブ時は `nil` です。
    private var activeUserIdentifier: String?

    /// 認証モデルとターゲット束を注入してドライバーを生成します。
    ///
    /// 責務: 認証状態の監視元とスコープ反映先を固定します。観測開始は `launch()` で行います。
    /// - Parameters:
    ///   - authentication: 認証段階とセッションを保持するモデル。
    ///   - targets: 各機能とローカル状態への反映処理束。
    init(
        authentication: AuthenticationSessionModel,
        targets: Targets
    ) {
        self.authentication = authentication
        self.targets = targets
    }

    /// 起動時の保存済みセッション確認を要求し、現在状態の即時反映と継続監視を開始します。
    ///
    /// 責務: 2回目以降の呼出しを無視し、View 表示に依存せず起動直後からアカウントスコープ同期を有効化します。
    func launch() {
        guard !isLaunched else { return }
        isLaunched = true
        authentication.send(.appeared)
        applyAuthenticationState()
        observeAuthenticationState()
    }

    /// アプリが前面へ復帰したこと(`scenePhase == .active`)を受け、サインイン済みなら各機能データを再同期します。
    ///
    /// 責務: 認証済み状態に限りアカウント設定・自動送信設定・履歴・整備・車両を前面復帰時に再読込させます。
    func appDidBecomeActive() {
        guard authentication.state.phase == .signedIn else { return }
        targets.refreshActiveAccount()
    }

    /// 認証段階とセッションの変化を1回観測し、変化後にメインアクターで反映と再登録を行います。
    ///
    /// 責務: `AuthenticationSessionModel` の `phase` と `session` を `withObservationTracking` で継続監視します。
    private func observeAuthenticationState() {
        withObservationTracking {
            _ = authentication.state.phase
            _ = authentication.state.session
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                observeAuthenticationState()
                applyAuthenticationState()
            }
        }
    }

    /// 現在の認証段階とユーザー識別子を読み取り、停止→スコープ切替→ローカルリセットの順で反映します。
    ///
    /// 責務: 進行中取得の終了を必ずスコープ解除より先に実行し、状態遷移後の `lastPhase` を更新します。
    private func applyAuthenticationState() {
        let phase = authentication.state.phase
        let userIdentifier = authentication.state.session?.userIdentifier
        let previousPhase = lastPhase
        endLiveTelemetryIfNeeded(for: phase, previousPhase: previousPhase)
        applyPhaseTransition(to: phase, previousPhase: previousPhase, userIdentifier: userIdentifier)
        lastPhase = phase
    }

    /// 認証段階の変化が取得停止を要求する場合、スコープ解除に先立ちテレメトリ取得を終了させます。
    ///
    /// 責務: `AuthenticationAcquisitionEndPolicy` に従い、段階変化時のみ「停止 → 消去」の停止側を実行します。
    /// - Parameters:
    ///   - phase: 現在の認証段階。
    ///   - previousPhase: 直前に反映した認証段階。
    private func endLiveTelemetryIfNeeded(
        for phase: AuthenticationPhase,
        previousPhase: AuthenticationPhase?
    ) {
        guard let previousPhase, phase != previousPhase else { return }
        guard let reason = acquisitionEndPolicy.endReason(forChangeTo: phase) else { return }
        targets.endLiveTelemetry(reason)
    }

    /// 新しい認証段階に応じてアカウントの有効化・解除・ローカル初期化を振り分けます。
    ///
    /// 責務: `.signedIn` での重複抑止付き有効化、`.deletingAccount` / `.revokingSession` での即時解除、
    /// `.signedOut` 遷移時の確実なローカルリセットを実行します。
    /// - Parameters:
    ///   - phase: 現在の認証段階。
    ///   - previousPhase: 直前に反映した認証段階。
    ///   - userIdentifier: 現在のセッション識別子。
    private func applyPhaseTransition(
        to phase: AuthenticationPhase,
        previousPhase: AuthenticationPhase?,
        userIdentifier: String?
    ) {
        switch phase {
        case .signedIn:
            activateIfNeeded(userIdentifier: userIdentifier)
        case .deletingAccount, .revokingSession:
            detachIfActive()
        case .signedOut:
            detachIfActive()
            resetLocalStateIfTransitionedToSignedOut(from: previousPhase)
        case .checkingSession, .signingIn:
            break
        }
    }

    /// 有効な識別子が現在アクティブな識別子と異なる場合のみアカウントスコープを配布します。
    ///
    /// 責務: 同一識別子の連続通知による重複リセットを防ぎつつ、削除失敗復帰時や識別子変更時は確実に再有効化します。
    /// - Parameter userIdentifier: セッションから取得したユーザー識別子。
    private func activateIfNeeded(userIdentifier: String?) {
        guard let userIdentifier, !userIdentifier.isEmpty else { return }
        guard userIdentifier != activeUserIdentifier else { return }
        activeUserIdentifier = userIdentifier
        targets.activateAccount(userIdentifier)
    }

    /// アクティブなアカウントが存在する場合だけ全機能のアカウントスコープを解除します。
    ///
    /// 責務: 不要な多重解除を避けながらアクティブなスコープを即時に切り離します。
    private func detachIfActive() {
        guard activeUserIdentifier != nil else { return }
        activeUserIdentifier = nil
        targets.detachAccount()
    }

    /// サインアウト以外の段階から `.signedOut` へ遷移した時のみ端末ローカル設定を初期化します。
    ///
    /// 責務: `.revokingSession -> .signedOut` など `activeUserIdentifier` が既に `nil` の経路でも確実にリセットします。
    /// - Parameter previousPhase: 遷移前の認証段階。
    private func resetLocalStateIfTransitionedToSignedOut(from previousPhase: AuthenticationPhase?) {
        guard let previousPhase, previousPhase != .signedOut else { return }
        targets.resetLocalStateOnSignOut()
    }
}
