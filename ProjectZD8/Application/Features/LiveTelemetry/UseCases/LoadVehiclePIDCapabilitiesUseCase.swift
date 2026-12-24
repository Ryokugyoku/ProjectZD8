import Foundation
import ZD8Domain

/// 車両別の保存済み対応PIDを再利用し、未収集時やマスタ改訂・車両属性変更時だけ初回プローブを実行します。
struct LoadVehiclePIDCapabilitiesUseCase: Sendable {
    /// 同一送信ヘッダー ECU で許容する連続タイムアウト回数上限です。
    static let maxConsecutiveTimeoutsPerECU = 3
    /// 1回の接続準備で初回プローブに許容する最大経過時間（秒）です。
    static let defaultMaxProbeDurationSeconds: TimeInterval = 15

    /// 車両別対応PIDの永続化境界です。
    private let repository: any VehiclePIDCapabilityRepository
    /// Service 01ビットマップおよび車種専用DIDを読み取る通信境界です。
    private let telemetry: any OBDPIDTelemetryPort
    /// 車種専用定義を取得するPIDカタログ境界です。
    private let definitionRepository: (any OBDPIDDefinitionRepository)?
    /// 車両別の拡張PIDプローブ状態・確定結果の永続化境界です。
    private let probeStateRepository: (any VehiclePIDProbeStateRepository)?
    /// 車両型式正規化ポリシーです。
    private let matchingPolicy = VehicleConnectionMatchingPolicy()
    /// プローブ総経過時間の上限秒数です。
    private let maxProbeDurationSeconds: TimeInterval
    /// 対応確認日時を供給するクロックです。
    private let now: @Sendable () -> Date
    /// 経過時間測定に使用する単調時計です。
    private let clock: (any MonotonicClockPort)?

    /// 永続化、通信、プローブ状態、時刻境界を固定します。
    ///
    /// 責務: 車両別対応PIDの再利用・初回プローブ・安全弁制御に必要な境界を保持します。
    /// - Parameters:
    ///   - repository: 車両別対応PID保存先。
    ///   - telemetry: 対応ビットマップ・拡張PID読取境界。
    ///   - definitionRepository: 車種専用PID定義の読込先。
    ///   - probeStateRepository: 拡張PID初回プローブ状態の永続化境界。
    ///   - maxProbeDurationSeconds: 初回プローブ総経過時間の上限秒数（既定 15 秒）。
    ///   - clock: 経過時間測定用の単調時計。
    ///   - now: 対応確認日時の供給元。
    init(
        repository: any VehiclePIDCapabilityRepository,
        telemetry: any OBDPIDTelemetryPort,
        definitionRepository: (any OBDPIDDefinitionRepository)? = nil,
        probeStateRepository: (any VehiclePIDProbeStateRepository)? = nil,
        maxProbeDurationSeconds: TimeInterval = LoadVehiclePIDCapabilitiesUseCase.defaultMaxProbeDurationSeconds,
        clock: (any MonotonicClockPort)? = nil,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.repository = repository
        self.telemetry = telemetry
        self.definitionRepository = definitionRepository
        self.probeStateRepository = probeStateRepository
        self.maxProbeDurationSeconds = max(0, maxProbeDurationSeconds)
        self.clock = clock
        self.now = now
    }

    /// 保存済み設定を返し、未探索の標準PIDや再プローブ条件該当時の車種専用PIDを確定・登録します。
    ///
    /// 責務: ローカル GRDB の定義とプローブ状態を参照し、不要な車両通信をスキップしつつ安全な初回プローブを実行します。
    /// - Parameters:
    ///   - vehicleID: 対応PIDを取得するアプリ内車両ID。
    ///   - vehicleModelCode: 車種専用PID探索を許可する確認済み型式。
    ///   - modelYear: 車両モデル年（条件判定・再プローブ検知用）。
    ///   - vinPrefix: VIN 接頭辞一致検証に使用する VIN 文字列。
    ///   - endpoint: 未収集時に探索へ使用するOBD終端。
    /// - Returns: 保存済みまたは新規登録した対応PID設定。
    /// - Throws: 永続化、通信、またはビットマップ応答が不正な場合のエラー。
    func execute(
        vehicleID: VehicleID,
        vehicleModelCode: String? = nil,
        modelYear: Int? = nil,
        vinPrefix: String? = nil,
        endpoint: OBDConnectionEndpoint
    ) async throws -> [VehiclePIDCapability] {
        let stored = try repository.capabilities(for: vehicleID)
        var capabilities = stored
        let storedStandard = stored.filter { $0.id.request.service == 0x01 && $0.id.request.header == nil }
        var didDiscoverStandardInSession = false
        if storedStandard.isEmpty {
            let requests = try await discover(using: endpoint)
            let discoveredAt = now()
            let discoveredCapabilities = requests.map {
                VehiclePIDCapability(vehicleID: vehicleID, request: $0, isCollectionEnabled: true, discoveredAt: discoveredAt)
            }
            if stored.isEmpty {
                try repository.insertInitial(discoveredCapabilities, for: vehicleID)
                capabilities = discoveredCapabilities
            } else if !discoveredCapabilities.isEmpty {
                try repository.mergeDiscovered(discoveredCapabilities, for: vehicleID)
                capabilities = VehiclePIDProbePlanner.mergingCapabilities(capabilities, with: discoveredCapabilities)
            }
            didDiscoverStandardInSession = !requests.isEmpty
        }
        let added = try await discoverVehicleSpecific(
            vehicleID: vehicleID,
            vehicleModelCode: vehicleModelCode,
            modelYear: modelYear,
            vinPrefix: vinPrefix,
            excluding: Set(capabilities.map(\.id.request)),
            storedStandard: storedStandard,
            didDiscoverStandardInSession: didDiscoverStandardInSession,
            endpoint: endpoint
        )
        if !added.isEmpty {
            try repository.mergeDiscovered(added, for: vehicleID)
            capabilities = VehiclePIDProbePlanner.mergingCapabilities(capabilities, with: added)
        }
        return capabilities.sorted { VehiclePIDProbePlanner.sortTuple($0.id.request) < VehiclePIDProbePlanner.sortTuple($1.id.request) }
    }

    /// 型式・条件に一致する専用PIDについてプローブ要否 A〜D を判定し、未確定候補のみプローブします。
    ///
    /// 責務: `NO DATA` 安全弁（同セッション正応答必須）・ECU 連続タイムアウト打切り・総時間上限を適用して確定結果を保存します。
    private func discoverVehicleSpecific(
        vehicleID: VehicleID,
        vehicleModelCode: String?,
        modelYear: Int?,
        vinPrefix: String?,
        excluding: Set<OBDPIDRequest>,
        storedStandard: [VehiclePIDCapability],
        didDiscoverStandardInSession: Bool,
        endpoint: OBDConnectionEndpoint
    ) async throws -> [VehiclePIDCapability] {
        guard let normalizedCode = matchingPolicy.normalizedModelCode(vehicleModelCode),
              let definitionRepository else {
            return []
        }
        let definitions = try definitionRepository.activeDefinitions(forVehicleModelCode: normalizedCode)
        let candidates = VehiclePIDProbePlanner.eligibleCandidates(
            from: definitions,
            modelYear: modelYear,
            vinPrefix: vinPrefix
        )
        guard let probeStateRepository else {
            return try await probeLegacyWithoutState(
                candidates: candidates,
                vehicleID: vehicleID,
                excluding: excluding,
                endpoint: endpoint
            )
        }
        return try await probeWithStateTracking(
            candidates: candidates,
            vehicleID: vehicleID,
            modelCode: normalizedCode,
            modelYear: modelYear,
            excluding: excluding,
            storedStandard: storedStandard,
            didDiscoverStandardInSession: didDiscoverStandardInSession,
            probeStateRepository: probeStateRepository,
            endpoint: endpoint
        )
    }

    /// プローブ状態リポジトリを用いて条件 A〜D を評価し、必要時のみ初回プローブを実行・永続化します。
    ///
    /// 責務: 既定確定済み車両では車両通信を完全スキップし、差分・属性変更時・改訂未反映候補がある時のみプローブします。
    private func probeWithStateTracking(
        candidates: [OBDPIDDefinition],
        vehicleID: VehicleID,
        modelCode: String,
        modelYear: Int?,
        excluding: Set<OBDPIDRequest>,
        storedStandard: [VehiclePIDCapability],
        didDiscoverStandardInSession: Bool,
        probeStateRepository: any VehiclePIDProbeStateRepository,
        endpoint: OBDConnectionEndpoint
    ) async throws -> [VehiclePIDCapability] {
        let existingState = try probeStateRepository.probeState(for: vehicleID)
        let existingOutcomes = try probeStateRepository.probeOutcomes(for: vehicleID)
        let currentMasterRevision = candidates.map(\.revision).max() ?? 0
        let conditionC = existingState?.vehicleModelCode != modelCode || existingState?.modelYear != modelYear
        let outcomeByRequest = conditionC
            ? [:]
            : Dictionary(existingOutcomes.map { ($0.request, $0) }, uniquingKeysWith: { latest, _ in latest })
        let hasStaleOrMissingCandidate = candidates.contains {
            (outcomeByRequest[$0.request]?.probedRevision ?? 0) < $0.revision
        }
        let needsProbe = existingState == nil
            || (existingState?.probedMasterRevision ?? 0) < currentMasterRevision
            || conditionC
            || hasStaleOrMissingCandidate
        guard needsProbe else { return [] }

        let toProbe = candidates.filter { candidate in
            guard let existing = outcomeByRequest[candidate.request] else { return true }
            return existing.probedRevision < candidate.revision
        }
        let observed = toProbe.isEmpty ? [:] : try await probeCandidates(toProbe, endpoint: endpoint)
        let hasSessionResponse = try await verifySessionAliveIfNeeded(
            observed: observed,
            didDiscoverStandardInSession: didDiscoverStandardInSession,
            storedStandard: storedStandard,
            endpoint: endpoint
        )
        let classified = VehiclePIDProbePlanner.classifyOutcomes(
            candidates: toProbe,
            observed: observed,
            vehicleID: vehicleID,
            excluding: excluding,
            hasSessionPositiveResponse: hasSessionResponse,
            probedAt: now()
        )
        if conditionC {
            try probeStateRepository.deleteProbeState(for: vehicleID)
        }
        let nextState = VehiclePIDProbeState(
            vehicleID: vehicleID,
            vehicleModelCode: modelCode,
            probedMasterRevision: currentMasterRevision,
            modelYear: modelYear,
            probedAt: now()
        )
        try probeStateRepository.saveProbeResult(state: nextState, outcomes: classified.outcomes)
        return classified.capabilities
    }

    /// プローブ状態リポジトリ未注入環境（後方互換テスト等）向けの探索を実行します。
    ///
    /// 責務: 未登録候補のみ送信し、正応答を確認した項目を対応 PID として返します。
    private func probeLegacyWithoutState(
        candidates: [OBDPIDDefinition],
        vehicleID: VehicleID,
        excluding: Set<OBDPIDRequest>,
        endpoint: OBDConnectionEndpoint
    ) async throws -> [VehiclePIDCapability] {
        let toProbe = candidates.filter { !excluding.contains($0.request) }
        guard !toProbe.isEmpty else { return [] }
        let observed = try await probeCandidates(toProbe, endpoint: endpoint)
        let discoveredAt = now()
        return toProbe.compactMap { definition in
            guard case .responded = observed[definition.request] else { return nil }
            return VehiclePIDCapability(
                vehicleID: vehicleID,
                request: definition.request,
                isCollectionEnabled: true,
                discoveredAt: discoveredAt
            )
        }
    }

    /// 候補定義を順次プローブし、ECU 連続タイムアウト打切りと総時間上限を制御します。
    ///
    /// 責務: タイムアウト時は同一ヘッダー連続 3 回で当該 ECU を打ち切り、15 秒上限超過時は残候補を未確定のまま持ち越します。
    private func probeCandidates(
        _ candidates: [OBDPIDDefinition],
        endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: OBDPIDSpecificTransportOutcome] {
        let startDate = now()
        let startNanoseconds = clock?.nowNanoseconds()
        var remaining = candidates
        var results: [OBDPIDRequest: OBDPIDSpecificTransportOutcome] = [:]
        var consecutiveTimeoutsByHeader: [UInt16: Int] = [:]

        while !remaining.isEmpty {
            if hasExceededProbeDuration(startDate: startDate, startNanoseconds: startNanoseconds) {
                break
            }
            let batch = remaining
            let observations = try await telemetry.readVehicleSpecificObservations(batch, using: endpoint)
            guard !observations.isEmpty else { break }
            let shouldContinue = consumeObservations(
                observations,
                batchCount: batch.count,
                remaining: &remaining,
                results: &results,
                consecutiveTimeoutsByHeader: &consecutiveTimeoutsByHeader
            )
            if !shouldContinue { break }
        }
        return results
    }

    /// 1 バッチ分の観測結果を反映し、後続プローブを継続すべきかを判定します。
    ///
    /// 責務: 連続 3 回タイムアウトの ECU を除外し、`transportFailure`/`cancelled` またはタイムアウト以外の完了時は停止します。
    private func consumeObservations(
        _ observations: [OBDPIDSpecificTransportObservation],
        batchCount: Int,
        remaining: inout [OBDPIDDefinition],
        results: inout [OBDPIDRequest: OBDPIDSpecificTransportOutcome],
        consecutiveTimeoutsByHeader: inout [UInt16: Int]
    ) -> Bool {
        var processedRequests: Set<OBDPIDRequest> = []
        var abortedByTransport = false
        for observation in observations {
            results[observation.request] = observation.outcome
            processedRequests.insert(observation.request)
            updateTimeoutBudget(
                for: observation,
                consecutiveTimeoutsByHeader: &consecutiveTimeoutsByHeader,
                remaining: &remaining
            )
            if Self.isAbortedOutcome(observation.outcome) {
                abortedByTransport = true
            }
        }
        remaining.removeAll { processedRequests.contains($0.request) }
        guard !abortedByTransport, !remaining.isEmpty else { return false }
        if case .timedOut = observations.last?.outcome { return true }
        return observations.count == batchCount
    }

    /// 観測結果に応じて送信ヘッダーごとの連続タイムアウト回数を更新し、上限到達 ECU を除外します。
    ///
    /// 責務: 同一送信ヘッダーで連続 3 回タイムアウトが発生した ECU の残候補を即時打ち切ります。
    private func updateTimeoutBudget(
        for observation: OBDPIDSpecificTransportObservation,
        consecutiveTimeoutsByHeader: inout [UInt16: Int],
        remaining: inout [OBDPIDDefinition]
    ) {
        guard let header = observation.request.header else { return }
        guard case .timedOut = observation.outcome else {
            consecutiveTimeoutsByHeader[header] = 0
            return
        }
        let count = consecutiveTimeoutsByHeader[header, default: 0] + 1
        consecutiveTimeoutsByHeader[header] = count
        if count >= Self.maxConsecutiveTimeoutsPerECU {
            remaining.removeAll { $0.header == header }
        }
    }

    /// プローブ全体を直ちに中断すべき致命的結果かを判定します。
    ///
    /// 責務: 通信切断および呼び出し元キャンセルを早期中断トリガーとして識別します。
    private static func isAbortedOutcome(_ outcome: OBDPIDSpecificTransportOutcome) -> Bool {
        outcome == .transportFailure || outcome == .cancelled
    }

    /// セッション内で正応答・確定 NRC が未観測かつ `NO DATA` を含む場合に軽量生存確認を行います。
    ///
    /// 責務: 2 回目以降の接続で新規候補が全件 `NO DATA`（例: MT 車への AT DID）だった場合に永久再プローブを防ぎつつ、IG-OFF 時は非対応誤確定を抑止します。
    private func verifySessionAliveIfNeeded(
        observed: [OBDPIDRequest: OBDPIDSpecificTransportOutcome],
        didDiscoverStandardInSession: Bool,
        storedStandard: [VehiclePIDCapability],
        endpoint: OBDConnectionEndpoint
    ) async throws -> Bool {
        if didDiscoverStandardInSession || observed.values.contains(where: VehiclePIDProbePlanner.isAliveEvidence) {
            return true
        }
        guard observed.values.contains(where: { $0 == .noData }) else { return false }
        let livenessRequest = storedStandard.first?.id.request ?? OBDPIDRequest(service: 0x01, pid: 0x00)
        do {
            let liveness = try await telemetry.readObservations([livenessRequest], using: endpoint)
            return liveness.contains {
                if case .responded = $0.outcome { return true }
                return false
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return false
        }
    }

    /// プローブ開始からの総経過時間が上限を超過したかを判定します。
    ///
    /// 責務: 単調時計優先（未注入時は `now()` 差分）で総プローブ時間上限を検査します。
    private func hasExceededProbeDuration(startDate: Date, startNanoseconds: UInt64?) -> Bool {
        if let clock, let startNanoseconds {
            let current = clock.nowNanoseconds()
            let elapsed = current >= startNanoseconds
                ? Double(current - startNanoseconds) / 1_000_000_000.0
                : 0
            return elapsed >= maxProbeDurationSeconds
        }
        return now().timeIntervalSince(startDate) >= maxProbeDurationSeconds
    }

    /// 対応PIDビットマップから標準PIDを探索します。
    ///
    /// 責務: 未登録車両の取得準備と共有する対応PID探索へ委譲します。
    private func discover(using endpoint: OBDConnectionEndpoint) async throws -> [OBDPIDRequest] {
        try await DiscoverSupportedStandardPIDsUseCase(telemetry: telemetry).execute(using: endpoint)
    }
}
