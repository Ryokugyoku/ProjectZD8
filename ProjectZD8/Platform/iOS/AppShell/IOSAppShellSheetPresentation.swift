#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOSシェルの上に出すシートおよびフルスクリーンモーダル（車両登録・編集、車両不明ログ紐付け、記録開始方法選択、設定、PID 設定、独自 PID 探索）を接続する修飾子です。
///
/// 表示の要否は各モデル状態と `IOSPIDSettingsSheetPresentationPolicy` だけで決まり、
/// 各 `.sheet` を背景プレースホルダ層へ階層分離して SwiftUI Presentation 競合を防止します。
struct IOSAppShellSheetPresentation: ViewModifier {
    /// 独自 PID 探索・数式ラボシートの表示状態です。
    @State private var isPIDExplorerPresented = false

    /// 車両を特定できなかったログの警告と紐付けを提供するモデルです。
    let vehicleUnknownSessionModel: VehicleUnknownSessionModel

    /// 紐付け先の候補および登録・編集・PID 設定対象を提供する車両管理モデルです。
    let vehicleManagementModel: VehicleManagementModel

    /// 自動記録設定と記録開始方法の選択画面の状態を提供するモデルです。
    let automaticRecordingModel: AutomaticRecordingPreferenceModel

    /// 言語・外観・実験 PID 表示設定を提供するアカウント設定モデルです。
    let accountSettingsModel: AccountSettingsModel

    /// Bluetooth アダプター選択状態と設定シート表示状態を提供するモデルです。
    let settingsModel: IOSSettingsPresentationModel

    /// 接続および走行記録の進行状態を提供するライブテレメトリモデルです。
    let liveTelemetryModel: LiveTelemetryModel

    /// 常駐リンク監視の現在状態です。
    let supervisionState: AdapterLinkSupervisionState

    /// 常駐 BLE リンク自体の現在状態です。
    let linkState: AdapterLinkState

    /// 独自 PID 探索のセッション Hex 抽出で参照する接続セッション履歴モデルです。
    let connectionHistoryModel: ConnectionHistoryModel

    /// 「走行ルートを記録」の設定と許可の状態を提供するモデルです。
    let routeRecordingSettingsModel: RouteRecordingSettingsModel

    /// 「エンジン停止とみなす時間」の設定を提供するモデルです。
    let vehicleOffDelayModel: VehicleOffDetectionDelayModel

    /// 交通規制データの管理画面の状態を提供するモデルです。
    let roadRegulationSettingsModel: RoadRegulationSettingsModel

    /// Authentication が管理するアカウント削除の現在段階です。
    let accountDeletionPhase: AccountDeletionPhase

    /// Authentication が保持する直近のアカウント削除失敗です。
    let accountDeletionFailure: AccountDeletionFailure?

    /// アカウント削除の型付き操作を Authentication へ通知します。
    let sendAuthenticationAction: (AuthenticationAction) -> Void

    /// 独自 PID 探索・数式ラボ・コミュニティ共有のモデルです。未配線時は `nil`。
    let pidExplorerModel: PIDExplorerModel?

    /// モーダル内容へ適用する言語のロケール識別子です。
    let localeIdentifier: String

    /// モーダル内容へ適用する外観設定です。
    var appearance: SettingsAppearance = .system

    /// シートとフルスクリーンモーダルを階層分離して接続した表示を返します。
    ///
    /// 責務: 車両登録・編集モーダルと各シート（紐付け、自動記録選択、設定、PID 設定）を独立階層に配置し、外観・ロケールを適用します。
    /// - Parameter content: モーダルを重ねる表示。
    /// - Returns: モーダルを接続した表示。
    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: vehicleEditorBinding, onDismiss: handleVehicleEditorDismiss) {
                vehicleEditorCoverContent
            }
            .background {
                Color.clear
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .sheet(isPresented: vehicleUnknownSessionAssignmentBinding, onDismiss: handleAssignmentSheetDismiss) {
                        IOSVehicleUnknownSessionAssignmentView(
                            state: vehicleUnknownSessionModel.assignment,
                            vehicles: vehicleManagementModel.state.vehicles,
                            send: vehicleUnknownSessionModel.send
                        )
                        .environment(\.locale, Locale(identifier: localeIdentifier))
                    }
            }
            .background {
                Color.clear
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .sheet(isPresented: automaticRecordingChoicePromptBinding) {
                        IOSAutomaticRecordingChoiceView { automaticRecordingModel.send(.promptChoiceSelected($0)) }
                            .environment(\.locale, Locale(identifier: localeIdentifier))
                    }
            }
            .background {
                Color.clear
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .sheet(isPresented: settingsSheetBinding) {
                        settingsSheetContent
                    }
            }
            .background {
                Color.clear
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .sheet(isPresented: pidSettingsBinding) {
                        pidSettingsSheetContent
                    }
            }
            .onChange(of: vehicleManagementModel.state.pidSettingsVehicleID) { _, _ in
                dismissPIDExplorerIfNeeded()
            }
            .onChange(of: accountDeletionPhase) { _, _ in
                dismissPIDExplorerIfNeeded()
            }
    }

    /// 車両登録・編集フルスクリーンモーダルの表示状態です。
    ///
    /// 閉じる操作は `IOSVehicleEditorView` 内のキャンセル確定または保存成功の状態遷移に委ねるため、書き込みは無視します。
    private var vehicleEditorBinding: Binding<Bool> {
        Binding(
            get: { IOSVehicleEditorPresentation.isPresented(state: vehicleManagementModel.state) },
            set: { _ in }
        )
    }

    /// 外観およびロケール設定を適用した車両登録・編集フルスクリーンモーダル本体です。
    @ViewBuilder
    private var vehicleEditorCoverContent: some View {
        applyLocaleAndAppearance(
            NavigationStack {
                if let vehicle = vehicleManagementModel.state.editingVehicle {
                    IOSVehicleEditorView(
                        vehicle: vehicle,
                        editingSessionID: vehicleManagementModel.state.editingSessionID,
                        photoRevision: vehicleManagementModel.state.photoRevision,
                        specificationLookup: vehicleManagementModel.state.specificationLookup,
                        isSaving: vehicleManagementModel.state.isSaving,
                        isRegistration: vehicleManagementModel.state.phase == .registering,
                        registrationOrigin: vehicleManagementModel.state.registrationOrigin,
                        editorFailureKey: vehicleManagementModel.state.editorFailureKey,
                        send: vehicleManagementModel.send
                    )
                }
            }
        )
    }

    /// 車両を特定できなかったログの紐付け画面の表示状態です。
    ///
    /// スワイプで閉じた時は、通常表示中の操作としてモデルへ通知し、車両登録への一時退避中は選択状態を保持します。
    private var vehicleUnknownSessionAssignmentBinding: Binding<Bool> {
        Binding(
            get: { vehicleUnknownSessionModel.assignment.isPresented },
            set: { isPresented in
                if IOSVehicleUnknownAssignmentSheetTransition.shouldDismissAssignmentInteractively(
                    isPresented: isPresented,
                    registrationFlowPhase: vehicleUnknownSessionModel.assignment.registrationFlowPhase
                ) {
                    vehicleUnknownSessionModel.send(.assignmentDismissed)
                }
            }
        )
    }

    /// 記録開始方法の選択画面の表示状態です。
    ///
    /// 選択せずに閉じる経路は持たないため、書き込みは無視し、表示済みになった時だけ閉じます。
    private var automaticRecordingChoicePromptBinding: Binding<Bool> {
        Binding(
            get: { automaticRecordingModel.state.isChoicePromptPresented },
            set: { _ in }
        )
    }

    /// 設定シートの表示状態です。
    private var settingsSheetBinding: Binding<Bool> {
        Binding(
            get: { settingsModel.state.isSettingsPresented },
            set: { if !$0 { settingsModel.send(.settingsDismissed) } }
        )
    }

    /// 歯車ボタンおよびアダプター設定誘導から開く設定シートです。
    private var settingsSheetContent: some View {
        applyLocaleAndAppearance(
            NavigationStack {
                IOSSettingsView(
                    state: settingsModel.state,
                    accountSettings: accountSettingsModel.settings,
                    send: settingsModel.send,
                    sendAccountSettingsAction: accountSettingsModel.send,
                    automaticRecordingSection: automaticRecordingModel.state.settingsSection,
                    sendAutomaticRecordingAction: automaticRecordingModel.send,
                    routeRecordingSection: routeRecordingSettingsModel.section,
                    sendRouteRecordingAction: routeRecordingSettingsModel.send,
                    vehicleOffSection: vehicleOffDelayModel.section,
                    sendVehicleOffAction: vehicleOffDelayModel.send,
                    accountDeletionPhase: accountDeletionPhase,
                    accountDeletionFailure: accountDeletionFailure,
                    sendAuthenticationAction: sendAuthenticationAction,
                    roadRegulationState: roadRegulationSettingsModel.state,
                    sendRoadRegulationAction: roadRegulationSettingsModel.send,
                    supervisionState: supervisionState,
                    linkState: linkState
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            settingsModel.send(.settingsDismissed)
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel(Text("common.close"))
                        .accessibilityIdentifier("ios-settings-close")
                    }
                }
            }
        )
    }

    /// PID 設定シートの表示状態です。
    ///
    /// 他のモーダル表示中またはアカウント削除中は表示を排他抑止します。
    private var pidSettingsBinding: Binding<Bool> {
        Binding(
            get: {
                IOSPIDSettingsSheetPresentationPolicy.isSheetPresented(
                    pidSettingsVehicleID: vehicleManagementModel.state.pidSettingsVehicleID,
                    vehicles: vehicleManagementModel.state.vehicles,
                    accountDeletionPhase: accountDeletionPhase,
                    isSettingsPresented: settingsModel.state.isSettingsPresented,
                    isVehicleEditorPresented: IOSVehicleEditorPresentation.isPresented(state: vehicleManagementModel.state),
                    isVehicleUnknownAssignmentPresented: vehicleUnknownSessionModel.assignment.isPresented,
                    isAutomaticRecordingChoicePresented: automaticRecordingModel.state.isChoicePromptPresented
                )
            },
            set: { if !$0 { vehicleManagementModel.send(.pidSettingsClosed) } }
        )
    }

    /// PID 設定シート本体とネストされた独自 PID 探索シートへの遷移配線です。
    private var pidSettingsSheetContent: some View {
        applyLocaleAndAppearance(
            IOSVehiclePIDSettingsView(
                items: vehicleManagementModel.state.pidSelectionItems,
                send: vehicleManagementModel.send,
                vehicleID: vehicleManagementModel.state.pidSettingsVehicleID,
                metricPreferences: vehicleManagementModel.state.metricPreferenceMap,
                isReprobingPIDs: vehicleManagementModel.state.isReprobingPIDs,
                pidReprobeErrorKey: vehicleManagementModel.state.pidReprobeErrorKey,
                pidReprobeNoticeKey: vehicleManagementModel.state.pidReprobeNoticeKey,
                showsExperimentalPIDs: accountSettingsModel.settings.showsExperimentalPIDs,
                isConnectionActive: liveTelemetryModel.state.isConnectionActive,
                changeShowsExperimentalPIDs: { accountSettingsModel.send(.showsExperimentalPIDsChanged($0)) },
                collectsExperimentalPIDs: selectedPIDSettingsVehicleCollectsExperimentalPIDs,
                changeCollectsExperimentalPIDs: { isEnabled, completion in
                    updateExperimentalCollection(isEnabled: isEnabled, completion: completion)
                },
                onOpenPIDExplorer: pidExplorerModel.map { explorer in
                    { openPIDExplorer(with: explorer) }
                }
            )
            .sheet(isPresented: $isPIDExplorerPresented) {
                pidExplorerSheetContent
            }
        )
    }

    /// 独自 PID 探索シートの本体です。
    @ViewBuilder
    private var pidExplorerSheetContent: some View {
        if let pidExplorerModel {
            applyLocaleAndAppearance(
                NavigationStack {
                    IOSPIDExplorerView(
                        model: pidExplorerModel,
                        availableSessions: connectionHistoryModel.state.sessions,
                        onClose: { isPIDExplorerPresented = false }
                    )
                }
            )
        }
    }

    /// 指定したシート表示へ現在のロケールと外観設定を一貫して適用します。
    ///
    /// 責務: ロケール環境値と `SettingsAppearance` に応じたカラースキームを全モーダルへ共通適用します。
    /// - Parameter sheetContent: ロケールと外観を適用するシート表示。
    /// - Returns: ロケールと外観設定を適用済みの表示。
    @ViewBuilder
    private func applyLocaleAndAppearance<SheetContent: View>(_ sheetContent: SheetContent) -> some View {
        let localized = sheetContent.environment(\.locale, Locale(identifier: localeIdentifier))
        switch appearance {
        case .system:
            localized
        case .light:
            localized.preferredColorScheme(.light)
        case .dark:
            localized.preferredColorScheme(.dark)
        }
    }

    /// 対象車両コンテキストを同期した上で独自 PID 探索シートを表示します。
    ///
    /// 責務: 設定シートの対象車両 ID と型式コードを `PIDExplorerModel` へ通知してから探索画面を開きます。
    /// - Parameter explorer: 接続先の独自 PID 探索モデル。
    private func openPIDExplorer(with explorer: PIDExplorerModel) {
        let context = IOSPIDSettingsSheetPresentationPolicy.explorerVehicleContext(
            pidSettingsVehicleID: vehicleManagementModel.state.pidSettingsVehicleID,
            vehicles: vehicleManagementModel.state.vehicles,
            specialPIDModelCodeByVehicleID: vehicleManagementModel.state.specialPIDModelCodeByVehicleID
        )
        explorer.send(.vehicleContextChanged(vehicleID: context.vehicleID, modelCode: context.modelCode))
        isPIDExplorerPresented = true
    }

    /// PID 設定シートの対象車両が実験的 PID の裏収集を有効にしているかを返します。
    private var selectedPIDSettingsVehicleCollectsExperimentalPIDs: Bool {
        guard let vehicleID = vehicleManagementModel.state.pidSettingsVehicleID else { return false }
        return vehicleManagementModel.state.vehicles.first(where: { $0.id == vehicleID })?.collectsExperimentalPIDs ?? false
    }

    /// 対象車両の収集モード変更を `VehicleManagementAction.experimentalCollectionUpdated` として送出します。
    ///
    /// 責務: 対象車両が特定できない場合はサイレント成功を防ぎ失敗結果を返します。
    /// - Parameters:
    ///   - isEnabled: 探索・収集モード（実験的 PID 収集）を有効にする場合は `true`。
    ///   - completion: 永続化結果を受け取るコールバック。
    private func updateExperimentalCollection(
        isEnabled: Bool,
        completion: @escaping @MainActor (Result<VehicleProfile, any Error>) -> Void
    ) {
        guard let vehicleID = vehicleManagementModel.state.pidSettingsVehicleID else {
            completion(.failure(VehicleAnalysisPreferencesUpdateError.vehicleNotFound))
            return
        }
        vehicleManagementModel.send(.experimentalCollectionUpdated(
            vehicleID: vehicleID,
            isEnabled: isEnabled,
            completion: completion
        ))
    }

    /// 親の PID 設定シートが閉じられたかアカウント削除が開始された場合に独自 PID 探索シートを閉じます。
    ///
    /// 責務: 車両削除やセッション無効化に伴い探索シートが孤立して残留しないよう同期閉鎖します。
    private func dismissPIDExplorerIfNeeded() {
        if IOSPIDSettingsSheetPresentationPolicy.shouldDismissPIDExplorer(
            pidSettingsVehicleID: vehicleManagementModel.state.pidSettingsVehicleID,
            accountDeletionPhase: accountDeletionPhase
        ) {
            isPIDExplorerPresented = false
        }
    }

    /// 車両登録・編集モーダルが閉じた時に、紐付け画面からの一時退避中であれば完了復帰を通知します。
    ///
    /// 責務: 紐付け画面からの車両登録完了またはキャンセル時に、最新車両一覧を渡して紐付け画面へ復帰させます。
    private func handleVehicleEditorDismiss() {
        guard IOSVehicleUnknownAssignmentSheetTransition.onVehicleEditorDismiss(
            registrationFlowPhase: vehicleUnknownSessionModel.assignment.registrationFlowPhase
        ) else { return }
        vehicleUnknownSessionModel.send(
            .vehicleRegistrationFinished(vehicles: vehicleManagementModel.state.vehicles)
        )
    }

    /// 車両不明ログの紐付けシートが閉じた時に、車両登録への退避中であれば新規車両登録モーダルを開きます。
    ///
    /// 責務: シート閉鎖完了後に手動新規登録を開始し、開始成否に応じた状態遷移アクションを紐付けモデルへ通知します。
    private func handleAssignmentSheetDismiss() {
        guard IOSVehicleUnknownAssignmentSheetTransition.onAssignmentSheetDismiss(
            registrationFlowPhase: vehicleUnknownSessionModel.assignment.registrationFlowPhase
        ) else { return }
        vehicleManagementModel.send(.manualRegistrationRequested)
        let action = IOSVehicleUnknownAssignmentSheetTransition.resolveEditorStart(
            isEditorPresented: IOSVehicleEditorPresentation.isPresented(state: vehicleManagementModel.state),
            vehicles: vehicleManagementModel.state.vehicles
        )
        vehicleUnknownSessionModel.send(action)
    }
}
#endif
