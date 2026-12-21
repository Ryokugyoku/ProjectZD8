import Foundation
import ZD8Domain

/// 手動接続と常駐リンク監視の両方から記録を始め、常駐リンク監視へ記録の終了を必ず1回返す調停役です。
///
/// 常駐リンク監視の記録制御ポートを実装します。LiveTelemetry と常駐リンク監視の具象型には依存せず、
/// テレメトリの開始・停止と監視への終了通知は、生成後に App が設定するクロージャで行います。
@MainActor
final class VehicleRecordingCoordinator: AdapterLinkRecordingControlPort {
    /// BG起動直後の認証復元(`.checkingSession`)確定待ちの上限(3秒)です。
    private static let authenticationWaitLimitNanoseconds: UInt64 = 3_000_000_000
    /// BG起動直後の車両一覧(`.loading`)完了待ちの上限(5秒)です。
    private static let vehicleLoadWaitLimitNanoseconds: UInt64 = 5_000_000_000
    /// 準備完了待機の確認間隔(50ミリ秒)です。
    private static let readinessPollIntervalNanoseconds: UInt64 = 50_000_000

    /// 常駐リンク監視から依頼された記録の段階です。
    private(set) var phase: VehicleRecordingCoordinatorPhase = .idle

    /// 手動接続がアダプターを使っている段階です。
    private(set) var manualAdapterUse: VehicleRecordingManualAdapterUse = .idle

    /// 直近の登録済み車両の照合で発生したエラーです。照合に成功するたびに `nil` へ戻ります。
    ///
    /// 照合に失敗した場合も記録は車両なし(観測VINあり)で続けます。失敗はこの値と診断記録に残します。
    private(set) var lastVehicleLookupError: (any Error)?

    /// 直近に常駐リンク監視からの記録開始要求を断った理由です。開始へ進んだ要求が来るたびに `nil` へ戻ります。
    private(set) var lastStartDeclineReason: VehicleRecordingStartDeclineReason?

    /// 記録開始要求でテレメトリを開始する処理です。未設定の場合、常駐リンクからの記録は開始失敗になります。
    var startTelemetry: (@MainActor (VehicleRecordingStartRequest) -> Void)?

    /// 進行中のテレメトリを、保存すべき終了理由を付けて停止する処理です。停止後のテレメトリ終了は `telemetryDidEnd(reason:)` で受け取ります。
    ///
    /// ユーザーの[切断]とは別の経路です(引数がユーザー切断になることはありません)。
    var stopTelemetry: (@MainActor (ConnectionSessionEndReason) -> Void)?

    /// テレメトリが現在アクティブかどうかを返す処理です。`stopTelemetry` 呼び出し時に既に非アクティブだった場合の滞留防止に使います。
    var isTelemetryActive: (@MainActor () -> Bool)?

    /// 常駐リンク監視から依頼された記録中に、リンクの可用性の変化をテレメトリへ伝える処理です。
    /// 引数はリンクが送受信できる状態へ戻ったら `true`、切れたら `false` です。
    var telemetryLinkAvailabilityDidChange: (@MainActor (Bool) -> Void)?

    /// 常駐リンク監視へ記録の終了を返す処理です(`AdapterLinkSupervisionUseCase.recordingDidFinish(endReason:)` を結び付けます)。
    /// 引数は記録中から終わった時のテレメトリ終了理由で、記録が始まらなかった・辞退した・手動記録に置き換えた場合は `nil` です。
    var supervisedRecordingDidFinish: (@MainActor (ConnectionSessionEndReason?) -> Void)?

    /// 常駐リンク監視から依頼された記録の開始が確定したことを監視へ伝える処理です(`AdapterLinkSupervisionUseCase.recordingDidStart()` を結び付けます)。
    var supervisedRecordingDidStart: (@MainActor () -> Void)?

    /// 手動接続がアダプターを使い始めたことを常駐リンク監視へ伝える処理です(`externalAdapterUseDidBegin()` を結び付けます)。
    var manualAdapterUseDidBegin: (@MainActor () -> Void)?

    /// 手動接続がアダプターを使い終えたことを終了理由と接続終端とともに常駐リンク監視へ伝える処理です(`externalAdapterUseDidEnd(recordingEndReason:endpoint:)` を結び付けます)。
    var manualAdapterUseDidEnd: (@MainActor (ConnectionSessionEndReason?, OBDConnectionEndpoint?) -> Void)?

    /// 接続セッション側の開始手順です。
    private let startSession: StartVehicleRecordingSessionUseCase

    /// リポジトリからVINおよびOBD識別子に一致する登録済み車両を取得する処理です。
    private let lookupVehicle: @MainActor (_ vin: String?, _ obdIdentifier: String?) async throws -> VehicleProfile?

    /// 読込済みの車両一覧を返す処理です。未読込なら `nil` を返し、リポジトリ取得へフォールバックします。
    private let loadedVehicles: @MainActor () -> [VehicleProfile]?

    /// 認証状態が復元確認中(`.checkingSession`)かどうかを返す処理です。
    private let isAuthenticationChecking: @MainActor () -> Bool

    /// 車両一覧が読込中(`.loading`)かどうかを返す処理です。
    private let isVehicleLoading: @MainActor () -> Bool

    /// 待機上限の計測に使う単調時計の現在値(ナノ秒)を返す処理です。
    private let monotonicNowNanoseconds: @MainActor () -> UInt64

    /// 指定ナノ秒だけ非同期待機する処理です。サスペンド耐性のある単調時計で待機します。
    private let sleepNanoseconds: @Sendable (UInt64) async throws -> Void

    /// 共通の車両識別子照合ポリシーです。
    private let matchingPolicy = VehicleConnectionMatchingPolicy()

    /// 照合中の依頼を識別する世代です。停止や置き換えで進め、古い照合結果を捨てます。
    private var lookupGeneration: UInt64 = 0

    /// 進行中の車両照合です。
    private var lookupTask: Task<Void, Never>?

    /// 手動接続で現在使用しているOBD接続終端です。
    private var manualEndpoint: OBDConnectionEndpoint?

    /// 開始拒否と照合失敗を診断記録へ残す境界です。`nil` なら出力しません(状態には残ります)。
    private let diagnostics: (any VehicleRecordingDiagnosticsPort)?

    /// 接続セッションの開始手順・車両照合・BG準備待機を注入して生成します。
    ///
    /// 責務: 記録開始とBG起動時の認証・車両読込待機・照合に使う依存関係を固定します。出力のクロージャは生成後に設定します。
    /// - Parameters:
    ///   - startSession: 接続セッション側の開始手順。
    ///   - lookupVehicle: 読込済み車両が使えない時にVIN・OBD識別子で保存先から照合するフォールバック処理。
    ///   - loadedVehicles: 読込済みの登録車両一覧を返す処理。未読込なら `nil`。
    ///   - isAuthenticationChecking: 認証状態が `.checkingSession` かどうかを返す処理。
    ///   - isVehicleLoading: 車両一覧が `.loading` かどうかを返す処理。
    ///   - monotonicClock: 待機上限の計測に使う単調時計。省略時は `CLOCK_MONOTONIC` を参照します。
    ///   - sleepNanoseconds: 準備待機の非同期スリープ。省略時は `ContinuousClock` で待機します。
    ///   - diagnostics: 開始拒否と照合失敗の診断記録先。既定は出力なし。
    init(
        startSession: StartVehicleRecordingSessionUseCase,
        lookupVehicle: @escaping @MainActor (_ vin: String?, _ obdIdentifier: String?) async throws -> VehicleProfile?,
        loadedVehicles: @escaping @MainActor () -> [VehicleProfile]? = { nil },
        isAuthenticationChecking: @escaping @MainActor () -> Bool = { false },
        isVehicleLoading: @escaping @MainActor () -> Bool = { false },
        monotonicClock: (any MonotonicClockPort)? = nil,
        sleepNanoseconds: (@Sendable (UInt64) async throws -> Void)? = nil,
        diagnostics: (any VehicleRecordingDiagnosticsPort)? = nil
    ) {
        self.startSession = startSession
        self.lookupVehicle = lookupVehicle
        self.loadedVehicles = loadedVehicles
        self.isAuthenticationChecking = isAuthenticationChecking
        self.isVehicleLoading = isVehicleLoading
        monotonicNowNanoseconds = monotonicClock.map { clock in { clock.nowNanoseconds() } }
            ?? { clock_gettime_nsec_np(CLOCK_MONOTONIC) }
        self.sleepNanoseconds = sleepNanoseconds ?? { nanoseconds in
            try await Task.sleep(for: .nanoseconds(nanoseconds), clock: .continuous)
        }
        self.diagnostics = diagnostics
    }

    /// 接続セッションの開始手順とVIN照合のみを注入して生成する互換イニシャライザです。
    ///
    /// 責務: 従来のVIN単位照合クロージャを新しい照合イニシャライザへ橋渡しします。
    /// - Parameters:
    ///   - startSession: 接続セッション側の開始手順。
    ///   - findVehicle: VINに一致するサインイン中アカウントの登録済み車両を返す処理。
    ///   - diagnostics: 開始拒否と照合失敗の診断記録先。既定は出力なし。
    convenience init(
        startSession: StartVehicleRecordingSessionUseCase,
        findVehicle: @escaping @MainActor (String?) async throws -> VehicleProfile?,
        diagnostics: (any VehicleRecordingDiagnosticsPort)? = nil
    ) {
        self.init(
            startSession: startSession,
            lookupVehicle: { vin, _ in try await findVehicle(vin) },
            diagnostics: diagnostics
        )
    }

    /// 手動接続の車両識別がアダプターへ接続し始めることを受け取ります。
    ///
    /// 責務: 手動接続がアダプターを使っていなければ、使い始めたことを常駐リンク監視へ1回伝えます。手動の記録中なら何もしません。
    func manualConnectionIdentificationWillBegin() {
        guard manualAdapterUse == .idle else { return }
        manualAdapterUse = .identifying
        manualAdapterUseDidBegin?()
    }

    /// 手動接続の車両識別が終わったことを受け取ります(成功・失敗・登録確認待ちのすべて)。
    ///
    /// 責務: 識別の直後に記録を始めなかった場合だけ、使い終えたことを常駐リンク監視へ1回伝えます。
    func manualConnectionIdentificationDidEnd() {
        guard manualAdapterUse == .identifying else { return }
        endManualAdapterUse(recordingEndReason: nil)
    }

    /// 手動接続で識別した車両(登録済み、または未登録で車両なし)の記録を始めます。
    ///
    /// 責務: 常駐リンク監視から依頼された記録があれば終了扱いにし、手動のアダプター使用と使用終端を記録中にしてから、
    /// セッションの有無に関係なくテレメトリを始めます。テレメトリを始められなければ使用を終えます。
    /// - Parameter request: 手動接続の記録開始要求。
    func startManualRecording(_ request: VehicleRecordingStartRequest) {
        endSupervisedRecordingForReplacement()
        if manualAdapterUse == .idle {
            manualAdapterUseDidBegin?()
        }
        manualAdapterUse = .recording
        manualEndpoint = request.endpoint
        if !begin(request, requirement: .optional) {
            endManualAdapterUse(recordingEndReason: nil)
        }
    }

    /// 常駐リンク監視からの記録開始要求を受け取ります。
    ///
    /// 責務: 他の記録が進行中なら開始せず終了を返し、そうでなければBG準備完了を待ってVIN/OBD識別子で登録済み車両を照合してから記録を始めます。
    /// - Parameter request: 接続終端・読み取ったVIN/OBD識別子・アダプター判定結果。
    func requestRecordingStart(_ request: AdapterLinkRecordingStartRequest) {
        guard phase == .idle else {
            declineRecordingStart(.coordinatorBusy(phase))
            return
        }
        guard !startSession.hasActiveSession else {
            declineRecordingStart(.anotherSessionActive)
            return
        }
        lastStartDeclineReason = nil
        phase = .resolvingVehicle
        lookupGeneration &+= 1
        let generation = lookupGeneration
        lookupTask = Task { [weak self] in
            guard let self else { return }
            let result: Result<VehicleProfile?, any Error>
            do {
                result = .success(try await resolveVehicle(for: request))
            } catch {
                result = .failure(error)
            }
            vehicleLookupDidFinish(result, for: request, generation: generation)
        }
    }

    /// 常駐リンク監視からの記録停止要求を受け取ります。
    ///
    /// 責務: 待機中や照合中なら即時に監視へ終了を返して `.finishing` 滞留を防ぎ、記録中なら停止理由の終了理由でテレメトリを停止します。
    /// テレメトリが既に非アクティブで終了通知が返らない場合も確実に終了を返します。
    /// - Parameter reason: 停止の理由。保存する終了理由へ写してテレメトリへ渡します。
    func requestRecordingStop(reason: AdapterLinkRecordingStopReason) {
        switch phase {
        case .idle:
            notifySupervisedRecordingFinished(endReason: nil)
        case .resolvingVehicle:
            cancelVehicleLookup()
            phase = .idle
            notifySupervisedRecordingFinished(endReason: nil)
        case .recording:
            guard let stopTelemetry else {
                phase = .idle
                notifySupervisedRecordingFinished(endReason: nil)
                return
            }
            stopTelemetry(reason.sessionEndReason)
            if phase == .recording, let isTelemetryActive, !isTelemetryActive() {
                phase = .idle
                notifySupervisedRecordingFinished(endReason: nil)
            }
        }
    }

    /// 常駐リンク監視から、記録中のリンク可用性の変化を受け取ります。
    ///
    /// 責務: 常駐リンク監視から依頼された記録中の時だけ、変化をテレメトリへ伝えます。手動接続の記録・照合中・待機中は何もしません。
    /// - Parameter isAvailable: リンクが送受信できる状態へ戻ったら `true`、切れたら `false`。
    func recordingLinkAvailabilityDidChange(isAvailable: Bool) {
        guard phase == .recording else { return }
        telemetryLinkAvailabilityDidChange?(isAvailable)
    }

    /// テレメトリの取得が始まった(取得対象が確定した)ことを受け取ります。
    ///
    /// 責務: 常駐リンク監視から依頼された記録中(接続セッションを作成してテレメトリを始めた後)の時だけ、開始の確定を監視へ伝えます。
    /// 手動接続の記録・照合中・待機中(既に終わった記録の古い通知を含む)は何もしません。
    func telemetryDidStart() {
        guard phase == .recording else { return }
        supervisedRecordingDidStart?()
    }

    /// テレメトリが終了したことを受け取ります(終了理由を問わず、テレメトリの終了通知ごとに呼びます)。
    ///
    /// 責務: 常駐リンク監視から依頼された記録の終了であれば終了理由とともに監視へ終了を1回だけ返し、
    /// 手動接続で始めた記録の終了であれば終了理由と終端とともに手動のアダプター使用を終えたことを1回伝えます。
    /// - Parameter reason: テレメトリの終了理由。
    func telemetryDidEnd(reason: ConnectionSessionEndReason) {
        if phase == .recording {
            phase = .idle
            notifySupervisedRecordingFinished(endReason: reason)
        } else if manualAdapterUse == .recording {
            endManualAdapterUse(recordingEndReason: reason)
        }
    }

    /// テレメトリ側が既に非アクティブな状態で停止要求を受けたことを受け取り、調停役の `.recording` 滞留を解消します。
    ///
    /// 責務: 進行中とみなしていた監視記録が既に終わっていた場合に `phase` を待機へ戻し、監視へ終了を返します。
    func telemetryDidFinishWhileInactive() {
        guard phase == .recording else { return }
        phase = .idle
        notifySupervisedRecordingFinished(endReason: nil)
    }

    /// BG起動直後の認証・車両一覧の準備完了を上限付きで待ってから、車両を照合します。
    ///
    /// 責務: 認証復元(`.checkingSession`)を最大3秒、車両読込(`.loading`)を最大5秒待ち、
    /// 読込済み車両があれば共通照合ポリシーで照合し、未読込ならリポジトリ取得へフォールバックします。
    /// - Parameter request: 読み取ったVINとOBD識別子を含む記録開始要求。
    /// - Returns: 一致した登録済み車両。未一致または該当識別子なしなら `nil`。
    /// - Throws: フォールバック時のリポジトリ読込エラーまたは取消エラー。
    private func resolveVehicle(for request: AdapterLinkRecordingStartRequest) async throws -> VehicleProfile? {
        try await waitUntilReady(limitNanoseconds: Self.authenticationWaitLimitNanoseconds, isWaiting: isAuthenticationChecking)
        try await waitUntilReady(limitNanoseconds: Self.vehicleLoadWaitLimitNanoseconds, isWaiting: isVehicleLoading)
        try Task.checkCancellation()
        if let vehicles = loadedVehicles() {
            return matchingPolicy.matchVehicle(vin: request.vin, obdIdentifier: request.obdIdentifier, in: vehicles)
        }
        return try await lookupVehicle(request.vin, request.obdIdentifier)
    }

    /// 準備条件が解消するまで単調時計の上限付きで待機します。
    ///
    /// 責務: サスペンド耐性のある単調時刻経過を測りながら、条件が真の間だけ上限までポーリング待機します。
    /// - Parameters:
    ///   - limitNanoseconds: 最大待機時間(ナノ秒)。
    ///   - isWaiting: 待機を続けるべきかどうかを返す判定処理。
    /// - Throws: タスク取消時のエラー。
    private func waitUntilReady(
        limitNanoseconds: UInt64,
        isWaiting: @MainActor () -> Bool
    ) async throws {
        guard isWaiting() else { return }
        let started = monotonicNowNanoseconds()
        while isWaiting() {
            try Task.checkCancellation()
            let elapsed = monotonicNowNanoseconds() &- started
            if elapsed >= limitNanoseconds { return }
            let remaining = limitNanoseconds - elapsed
            try await sleepNanoseconds(min(Self.readinessPollIntervalNanoseconds, remaining))
        }
    }

    /// 車両照合の結果から記録を始めます。
    ///
    /// 責務: 古い世代の結果を捨て、照合結果の車両(失敗時は車両なし)でセッション必須の記録開始を試みます。
    /// - Parameters:
    ///   - result: 照合結果。
    ///   - request: 常駐リンク監視からの記録開始要求。
    ///   - generation: 照合を始めた時の世代。
    private func vehicleLookupDidFinish(
        _ result: Result<VehicleProfile?, any Error>,
        for request: AdapterLinkRecordingStartRequest,
        generation: UInt64
    ) {
        guard generation == lookupGeneration, phase == .resolvingVehicle else { return }
        lookupTask = nil
        let vehicle: VehicleProfile?
        switch result {
        case let .success(found):
            lastVehicleLookupError = nil
            vehicle = found
        case let .failure(error):
            lastVehicleLookupError = error
            diagnostics?.vehicleLookupFailed(error)
            vehicle = nil
        }
        if begin(.residentLink(request, vehicle: vehicle), requirement: .required) {
            phase = .recording
        } else {
            phase = .idle
            notifySupervisedRecordingFinished(endReason: nil)
        }
    }

    /// 接続セッションを準備してテレメトリを始めます。
    ///
    /// 責務: テレメトリの開始手段とセッションの要件を確かめ、満たす時だけテレメトリを始めます。
    /// - Parameters:
    ///   - request: 記録開始要求。
    ///   - requirement: セッションを開始できなかった時の方針。
    /// - Returns: テレメトリを始めたら `true`。
    private func begin(_ request: VehicleRecordingStartRequest, requirement: VehicleRecordingSessionRequirement) -> Bool {
        guard let startTelemetry else { return false }
        let hasSession = startSession.execute(request)
        guard hasSession || requirement == .optional else { return false }
        startTelemetry(request)
        return true
    }

    /// 手動接続の開始で置き換えられる、常駐リンク監視から依頼された記録を終了扱いにします。
    ///
    /// 責務: 照合中なら照合を捨て、記録中ならテレメトリの置き換えを待たずに監視へ終了を返します。
    private func endSupervisedRecordingForReplacement() {
        guard phase != .idle else { return }
        cancelVehicleLookup()
        phase = .idle
        notifySupervisedRecordingFinished(endReason: nil)
    }

    /// 進行中の車両照合を捨てます。
    ///
    /// 責務: 世代を進めて照合結果が反映されないようにし、照合タスクをキャンセルします。
    private func cancelVehicleLookup() {
        lookupGeneration &+= 1
        lookupTask?.cancel()
        lookupTask = nil
    }

    /// 常駐リンク監視からの記録開始要求を断ります。
    ///
    /// 責務: 理由を状態と診断記録へ残し、何も始めずに監視へ終了を返します。
    /// - Parameter reason: 断った理由。
    private func declineRecordingStart(_ reason: VehicleRecordingStartDeclineReason) {
        lastStartDeclineReason = reason
        diagnostics?.recordingStartDeclined(reason)
        notifySupervisedRecordingFinished(endReason: nil)
    }

    /// 手動のアダプター使用を終えます。
    ///
    /// 責務: 段階を `idle` へ戻して保持終端を解放し、終了理由と接続終端を常駐リンク監視へ伝えます。
    /// - Parameter recordingEndReason: 手動記録の終了理由。識別のみまたは未記録時は `nil`。
    private func endManualAdapterUse(recordingEndReason: ConnectionSessionEndReason?) {
        let endpoint = manualEndpoint
        manualAdapterUse = .idle
        manualEndpoint = nil
        manualAdapterUseDidEnd?(recordingEndReason, endpoint)
    }

    /// 常駐リンク監視へ記録の終了を返します。
    ///
    /// 責務: 設定済みの終了通知先を終了理由つきで1回呼びます。
    /// - Parameter endReason: 記録中から終わった時のテレメトリ終了理由。それ以外は `nil`。
    private func notifySupervisedRecordingFinished(endReason: ConnectionSessionEndReason?) {
        supervisedRecordingDidFinish?(endReason)
    }
}
