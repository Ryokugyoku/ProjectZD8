import Foundation
import ZD8Domain

/// 接続セッション正本とPID継続取得の状態変化・前面復帰を受け、記録中の常時表示(Live Activity)を開始・更新・終了します。
///
/// - 開始はアプリが前面の時だけです。バックグラウンドで始まった記録は、次の前面復帰で表示します。
/// - バックグラウンド遷移競合等で開始が一時失敗した場合は、前面下での状態変化時に最短5秒間隔・1回の前面滞在につき1回まで自動再試行し、
///   連続失敗時は次回の前面復帰まで待機します。許可不足(`.notAuthorized`)時は前面復帰時のみ再確認します。
/// - 開始・更新には有効期限を付け、更新が途絶えた表示はシステムが古い扱いにします。
/// - 記録中でない起動・前面復帰では、前回のプロセスが残した表示を片付けます。
/// - システムに表示を閉じられても(8時間上限等)記録は止めず、次の前面復帰で表示し直します。
/// - 取得が待機(`idle`)か失敗(`failed`)へ移ったら最終内容を出して閉じ、システム上の残留表示も掃討して表示用の車両写真を消します。
/// - 表示・写真の失敗はすべて診断へ残し、記録処理へは波及させません。
@MainActor
final class RecordingSessionActivityUseCase {
    /// 一時的な開始失敗後に前面下で自動再試行する最短間隔(5秒)です。
    private static let startRetryMinimumIntervalNanoseconds: UInt64 = 5_000_000_000

    /// 常時表示の境界です。
    private let activity: any SessionActivityPort
    /// 境界への操作の直列化と、セッションの世代による古い操作の破棄です。
    private let operations: RecordingSessionActivityOperationSequencer
    /// 表示用の車両写真を置く境界です。
    private let photos: any SessionActivityVehiclePhotoPort
    /// 失敗を残す診断記録です。
    private let diagnostics: any RecordingSessionActivityDiagnosticsPort
    /// 表示の開始・終了を残す診断記録です。未設定なら記録しません。
    private let lifecycleDiagnostics: (any RecordingSessionActivityLifecycleDiagnosticsPort)?
    /// 現在時刻を返す処理です。
    private let now: @MainActor () -> Date
    /// 再試行間隔を測る単調時計の現在値(ナノ秒)を返す処理です。
    private let monotonicNowNanoseconds: @MainActor () -> UInt64
    /// アプリがいま前面(操作可能)かどうかを返す処理です。
    private let isForeground: @MainActor () -> Bool
    /// 登録済み車両のプロフィールを返す処理です。見つからなければ `nil` を返します。
    private let vehicleProfile: @MainActor (VehicleID) -> VehicleProfile?
    /// 表示更新の間引きです。セッションごとに作り直します。
    private var throttle = RecordingSessionActivityUpdateThrottle()
    /// セッション中の項目別最大値の集計器です。表示更新の間引きとは独立に、受け取った観測をすべて集計します。
    private var maximumTracker = RecordingSessionActivityMaximumTracker()
    /// 直近に受け取った統合入力です。
    private var latestInput = RecordingSessionActivityInput()
    /// 記録中のセッションの表示情報です。記録中でなければ `nil` です。
    private var session: RecordingSessionActivitySession?
    /// 現在実行中(待機中含む)の開始操作の世代です。
    private var inFlightStartGeneration: RecordingSessionActivityOperationSequencer.Generation?
    /// 一時的な開始失敗により自動再試行が必要かどうかです。
    private var needsStartRetry = false
    /// 直近の開始失敗種別です。
    private var lastStartFailureKind: RecordingSessionActivityStartFailureKind?
    /// 直近に開始を試行した単調時刻(ナノ秒)です。
    private var lastStartAttemptNanoseconds: UInt64?
    /// 現在の前面滞在中に自動再試行が連続失敗した回数です。前面復帰で0に戻します。
    private var consecutiveRetryFailuresInForeground = 0

    /// 境界・時刻・前面状態・車両の参照先を固定して生成します。
    ///
    /// 責務: 常時表示の制御に必要な副作用をすべて注入で受け取ります。
    /// - Parameters:
    ///   - activity: 常時表示の境界。
    ///   - photos: 表示用の車両写真を置く境界。
    ///   - diagnostics: 失敗を残す診断記録。
    ///   - now: 現在時刻を返す処理。
    ///   - monotonicClock: 再試行間隔の計測に使う単調時計。省略時は `CLOCK_MONOTONIC` を参照します。
    ///   - isForeground: アプリがいま前面かどうかを返す処理。
    ///   - vehicleProfile: 登録済み車両のプロフィールを返す処理。
    ///   - lifecycleDiagnostics: 表示の開始・終了を残す診断記録。
    init(
        activity: any SessionActivityPort,
        photos: any SessionActivityVehiclePhotoPort,
        diagnostics: any RecordingSessionActivityDiagnosticsPort,
        now: @escaping @MainActor () -> Date = { Date() },
        monotonicClock: (any MonotonicClockPort)? = nil,
        isForeground: @escaping @MainActor () -> Bool,
        vehicleProfile: @escaping @MainActor (VehicleID) -> VehicleProfile?,
        lifecycleDiagnostics: (any RecordingSessionActivityLifecycleDiagnosticsPort)? = nil
    ) {
        self.activity = activity
        operations = RecordingSessionActivityOperationSequencer(activity: activity, diagnostics: diagnostics, now: now)
        self.photos = photos
        self.diagnostics = diagnostics
        self.now = now
        monotonicNowNanoseconds = monotonicClock.map { clock in { clock.nowNanoseconds() } }
            ?? { clock_gettime_nsec_np(CLOCK_MONOTONIC) }
        self.isForeground = isForeground
        self.vehicleProfile = vehicleProfile
        self.lifecycleDiagnostics = lifecycleDiagnostics
    }

    /// 境界へ受け付けた操作がすべて終わるまで待ちます。
    ///
    /// 責務: 呼び出し時点までに受け付けた開始・更新・終了・片付けの完了を待てるようにします。
    func waitForPendingOperations() async {
        await operations.waitForPendingOperations()
    }

    /// セッション正本と取得状態の統合入力の変化を表示へ反映します。
    ///
    /// 責務: 記録の開始・継続・終了を判定し、表示の開始(前面時のみ・一時失敗時は間引き再試行)・間引いた更新・最終内容での終了へ変換します。
    /// - Parameter input: セッション正本とテレメトリ指標を統合した最新入力。
    func inputDidChange(_ input: RecordingSessionActivityInput) {
        latestInput = input
        guard input.isConnectionActive else {
            maximumTracker.record(input.samples)
            finishSessionIfNeeded()
            return
        }
        if session == nil {
            beginSession()
            maximumTracker.record(input.samples)
            return
        }
        if let sessionStartedAt = input.sessionStartedAt {
            session?.startedAt = sessionStartedAt
        }
        maximumTracker.record(input.samples)
        let vehicleChanged = refreshVehicleIfNeeded()
        if !activity.isPresenting {
            retryStartInForegroundIfDue()
            return
        }
        guard let content = makeContent(), let generation = operations.currentGeneration else { return }
        if vehicleChanged {
            _ = throttle.admit(content, at: now())
            operations.enqueueUpdate(content, generation: generation)
            return
        }
        guard throttle.admit(content, at: now()) else { return }
        operations.enqueueUpdate(content, generation: generation)
    }

    /// アプリが起動したことを表示へ反映します。起動時に1回だけ呼びます(背面での起動を含む)。
    ///
    /// 責務: 記録中でなければ、前回のプロセスが残した表示の片付けを受け付けます。
    func appDidLaunch() {
        endOrphanedPresentationsIfIdle()
    }

    /// アプリが前面へ戻ったことを表示へ反映します。
    ///
    /// 責務: 前面滞在中の連続失敗カウントを戻し、記録中でなければ残った表示の片付けを、記録中で表示が出ていなければ表示開始を受け付けます。
    func appDidEnterForeground() {
        consecutiveRetryFailuresInForeground = 0
        guard session != nil else {
            endOrphanedPresentationsIfIdle()
            return
        }
        guard !activity.isPresenting else { return }
        startPresentation(isAutomaticRetry: false)
    }

    /// 記録中でなければ、前回のプロセスが残した表示の片付けを受け付けます。
    ///
    /// 責務: 記録中のセッションが無い時だけ、片付けを他の操作と同じ列へ並べます。
    private func endOrphanedPresentationsIfIdle() {
        guard session == nil else { return }
        operations.enqueueOrphanCleanup()
    }

    /// 新しい記録セッションの表示情報を作り、前面なら表示を開始します。
    ///
    /// 責務: セッション正本の開始時刻・車両・写真を確定し、世代と間引きを初期化して、前面の時だけ表示開始を受け付けます。
    private func beginSession() {
        session = RecordingSessionActivitySession(startedAt: latestInput.sessionStartedAt ?? now())
        operations.beginSession()
        resetRetryState()
        maximumTracker.reset()
        throttle = RecordingSessionActivityUpdateThrottle()
        _ = refreshVehicleIfNeeded()
        guard isForeground() else { return }
        startPresentation(isAutomaticRetry: false)
    }

    /// 一時的な開始失敗後の自動再試行条件を満たす場合に表示開始を試みます。
    ///
    /// 責務: 前面中・未提示・非許可不足・未実行中・連続失敗未発生・単調時計で最短5秒経過のすべてを満たす時だけ再試行します。
    private func retryStartInForegroundIfDue() {
        guard needsStartRetry,
              lastStartFailureKind != .notAuthorized,
              inFlightStartGeneration == nil,
              consecutiveRetryFailuresInForeground == 0,
              isForeground() else { return }
        let currentMonotonic = monotonicNowNanoseconds()
        if let lastStartAttemptNanoseconds,
           currentMonotonic &- lastStartAttemptNanoseconds < Self.startRetryMinimumIntervalNanoseconds {
            return
        }
        startPresentation(isAutomaticRetry: true)
    }

    /// 現在の内容で表示開始を受け付けます。
    ///
    /// 責務: 開始する内容を送信済みとして間引きへ記録し、開始成功・失敗・見送りそれぞれの状態を世代安全に更新します。
    /// - Parameter isAutomaticRetry: 状態変化による自動再試行かどうか。
    private func startPresentation(isAutomaticRetry: Bool) {
        guard let content = makeContent(),
              let generation = operations.currentGeneration,
              inFlightStartGeneration != generation else { return }
        inFlightStartGeneration = generation
        lastStartAttemptNanoseconds = monotonicNowNanoseconds()
        throttle = RecordingSessionActivityUpdateThrottle()
        _ = throttle.admit(content, at: now())
        let lifecycleDiagnostics = lifecycleDiagnostics
        operations.enqueueStart(
            content,
            generation: generation,
            didStart: { [weak self] in
                self?.handleStartSucceeded(generation: generation)
                lifecycleDiagnostics?.activityStarted()
            },
            didFail: { [weak self] kind in
                self?.handleStartFailed(kind: kind, generation: generation, isAutomaticRetry: isAutomaticRetry)
            },
            didSkip: { [weak self] in
                self?.clearInFlightGenerationIfMatching(generation)
            }
        )
    }

    /// 開始成功時の再試行状態を解消します。
    ///
    /// 責務: 実行中世代を解放し、現在の世代が続いていれば再試行フラグをすべて初期化します。
    /// - Parameter generation: 成功した操作の世代。
    private func handleStartSucceeded(generation: RecordingSessionActivityOperationSequencer.Generation) {
        clearInFlightGenerationIfMatching(generation)
        guard operations.isLive(generation) else { return }
        resetRetryState()
    }

    /// 開始失敗時の再試行方針を更新します。
    ///
    /// 責務: 許可不足は前面復帰待ち、一時失敗は自動再試行対象にし、自動再試行の連続失敗は次回前面復帰まで抑制します。
    /// - Parameters:
    ///   - kind: 開始失敗の種別。
    ///   - generation: 失敗した操作の世代。
    ///   - isAutomaticRetry: 自動再試行による失敗かどうか。
    private func handleStartFailed(
        kind: RecordingSessionActivityStartFailureKind,
        generation: RecordingSessionActivityOperationSequencer.Generation,
        isAutomaticRetry: Bool
    ) {
        clearInFlightGenerationIfMatching(generation)
        guard operations.isLive(generation) else { return }
        lastStartFailureKind = kind
        switch kind {
        case .notAuthorized:
            needsStartRetry = false
        case .transientOrBackgroundBlocked:
            needsStartRetry = true
            if isAutomaticRetry {
                consecutiveRetryFailuresInForeground += 1
            }
        }
    }

    /// 実行中の開始世代が一致する場合のみ解放します。
    ///
    /// 責務: 古い世代の遅延コールバックが新しい世代の実行中フラグを消さないようにします。
    /// - Parameter generation: 終了した操作の世代。
    private func clearInFlightGenerationIfMatching(_ generation: RecordingSessionActivityOperationSequencer.Generation) {
        if inFlightStartGeneration == generation {
            inFlightStartGeneration = nil
        }
    }

    /// 開始再試行に関する状態を初期値へ戻します。
    ///
    /// 責務: セッション開始・終了・開始成功時に再試行フラグと連続失敗回数を消去します。
    private func resetRetryState() {
        inFlightStartGeneration = nil
        needsStartRetry = false
        lastStartFailureKind = nil
        lastStartAttemptNanoseconds = nil
        consecutiveRetryFailuresInForeground = 0
    }

    /// 記録中のセッションがあれば、最終内容を出して表示を閉じ、表示用写真を消します。
    ///
    /// 責務: セッション正本の終了時刻(未設定時は現在時刻)を使って最終表示を送り、システム上の残留掃討と写真削除を行います。
    private func finishSessionIfNeeded() {
        let endedAt = latestInput.sessionEndedAt ?? now()
        guard let current = session else { return }
        let resolvedEndedAt = max(endedAt, current.startedAt)
        guard let finalContent = makeEndedContent(endedAt: resolvedEndedAt) else { return }
        session = nil
        operations.endSession()
        resetRetryState()
        let lifecycleDiagnostics = lifecycleDiagnostics
        operations.enqueueEnd(finalContent, dismissAt: RecordingSessionActivityDismissalPolicy.dismissAt(endedAt: resolvedEndedAt)) {
            lifecycleDiagnostics?.activityEnded()
        }
        removePhotos()
    }

    /// 取得中の車両または車両プロフィールの読込状態が変わっていれば、表示用の写真を置き換えます。
    ///
    /// 責務: 車両IDの変化またはBG起動後の車両プロフィール読込完了を検知し、写真の保存・削除を更新します。
    /// - Returns: 車両IDまたはプロフィール解決状態が更新された場合は `true`。
    private func refreshVehicleIfNeeded() -> Bool {
        guard var current = session else { return false }
        let vehicleID = latestInput.vehicleID
        let profile = vehicleID.flatMap { vehicleProfile($0) }
        let vehicleChanged = !current.hasResolvedVehicle || current.vehicleID != vehicleID
        let profileLoadedAfterMissing = current.vehicleID == vehicleID
            && vehicleID != nil
            && !current.hasResolvedVehicleProfile
            && profile != nil
        guard vehicleChanged || profileLoadedAfterMissing else { return false }
        current.hasResolvedVehicle = true
        current.vehicleID = vehicleID
        current.hasResolvedVehicleProfile = profile != nil
        current.photoFileName = storePhoto(for: vehicleID, profile: profile)
        session = current
        return true
    }

    /// 車両の写真を表示用に保存します。
    ///
    /// 責務: 写真がある登録済み車両なら保存してファイル名を返し、無ければ古い写真を消します。失敗は診断へ残して `nil` を返します。
    /// - Parameters:
    ///   - vehicleID: 取得中の車両ID。未登録なら `nil`。
    ///   - profile: 解決済みの登録車両プロフィール。
    /// - Returns: 表示用写真のファイル名。写真なしなら `nil`。
    private func storePhoto(for vehicleID: VehicleID?, profile: VehicleProfile?) -> String? {
        guard let vehicleID, let photoData = profile?.photoData else {
            removePhotos()
            return nil
        }
        do {
            return try photos.replacePhoto(with: photoData, for: vehicleID)
        } catch {
            diagnostics.operationFailed(.storePhoto, error: error)
            return nil
        }
    }

    /// 表示用写真をすべて消します。
    ///
    /// 責務: 写真の削除を実行し、失敗を診断へ残します。直後に保存する写真を消さないよう、操作の列へは並べず即時に行います。
    private func removePhotos() {
        do {
            try photos.removeAllPhotos()
        } catch {
            diagnostics.operationFailed(.removePhotos, error: error)
        }
    }

    /// 記録中のセッションの車両名を引きます。
    ///
    /// 責務: 登録済みプロフィールの最新名称を最優先し、未読込時はセッション正本の車両名へフォールバックします。
    /// - Returns: 車両名。セッションが無い・未登録・名称不明なら `nil`。
    private func currentVehicleName() -> String? {
        if let profileName = session?.vehicleID.flatMap({ vehicleProfile($0)?.name }) {
            return profileName
        }
        return latestInput.vehicleName
    }

    /// 現在の統合入力とセッション情報から表示内容を作ります。
    ///
    /// 責務: 車両名を引き、純粋型の表示内容へ変換します。
    /// - Returns: 表示内容。セッションが無ければ `nil`。
    private func makeContent() -> RecordingSessionActivityContent? {
        guard let session else { return nil }
        return RecordingSessionActivityContent(
            input: latestInput,
            vehicleName: currentVehicleName(),
            startedAt: session.startedAt,
            vehiclePhotoFileName: session.photoFileName
        )
    }

    /// 現在の統合入力・最大値・セッション情報から終了表示の内容を作ります。
    ///
    /// 責務: 車両名を引き、走行時間(開始〜`endedAt`の固定値)と最大値を持つ終了表示へ変換します。
    /// - Parameter endedAt: 記録が終わった時刻。
    /// - Returns: 終了表示の内容。セッションが無ければ `nil`。
    private func makeEndedContent(endedAt: Date) -> RecordingSessionActivityContent? {
        guard let session else { return nil }
        return RecordingSessionActivityContent(
            endedInput: latestInput,
            vehicleName: currentVehicleName(),
            startedAt: session.startedAt,
            endedAt: endedAt,
            maximums: maximumTracker.maximums,
            vehiclePhotoFileName: session.photoFileName
        )
    }
}
