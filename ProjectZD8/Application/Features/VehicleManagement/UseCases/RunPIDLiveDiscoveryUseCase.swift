import Foundation
import ZD8Domain

/// ライブ探索の個別選択サンプリング・世代管理・メモリ上リングバッファ（PIDあたり32サンプル）集計・スナップショット永続化を実行します。
@MainActor
final class RunPIDLiveDiscoveryUseCase {
    /// PIDあたりメモリ上に保持する直近サンプルの上限数です。
    static let ringBufferCapacity = 32

    /// 探索ユースケースで明示的に通知する入力エラーです。
    enum Error: Swift.Error, Equatable, Sendable {
        /// アカウント識別子が空のため保存・読込・開始を実行できません。
        case emptyAccountIdentifier
    }

    /// 連続ライブ探索ループが終了した理由です。
    enum StopReason: Equatable, Sendable {
        /// 停止指示またはタスク取消により終了しました。
        case cancelled
        /// ECUまたはアダプター応答のタイムアウトにより安全停止しました。
        case timedOut
        /// アダプターとの通信切断により終了しました。
        case transportFailure
        /// アダプターが設定コマンドまたは要求を拒否しました。
        case adapterRejected
        /// その他のエラーにより終了しました。
        case failed(String)
    }

    /// 1周回サンプリングの実行結果です。
    nonisolated struct RoundResult: Equatable, Sendable {
        /// 実行時または最新世代番号です。
        let generation: UInt64
        /// 非同期実行中に停止・再開始で世代が更新されたため結果を破棄したかどうかです。
        let wasDiscardedAsStale: Bool
        /// この周回で取得された通信観測列です。
        let observations: [PIDDiscoverySamplingObservation]
        /// 現在のリングバッファから集計された最新候補一覧です。
        let candidates: [PIDDiscoveryCandidate]
    }

    /// リングバッファの識別キー（Service・PID・送信/受信ヘッダー）です。
    private struct TargetKey: Hashable, Sendable {
        let service: UInt8
        let pid: UInt16
        let header: UInt16?
        let responseHeader: UInt16?
    }

    /// メモリ上に蓄積する単一PIDの直近32サンプルリングバッファです。
    private struct BufferedObservation: Sendable {
        let target: PIDDiscoverySamplingTarget
        var payloadRingBuffer: [[UInt8]]
        var lastObservedAt: Date
    }

    private let samplingPort: any PIDDiscoverySamplingPort
    private let snapshotRepository: any PIDDiscoverySnapshotRepository
    private let observationPolicy: PIDDiscoveryObservationPolicy
    private let now: @Sendable () -> Date
    private let roundIntervalNanoseconds: UInt64

    /// 探索セッションの現在世代番号です（開始・停止・リセットごとに更新）。
    private(set) var generation: UInt64 = 0
    /// 連続ライブ探索ループが実行中かどうかです。
    private(set) var isRunning: Bool = false
    /// 現在選択されているサンプリング対象一覧です。
    private(set) var selectedTargets: [PIDDiscoverySamplingTarget] = []

    private var bufferedByKey: [TargetKey: BufferedObservation] = [:]
    private var savedFallbackByKey: [TargetKey: PIDDiscoveryCandidate] = [:]
    private var runningTask: Task<Void, Never>?

    /// ライブ探索ユースケースを生成します。
    ///
    /// 責務: 選択サンプリングポート・スナップショット永続化境界・観測ポリシー・時刻生成器を注入します。
    /// - Parameters:
    ///   - samplingPort: 個別選択サンプリングを実行する通信ポート。
    ///   - snapshotRepository: 停止時/明示保存時にのみ使用するスナップショット永続化境界。
    ///   - observationPolicy: 選択上限・安全検証・変化集計ポリシー。
    ///   - now: 観測日時を供給するクロージャ。
    ///   - roundIntervalNanoseconds: 周回間の任意待機ナノ秒数（既定は応答駆動の `0`）。
    init(
        samplingPort: any PIDDiscoverySamplingPort,
        snapshotRepository: any PIDDiscoverySnapshotRepository,
        observationPolicy: PIDDiscoveryObservationPolicy = .init(),
        now: @escaping @Sendable () -> Date = Date.init,
        roundIntervalNanoseconds: UInt64 = 0
    ) {
        self.samplingPort = samplingPort
        self.snapshotRepository = snapshotRepository
        self.observationPolicy = observationPolicy
        self.now = now
        self.roundIntervalNanoseconds = roundIntervalNanoseconds
    }

    /// 選択対象一覧の上限（16件）と読取専用安全性・PID幅・ヘッダー整合性を検証して計画を構築します。
    ///
    /// 責務: `PIDDiscoveryObservationPolicy` へ委譲し、安全検証済みの `PIDDiscoverySamplingPlan` を返します。
    /// - Parameter targets: ユーザーが選択したサンプリング対象一覧。
    /// - Returns: 検証・整列済みのサンプリング計画。
    /// - Throws: `PIDDiscoverySamplingPlanError`。
    func validateSamplingPlan(from targets: [PIDDiscoverySamplingTarget]) throws -> PIDDiscoverySamplingPlan {
        try observationPolicy.buildSamplingPlan(from: targets)
    }

    /// 保存済み探索スナップショットを読み込み、未観測キーの復元候補として保持します。
    ///
    /// 責務: 永続化済みスナップショットを現在のリングバッファ結果と統合して返します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象車両識別子。
    ///   - includeUnchanged: `false` 時は変化候補のみ返却。
    /// - Returns: 復元・集計済みの探索候補一覧。
    func loadSavedCandidates(
        for accountIdentifier: String,
        vehicleID: VehicleID,
        includeUnchanged: Bool = true
    ) throws -> [PIDDiscoveryCandidate] {
        let trimmed = try requireNonEmptyAccountIdentifier(accountIdentifier)
        let saved = try snapshotRepository.candidates(for: trimmed, vehicleID: vehicleID)
        savedFallbackByKey = Dictionary(
            uniqueKeysWithValues: saved.map { (targetKey(for: $0), $0) }
        )
        return candidates(includeUnchanged: includeUnchanged)
    }

    /// 現在のメモリ上リングバッファおよび未観測復元候補から変化統計付き候補一覧を集計して返します。
    ///
    /// 責務: 永続I/Oを伴わず、直近32サンプルの変化回数・ユニーク数降順と固定値フィルタを適用します。
    /// - Parameter includeUnchanged: `false` 時は `distinctValueCount > 1` の候補のみ返します。
    /// - Returns: 整列・フィルタ済みの候補一覧。
    func candidates(includeUnchanged: Bool = true) -> [PIDDiscoveryCandidate] {
        let selectedRequests = Set(selectedTargets.map(\.request))
        let observations = bufferedByKey.values.map { entry in
            PIDDiscoveryObservation(
                service: entry.target.service,
                pid: entry.target.pid,
                header: entry.target.header,
                responseHeader: entry.target.responseHeader,
                payloadHistory: entry.payloadRingBuffer,
                lastObservedAt: entry.lastObservedAt
            )
        }
        var summarized = observationPolicy.summarize(observations: observations, selectedRequests: selectedRequests)
        for (key, fallback) in savedFallbackByKey where bufferedByKey[key] == nil {
            summarized.append(
                PIDDiscoveryCandidate(
                    service: fallback.service,
                    pid: fallback.pid,
                    header: fallback.header,
                    responseHeader: fallback.responseHeader,
                    distinctValueCount: fallback.distinctValueCount,
                    changeCount: fallback.changeCount,
                    sampleCount: fallback.sampleCount,
                    latestHexPayload: fallback.latestHexPayload,
                    isSelectedForSampling: selectedRequests.contains(fallback.request),
                    lastObservedAt: fallback.lastObservedAt
                )
            )
        }
        let sorted = summarized.sorted { lhs, rhs in
            if lhs.changeCount != rhs.changeCount { return lhs.changeCount > rhs.changeCount }
            if lhs.distinctValueCount != rhs.distinctValueCount { return lhs.distinctValueCount > rhs.distinctValueCount }
            if lhs.sampleCount != rhs.sampleCount { return lhs.sampleCount > rhs.sampleCount }
            let lhsID = (lhs.header ?? 0, lhs.responseHeader ?? 0, lhs.service, lhs.pid)
            let rhsID = (rhs.header ?? 0, rhs.responseHeader ?? 0, rhs.service, rhs.pid)
            return lhsID < rhsID
        }
        return observationPolicy.filterChangedCandidates(from: sorted, includeUnchanged: includeUnchanged)
    }

    /// 選択ターゲットに対して1周回分の個別サンプリングを実行し、世代一致時のみリングバッファへ反映します。
    ///
    /// 責務: 非同期通信中の停止・再開始で古い結果が混入しないよう世代検証を行い、DB保存は行わずメモリ集計のみ更新します。
    /// - Parameters:
    ///   - targets: 選択されたサンプリング対象一覧。
    ///   - endpoint: OBDアダプターの物理終端。
    ///   - expectedGeneration: 外部が指定する期待世代。`nil` 時は新規世代を採番します。
    /// - Returns: 周回結果および更新後の候補一覧。
    func sampleOnce(
        targets: [PIDDiscoverySamplingTarget],
        using endpoint: OBDConnectionEndpoint,
        expectedGeneration: UInt64? = nil
    ) async throws -> RoundResult {
        let plan = try validateSamplingPlan(from: targets)
        let activeGeneration: UInt64
        if let expectedGeneration {
            guard generation == expectedGeneration else {
                return RoundResult(
                    generation: generation,
                    wasDiscardedAsStale: true,
                    observations: [],
                    candidates: candidates(includeUnchanged: true)
                )
            }
            activeGeneration = expectedGeneration
        } else {
            generation &+= 1
            activeGeneration = generation
        }
        selectedTargets = plan.targets

        let observations = try await samplingPort.sample(plan, using: endpoint)
        guard generation == activeGeneration else {
            return RoundResult(
                generation: generation,
                wasDiscardedAsStale: true,
                observations: [],
                candidates: candidates(includeUnchanged: true)
            )
        }

        ingest(observations)
        return RoundResult(
            generation: activeGeneration,
            wasDiscardedAsStale: false,
            observations: observations,
            candidates: candidates(includeUnchanged: true)
        )
    }

    /// 個別選択サンプリングの連続探索ループを新世代で開始します。
    ///
    /// 責務: 選択制約検証・既存タスク取消と新世代採番を行い、探索停止時にのみスナップショット保存を実行します。
    /// - Parameters:
    ///   - targets: 選択されたサンプリング対象一覧（1〜16件）。
    ///   - endpoint: OBDアダプターの物理終端。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象車両識別子。
    ///   - includeUnchanged: `onUpdate` へ通知するフィルタ設定。
    ///   - onUpdate: 周回ごとの最新候補一覧通知コールバック。
    ///   - onStop: 自発停止・エラー停止時の終了理由通知コールバック。
    /// - Returns: 開始した探索セッションの世代番号。
    @discardableResult
    func start(
        targets: [PIDDiscoverySamplingTarget],
        using endpoint: OBDConnectionEndpoint,
        accountIdentifier: String,
        vehicleID: VehicleID,
        includeUnchanged: Bool = true,
        onUpdate: @MainActor @escaping ([PIDDiscoveryCandidate]) -> Void = { _ in },
        onStop: @MainActor @escaping (StopReason) -> Void = { _ in }
    ) throws -> UInt64 {
        let trimmed = try requireNonEmptyAccountIdentifier(accountIdentifier)
        let plan = try validateSamplingPlan(from: targets)
        let previousTask = runningTask
        previousTask?.cancel()

        generation &+= 1
        let activeGeneration = generation
        selectedTargets = plan.targets
        isRunning = true

        runningTask = Task { [weak self] in
            _ = await previousTask?.value
            await self?.runLoop(
                generation: activeGeneration,
                plan: plan,
                endpoint: endpoint,
                accountIdentifier: trimmed,
                vehicleID: vehicleID,
                includeUnchanged: includeUnchanged,
                onUpdate: onUpdate,
                onStop: onStop
            )
        }
        return activeGeneration
    }

    /// 進行中の連続探索を停止・ドレインした上で、メモリ上の集計結果をスナップショットへ永続化します。
    ///
    /// 責務: 世代更新と通信タスク完了待機・セッション解放の後に1回だけDB保存を行います。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象車両識別子。
    /// - Returns: 保存した候補一覧。
    @discardableResult
    func stopAndPersist(accountIdentifier: String, vehicleID: VehicleID) async throws -> [PIDDiscoveryCandidate] {
        let trimmed = try requireNonEmptyAccountIdentifier(accountIdentifier)
        await stopTaskAndDrainSession()
        return try saveSnapshot(for: trimmed, vehicleID: vehicleID)
    }

    /// 永続化を行わずに進行中の連続探索を停止し、通信セッションをドレイン解放します。
    ///
    /// 責務: アカウント削除・ログアウト・キャンセル時にDB再書込を起こさず通信資源を安全解放します。
    func stopWithoutPersisting() async {
        await stopTaskAndDrainSession()
    }

    /// 現在のメモリ上集計結果を明示的にスナップショットリポジトリへ保存します。
    ///
    /// 責務: 明示保存操作時に限り、`PIDDiscoverySnapshotRepository` へ最新候補群を書き込みます。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象車両識別子。
    /// - Returns: 保存対象となった全候補一覧。
    @discardableResult
    func saveSnapshot(for accountIdentifier: String, vehicleID: VehicleID) throws -> [PIDDiscoveryCandidate] {
        let trimmed = try requireNonEmptyAccountIdentifier(accountIdentifier)
        let current = candidates(includeUnchanged: true)
        if !current.isEmpty {
            try snapshotRepository.saveSnapshot(current, for: trimmed, vehicleID: vehicleID)
        }
        return current
    }

    /// メモリ上のリングバッファおよび任意の復元候補をリセットします。
    ///
    /// 責務: 新規条件での再探索時に過去の観測履歴を破棄します。
    /// - Parameter clearSavedFallback: 復元済みスナップショット参照も同時に消去する場合は `true`。
    func resetBufferedObservations(clearSavedFallback: Bool = true) {
        bufferedByKey.removeAll()
        if clearSavedFallback {
            savedFallbackByKey.removeAll()
        }
    }

    /// 探索を停止し、メモリ上バッファと永続スナップショットの双方をクリアします。
    ///
    /// 責務: ユーザーによる探索結果リセット時に保存済みスナップショットを原子的に空へ置換します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象車両識別子。
    func clearPersistedSnapshot(for accountIdentifier: String, vehicleID: VehicleID) async throws {
        let trimmed = try requireNonEmptyAccountIdentifier(accountIdentifier)
        await stopTaskAndDrainSession()
        resetBufferedObservations(clearSavedFallback: true)
        selectedTargets = []
        try snapshotRepository.replaceSnapshot([], for: trimmed, vehicleID: vehicleID)
    }

    /// 世代を進めて実行中タスクのキャンセル・完了待機・通信セッション終了を行います。
    ///
    /// 責務: 停止・リセット・新規開始前の直列ドレインを保証します。
    private func stopTaskAndDrainSession() async {
        generation &+= 1
        isRunning = false
        let task = runningTask
        runningTask = nil
        task?.cancel()
        await task?.value
        await samplingPort.endSession()
    }

    /// 単一世代の連続サンプリングループを実行し、終了時は停止通知とスナップショット保存を行います。
    ///
    /// 責務: 世代一致・取消状態を毎ステップ確認し、自発停止時のみ後処理を実行します。
    private func runLoop(
        generation activeGeneration: UInt64,
        plan: PIDDiscoverySamplingPlan,
        endpoint: OBDConnectionEndpoint,
        accountIdentifier: String,
        vehicleID: VehicleID,
        includeUnchanged: Bool,
        onUpdate: @MainActor @escaping ([PIDDiscoveryCandidate]) -> Void,
        onStop: @MainActor @escaping (StopReason) -> Void
    ) async {
        var stopReason: StopReason = .cancelled
        while !Task.isCancelled && generation == activeGeneration {
            if let reason = await executeLoopStep(
                generation: activeGeneration,
                plan: plan,
                endpoint: endpoint,
                includeUnchanged: includeUnchanged,
                onUpdate: onUpdate
            ) {
                stopReason = reason
                break
            }
            if roundIntervalNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: roundIntervalNanoseconds)
            } else {
                await Task.yield()
            }
        }
        guard generation == activeGeneration else { return }
        isRunning = false
        runningTask = nil
        await samplingPort.endSession()
        _ = try? saveSnapshot(for: accountIdentifier, vehicleID: vehicleID)
        onStop(stopReason)
    }

    /// 連続ループ内の1周回分を実行し、継続時は `nil`、終了すべき場合は `StopReason` を返します。
    ///
    /// 責務: 通信実行・世代一致ガード・リングバッファ蓄積・終了条件判定を1周回単位で処理します。
    private func executeLoopStep(
        generation activeGeneration: UInt64,
        plan: PIDDiscoverySamplingPlan,
        endpoint: OBDConnectionEndpoint,
        includeUnchanged: Bool,
        onUpdate: @MainActor @escaping ([PIDDiscoveryCandidate]) -> Void
    ) async -> StopReason? {
        do {
            let observations = try await samplingPort.sample(plan, using: endpoint)
            guard !Task.isCancelled && generation == activeGeneration else { return .cancelled }
            ingest(observations)
            onUpdate(candidates(includeUnchanged: includeUnchanged))
            return terminalStopReason(in: observations)
        } catch {
            return mappedStopReason(from: error)
        }
    }

    /// 正応答ペイロードをターゲット単位のリングバッファ（最大32件）へ蓄積します。
    ///
    /// 責務: 上限超過時に最古サンプルを破棄し、各PIDあたり直近32サンプルのみを保持します。
    private func ingest(_ observations: [PIDDiscoverySamplingObservation]) {
        let observedAt = now()
        for observation in observations {
            guard case .responded(let payload) = observation.outcome else { continue }
            let key = TargetKey(
                service: observation.target.service,
                pid: observation.target.pid,
                header: observation.target.header,
                responseHeader: observation.target.responseHeader
            )
            var entry = bufferedByKey[key] ?? BufferedObservation(
                target: observation.target,
                payloadRingBuffer: [],
                lastObservedAt: observedAt
            )
            entry.payloadRingBuffer.append(payload)
            if entry.payloadRingBuffer.count > Self.ringBufferCapacity {
                entry.payloadRingBuffer.removeFirst(entry.payloadRingBuffer.count - Self.ringBufferCapacity)
            }
            entry.lastObservedAt = observedAt
            bufferedByKey[key] = entry
        }
    }

    /// 観測結果列からループ継続を中断すべき通信終端理由を検出します。
    ///
    /// 責務: キャンセル・タイムアウト・通信切断の観測結果をループ停止判定へ変換します。
    private func terminalStopReason(in observations: [PIDDiscoverySamplingObservation]) -> StopReason? {
        for observation in observations {
            switch observation.outcome {
            case .cancelled: return .cancelled
            case .timedOut: return .timedOut
            case .transportFailure: return .transportFailure
            case .responded, .negativeResponse, .noData, .rejected, .malformed: continue
            }
        }
        return nil
    }

    /// 通信ポートから送出されたエラーを連続ループ停止理由へ変換します。
    ///
    /// 責務: キャンセル・拒否・利用不可・通信断を識別可能な停止理由へ正規化します。
    private func mappedStopReason(from error: any Swift.Error) -> StopReason {
        if error is CancellationError { return .cancelled }
        switch error {
        case OBDPIDTelemetryError.commandRejected: return .adapterRejected
        case OBDPIDTelemetryError.connectionLost, OBDPIDTelemetryError.noVehicleResponse: return .transportFailure
        default: return .failed(error.localizedDescription)
        }
    }

    /// 候補からリングバッファ識別キーを生成します。
    ///
    /// 責務: 送信/受信ヘッダーを含む一意キーを生成します。
    private func targetKey(for candidate: PIDDiscoveryCandidate) -> TargetKey {
        TargetKey(
            service: candidate.service,
            pid: candidate.pid,
            header: candidate.header,
            responseHeader: candidate.responseHeader
        )
    }

    /// アカウント識別子が空文字や空白のみでないことを検証します。
    ///
    /// 責務: 空アカウントによる保存・読込・探索開始を境界入口で明示拒否します。
    private func requireNonEmptyAccountIdentifier(_ accountIdentifier: String) throws -> String {
        let trimmed = accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw Error.emptyAccountIdentifier
        }
        return trimmed
    }
}
