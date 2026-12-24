#if os(iOS)
import Foundation
import ZD8Domain

/// iOSの常駐リンク監視と記録の調停役を組み立てます。
@MainActor
enum IOSAdapterLinkComposition {
    /// 常駐リンク上の具象ポートと記録制御を注入した常駐リンク監視を生成します。
    ///
    /// 責務: ELM初期化・車両確認・VIN読取・通知・自動記録設定・時計を1本の常駐リンクへ結び付け、
    /// 調停役の記録開始の確定・記録終了と手動接続のアダプター使用の開始・終了を監視の入力へ結び付けます。
    /// - Parameters:
    ///   - residentLink: プロセスに1本だけの常駐リンク一式。
    ///   - notifier: 応答処理を有効化済みの車両検知通知。
    ///   - recordingControl: 記録の開始・停止を受け取る調停役。
    /// - Returns: 未開始の常駐リンク監視。`IOSAdapterLinkSupervisionDriver.launch()` で開始します。
    static func makeSupervision(
        residentLink: IOSResidentAdapterLink,
        notifier: IOSVehicleDetectionNotifier,
        recordingControl: VehicleRecordingCoordinator
    ) -> AdapterLinkSupervisionUseCase {
        let supervision = AdapterLinkSupervisionUseCase(
            link: residentLink.link,
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: UserDefaultsDefaultAdapterPreferenceStore()
            ),
            initialization: AdapterLinkELMInitializer(stream: residentLink.stream),
            vehicleResponse: AdapterLinkVehicleResponseConfirmer(stream: residentLink.stream),
            vinReader: AdapterLinkVehicleIdentificationNumberReader(stream: residentLink.stream),
            notifications: notifier,
            automaticRecordingPreference: UserDefaultsAutomaticRecordingPreferenceStore(),
            recordingControl: recordingControl,
            clock: SystemAdapterLinkSupervisionClock()
        )
        recordingControl.supervisedRecordingDidFinish = { [weak supervision] endReason in
            supervision?.recordingDidFinish(endReason: endReason)
        }
        recordingControl.supervisedRecordingDidStart = { [weak supervision] in
            supervision?.recordingDidStart()
        }
        recordingControl.manualAdapterUseDidBegin = { [weak supervision] in
            supervision?.externalAdapterUseDidBegin()
        }
        recordingControl.manualAdapterUseDidEnd = { [weak supervision] recordingEndReason, endpoint in
            supervision?.externalAdapterUseDidEnd(
                recordingEndReason: recordingEndReason,
                endpoint: endpoint
            )
        }
        return supervision
    }

    /// 接続セッションと登録済み車両の照合を注入した記録の調停役を生成します。
    ///
    /// 責務: 記録開始の手順・BG起動時の認証および車両一覧読込待機・読込済みキャッシュ優先の車両照合・
    /// サインイン中アカウントの取得元・統合ログへの診断記録を調停役へ結び付けます。
    /// - Parameters:
    ///   - vehicleRepository: プロセス内で共有する車両 Repository。
    ///   - lifecycle: 接続セッションの開始・車両関連付け・終了を保持するモデル。
    ///   - authentication: サインイン中アカウントの識別子と復元状態を持つ認証モデル。
    ///   - vehicleManagement: 読込済み車両一覧と読込中状態の参照先。
    /// - Returns: テレメトリの開始・停止の出力が未設定の調停役。`connectTelemetry(of:to:residentLink:vehicleManagement:)` で設定します。
    static func makeRecordingCoordinator(
        vehicleRepository: any VehicleRepository,
        lifecycle: ConnectionSessionLifecycleModel,
        authentication: AuthenticationSessionModel,
        vehicleManagement: @escaping @MainActor () -> VehicleManagementModel?
    ) -> VehicleRecordingCoordinator {
        let findVehicle = FindRegisteredVehicleByVINUseCase(repository: vehicleRepository)
        return VehicleRecordingCoordinator(
            startSession: StartVehicleRecordingSessionUseCase(lifecycle: lifecycle),
            lookupVehicle: { vin, obdIdentifier in
                try await findVehicle.execute(
                    vin: vin,
                    obdIdentifier: obdIdentifier,
                    accountIdentifier: authentication.state.session?.userIdentifier
                )
            },
            loadedVehicles: {
                guard let state = vehicleManagement()?.state, state.hasLoadedVehicles else { return nil }
                return state.vehicles
            },
            isAuthenticationChecking: {
                authentication.state.phase == .checkingSession
            },
            isVehicleLoading: {
                guard let state = vehicleManagement()?.state else { return false }
                if state.phase == .loading { return true }
                return authentication.state.phase == .signedIn && !state.hasLoadedVehicles && state.phase == .idle
            },
            diagnostics: OSLogVehicleRecordingDiagnosticsAdapter()
        )
    }

    /// 調停役のテレメトリ開始・停止・リンク可用性の出力を LiveTelemetry と車両管理へ結び付けます。
    ///
    /// 責務: Logging の記録開始要求を LiveTelemetry の開始要求および未登録セッション識別通知へ写し、
    /// 理由付きの停止をユーザーの[切断]とは別の終了操作へ、記録中のリンク可用性の変化をリンク状態の通知へ写します。
    /// - Parameters:
    ///   - coordinator: 記録の調停役。
    ///   - liveTelemetryModel: テレメトリの取得を保持するモデル。
    ///   - residentLink: 取得のトランスポートを選ぶ常駐リンク一式。
    ///   - vehicleManagement: 未登録セッション開始時の識別観測を通知する車両管理モデル。
    static func connectTelemetry(
        of coordinator: VehicleRecordingCoordinator,
        to liveTelemetryModel: LiveTelemetryModel,
        residentLink: IOSResidentAdapterLink,
        vehicleManagement: @escaping @MainActor () -> VehicleManagementModel? = { nil }
    ) {
        coordinator.startTelemetry = { request in
            if request.vehicle == nil {
                let snapshot = VehicleIdentificationSnapshot(
                    vin: request.observedVIN,
                    obdIdentifier: request.observedOBDIdentifier,
                    fields: [],
                    observedAt: Date()
                )
                vehicleManagement()?.send(.unregisteredSessionIdentificationChanged(snapshot))
            } else {
                vehicleManagement()?.send(.unregisteredSessionIdentificationChanged(nil))
            }
            let vehicle: LiveTelemetryVehicleContext = request.vehicle.map {
                .registered($0.id, vehicleModelCode: request.vehicleModelCode, modelYear: $0.modelYear)
            } ?? .unregistered
            liveTelemetryModel.send(
                .startRequested(request.endpoint, vehicle, adapterProbeEvidence: request.adapterProbeEvidence)
            )
        }
        coordinator.stopTelemetry = { reason in liveTelemetryModel.send(.endRequested(reason)) }
        coordinator.isTelemetryActive = { [weak liveTelemetryModel] in
            liveTelemetryModel?.state.isConnectionActive ?? false
        }
        liveTelemetryModel.acquisitionDidStart = { [weak coordinator] in coordinator?.telemetryDidStart() }
        liveTelemetryModel.stopWhenInactiveDidOccur = { [weak coordinator] in
            coordinator?.telemetryDidFinishWhileInactive()
        }
        coordinator.telemetryLinkAvailabilityDidChange = { isAvailable in
            liveTelemetryModel.send(.adapterLinkAvailabilityChanged(isAvailable: isAvailable))
        }
        residentLink.transportSelector.isResidentLinkRecordingActive = { [weak coordinator] in
            coordinator?.phase == .recording
        }
    }
}
#endif
