#if os(iOS)
import SwiftUI

/// iOS専用の設定画面レイアウトを `.insetGrouped` リストとして描画します。
///
/// 設定項目を追加する際は、アカウント同期対象に含めるか、
/// Connection固有の同期除外対象にするかを併せて検討する必要があります。
/// 画面ルートはセクション配置・シート・オーバーレイ・Action 送出だけを持ち、各区画は `IOSSettings` 接頭辞の部品 View に分けています。
struct IOSSettingsView: View {
    /// アクセシビリティ設定で動きを抑える必要があるかどうかです。
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    /// アダプター設定行グループの振動アニメーション進行値です。
    @State private var adapterAttentionProgress: CGFloat = 0

    /// このViewが最後に処理した注目要求番号です。
    @State private var handledAdapterAttentionSequence: UInt = 0

    /// 交通規制データの管理画面（シート）を出しているかどうかです。
    @State private var isRoadRegulationDataPresented = false

    /// 注目要求を強調表示すべきかの判定です。
    private let attentionPolicy = AdapterSettingsAttentionPolicy()

    /// 設定画面に表示する現在のConnection選択状態です。
    let state: IOSSettingsState

    /// 設定画面に表示するアカウント同期対象の表示設定と自動アップロード設定です。
    let accountSettings: AccountSettings

    /// 設定画面のConnection操作をAppShellへ通知するクロージャです。
    let send: (IOSSettingsAction) -> Void

    /// 表示設定と自動アップロード設定の操作をアカウント設定モデルへ通知するクロージャです。
    let sendAccountSettingsAction: (AccountSettingsAction) -> Void

    /// 車両検知時の記録開始方法の区画に表示する内容です。
    let automaticRecordingSection: AutomaticRecordingSettingsSection

    /// 記録開始方法の操作を自動記録設定モデルへ通知するクロージャです。
    let sendAutomaticRecordingAction: (AutomaticRecordingPreferenceAction) -> Void

    /// 「走行ルートを記録」の区画に表示する内容です。
    let routeRecordingSection: RouteRecordingSettingsSection

    /// 「走行ルートを記録」の操作を設定モデルへ通知するクロージャです。
    let sendRouteRecordingAction: (RouteRecordingSettingsAction) -> Void

    /// 「エンジン停止とみなす時間」の区画に表示する内容です。
    let vehicleOffSection: VehicleOffDetectionSettingsSection

    /// 「エンジン停止とみなす時間」の操作を設定モデルへ通知するクロージャです。
    let sendVehicleOffAction: (VehicleOffDetectionDelayAction) -> Void

    /// Authenticationが管理するアカウント削除の現在段階です。
    let accountDeletionPhase: AccountDeletionPhase

    /// Authenticationが保持する直近のアカウント削除失敗です。
    let accountDeletionFailure: AccountDeletionFailure?

    /// アカウント削除の型付き操作をAuthenticationへ通知します。
    let sendAuthenticationAction: (AuthenticationAction) -> Void

    /// 交通規制データのカードと管理画面に表示する状態です。
    let roadRegulationState: RoadRegulationSettingsState

    /// 交通規制データの管理画面の操作をRoadRegulationへ通知するクロージャです。
    let sendRoadRegulationAction: (RoadRegulationSettingsAction) -> Void

    /// 常駐リンク監視の現在状態です。
    var supervisionState: AdapterLinkSupervisionState = .standby

    /// 常駐BLEリンクの現在状態です。
    var linkState: AdapterLinkState = .idle

    /// 現在の設定言語から生成したロケールです。
    private var currentLocale: Locale {
        Locale(identifier: accountSettings.language.localeIdentifier)
    }

    /// 統一 `NavigationStack` 内で `.insetGrouped` 形式のiOS設定画面を提供します。
    ///
    /// 責務: 4セクションの設定リスト、アダプター注目誘導、シート・削除フローの接続とロケール伝播を行います。
    var body: some View {
        ScrollViewReader { scrollProxy in
            settingsList
                .onAppear {
                    send(.settingsAppeared)
                    presentAdapterAttentionIfNeeded(
                        sequence: state.adapterAttentionSequence,
                        isPending: state.hasPendingAdapterAttention,
                        scrollProxy: scrollProxy
                    )
                }
                .onChange(of: state.adapterAttentionSequence) { _, sequence in
                    presentAdapterAttentionIfNeeded(
                        sequence: sequence,
                        isPending: state.hasPendingAdapterAttention,
                        scrollProxy: scrollProxy
                    )
                }
        }
        .sheet(
            isPresented: Binding(
                get: { state.presentedAdapterSlot != nil },
                set: { isPresented in
                    if !isPresented { send(.adapterSelectionCancelled) }
                }
            )
        ) {
            if let slot = state.presentedAdapterSlot {
                IOSAdapterSelectionView(slot: slot, state: state, send: send)
                    .environment(\.locale, currentLocale)
            }
        }
        .sheet(isPresented: $isRoadRegulationDataPresented) {
            IOSRoadRegulationDataView(state: roadRegulationState, send: sendRoadRegulationAction)
                .environment(\.locale, currentLocale)
        }
        .overlay {
            IOSAccountDeletionFlowView(
                phase: accountDeletionPhase,
                failure: accountDeletionFailure,
                send: sendAuthenticationAction
            )
            .environment(\.locale, currentLocale)
        }
    }

    /// 4セクションから成る `.insetGrouped` 設定リストです。
    private var settingsList: some View {
        List {
            IOSSettingsGeneralSection(
                language: accountSettings.language,
                appearance: accountSettings.appearance,
                selectLanguage: { sendAccountSettingsAction(.languageSelected($0)) },
                selectAppearance: { sendAccountSettingsAction(.appearanceSelected($0)) }
            )

            IOSSettingsOBDSection(
                selectedAdapters: state.selectedAdapters,
                defaultAdapterPreference: state.defaultAdapterPreference,
                supervisionState: supervisionState,
                linkState: linkState,
                attentionProgress: accessibilityReduceMotion ? 0 : adapterAttentionProgress,
                automaticRecordingSection: automaticRecordingSection,
                routeRecordingSection: routeRecordingSection,
                vehicleOffSection: vehicleOffSection,
                requestAdapterSelection: { send(.adapterSelectionRequested($0)) },
                selectAutomaticRecording: { sendAutomaticRecordingAction(.settingsChoiceSelected($0)) },
                toggleRouteRecording: { sendRouteRecordingAction(.toggled(isEnabled: $0)) },
                selectVehicleOffDelay: { sendVehicleOffAction(.delaySelected($0)) }
            )

            IOSSettingsSyncSection(
                isAutomaticUploadEnabled: accountSettings.automaticSessionUploadEnabled,
                isAutomaticWeatherFetchEnabled: accountSettings.automaticWeatherFetchEnabled,
                showsExperimentalPIDs: accountSettings.showsExperimentalPIDs,
                roadRegulationSummary: roadRegulationState.summary,
                changeAutomaticUpload: { sendAccountSettingsAction(.automaticSessionUploadChanged($0)) },
                changeAutomaticWeatherFetch: { sendAccountSettingsAction(.automaticWeatherFetchChanged($0)) },
                changeShowsExperimentalPIDs: { sendAccountSettingsAction(.showsExperimentalPIDsChanged($0)) },
                manageRoadRegulation: { isRoadRegulationDataPresented = true }
            )
            .onAppear { sendRoadRegulationAction(.appeared) }

            IOSSettingsAccountSection {
                sendAuthenticationAction(.accountDeletionRequested)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("settings.title")
        .navigationBarTitleDisplayMode(.large)
        .accessibilityIdentifier("ios-settings-screen")
    }

    /// HOMEの「アダプターを設定」ボタン由来で未消費の注目要求がある場合だけ設定行へスクロールして振動させます。
    ///
    /// 責務: 判定 `AdapterSettingsAttentionPolicy` が許す時だけ、要求を消費済みにしてスクロールと振動を始めます。
    /// - Parameters:
    ///   - sequence: 処理対象の注目要求番号。
    ///   - isPending: 直前の「アダプターを設定」ボタン押下による未消費要求が残っているかどうか。
    ///   - scrollProxy: アダプター設定行を表示領域へ移動するスクロール操作境界。
    private func presentAdapterAttentionIfNeeded(
        sequence: UInt,
        isPending: Bool,
        scrollProxy: ScrollViewProxy
    ) {
        guard attentionPolicy.shouldPresent(
            sequence: sequence,
            isPending: isPending,
            handledSequence: handledAdapterAttentionSequence
        ) else { return }
        handledAdapterAttentionSequence = sequence
        send(.adapterAttentionConsumed(sequence))
        if accessibilityReduceMotion {
            scrollProxy.scrollTo(IOSSettingsOBDSection.adapterScrollID, anchor: .center)
        } else {
            withAnimation(.snappy(duration: IOSSettingsMetrics.attentionScrollDuration)) {
                scrollProxy.scrollTo(IOSSettingsOBDSection.adapterScrollID, anchor: .center)
            }
        }
        adapterAttentionProgress = 0
        guard !accessibilityReduceMotion else { return }
        withAnimation(.linear(duration: IOSSettingsMetrics.attentionShakeDuration)) {
            adapterAttentionProgress = 1
        }
    }
}
#endif
