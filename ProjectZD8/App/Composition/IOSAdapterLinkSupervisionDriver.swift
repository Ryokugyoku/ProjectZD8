#if os(iOS)
import Observation

/// アプリ側の事実(起動・認証状態・既定アダプター設定・前面復帰・背面移行)を常駐リンク監視の入力へ伝えます。
///
/// 稼働条件の判断は `AdapterLinkSupervisionUseCase` に任せ、この型は事実を対応する入力へ写すだけです。
/// 認証状態は画面の表示を待たずに観測するため、バックグラウンド起動・状態復元でも伝わります。
@MainActor
@Observable
final class IOSAdapterLinkSupervisionDriver {
    /// 常駐リンク監視の現在状態です。画面側の表示状態源として観測できます。
    private(set) var currentState: AdapterLinkSupervisionState

    /// 常駐BLEリンク自体の現在状態です。ホーム・設定の表示と接続状態同期の観測源として公開します。
    private(set) var currentLinkState: AdapterLinkState

    /// 常駐リンク監視です。
    private let supervision: AdapterLinkSupervisionUseCase

    /// 認証状態の持ち主です。
    private let authentication: AuthenticationSessionModel

    /// 認証状態から監視へ伝える指示を決める純粋型です。同じ段階・同じ識別子の再通知を省きます。
    private var authenticationRelay = AdapterLinkSupervisionAuthenticationRelay()

    /// 常駐リンク監視と認証状態の持ち主を固定して生成します。
    ///
    /// 責務: 監視の送り先と観測元を結び付け、監視状態の変化を `currentState` へ安全に反映します。
    /// アカウントスコープ配布は `AccountScopeDriver` が担い、この型は常駐リンク監視専用です。
    /// - Parameters:
    ///   - supervision: 常駐リンク監視。
    ///   - authentication: 認証状態の持ち主。
    init(
        supervision: AdapterLinkSupervisionUseCase,
        authentication: AuthenticationSessionModel
    ) {
        self.supervision = supervision
        self.authentication = authentication
        self.currentState = supervision.state
        self.currentLinkState = supervision.currentLinkState
        let previousStateDidChange = supervision.stateDidChange
        supervision.stateDidChange = { [weak self] newState in
            previousStateDidChange?(newState)
            guard let self, self.currentState != newState else { return }
            self.currentState = newState
        }
        let previousLinkStateDidChange = supervision.linkStateDidChange
        supervision.linkStateDidChange = { [weak self] newLinkState in
            previousLinkStateDidChange?(newLinkState)
            guard let self, self.currentLinkState != newLinkState else { return }
            self.currentLinkState = newLinkState
        }
    }

    /// アプリ起動時に監視を始めます。画面の表示を待たない場所(App の生成時)で1回だけ呼びます。
    ///
    /// 責務: 保存済み認証セッションの確認を始め、監視を開始し、現在の認証状態を伝えて以後の変化の観測を始めます。
    func launch() {
        authentication.send(.appeared)
        supervision.start()
        applyAuthenticationState()
        observeAuthenticationState()
    }

    /// アプリが前面へ戻ったこと(scenePhase が active)を伝えます。
    ///
    /// 責務: 前面復帰を監視の入力へ写します。
    func appDidBecomeActive() {
        supervision.appDidBecomeActive()
    }

    /// アプリが背面へ移ったこと(scenePhase が background)を伝えます。
    ///
    /// 責務: 背面移行を監視の入力へ写します(前面かどうかを監視の稼働条件にするため)。
    func appDidEnterBackground() {
        supervision.appDidEnterBackground()
    }

    /// 既定アダプター設定が保存・削除・変更されたことを伝えます。
    ///
    /// 責務: 設定変更を監視の入力へ写します(監視が保存先から読み直します)。
    func defaultAdapterPreferenceDidChange() {
        supervision.defaultAdapterPreferenceDidChange()
    }

    /// 認証状態の次の変化を1回だけ観測します。変化のたびに観測を登録し直します。
    ///
    /// 責務: 認証段階とセッションの読み取りを観測へ登録し、変化後の値をメインアクターで反映します。
    private func observeAuthenticationState() {
        withObservationTracking {
            _ = authentication.state.phase
            _ = authentication.state.session
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.applyAuthenticationState()
                self?.observeAuthenticationState()
            }
        }
    }

    /// 現在の認証状態を常駐リンク監視へ伝えます。
    ///
    /// 責務: 認証状態を `AdapterLinkSupervisionAuthenticationRelay` へ渡し、返った指示(サインイン有無・
    /// 既定アダプター設定の読み直し)だけを監視へ写します。
    private func applyAuthenticationState() {
        let state = authentication.state
        let instruction = authenticationRelay.apply(phase: state.phase, userIdentifier: state.session?.userIdentifier)
        if let isSignedIn = instruction.isSignedIn {
            supervision.authenticationDidChange(isSignedIn: isSignedIn)
        }
        if instruction.reloadsDefaultAdapterPreference {
            supervision.defaultAdapterPreferenceDidChange()
        }
    }
}
#endif
