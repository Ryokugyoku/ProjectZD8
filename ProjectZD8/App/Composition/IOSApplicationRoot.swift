#if os(iOS)
import Foundation
import ZD8Domain

/// iOSアプリのルートが保持する、共通のモデル一式とiOS固有のモデル・常駐リンク監視です。
///
/// 保存先と接続セッション系のモデルは `ApplicationRootAssembly.makeFoundation` の土台を使い、
/// PID継続取得と車両管理のモデルだけを、常駐リンクと記録の調停役を通す配線で結び付けます。
@MainActor
struct IOSApplicationRoot {
    /// iOSとmacOSで共通のモデル一式です。
    let models: ApplicationRootModels
    /// 自動記録設定と記録開始方法の選択画面の状態を保持するモデルです。
    let automaticRecording: AutomaticRecordingPreferenceModel
    /// 未登録車両の警告を保持するモデルです。
    let unassignedVINWarning: UnassignedObservedVINWarningModel
    /// 車両を特定できなかったログの警告と紐付けを保持するモデルです。
    let vehicleUnknownSessions: VehicleUnknownSessionModel
    /// アプリ側の事実を常駐リンク監視へ伝える型です。
    let adapterLinkSupervision: IOSAdapterLinkSupervisionDriver
    /// PID継続取得の状態と前面復帰を記録中の常時表示(Live Activity)へ伝える型です。
    let sessionActivity: IOSRecordingSessionActivityDriver
    /// 設定画面の「走行ルートを記録」区画のモデルです。
    let routeRecordingSettings: RouteRecordingSettingsModel

    /// iOSのルートモデル一式を組み立てます。
    ///
    /// 責務: 共通の土台・常駐リンク・記録の調停役・各Featureのモデルを生成し、通知応答の受け口と
    /// Live Activityの[切断]操作の受け口と、セッション終了後の後処理(`BGProcessingTask`)の予約・起動を有効にします。
    /// - Returns: 常駐リンク監視・常時表示・走行ルート記録の観測が未開始のルートモデル一式。
    ///   `adapterLinkSupervision.launch()`、`sessionActivity.launch()`、`models.sessionLocationRecording.launch()` で開始します。
    /// - Side Effects: 通知センターの delegate を車両検知通知へ置き換えます(起動完了前に呼ぶこと)。
    ///   [切断]操作の停止処理を `RecordingSessionStopIntentHandlerRegistry` へ登録します。
    ///   後処理の起動ハンドラを `BGTaskScheduler` へ登録します(起動完了前に呼ぶこと)。
    static func make() -> IOSApplicationRoot {
        let postSessionProcessing = IOSPostSessionProcessingComposition()
        let accountSettings = IOSApplicationComposition.makeAccountSettingsModel()
        let localeProvider: @Sendable () -> Locale = { [weak accountSettings] in accountSettings?.currentLocale ?? .autoupdatingCurrent }
        weak var weakAnalysisWorkspace: AnalysisWorkspaceModel?
        let foundation = ApplicationRootAssembly.makeFoundation(
            IOSApplicationComposition.self,
            synchronizationCoordinator: postSessionProcessing.synchronizationCoordinator,
            narrativeLocaleProvider: localeProvider,
            sessionEndPersisted: { postSessionProcessing.sessionEndPersisted($0) },
            analysisDataDidChange: { weakAnalysisWorkspace?.send(.dataChanged(nil)) }
        )
        let authentication = IOSApplicationComposition.makeAuthenticationSessionModel(
            database: foundation.database,
            vehicleRepository: foundation.vehicleRepository,
            connectionSessionStorage: foundation.storage.sessions
        )
        let maintenance = IOSApplicationComposition.makeMaintenanceModel(database: foundation.database)
        weak var weakVehicleManagement: VehicleManagementModel?
        let coordinator = IOSAdapterLinkComposition.makeRecordingCoordinator(
            vehicleRepository: foundation.vehicleRepository,
            lifecycle: foundation.lifecycle,
            authentication: authentication,
            vehicleManagement: { weakVehicleManagement }
        )
        let liveTelemetry = makeLiveTelemetryModel(
            foundation: foundation,
            coordinator: coordinator,
            authentication: authentication,
            vehicleManagement: { weakVehicleManagement }
        )
        let vehicleManagement = makeVehicleManagementModel(
            foundation: foundation,
            coordinator: coordinator,
            liveTelemetry: liveTelemetry,
            maintenance: maintenance,
            localeProvider: localeProvider,
            analysisDataDidChange: { weakAnalysisWorkspace?.send(.dataChanged(nil)) }
        )
        weakVehicleManagement = vehicleManagement
        let analysisWorkspace = AnalysisWorkspaceComposition.makeModel(
            database: foundation.database,
            vehicleRepository: foundation.vehicleRepository,
            sessionStorage: foundation.storage.sessions,
            definitionRepository: foundation.definitionRepository,
            vehicleManagement: vehicleManagement,
            history: foundation.history,
            synchronizationCoordinator: foundation.logHistorySynchronizationCoordinator
        )
        weakAnalysisWorkspace = analysisWorkspace
        ConnectionSessionActivityRelay.start(lifecycle: foundation.lifecycle, vehicleManagement: vehicleManagement)
        registerSessionActivityStop(liveTelemetry: liveTelemetry)
        postSessionProcessing.registerLaunchHandler(foundation: foundation, liveTelemetry: liveTelemetry, authentication: authentication)
        let explorerWiring = makePIDExplorerWiring(
            coordinator: coordinator, foundation: foundation,
            liveTelemetry: liveTelemetry, vehicleManagement: vehicleManagement, localeProvider: localeProvider
        )
        let models = makeApplicationRootModels(
            foundation: foundation, authentication: authentication, accountSettings: accountSettings,
            maintenance: maintenance, liveTelemetry: liveTelemetry, vehicleManagement: vehicleManagement,
            analysisWorkspace: analysisWorkspace, postSessionProcessing: postSessionProcessing,
            pidExplorer: explorerWiring.model
        )
        explorerWiring.connectAccountDeletionDrain(models)
        return buildRoot(
            models: models, foundation: foundation, coordinator: coordinator,
            authentication: authentication, liveTelemetry: liveTelemetry, vehicleManagement: vehicleManagement
        )
    }

    /// 共通ルートモデル構築前に `PIDExplorerModel` と iOS 記録調停役の双方向排他を組み立てます。
    ///
    /// 責務: `LiveTelemetry`・`VehicleManagement`・`VehicleRecordingCoordinator` との排他制御と削除ドレイン接続処理を対称配線します。
    private static func makePIDExplorerWiring(
        coordinator: VehicleRecordingCoordinator,
        foundation: ApplicationRootFoundation,
        liveTelemetry: LiveTelemetryModel,
        vehicleManagement: VehicleManagementModel,
        localeProvider: @escaping @Sendable () -> Locale
    ) -> (model: PIDExplorerModel, connectAccountDeletionDrain: @MainActor (ApplicationRootModels) -> Void) {
        let wiring = PIDExplorerComposition.makeRootExplorer(
            liveTelemetry: liveTelemetry,
            vehicleManagement: vehicleManagement,
            database: foundation.database,
            sessionStorage: foundation.storage.sessions,
            definitionRepository: foundation.definitionRepository,
            vehicleRepository: foundation.vehicleRepository,
            localeProvider: localeProvider,
            additionalCanStartDiscovery: { [weak coordinator] in
                coordinator?.phase == .idle && coordinator?.manualAdapterUse == .idle
            }
        )
        let pidExplorer = wiring.model
        let originalStartTelemetry = coordinator.startTelemetry
        coordinator.startTelemetry = { [weak pidExplorer, weak coordinator] request in
            guard let pidExplorer, pidExplorer.isPIDDiscoveryActive else {
                originalStartTelemetry?(request)
                return
            }
            Task { @MainActor in
                await pidExplorer.stopDiscoveryAndWait()
                guard let coordinator,
                      coordinator.phase == .recording || coordinator.manualAdapterUse == .recording else {
                    return
                }
                originalStartTelemetry?(request)
            }
        }
        return wiring
    }

    /// 共通モデル一式と iOS 固有ドライバーを束ねた `IOSApplicationRoot` を構築します。
    ///
    /// 責務: `make()` の初期化長を抑制しつつ iOS 専用モデル・常駐リンク・Live Activity ドライバーを組み立てます。
    private static func buildRoot(
        models: ApplicationRootModels,
        foundation: ApplicationRootFoundation,
        coordinator: VehicleRecordingCoordinator,
        authentication: AuthenticationSessionModel,
        liveTelemetry: LiveTelemetryModel,
        vehicleManagement: VehicleManagementModel
    ) -> IOSApplicationRoot {
        IOSApplicationRoot(
            models: models,
            automaticRecording: IOSApplicationComposition.makeAutomaticRecordingPreferenceModel(),
            unassignedVINWarning: IOSApplicationComposition.makeUnassignedObservedVINWarningModel(
                repository: foundation.storage.sessions
            ),
            vehicleUnknownSessions: IOSApplicationComposition.makeVehicleUnknownSessionModel(
                repository: foundation.storage.sessions,
                historyDidChange: { [weak history = foundation.history] in history?.send(.localDataChanged) },
                metadataNeedsSync: { [weak history = foundation.history] in history?.send(.refreshRequested) }
            ),
            adapterLinkSupervision: makeSupervisionDriver(
                coordinator: coordinator,
                authentication: authentication
            ),
            sessionActivity: IOSRecordingSessionActivityDriver.make(
                liveTelemetry: liveTelemetry,
                connectionSessionLifecycle: foundation.lifecycle,
                vehicleManagement: vehicleManagement
            ),
            routeRecordingSettings: foundation.routeRecordingSettings
        )
    }

    /// 共通モデル一式をiOS向けバックグラウンド転送制御コールバック付きで組み立てます。
    ///
    /// 責務: `ApplicationRootFoundation` と各OSモデル、および後処理ドレインの境界を `ApplicationRootModels` へ集約します。
    /// - Parameters:
    ///   - foundation: 共通の土台。
    ///   - authentication: 認証セッションのモデル。
    ///   - maintenance: 整備モデル。
    ///   - liveTelemetry: PID継続取得モデル。
    ///   - vehicleManagement: 車両管理モデル。
    ///   - postSessionProcessing: セッション終了後処理の調停役。
    /// - Returns: 組み立て済みの共通モデル一式。
    private static func makeApplicationRootModels(
        foundation: ApplicationRootFoundation,
        authentication: AuthenticationSessionModel,
        accountSettings: AccountSettingsModel,
        maintenance: MaintenanceModel,
        liveTelemetry: LiveTelemetryModel,
        vehicleManagement: VehicleManagementModel,
        analysisWorkspace: AnalysisWorkspaceModel,
        postSessionProcessing: IOSPostSessionProcessingComposition,
        pidExplorer: PIDExplorerModel
    ) -> ApplicationRootModels {
        ApplicationRootModels(
            authentication: authentication,
            accountSettings: accountSettings,
            vehicleManagement: vehicleManagement,
            maintenance: maintenance,
            liveTelemetry: liveTelemetry,
            connectionSessionLifecycle: foundation.lifecycle,
            connectionHistory: foundation.history,
            sessionLogAnalysis: foundation.analysis,
            vehicleConditionSummary: foundation.vehicleConditionSummary,
            analysisWorkspace: analysisWorkspace,
            drivingRouteDetail: foundation.drivingRouteDetail,
            connectionSessionDrivingKPI: foundation.connectionSessionDrivingKPI,
            connectionSessionAcquisitionLoad: ConnectionSessionAcquisitionLoadComposition.makeModel(
                storage: foundation.storage,
                definitionRepository: foundation.definitionRepository,
                vehicleRepository: foundation.vehicleRepository,
                history: foundation.history
            ),
            routeAnalysis: foundation.routeAnalysis,
            sessionLocationRecording: foundation.sessionLocationRecording,
            roadRegulationSettings: foundation.roadRegulationSettings,
            sessionRoadRegulationReview: foundation.sessionRoadRegulationReview,
            logHistorySynchronizationCoordinator: foundation.logHistorySynchronizationCoordinator,
            beginPlatformBackgroundTransferDrain: { postSessionProcessing.beginAccountDeletionDrain() },
            waitForPlatformBackgroundTransferDrain: { await postSessionProcessing.waitUntilDrainedForAccountDeletion() },
            resumePlatformBackgroundTransfers: { postSessionProcessing.resumeAfterAccountDeletion() },
            cancelDrivingEnvironmentWork: { await foundation.sessionEnvironmentWeather.cancelAllWork() },
            pidExplorer: pidExplorer
        )
    }

    /// Live Activityの[切断]操作を、手動切断と同じ取得停止の要求へ結び付けます。
    ///
    /// 責務: 記録中(停止処理中を除く)だけ `LiveTelemetryAction.stopRequested` を送る停止処理を、Intentの登録先へ登録します。
    /// - Parameter liveTelemetry: 停止を要求するPID継続取得のモデル。
    private static func registerSessionActivityStop(liveTelemetry: LiveTelemetryModel) {
        let stop = StopRecordingFromSessionActivityUseCase(
            canStopRecording: { liveTelemetry.state.isConnectionActive && !liveTelemetry.state.isDisconnecting },
            requestStop: { liveTelemetry.send(.stopRequested) },
            lifecycleDiagnostics: OSLogRecordingSessionActivityLifecycleDiagnosticsAdapter()
        )
        RecordingSessionStopIntentHandlerRegistry.register { stop.execute() }
    }

    /// iOS固有の自動記録・警告・ルート設定を含めたアカウントスコープ制御ドライバーを組み立てます。
    ///
    /// 責務: 共通モデルとiOS固有モデル群へのアカウント配布・解除・リセットを1本の `AccountScopeDriver` へ統合します。
    /// - Parameters:
    ///   - vehicleOffDelay: エンジン停止判定時間モデル。
    ///   - pollingPreset: OBD ポーリングプリセット設定モデル。
    ///   - settingsModel: iOS設定プレゼンテーションモデル。
    /// - Returns: `launch()` 未呼出しのアカウントスコープドライバー。
    func makeAccountScopeDriver(
        vehicleOffDelay: VehicleOffDetectionDelayModel,
        pollingPreset: OBDPollingPresetModel,
        settingsModel: IOSSettingsPresentationModel
    ) -> AccountScopeDriver {
        let targets = models.makeAccountScopeTargets(
            vehicleOffDelay: vehicleOffDelay,
            pollingPreset: pollingPreset,
            resetPlatformSettings: { settingsModel.resetForSignOut() },
            platformActivate: { userIdentifier in
                automaticRecording.send(.signInStateChanged(isSignedIn: true))
                unassignedVINWarning.send(.accountIdentifierChanged(userIdentifier))
                vehicleUnknownSessions.send(.accountIdentifierChanged(userIdentifier))
            },
            platformDetach: {
                automaticRecording.send(.signInStateChanged(isSignedIn: false))
                unassignedVINWarning.send(.accountIdentifierChanged(nil))
                vehicleUnknownSessions.send(.accountIdentifierChanged(nil))
            },
            platformReloadPreferences: {
                automaticRecording.send(.reloadPreference)
                routeRecordingSettings.send(.reloadPreference)
            }
        )
        return AccountScopeDriver(authentication: models.authentication, targets: targets)
    }

    /// 通知応答を有効にした常駐リンク監視と、アプリ側の事実をそこへ伝える型を生成します。
    ///
    /// 責務: 車両検知通知の応答処理を有効にし、常駐リンク監視を認証状態へ結び付けます。
    /// アカウント識別子の接続セッション側への通知は `AccountScopeDriver` に一本化しています。
    /// - Parameters:
    ///   - coordinator: 記録の開始・停止を受け取る調停役。
    ///   - authentication: 認証状態の持ち主。
    /// - Returns: 未開始の常駐リンク監視を持つ型。
    private static func makeSupervisionDriver(
        coordinator: VehicleRecordingCoordinator,
        authentication: AuthenticationSessionModel
    ) -> IOSAdapterLinkSupervisionDriver {
        let notifier = IOSVehicleDetectionNotifier()
        notifier.activateResponseHandling()
        let supervision = IOSAdapterLinkComposition.makeSupervision(
            residentLink: IOSApplicationComposition.residentLink,
            notifier: notifier,
            recordingControl: coordinator
        )
        return IOSAdapterLinkSupervisionDriver(
            supervision: supervision,
            authentication: authentication
        )
    }

    /// 記録の調停役へ結び付けたPID継続取得のモデルを生成します。
    ///
    /// 責務: 取得の終了を接続セッションの終了と調停役へ伝え、調停役の取得開始・停止をこのモデルへ結び付けます。
    /// - Parameters:
    ///   - foundation: 共通の土台。
    ///   - coordinator: 記録の調停役。
    ///   - authentication: 認証状態の持ち主。
    ///   - vehicleManagement: 車両管理モデルの遅延参照。
    /// - Returns: 手動接続と常駐リンクの両方から取得を始められるモデル。
    private static func makeLiveTelemetryModel(
        foundation: ApplicationRootFoundation,
        coordinator: VehicleRecordingCoordinator,
        authentication: AuthenticationSessionModel,
        vehicleManagement: @escaping @MainActor () -> VehicleManagementModel?
    ) -> LiveTelemetryModel {
        let lifecycle = foundation.lifecycle
        let vehicleRepository = foundation.vehicleRepository
        let model = IOSApplicationComposition.makeLiveTelemetryModel(
            database: foundation.database,
            connectionSessionStorage: foundation.storage,
            activeSessionID: { await lifecycle.activeSession?.id },
            performanceEvents: foundation.performanceEvents,
            sessionDidEnd: { reason, endedAt in
                lifecycle.send(.endRequested(reason, endedAt: endedAt))
                coordinator.telemetryDidEnd(reason: reason)
            },
            distanceDidChange: { lifecycle.send(.distanceObserved($0)) },
            collectsExperimentalPIDs: { vehicleID in
                let accountIdentifier = lifecycle.activeSession?.accountIdentifier
                    ?? authentication.state.session?.userIdentifier
                guard let accountIdentifier, !accountIdentifier.isEmpty else {
                    return false
                }
                let vehicles = try await vehicleRepository.loadVehicles(for: accountIdentifier)
                return vehicles.first { $0.id == vehicleID }?.collectsExperimentalPIDs ?? false
            }
        )
        model.sessionWillRestartForVehicleUpdate = { vehicleContext, endedAt in
            VehicleConnectionStartWiring.handleSessionRestartForVehicleUpdate(
                vehicleContext,
                endedAt: endedAt,
                lifecycle: lifecycle,
                vehicleManagement: vehicleManagement
            )
        }
        IOSAdapterLinkComposition.connectTelemetry(
            of: coordinator,
            to: model,
            residentLink: IOSApplicationComposition.residentLink,
            vehicleManagement: vehicleManagement
        )
        return model
    }

    /// 手動接続の記録開始と登録後の紐付けを結び付けた車両管理のモデルを生成します。
    ///
    /// 責務: 手動接続の車両識別の開始・終了と識別結果(登録済み・未登録)を調停役へ、接続中に登録した車両を現在セッションとテレメトリへ、
    /// 新規登録を観測VINセッションの紐付け(記録中の現在セッション・テレメトリ、続けて保存済みセッション)へ結び付けます。
    /// - Parameters:
    ///   - foundation: 共通の土台。
    ///   - coordinator: 記録の調停役。
    ///   - liveTelemetry: 途中登録された車両を反映するPID継続取得のモデル。
    ///   - maintenance: 車両削除時の整備記録カスケード削除後に再読込する整備モデル。
    /// - Returns: 車両管理のモデル。
    private static func makeVehicleManagementModel(
        foundation: ApplicationRootFoundation,
        coordinator: VehicleRecordingCoordinator,
        liveTelemetry: LiveTelemetryModel,
        maintenance: MaintenanceModel,
        localeProvider: @escaping @Sendable () -> Locale,
        analysisDataDidChange: @escaping @MainActor () -> Void = {}
    ) -> VehicleManagementModel {
        let history = foundation.history
        let lifecycle = foundation.lifecycle
        let assignSessions = AssignVehicleToObservedVINConnectionSessionsUseCase(
            repository: foundation.storage.sessions,
            historyDidChange: { [weak history] in history?.send(.localDataChanged) },
            metadataNeedsSync: { [weak history] in history?.send(.refreshRequested) }
        )
        return IOSApplicationComposition.makeVehicleManagementModel(
            database: foundation.database,
            vehicleRepository: foundation.vehicleRepository,
            connectionSessionRepository: foundation.storage.sessions,
            localeProvider: localeProvider,
            isReprobeConnectionActive: { [weak liveTelemetry, weak coordinator] in
                (liveTelemetry?.state.isConnectionActive ?? false) || (coordinator?.phase == .recording)
            },
            performSynchronizedHistoryOperation: {
                try await foundation.logHistorySynchronizationCoordinator.perform($0)
            },
            vehicleSessionsDidDelete: { [weak history] in
                history?.send(.refreshRequested)
                analysisDataDidChange()
            },
            vehicleMaintenanceDidDelete: {
                maintenance.send(.refreshRequested)
                analysisDataDidChange()
            },
            connectionVehicleDidResolve: { vehicle, endpoint, identification in
                coordinator.startManualRecording(
                    .manualConnection(vehicle: vehicle, endpoint: endpoint, identification: identification)
                )
            },
            unregisteredConnectionDidStart: { endpoint, identification in
                coordinator.startManualRecording(
                    .manualUnregisteredConnection(endpoint: endpoint, identification: identification)
                )
            },
            unregisteredConnectionVehicleDidRegister: { vehicle in
                VehicleConnectionStartWiring.applyUnregisteredConnectionVehicleRegistration(
                    vehicle,
                    lifecycle: lifecycle,
                    liveTelemetry: liveTelemetry
                )
            },
            registeredVehicleDidUpdate: { vehicle in
                VehicleConnectionStartWiring.applyRegisteredVehicleUpdate(
                    vehicle,
                    lifecycle: lifecycle,
                    liveTelemetry: liveTelemetry
                )
            },
            vehicleDidRegister: { vehicle, accountIdentifier in
                try VehicleConnectionStartWiring.applyObservedVINVehicleRegistration(
                    vehicle,
                    accountIdentifier: accountIdentifier,
                    lifecycle: lifecycle,
                    liveTelemetry: liveTelemetry,
                    assignSessions: assignSessions
                )
            },
            connectionIdentificationWillBegin: { coordinator.manualConnectionIdentificationWillBegin() },
            connectionIdentificationDidEnd: { coordinator.manualConnectionIdentificationDidEnd() }
        )
    }
}
#endif
