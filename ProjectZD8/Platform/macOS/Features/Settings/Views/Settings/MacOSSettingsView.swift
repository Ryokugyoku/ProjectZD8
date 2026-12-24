#if os(macOS)
import SwiftUI

/// macOS専用の設定画面レイアウトを `.grouped` フォームとして描画します。
///
/// 設定項目を追加する際は、アカウント同期対象に含めるか、Connection固有の同期除外対象にするかを併せて検討する必要があります。
/// 画面ルートはセクション配置・シート・オーバーレイ・Action 送出だけを持ち、各区画は `MacOSSettings` 接頭辞の部品 View に分けています。
struct MacOSSettingsView: View {
    /// グループ化フォームの最大コンテンツ幅（pt）です。
    private static let formMaxWidth: CGFloat = 700

    /// アダプター設定行グループを振動させるアニメーションの時間（秒）です。
    private static let attentionShakeDuration: Double = 0.56

    /// Phase 1 で未刷新のシート（アダプター選択・交通規制データ管理）へ渡す互換寸法です。
    private static let sheetCompatibilityMetrics = MacOSAppShellMetrics.resolve(
        for: CGSize(width: 1_200, height: 800)
    )

    /// アクセシビリティ設定で動きを抑える必要があるかどうかです。
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    /// アダプター設定行グループの振動アニメーション進行値です。
    @State private var adapterAttentionProgress: CGFloat = 0

    /// このViewが最後に処理した注目要求番号です。
    @State private var handledAdapterAttentionSequence: UInt = 0

    /// 交通規制データの管理画面（シート）を出しているかどうかです。
    @State private var isRoadRegulationDataPresented = false

    /// 注目要求を強調表示すべきかの判定です（iOSと共通の純粋型）。
    private let attentionPolicy = AdapterSettingsAttentionPolicy()

    /// 設定画面に表示する現在のConnection選択状態です。
    let state: MacOSSettingsState

    /// 設定画面に表示するアカウント同期対象の表示設定と自動アップロード設定です。
    let accountSettings: AccountSettings

    /// 設定画面のConnection操作をAppShellへ通知するクロージャです。
    let send: (MacOSSettingsAction) -> Void

    /// 表示設定と自動アップロード設定の操作をアカウント設定モデルへ通知するクロージャです。
    let sendAccountSettingsAction: (AccountSettingsAction) -> Void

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

    /// 現在の設定言語から生成したロケールです。
    private var currentLocale: Locale {
        Locale(identifier: accountSettings.language.localeIdentifier)
    }

    /// グループ化フォームと統合ツールバー見出しを備えたmacOS設定画面を提供します。
    ///
    /// 責務: 4セクションの設定フォーム、アダプター注目誘導、シート・削除フローの接続とロケール伝播を行います。
    var body: some View {
        ScrollViewReader { scrollProxy in
            settingsForm
                .onAppear {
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
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle("settings.title")
        .sheet(
            item: Binding(
                get: { state.presentedAdapterSlot },
                set: { slot in
                    if slot == nil { send(.adapterSelectionCancelled) }
                }
            )
        ) { slot in
            MacOSAdapterSelectionView(
                slot: slot,
                state: state,
                send: send,
                metrics: Self.sheetCompatibilityMetrics
            )
            .environment(\.locale, currentLocale)
        }
        .sheet(isPresented: $isRoadRegulationDataPresented) {
            MacOSRoadRegulationDataView(
                state: roadRegulationState,
                send: sendRoadRegulationAction,
                metrics: Self.sheetCompatibilityMetrics
            )
            .environment(\.locale, currentLocale)
        }
        .overlay {
            MacOSAccountDeletionFlowView(
                phase: accountDeletionPhase,
                failure: accountDeletionFailure,
                send: sendAuthenticationAction
            )
            .environment(\.locale, currentLocale)
        }
    }

    /// 4セクションから成る `.grouped` 形式のmacOS設定フォームです。
    private var settingsForm: some View {
        Form {
            MacOSSettingsGeneralSection(
                language: accountSettings.language,
                appearance: accountSettings.appearance,
                selectLanguage: { sendAccountSettingsAction(.languageSelected($0)) },
                selectAppearance: { sendAccountSettingsAction(.appearanceSelected($0)) }
            )

            MacOSSettingsOBDSection(
                selectedAdapters: state.selectedAdapters,
                defaultAdapterPreference: state.defaultAdapterPreference,
                attentionProgress: accessibilityReduceMotion ? 0 : adapterAttentionProgress,
                vehicleOffSection: vehicleOffSection,
                requestAdapterSelection: { send(.adapterSelectionRequested($0)) },
                selectVehicleOffDelay: { sendVehicleOffAction(.delaySelected($0)) }
            )

            MacOSSettingsSyncSection(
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

            MacOSSettingsAccountSection {
                sendAuthenticationAction(.accountDeletionRequested)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: Self.formMaxWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("macos-settings-screen")
    }

    /// HOMEの「アダプターを設定」ボタン由来で未消費の注目要求がある場合だけ設定行へスクロールして振動させます。
    ///
    /// 責務: 「アダプターを設定」ボタンを押すたびに遷移直後の1回だけを強調し、通常の手動遷移では再表示されない消費済み状態へ変換します。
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
        scrollProxy.scrollTo(MacOSSettingsOBDSection.adapterScrollID, anchor: .center)
        adapterAttentionProgress = 0
        guard !accessibilityReduceMotion else { return }
        withAnimation(.linear(duration: Self.attentionShakeDuration)) {
            adapterAttentionProgress = 1
        }
    }
}
#endif
