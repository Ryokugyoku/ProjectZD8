import Foundation
import ZD8Domain

/// iOSとmacOSで共通の、応答駆動の取得ループと取得記録を組み立てる手順です。
///
/// OS固有の値(PID取得境界、PID定義・対応PIDの保存先、取得platform、スリープ抑止)は各OSのCompositionから受け取ります。
@MainActor
enum LiveTelemetryModelAssembly {
    /// OS固有の境界を受け取り、取得記録付きのLiveTelemetryモデルを組み立てます。
    ///
    /// 責務: 取得ループ、Loggingの取得記録、単調時計、表示モデルを1組の構成へ結び付けます。
    /// 取得ループには、取得開始時点の「エンジン停止とみなす時間」とポーリング間引きプリセット(いずれも端末ローカルの設定)を読む処理を渡します。
    /// - Parameters:
    ///   - telemetry: PID単位および故障コード・フリーズフレームのtyped Transport観測を返す取得境界。
    ///   - linkRecovery: 途切れた後の回復操作の境界。
    ///   - definitionRepository: PID定義の保存先。
    ///   - capabilityRepository: 車両別対応PIDの保存先。
    ///   - probeStateRepository: 車両別拡張PIDプローブ状態の保存先。
    ///   - metricPreferenceRepository: 車両単位の共通指標手動採用元選択の保存先。
    ///   - storage: 接続session・取得証拠・チャンク・区間・欠損の保存先。
    ///   - acquisitionPlatform: manifestへ記録する取得platform。
    ///   - activeSessionID: 現在Logging sessionの識別子を返す境界。
    ///   - performanceEvents: 取得区間を通知する匿名計測境界。
    ///   - sessionDidEnd: PID取得終了原因と終了時刻(`nil` は処理時刻)をLoggingへ通知する処理。
    ///   - distanceDidChange: 取得元付き累積距離をLoggingへ通知する処理。
    ///   - collectsExperimentalPIDs: 対象車両が実験的PIDを収集するかどうかを返す境界（既定は `false`）。
    ///   - systemSleepInhibitor: 車両接続中だけシステムスリープを抑止する境界。
    ///   - acquisitionDiagnostics: 取得ループの開始・段階の変化・終了を残す診断記録の境界。
    /// - Returns: 取得記録付きの取得ループを購読するモデル。
    static func makeModel(
        telemetry: any OBDPIDTelemetryPort & OBDDiagnosticTroubleCodePort,
        linkRecovery: any LiveTelemetryLinkRecoveryPort,
        definitionRepository: any OBDPIDDefinitionRepository,
        capabilityRepository: any VehiclePIDCapabilityRepository,
        probeStateRepository: (any VehiclePIDProbeStateRepository)? = nil,
        metricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)? = nil,
        storage: ConnectionSessionStorageDependencies,
        acquisitionPlatform: ConnectionSessionAcquisitionPlatform,
        activeSessionID: @escaping @Sendable () async -> ConnectionSessionID?,
        performanceEvents: any AcquisitionPerformanceEventPort,
        sessionDidEnd: @escaping @MainActor (ConnectionSessionEndReason, Date?) -> Void,
        distanceDidChange: @escaping @MainActor (ConnectionSessionDistanceObservation) -> Void,
        collectsExperimentalPIDs: @escaping @MainActor (VehicleID) async throws -> Bool = { _ in false },
        systemSleepInhibitor: (any VehicleConnectionSystemSleepInhibiting)?,
        acquisitionDiagnostics: any LiveTelemetryAcquisitionDiagnosticsPort
    ) -> LiveTelemetryModel {
        let clock = ContinuousMonotonicClock()
        let vehicleOffDelayStore = UserDefaultsVehicleOffDetectionDelayStore()
        let pollingPresetStore = UserDefaultsOBDPollingPresetStore()
        let recorder = makeRecorder(
            storage: storage,
            acquisitionPlatform: acquisitionPlatform,
            activeSessionID: activeSessionID,
            clock: clock,
            performanceEvents: performanceEvents
        )
        let readMajorPIDs = ReadMajorOBDPIDsUseCase(
            definitionRepository: definitionRepository,
            telemetry: telemetry,
            metricPreferenceRepository: metricPreferenceRepository
        )
        let acquisitionLoop = LiveTelemetryAcquisitionLoop(
            telemetry: telemetry,
            recorder: recorder,
            clock: clock,
            linkRecovery: linkRecovery,
            deadlineWaiter: ContinuousMonotonicDeadlineWaiter(clock: clock),
            vehicleOffDelay: { vehicleOffDelayStore.load() },
            pollingPreset: { pollingPresetStore.load() }
        )
        let readDiagnosticTroubleCodes = ReadDiagnosticTroubleCodesUseCase(
            diagnosticPort: telemetry,
            acquisitionLoop: acquisitionLoop,
            definitionRepository: definitionRepository
        )
        return LiveTelemetryModel(
            state: LiveTelemetryState(),
            prepareAcquisition: PrepareLiveTelemetryAcquisitionUseCase(
                readMajorPIDs: readMajorPIDs,
                loadVehicleCapabilities: LoadVehiclePIDCapabilitiesUseCase(
                    repository: capabilityRepository,
                    telemetry: telemetry,
                    definitionRepository: definitionRepository,
                    probeStateRepository: probeStateRepository,
                    clock: clock
                ),
                discoverSupportedStandardPIDs: DiscoverSupportedStandardPIDsUseCase(telemetry: telemetry),
                metricPreferenceRepository: metricPreferenceRepository,
                collectsExperimentalPIDs: collectsExperimentalPIDs
            ),
            acquisitionLoop: acquisitionLoop,
            clock: clock,
            sessionDidEnd: sessionDidEnd,
            distanceDidChange: distanceDidChange,
            systemSleepInhibitor: systemSleepInhibitor,
            acquisitionDiagnostics: acquisitionDiagnostics,
            readDiagnosticTroubleCodes: readDiagnosticTroubleCodes
        )
    }

    /// 取得チャンクを保存するLoggingの取得記録を組み立てます。
    ///
    /// 責務: manifest作成、チャンク・区間・欠損の保存先、Raw記録順序とbatch番号の続き、clockを取得記録へ注入します。
    /// - Parameters:
    ///   - storage: 接続session・取得証拠・チャンク・区間・欠損の保存先。
    ///   - acquisitionPlatform: manifestへ記録する取得platform。
    ///   - activeSessionID: 現在Logging sessionの識別子を返す境界。
    ///   - clock: Rawの単調時刻とcommit経過を測る単調時計。
    ///   - performanceEvents: 取得区間を通知する匿名計測境界。
    /// - Returns: 取得ループへ渡す取得記録。
    private static func makeRecorder(
        storage: ConnectionSessionStorageDependencies,
        acquisitionPlatform: ConnectionSessionAcquisitionPlatform,
        activeSessionID: @escaping @Sendable () async -> ConnectionSessionID?,
        clock: any MonotonicClockPort,
        performanceEvents: any AcquisitionPerformanceEventPort
    ) -> ConnectionSessionAcquisitionRecorder {
        let configuration = ProductionConnectionSessionAcquisitionConfiguration.phase6
        let sessions = storage.sessions
        let acquisition = storage.acquisition
        return ConnectionSessionAcquisitionRecorder(
            createManifest: CreateConnectionSessionAcquisitionManifestUseCase(
                acquisitionRepository: storage.acquisition,
                evidencePort: BundleConnectionSessionAcquisitionEvidenceAdapter(
                    schemaContractVersion: configuration.schemaContractVersion,
                    acquisitionPlatform: acquisitionPlatform
                )
            ),
            chunkRepository: storage.chunks,
            segmentRepository: storage.segments,
            gapRepository: storage.gaps,
            nextRawSequence: { sessionID in
                try await MainActor.run { Int64(try sessions.entryCount(for: sessionID)) }
            },
            nextBatchOrdinal: { sessionID in
                try await MainActor.run { (try acquisition.batches(for: sessionID).map(\.identity.ordinal).max() ?? -1) + 1 }
            },
            activeSessionID: activeSessionID,
            versions: AcquisitionManifestVersions(
                manifestVersion: configuration.manifestVersion,
                pollingPolicyVersion: configuration.pollingPolicyVersion,
                modelInputManifestVersion: configuration.modelInputManifestVersion,
                formulaCanonicalizationVersion: configuration.formulaCanonicalizationVersion
            ),
            clock: clock,
            performanceEvents: performanceEvents
        )
    }
}
