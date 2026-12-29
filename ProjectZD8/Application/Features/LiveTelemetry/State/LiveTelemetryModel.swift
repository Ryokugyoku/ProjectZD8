import Foundation
import Observation
import ZD8Domain

/// 応答駆動の取得ループの開始・停止を指示し、その出来事を購読して表示状態へ反映します。
@MainActor
@Observable
final class LiveTelemetryModel {
    /// Platformが描画する現在状態です。
    var state: LiveTelemetryState
    /// 取得開始前に取得対象のPID定義とcapabilityを確定するユースケースです。
    @ObservationIgnored private let prepareAcquisition: PrepareLiveTelemetryAcquisitionUseCase
    /// PIDを1件ずつ送る応答駆動の取得ループです。
    @ObservationIgnored private let acquisitionLoop: LiveTelemetryAcquisitionLoop
    /// 表示順を決める方針です。
    @ObservationIgnored private let pollingPolicy: OBDPIDPollingPolicy
    /// 表示更新の間引きを測る単調時計です。
    @ObservationIgnored private let clock: any MonotonicClockPort
    /// PID取得セッションが終了した原因と終了時刻をLoggingへ通知する処理です。終了時刻が `nil` なら処理した時刻を使います。
    @ObservationIgnored private let sessionDidEnd: @MainActor (ConnectionSessionEndReason, Date?) -> Void
    /// 取得できた取得元付き累積距離をLoggingへ通知する処理です。
    @ObservationIgnored private let distanceDidChange: @MainActor (ConnectionSessionDistanceObservation) -> Void
    /// 車両接続中のシステムスリープ抑止を切り替えるOS境界です。
    @ObservationIgnored private let systemSleepInhibitor: (any VehicleConnectionSystemSleepInhibiting)?
    /// 取得ループの開始・段階の変化・終了を残す診断記録の境界です。未設定なら記録しません。
    @ObservationIgnored private let acquisitionDiagnostics: (any LiveTelemetryAcquisitionDiagnosticsPort)?
    /// 故障コード（DTC）とフリーズフレームを読み取るユースケースです。未注入時は単発読取を提供しません。
    @ObservationIgnored let readDiagnosticTroubleCodes: ReadDiagnosticTroubleCodesUseCase?
    /// 取得対象の確定と取得ループの購読を行うタスクです。
    @ObservationIgnored private var acquisitionTask: Task<Void, Never>?
    /// 実行中の DTC 単発読取タスクです。
    @ObservationIgnored var dtcScanTask: Task<Void, Never>?
    /// 古い取得の出来事を新しい接続状態へ反映しないための世代です。
    @ObservationIgnored private var generation: UInt = 0
    /// 古い DTC スキャン結果を現在の表示状態へ反映しないための世代です。
    @ObservationIgnored var dtcScanGeneration: UInt = 0
    /// 受け付けて終わりを待っている停止の世代です(停止で進めた後の世代)。停止を待っていなければ `nil` です。
    ///
    /// 同じ世代のうちに届いた2つ目の停止は受け付けず、先の停止の理由で取得記録と終了通知を1回だけ終えます。
    @ObservationIgnored private var pendingStopGeneration: UInt?
    /// 取得ループを始めずに終えた(準備の失敗・準備中の取り消し)最も新しい世代です。この世代へは停止の理由を結び付けません。
    @ObservationIgnored private var preparationEndedGeneration: UInt?
    /// 表示更新の間引き状態です。
    @ObservationIgnored private var refreshThrottle = LiveTelemetryDisplayRefreshThrottle()
    /// 初回周回で確定した取得対象です。表示順の基準に使います。
    @ObservationIgnored private var supportedDefinitions: [OBDPIDDefinition] = []
    /// 取得が始まった(最初の取得対象が確定した)時に呼ぶ処理です。現在の世代で1回だけ呼びます。App の配線で設定します。
    @ObservationIgnored var acquisitionDidStart: (@MainActor () -> Void)?
    /// テレメトリ側が既に非アクティブな状態で停止要求を受けた時に呼ぶ処理です。調停役の `.recording` 滞留防止に使います。
    @ObservationIgnored var stopWhenInactiveDidOccur: (@MainActor () -> Void)?
    /// 車両更新による再起動で旧ループ停止完了後・新取得開始前に呼ばれ、接続セッション切替を行う処理です。
    @ObservationIgnored var sessionWillRestartForVehicleUpdate: (@MainActor (LiveTelemetryVehicleContext, Date?) -> Void)?
    /// 現在の取得セッションで受信した応答の件数です。表示状態へは観測値の反映時にまとめて写します。
    @ObservationIgnored private var receivedResponseCount = 0
    /// 現在の停止完了時、または非アクティブ時の停止で前アカウントの取得メモリ状態を消去するかどうかです。
    @ObservationIgnored private var pendingAccountSignOutMemoryClear = false

    /// 初期状態、取得対象の確定、取得ループ、通知先を固定します。
    ///
    /// 責務: 表示状態を取得ループの購読者として結び付けます。
    /// - Parameters:
    ///   - state: Platformへ公開する初期状態。
    ///   - prepareAcquisition: 取得対象のPID定義とcapabilityを確定するユースケース。
    ///   - acquisitionLoop: PIDを1件ずつ送る応答駆動の取得ループ。
    ///   - pollingPolicy: 表示順を決める方針。
    ///   - clock: 表示更新の間引きを測る単調時計。
    ///   - sessionDidEnd: PID取得終了原因と終了時刻(猶予切れでは最後に受信した時刻、それ以外は `nil`)をLoggingへ通知する処理。
    ///   - distanceDidChange: 車種専用PID、Service 01 PID A6、またはPID 31の累積距離をLoggingへ通知する処理。
    ///   - systemSleepInhibitor: 車両接続中だけシステムスリープを抑止する境界。
    ///   - acquisitionDiagnostics: 取得ループの開始・段階の変化・終了を残す診断記録の境界。
    ///   - readDiagnosticTroubleCodes: 故障コードとフリーズフレームを読み取るユースケース。
    init(
        state: LiveTelemetryState,
        prepareAcquisition: PrepareLiveTelemetryAcquisitionUseCase,
        acquisitionLoop: LiveTelemetryAcquisitionLoop,
        pollingPolicy: OBDPIDPollingPolicy = OBDPIDPollingPolicy(),
        clock: any MonotonicClockPort,
        sessionDidEnd: @escaping @MainActor (ConnectionSessionEndReason, Date?) -> Void = { _, _ in },
        distanceDidChange: @escaping @MainActor (ConnectionSessionDistanceObservation) -> Void = { _ in },
        systemSleepInhibitor: (any VehicleConnectionSystemSleepInhibiting)? = nil,
        acquisitionDiagnostics: (any LiveTelemetryAcquisitionDiagnosticsPort)? = nil,
        readDiagnosticTroubleCodes: ReadDiagnosticTroubleCodesUseCase? = nil
    ) {
        self.state = state
        self.prepareAcquisition = prepareAcquisition
        self.acquisitionLoop = acquisitionLoop
        self.pollingPolicy = pollingPolicy
        self.clock = clock
        self.sessionDidEnd = sessionDidEnd
        self.distanceDidChange = distanceDidChange
        self.systemSleepInhibitor = systemSleepInhibitor
        self.acquisitionDiagnostics = acquisitionDiagnostics
        self.readDiagnosticTroubleCodes = readDiagnosticTroubleCodes
    }

    /// 型付き操作を取得ワークフローへ変換します。
    ///
    /// 責務: 1件のLiveTelemetry操作を開始・再開・停止・アプリ状態とリンク状態の通知へ振り分けます。
    /// - Parameter action: Platformから通知された型付き操作。
    func send(_ action: LiveTelemetryAction) {
        switch action {
        case let .startRequested(endpoint, vehicle, adapterProbeEvidence):
            start(using: endpoint, vehicle: vehicle, adapterProbeEvidence: adapterProbeEvidence)
        case .retryRequested:
            retry()
        case .stopRequested:
            stop(reason: .userDisconnected)
        case let .endRequested(reason):
            stop(reason: reason)
        case let .vehicleUpdated(vehicle):
            updateVehicle(vehicle)
        case .backgroundTransitionOccurred, .foregroundTransitionOccurred:
            notifyLifecycleTransition(isBackground: action == .backgroundTransitionOccurred)
        case let .adapterLinkAvailabilityChanged(isAvailable):
            notifyLinkAvailability(isAvailable)
        case .diagnosticTroubleCodesScanRequested, .diagnosticTroubleCodesScanCancelled, .diagnosticTroubleCodesSheetDismissed:
            handleDiagnosticTroubleCodesAction(action)
        }
    }

    /// アプリのバックグラウンド・フォアグラウンド遷移を取得ループへ通知します。
    ///
    /// 責務: 背景遷移時は事前フラッシュ後に通知し、前面復帰時は復帰通知を送ります。
    private func notifyLifecycleTransition(isBackground: Bool) {
        Task { [acquisitionLoop] in
            if isBackground {
                await acquisitionLoop.flush(.backgroundTransition)
                await acquisitionLoop.notify(.backgroundEntered)
            } else {
                await acquisitionLoop.notify(.foregroundEntered)
            }
        }
    }

    /// 直近の接続終端と車両で継続取得を再試行します。
    ///
    /// 責務: 終端と車両が保持されている場合だけ、同じ設定で継続取得を再開します。
    private func retry() {
        guard let endpoint = state.endpoint, let vehicle = state.vehicle else { return }
        start(using: endpoint, vehicle: vehicle, adapterProbeEvidence: state.adapterProbeEvidence)
    }

    /// 接続中に車両登録・型式更新が行われた車両コンテキストへ取得対象を安全に切り替えます。
    ///
    /// 責務: `.idle` へ落とさず `.reading` を維持したまま旧ループ停止完了を待機し、セッション切替コールバック後に
    /// 新車両の PID 定義・capability で取得を再準備・再起動します。
    /// - Parameter vehicle: 更新後の車両コンテキスト。
    private func updateVehicle(_ vehicle: LiveTelemetryVehicleContext) {
        guard state.isConnectionActive, !state.isDisconnecting, let endpoint = state.endpoint, state.vehicle != vehicle else { return }
        let previousTask = acquisitionTask
        if previousTask != nil, preparationEndedGeneration != generation {
            acquisitionLoop.registerStopReason(.superseded, forGeneration: generation)
        }
        previousTask?.cancel()
        acquisitionTask = nil
        generation &+= 1
        let nextGeneration = generation
        state.vehicle = vehicle
        state.phase = .reading
        resetMetricsAndThrottle()
        let adapterProbeEvidence = state.adapterProbeEvidence
        acquisitionTask = Task { [weak self] in
            await self?.restartAcquisitionAfterVehicleUpdate(
                previousTask: previousTask, using: endpoint, vehicle: vehicle,
                adapterProbeEvidence: adapterProbeEvidence, generation: nextGeneration
            )
        }
    }

    /// 観測サンプル・受信件数・間引き状態を初期値へ戻します。
    ///
    /// 責務: 取得開始・車両更新再起動・メモリ消去時のリセット手順を共通化します。
    private func resetMetricsAndThrottle(clearConnectionContext: Bool = false) {
        LiveTelemetrySamplePresentationSupport.resetDisplayMetrics(in: &state, clearConnectionContext: clearConnectionContext)
        receivedResponseCount = 0
        supportedDefinitions = []
        refreshThrottle = LiveTelemetryDisplayRefreshThrottle()
    }

    /// 旧取得ループを完全停止し、接続セッション切替通知後に新車両で取得を再開します。
    ///
    /// 責務: 旧ループと通信資源の停止完了を待機してから新セッション開始と新マニフェスト取得を実行し、不変契約競合を防ぎます。
    private func restartAcquisitionAfterVehicleUpdate(
        previousTask: Task<Void, Never>?,
        using endpoint: OBDConnectionEndpoint,
        vehicle: LiveTelemetryVehicleContext,
        adapterProbeEvidence: AcquisitionAdapterProbeEvidence?,
        generation: UInt
    ) async {
        _ = await previousTask?.value
        let termination = await acquisitionLoop.stop(reason: .superseded)
        await prepareAcquisition.endSession()
        guard self.generation == generation, !Task.isCancelled else {
            endWithoutAcquisitionLoop(generation: generation)
            return
        }
        sessionWillRestartForVehicleUpdate?(vehicle, termination?.sessionEndedAt)
        await acquire(using: endpoint, vehicle: vehicle, adapterProbeEvidence: adapterProbeEvidence, generation: generation)
    }

    /// アダプターとのリンク可用性の変化を取得ループへ通知します。
    ///
    /// 責務: リンク可用性の真偽値を取得ループの起床シグナルへ変換して送信します。
    /// - Parameter isAvailable: 送受信可能なら `true`、切断なら `false`。
    private func notifyLinkAvailability(_ isAvailable: Bool) {
        let signal: LiveTelemetryAcquisitionWakeSignal = isAvailable ? .linkRestored : .linkLost
        Task { [acquisitionLoop] in await acquisitionLoop.notify(signal) }
    }

    /// 指定OBD終端からPID継続取得を開始します。
    ///
    /// 責務: 以前の取得の購読を無効化し(その取得記録は置き換えで終えます)、最新接続のスリープ抑止と取得ループの購読を開始します。
    /// - Parameters:
    ///   - endpoint: OBDアダプターの物理終端。
    ///   - vehicle: 登録済み車両(ID・型式コード)または未登録。
    ///   - adapterProbeEvidence: 取得manifestへ記録するアダプター判定結果。判定していなければ `nil`。
    private func start(
        using endpoint: OBDConnectionEndpoint,
        vehicle: LiveTelemetryVehicleContext,
        adapterProbeEvidence: AcquisitionAdapterProbeEvidence?
    ) {
        let previousTask = acquisitionTask
        if previousTask != nil { acquisitionLoop.registerStopReason(.superseded, forGeneration: generation) }
        previousTask?.cancel()
        generation &+= 1
        let generation = generation
        pendingAccountSignOutMemoryClear = false
        state.endpoint = endpoint
        state.vehicle = vehicle
        state.adapterProbeEvidence = adapterProbeEvidence
        state.phase = .reading
        resetMetricsAndThrottle()
        resetDiagnosticTroubleCodesOnConnectionStart()
        systemSleepInhibitor?.setVehicleConnectionActive(true)
        acquisitionTask = Task { [weak self] in
            _ = await previousTask?.value
            await self?.acquire(using: endpoint, vehicle: vehicle, adapterProbeEvidence: adapterProbeEvidence, generation: generation)
        }
    }

    /// 現在のPID継続取得を停止し、終了完了後に待機状態へ戻します。
    ///
    /// 責務: 停止理由の事前結び付け・二重停止抑止・取得メモリ状態消去（サインアウト時）を一貫して制御します。
    /// - Parameter reason: 停止の理由。取得記録と終了通知の両方へ同じ値を渡します。
    private func stop(reason: ConnectionSessionEndReason) {
        if reason == .accountSignedOut { pendingAccountSignOutMemoryClear = true }
        guard pendingStopGeneration != generation else { return }
        let shouldNotifySessionEnd = acquisitionTask != nil || state.isConnectionActive
        guard shouldNotifySessionEnd else {
            handleInactiveStopDiagnosticCleanup(isAccountSignOut: pendingAccountSignOutMemoryClear)
            if pendingAccountSignOutMemoryClear {
                pendingAccountSignOutMemoryClear = false
                resetMetricsAndThrottle(clearConnectionContext: true)
            }
            stopWhenInactiveDidOccur?()
            return
        }
        let previousTask = acquisitionTask
        let stoppedLoopGeneration = generation
        if previousTask != nil, preparationEndedGeneration != generation {
            acquisitionLoop.registerStopReason(reason, forGeneration: generation)
        }
        let stoppedDTCTask = prepareDiagnosticScanStop(reason: reason)
        previousTask?.cancel(); acquisitionTask = nil
        generation &+= 1; let generation = generation; pendingStopGeneration = generation
        state.phase = .stopping; state.failureKey = nil; state.pauseStatus = nil
        Task { [weak self, acquisitionLoop, prepareAcquisition] in
            _ = await previousTask?.value
            let termination = await acquisitionLoop.stop(reason: reason)
            _ = await stoppedDTCTask?.value
            let loadSummary = await acquisitionLoop.stoppedLoadSummary(forGeneration: stoppedLoopGeneration, termination: termination)
            await prepareAcquisition.endSession()
            guard let self, self.generation == generation else { return }
            self.pendingStopGeneration = nil
            self.finishStop(termination: termination, loadSummary: loadSummary, stopReason: reason, notifiesSessionEnd: shouldNotifySessionEnd)
        }
    }

    /// 停止の完了を表示状態へ反映します。
    ///
    /// 責務: 停止時の記録失敗を成功扱いせず待機状態・終了通知へ変換し、サインアウト時は取得メモリ状態を消去します。
    private func finishStop(
        termination: LiveTelemetryAcquisitionTermination?,
        loadSummary: ConnectionSessionAcquisitionLoadSummary?,
        stopReason: ConnectionSessionEndReason,
        notifiesSessionEnd: Bool
    ) {
        if let termination { recordTermination(termination) }
        if let loadSummary { state.lastAcquisitionLoadSummary = loadSummary }
        applyPendingSamples(force: true)
        systemSleepInhibitor?.setVehicleConnectionActive(false)
        if termination == .recordingFailed {
            state.phase = .failed; state.failureKey = "telemetry.error.read_failed"
            sessionDidEnd(.acquisitionFailed, nil)
        } else {
            state.phase = .idle
            if notifiesSessionEnd {
                sessionDidEnd(termination?.sessionEndReason(stoppedFor: stopReason) ?? stopReason, termination?.sessionEndedAt)
            }
        }
        if pendingAccountSignOutMemoryClear {
            pendingAccountSignOutMemoryClear = false
            resetMetricsAndThrottle(clearConnectionContext: true)
            state.dtcScan = .idle
        }
    }

    /// 取得対象を確定して取得ループを始め、その出来事を購読します。
    ///
    /// 責務: 1世代の取得準備と出来事の購読を行い、古い世代の出来事を捨てます。取得ループを始めずに終える世代
    /// (準備の失敗・準備中の取り消し)は、結び付けた停止の理由を取り出されないまま残さないよう消します。
    /// - Parameters:
    ///   - endpoint: OBDアダプターの物理終端。
    ///   - vehicle: 登録済み車両(ID・型式コード)または未登録。
    ///   - adapterProbeEvidence: 取得manifestへ記録するアダプター判定結果。判定していなければ `nil`。
    ///   - generation: この取得開始時の世代。
    private func acquire(
        using endpoint: OBDConnectionEndpoint,
        vehicle: LiveTelemetryVehicleContext,
        adapterProbeEvidence: AcquisitionAdapterProbeEvidence?,
        generation: UInt
    ) async {
        let prepared: (definitions: [OBDPIDDefinition], capabilities: [ConnectionSessionAcquisitionPIDCapabilityInput])
        do {
            prepared = try await prepareAcquisition.execute(vehicle: vehicle, endpoint: endpoint)
        } catch {
            endWithoutAcquisitionLoop(generation: generation)
            await prepareAcquisition.endSession()
            guard self.generation == generation, !(error is CancellationError) else { return }
            handlePreparationFailure(error)
            return
        }
        guard self.generation == generation, !Task.isCancelled else {
            endWithoutAcquisitionLoop(generation: generation)
            return
        }
        let events = await acquisitionLoop.start(
            LiveTelemetryAcquisitionLoopInput(
                generation: generation, definitions: prepared.definitions, capabilities: prepared.capabilities,
                endpoint: endpoint, adapterProbeEvidence: adapterProbeEvidence
            )
        )
        acquisitionDiagnostics?.acquisitionStarted()
        for await event in events {
            guard self.generation == generation else { return }
            apply(event)
        }
    }

    /// 取得ループを始めずに終えた世代の停止の理由を消し、以後その世代へ理由を結び付けないようにします。
    ///
    /// 責務: 準備の失敗・準備中の取り消しで終えた世代を覚え、既に結び付けた理由を取り出されないまま残さないよう消します。
    /// 待ちを挟まずに行うので、この後に届いた停止はこの世代へ理由を結び付けません。
    /// - Parameter generation: 取得ループを始めなかった世代。
    private func endWithoutAcquisitionLoop(generation: UInt) {
        preparationEndedGeneration = generation
        acquisitionLoop.discardStopReason(forGeneration: generation)
    }

    /// 取得ループの出来事を表示状態へ反映します。
    ///
    /// 責務: 観測は間引いて反映し、取得対象の確定・段階の変化・終了は間引かずに反映します。
    /// 最初の取得対象の確定(取得が実際に始まった時点)で `acquisitionDidStart` を呼びます。
    /// - Parameter event: 取得ループが流した出来事。
    private func apply(_ event: LiveTelemetryAcquisitionEvent) {
        switch event {
        case let .targetsConfirmed(definitions):
            let isFirstConfirmation = supportedDefinitions.isEmpty
            supportedDefinitions = definitions
            state.supportedPIDCount = definitions.count
            state.phase = .loaded
            applyPendingSamples(force: true)
            if isFirstConfirmation { acquisitionDidStart?() }
        case let .sampleDecoded(sample):
            receivedResponseCount += 1
            refreshThrottle.hold(sample)
            if state.phase == .loaded { applyPendingSamples(force: false) }
        case let .phaseChanged(acquisitionPhase):
            acquisitionDiagnostics?.acquisitionPhaseChanged(acquisitionPhase)
            applyPhase(acquisitionPhase)
        case let .loadSummaryUpdated(summary):
            state.lastAcquisitionLoadSummary = summary
        case let .ended(termination):
            recordTermination(termination)
            applyPendingSamples(force: true)
            handleTermination(termination)
        }
    }

    /// 取得ループの段階を表示状態へ反映します。
    ///
    /// 責務: 回復中・一時停止中を `paused` へ、取得中への復帰を確定前なら `reading`、確定後なら `loaded` へ変換します。
    /// - Parameter acquisitionPhase: 取得ループが報告した段階。
    private func applyPhase(_ acquisitionPhase: LiveTelemetryAcquisitionPhase) {
        guard state.phase != .stopping else { return }
        if let pauseStatus = LiveTelemetryPauseStatus(acquisitionPhase) {
            applyPendingSamples(force: true)
            state.pauseStatus = pauseStatus
            state.phase = .paused
            return
        }
        state.pauseStatus = nil
        state.phase = supportedDefinitions.isEmpty ? .reading : .loaded
    }

    /// 保持中の観測をPIDごとの最新値へまとめて反映します。
    ///
    /// 責務: 間引き判定を通った観測、または強制時の全観測で同一PIDの表示値と受信件数を置き換えます。
    /// - Parameter force: 間引き間隔を待たずに反映するかどうか。
    private func applyPendingSamples(force: Bool) {
        let now = clock.nowNanoseconds()
        let samples = force ? refreshThrottle.takeAll(nowNanoseconds: now) : refreshThrottle.takeIfDue(nowNanoseconds: now)
        guard let samples, !samples.isEmpty else { return }
        state.receivedResponseCount = receivedResponseCount
        var latest = Dictionary(state.samples.map { ($0.request, $0) }, uniquingKeysWith: { _, last in last })
        for sample in samples { latest[sample.request] = sample }
        state.samples = LiveTelemetrySamplePresentationSupport.ordered(
            Array(latest.values),
            supportedDefinitions: supportedDefinitions,
            pollingPolicy: pollingPolicy
        )
        notifyDistance(from: samples)
    }

    /// 取得ループの終了理由を表示状態と終了通知へ反映します。
    ///
    /// 責務: 停止以外の終了をスリープ抑止解除済みの終了状態とLogging通知へ変換します。
    /// 猶予切れでは最後に受信した時刻をセッションの終了時刻として通知します。
    /// - Parameter termination: 取得ループの終了理由。
    private func handleTermination(_ termination: LiveTelemetryAcquisitionTermination) {
        guard termination != .stopped else { return }
        acquisitionTask = nil
        state.pauseStatus = nil
        systemSleepInhibitor?.setVehicleConnectionActive(false)
        switch termination {
        case .stopped:
            return
        case .gracePeriodExpired(.responseStall, _):
            state.phase = .idle
            state.failureKey = "telemetry.disconnected.no_response"
        case .gracePeriodExpired(.linkLost, _):
            state.phase = .idle
            state.failureKey = "telemetry.disconnected.connection_lost"
        case .recordingFailed:
            state.phase = .failed
            state.failureKey = "telemetry.error.read_failed"
        }
        sessionDidEnd(termination.sessionEndReason, termination.sessionEndedAt)
    }

    /// 取得ループの終了理由を診断記録へ渡します。
    ///
    /// 責務: 終了理由を停止・猶予切れ(原因つき)・記録失敗の記録へ振り分けます。最後に受信した時刻は渡しません。
    /// 現在世代の `ended` の出来事と、停止の指示で `stop()` が返した終了理由の両方から呼びます。
    /// 停止の指示で世代が進むと以後の出来事は捨てられ、ループ側も終了済みなら `stop()` が `nil` を返すため、同じ終了を二重には記録しません。
    /// - Parameter termination: 取得ループの終了理由。
    private func recordTermination(_ termination: LiveTelemetryAcquisitionTermination) {
        switch termination {
        case .stopped: acquisitionDiagnostics?.acquisitionStopped()
        case let .gracePeriodExpired(cause, _): acquisitionDiagnostics?.acquisitionGracePeriodExpired(cause: cause)
        case .recordingFailed: acquisitionDiagnostics?.acquisitionRecordingFailed()
        }
    }

    /// 取得対象を確定できなかった失敗を表示状態へ反映します。
    ///
    /// 責務: 1件の準備エラーをスリープ抑止解除済みの失敗状態とLogging通知へ変換します。
    /// - Parameter error: 取得対象の確定で送出されたエラー。
    private func handlePreparationFailure(_ error: Error) {
        acquisitionTask = nil
        systemSleepInhibitor?.setVehicleConnectionActive(false)
        let outcome = LiveTelemetrySamplePresentationSupport.preparationFailureOutcome(for: error)
        state.phase = outcome.phase
        state.failureKey = outcome.failureKey
        sessionDidEnd(outcome.endReason, nil)
    }

    /// PID観測一覧から優先順位が最も高い累積距離をLoggingへ通知します。
    ///
    /// 責務: 1回分のPID観測を車種専用距離、A6、PID 31の優先順で取得元付き累積距離通知へ変換します。
    /// - Parameter samples: 今回反映した数値化済みPID観測。受信順に並びます。
    private func notifyDistance(from samples: [OBDPIDSample]) {
        guard let candidate = LiveTelemetrySamplePresentationSupport.distanceObservation(from: samples) else { return }
        distanceDidChange(candidate)
    }
}
