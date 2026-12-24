import Foundation
import ZD8Domain

/// 車両別の保存済み対応PIDを再利用し、未収集時・マスタ改訂・車両属性変更時の初回プローブ、および手動再プローブを実行します。
struct LoadVehiclePIDCapabilitiesUseCase: Sendable {
    /// 同一送信ヘッダー ECU で許容する連続タイムアウト回数上限です。
    static let maxConsecutiveTimeoutsPerECU = VehiclePIDSpecificProbeRunner.maxConsecutiveTimeoutsPerECU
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
    /// 対応確認日時を供給するクロックです。
    private let now: @Sendable () -> Date
    /// 拡張PIDプローブの送信・タイムアウト・生存確認ランナーです。
    private let probeRunner: VehiclePIDSpecificProbeRunner

    /// 永続化、通信、プローブ状態、時刻境界を固定します。
    ///
    /// 責務: 車両別対応PIDの再利用・初回プローブ・手動再プローブ・安全弁制御に必要な境界を保持します。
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
        self.now = now
        self.probeRunner = VehiclePIDSpecificProbeRunner(
            telemetry: telemetry,
            maxProbeDurationSeconds: maxProbeDurationSeconds,
            clock: clock,
            now: now
        )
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
        try await runProbeFlow(
            vehicleID: vehicleID,
            vehicleModelCode: vehicleModelCode,
            modelYear: modelYear,
            vinPrefix: vinPrefix,
            endpoint: endpoint,
            forceReprobeAll: false
        )
    }

    /// 過去の `noData` 確定結果や既知改訂も含めた全適格候補を再送信して再確定し、手動収集OFF設定を保ったまま非破壊マージします。
    ///
    /// 責務: 車両PID設定画面からの手動再探索として、15 秒上限・ECU 3 連続タイムアウト・`NO DATA` 生存確認保護を再利用し、
    /// 既存の `isCollectionEnabled == false` 設定を上書きせず新規発見PIDだけを追加します。
    /// - Parameters:
    ///   - vehicleID: 再プローブ対象のアプリ内車両ID。
    ///   - vehicleModelCode: 車種専用PID探索を許可する確認済み型式。
    ///   - modelYear: 車両モデル年。
    ///   - vinPrefix: VIN 接頭辞一致検証に使用する VIN 文字列。
    ///   - endpoint: 再プローブに使用するOBD終端。
    /// - Returns: 非破壊マージ後の最新対応PID設定一覧。
    /// - Throws: 永続化、通信、またはビットマップ応答が不正な場合のエラー。
    func reprobe(
        vehicleID: VehicleID,
        vehicleModelCode: String? = nil,
        modelYear: Int? = nil,
        vinPrefix: String? = nil,
        endpoint: OBDConnectionEndpoint
    ) async throws -> [VehiclePIDCapability] {
        try await runProbeFlow(
            vehicleID: vehicleID,
            vehicleModelCode: vehicleModelCode,
            modelYear: modelYear,
            vinPrefix: vinPrefix,
            endpoint: endpoint,
            forceReprobeAll: true
        )
    }

    /// 標準PID読込・必要時探索と車種専用PIDプローブ（初回または全候補再探索）を共通実行します。
    ///
    /// 責務: 標準PIDの初回確保と、車種専用PIDの非破壊 `mergeDiscovered`・決定的ソートを一元化します。
    private func runProbeFlow(
        vehicleID: VehicleID,
        vehicleModelCode: String?,
        modelYear: Int?,
        vinPrefix: String?,
        endpoint: OBDConnectionEndpoint,
        forceReprobeAll: Bool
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
            forceReprobeAll: forceReprobeAll,
            endpoint: endpoint
        )
        if !added.isEmpty {
            try repository.mergeDiscovered(added, for: vehicleID)
            capabilities = VehiclePIDProbePlanner.mergingCapabilities(capabilities, with: added)
        }
        return capabilities.sorted { VehiclePIDProbePlanner.sortTuple($0.id.request) < VehiclePIDProbePlanner.sortTuple($1.id.request) }
    }

    /// 型式・条件に一致する専用PIDについて候補を抽出し、初回または手動再プローブを実行します。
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
        forceReprobeAll: Bool,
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
                forceReprobeAll: forceReprobeAll,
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
            forceReprobeAll: forceReprobeAll,
            probeStateRepository: probeStateRepository,
            endpoint: endpoint
        )
    }

    /// プローブ状態リポジトリを用いてプローブ対象を選別・送信し、確定結果を永続化します。
    ///
    /// 責務: 通常時は未確定・改訂更新候補のみをプローブし、`forceReprobeAll == true` 時は `noData` や既知改訂も含む全候補を再送信します。
    private func probeWithStateTracking(
        candidates: [OBDPIDDefinition],
        vehicleID: VehicleID,
        modelCode: String,
        modelYear: Int?,
        excluding: Set<OBDPIDRequest>,
        storedStandard: [VehiclePIDCapability],
        didDiscoverStandardInSession: Bool,
        forceReprobeAll: Bool,
        probeStateRepository: any VehiclePIDProbeStateRepository,
        endpoint: OBDConnectionEndpoint
    ) async throws -> [VehiclePIDCapability] {
        let existingState = try probeStateRepository.probeState(for: vehicleID)
        let existingOutcomes = try probeStateRepository.probeOutcomes(for: vehicleID)
        let currentMasterRevision = candidates.map(\.revision).max() ?? 0
        let conditionC = existingState?.vehicleModelCode != modelCode || existingState?.modelYear != modelYear
        guard let toProbe = selectCandidatesToProbe(
            candidates: candidates,
            existingState: existingState,
            existingOutcomes: existingOutcomes,
            currentMasterRevision: currentMasterRevision,
            conditionC: conditionC,
            forceReprobeAll: forceReprobeAll
        ) else {
            return []
        }
        let observed = toProbe.isEmpty ? [:] : try await probeRunner.probeCandidates(toProbe, endpoint: endpoint)
        let hasSessionResponse = try await probeRunner.verifySessionAliveIfNeeded(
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

    /// プローブ状態と改訂番号から今回送信すべき候補配列を選別します（スキップ時は `nil`）。
    ///
    /// 責務: `forceReprobeAll == true` 時は全候補を返し、通常時は未確認・改訂更新・属性変化該当候補のみ抽出します。
    private func selectCandidatesToProbe(
        candidates: [OBDPIDDefinition],
        existingState: VehiclePIDProbeState?,
        existingOutcomes: [VehiclePIDProbeOutcome],
        currentMasterRevision: Int,
        conditionC: Bool,
        forceReprobeAll: Bool
    ) -> [OBDPIDDefinition]? {
        if forceReprobeAll {
            return candidates
        }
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
        guard needsProbe else { return nil }
        return candidates.filter { candidate in
            guard let existing = outcomeByRequest[candidate.request] else { return true }
            return existing.probedRevision < candidate.revision
        }
    }

    /// プローブ状態リポジトリ未注入環境（後方互換テスト等）向けの探索を実行します。
    ///
    /// 責務: 初回時は未登録候補、手動再プローブ時は全候補を送信し、既存の収集OFF設定を上書きしない新規対応PIDだけを返します。
    private func probeLegacyWithoutState(
        candidates: [OBDPIDDefinition],
        vehicleID: VehicleID,
        excluding: Set<OBDPIDRequest>,
        forceReprobeAll: Bool,
        endpoint: OBDConnectionEndpoint
    ) async throws -> [VehiclePIDCapability] {
        let toProbe = forceReprobeAll ? candidates : candidates.filter { !excluding.contains($0.request) }
        guard !toProbe.isEmpty else { return [] }
        let observed = try await probeRunner.probeCandidates(toProbe, endpoint: endpoint)
        let discoveredAt = now()
        return toProbe.compactMap { definition in
            guard case .responded = observed[definition.request],
                  !excluding.contains(definition.request) else {
                return nil
            }
            return VehiclePIDCapability(
                vehicleID: vehicleID,
                request: definition.request,
                isCollectionEnabled: true,
                discoveredAt: discoveredAt
            )
        }
    }

    /// 対応PIDビットマップから標準PIDを探索します。
    ///
    /// 責務: 未登録車両の取得準備と共有する対応PID探索へ委譲します。
    private func discover(using endpoint: OBDConnectionEndpoint) async throws -> [OBDPIDRequest] {
        try await DiscoverSupportedStandardPIDsUseCase(telemetry: telemetry).execute(using: endpoint)
    }
}
