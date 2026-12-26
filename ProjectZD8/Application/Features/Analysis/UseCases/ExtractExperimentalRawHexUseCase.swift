import Foundation
import ZD8Domain

/// 所有権を事前検証した上で、過去セッションのRawログから実験的PIDおよび未定義応答の生Hexを抽出します。
@MainActor
struct ExtractExperimentalRawHexUseCase: PIDDiscoverySessionHexPort {
    /// 抽出対象グループへ付与する定義解決メタデータです。
    private struct DefinitionMetadata {
        let hasExistingDefinition: Bool
        let responseHeader: UInt16?
        let originKind: OBDPIDOriginKind?
        let existingNameKey: String?
    }

    /// 車両型式および属性の解決結果です。
    private struct ResolvedVehicleInfo {
        let context: AnalysisWorkspaceDefinitionResolver.VehicleContext
        let modelCode: String?
    }

    private let sessionRepository: any ConnectionSessionRepository
    private let rawLogRepository: any ConnectionSessionRawLogRepository
    private let definitionRepository: any OBDPIDDefinitionRepository
    private let customDefinitionRepository: any CustomOBDPIDDefinitionRepository
    private let vehicleRepository: (any VehicleRepository)?
    private let observationPolicy: PIDDiscoveryObservationPolicy
    private let matchingPolicy: VehicleConnectionMatchingPolicy

    /// 必要な保存先境界と集計ポリシーを注入して生成します。
    ///
    /// 責務: セッション所有権検証・定義照合・Rawログ直読・変化統計集計の依存関係を固定します。
    /// - Parameters:
    ///   - sessionRepository: セッション所有権確認に用いる接続セッション保存先。
    ///   - rawLogRepository: `connection_session_raw_logs` を直接読み出すRawログ保存先。
    ///   - definitionRepository: 公式PID定義（`obd_pid_definitions`）の読取先。
    ///   - customDefinitionRepository: 端末独自PID定義（`custom_obd_pid_definitions`）の読取先。
    ///   - vehicleRepository: 車両プロフィール補完用の任意リポジトリ。
    ///   - observationPolicy: 生バイト列の変化統計算出・整列ポリシー。
    ///   - matchingPolicy: 車両識別子・型式コード正規化ポリシー。
    init(
        sessionRepository: any ConnectionSessionRepository,
        rawLogRepository: any ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        customDefinitionRepository: any CustomOBDPIDDefinitionRepository,
        vehicleRepository: (any VehicleRepository)? = nil,
        observationPolicy: PIDDiscoveryObservationPolicy = .init(),
        matchingPolicy: VehicleConnectionMatchingPolicy = .init()
    ) {
        self.sessionRepository = sessionRepository
        self.rawLogRepository = rawLogRepository
        self.definitionRepository = definitionRepository
        self.customDefinitionRepository = customDefinitionRepository
        self.vehicleRepository = vehicleRepository
        self.observationPolicy = observationPolicy
        self.matchingPolicy = matchingPolicy
    }

    /// 指定セッションのRawログから実験的PIDおよび未定義応答の生Hex一覧を抽出します。
    ///
    /// 責務: `ConnectionSessionRepository` によるアカウント所有権検証完了後にのみ `entries(for:)` を呼び出し、
    /// `.verified` 定義を除外した未定義/実験的応答を集約して返します。
    /// - Parameters:
    ///   - sessionID: 抽出対象の接続セッションID。
    ///   - accountIdentifier: 現在サインイン中のAppleアカウント識別子。
    ///   - vehicleModelCode: 呼び出し元が把握している車両型式コード（未指定時は `nil`）。
    /// - Returns: 変化回数・ユニーク数降順で整列された生Hex抽出エントリ一覧。
    /// - Throws: 非所有・不在・空アカウント時は `PIDDiscoverySessionHexError`、その他読込失敗・取消時エラー。
    func extractExperimentalRawHex(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        vehicleModelCode: String? = nil
    ) async throws -> [PIDDiscoverySessionRawHexEntry] {
        let trimmedAccount = accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAccount.isEmpty else {
            throw PIDDiscoverySessionHexError.emptyAccountIdentifier
        }
        try Task.checkCancellation()

        // C-6: Rawログ読み出し前に必ずセッション所有権を事前検証する
        let session = try verifyOwnedSession(sessionID: sessionID, accountIdentifier: trimmedAccount)
        try Task.checkCancellation()

        let vehicleInfo = try await resolveVehicleInfo(
            for: session,
            accountIdentifier: trimmedAccount,
            explicitModelCode: vehicleModelCode
        )
        try Task.checkCancellation()

        let resolvedDefinitions = try loadVehicleDefinitions(vehicleInfo: vehicleInfo)
        let customDefinitions = try loadCustomDefinitions(
            for: session,
            accountIdentifier: trimmedAccount,
            resolvedModelCode: vehicleInfo.modelCode
        )
        try Task.checkCancellation()

        let rawEntries = try rawLogRepository.entries(for: sessionID)
        guard !rawEntries.isEmpty else { return [] }

        return buildEntries(
            from: rawEntries,
            resolvedDefinitions: resolvedDefinitions,
            customDefinitions: customDefinitions
        )
    }

    /// 指定アカウントが対象セッションを所有していることを検証してセッション情報を返します。
    ///
    /// 責務: `ConnectionSessionRepository.sessions(for:)` を照合し、非所有・不在時は拒否します。
    private func verifyOwnedSession(
        sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession {
        let ownedSessions = try sessionRepository.sessions(for: accountIdentifier)
        guard let session = ownedSessions.first(where: {
            $0.id == sessionID && $0.accountIdentifier == accountIdentifier
        }) else {
            throw PIDDiscoverySessionHexError.unauthorizedOrMissingSession
        }
        return session
    }

    /// セッション情報と任意登録車両から車両コンテキストおよび確定型式コードを解決します。
    ///
    /// 責務: 車両プロフィール・観測VIN・表示識別子・明示型式コードから照合用コンテキストを組み立てます。
    private func resolveVehicleInfo(
        for session: ConnectionSession,
        accountIdentifier: String,
        explicitModelCode: String?
    ) async throws -> ResolvedVehicleInfo {
        var matchedVehicle: VehicleProfile?
        if let vehicleID = session.vehicle?.id, let vehicleRepository {
            let vehicles = try await vehicleRepository.loadVehicles(for: accountIdentifier)
            matchedVehicle = vehicles.first { $0.id == vehicleID }
        }
        let fallbackModelCode = matchingPolicy.normalizedModelCode(explicitModelCode)
            ?? matchingPolicy.vehicleModelCode(identifiers: [
                session.observedVIN,
                session.vehicle?.displayIdentifier
            ])
            ?? matchingPolicy.normalizedModelCode(session.distanceSourceModelCode)
        let explicitVIN = session.observedVIN
            ?? matchingPolicy.normalizedIdentifier(session.vehicle?.displayIdentifier)
        let context = AnalysisWorkspaceDefinitionResolver.VehicleContext(
            vehicle: matchedVehicle,
            fallbackModelCode: fallbackModelCode,
            explicitVINPrefix: explicitVIN
        )
        return ResolvedVehicleInfo(context: context, modelCode: context.vehicleModelCode)
    }

    /// 車両属性に一致する `obd_pid_definitions` を解決済みマップとして取得します。
    ///
    /// 責務: 型式不明時に他車種の車種専用定義や `responseHeader` を誤照合しないよう絞り込みます。
    private func loadVehicleDefinitions(
        vehicleInfo: ResolvedVehicleInfo
    ) throws -> [OBDPIDRequest: OBDPIDDefinition] {
        let definitions = try definitionRepository.definitions().filter { definition in
            guard vehicleInfo.modelCode == nil else { return true }
            return !definition.isVehicleSpecific
        }
        return AnalysisWorkspaceDefinitionResolver.definitionLookup(
            from: definitions,
            vehicleContext: vehicleInfo.context
        )
    }

    /// セッション車両に一致する `custom_obd_pid_definitions` をリクエスト別にマップ化します。
    ///
    /// 責務: 車両固有定義を全車両共通（`vehicleID == nil`）より優先し、`responseHeader` 復元元として保持します。
    private func loadCustomDefinitions(
        for session: ConnectionSession,
        accountIdentifier: String,
        resolvedModelCode: String?
    ) throws -> [OBDPIDRequest: CustomOBDPIDDefinition] {
        let candidates: [CustomOBDPIDDefinition]
        if let vehicleID = session.vehicle?.id {
            candidates = try customDefinitionRepository.activeDefinitions(
                for: accountIdentifier,
                vehicleID: vehicleID,
                includeShared: true
            )
        } else {
            candidates = try customDefinitionRepository
                .activeDefinitions(for: accountIdentifier)
                .filter { $0.vehicleID == nil }
        }

        let filtered = candidates.filter { custom in
            matchesCustomVehicleScope(custom, sessionVehicleID: session.vehicle?.id, resolvedModelCode: resolvedModelCode)
        }
        var mapped: [OBDPIDRequest: CustomOBDPIDDefinition] = [:]
        for candidate in filtered {
            let key = candidate.definition.request
            if let existing = mapped[key], !isPreferredCustom(candidate, over: existing, sessionVehicleID: session.vehicle?.id) {
                continue
            }
            mapped[key] = candidate
        }
        return mapped
    }

    /// 独自PID定義が対象セッションの車両スコープに適合するか判定します。
    ///
    /// 責務: 対象車両固有定義を許可し、共通定義内の他車種専用定義による `responseHeader` 誤復元を防ぎます。
    private func matchesCustomVehicleScope(
        _ custom: CustomOBDPIDDefinition,
        sessionVehicleID: VehicleID?,
        resolvedModelCode: String?
    ) -> Bool {
        if let sessionVehicleID, custom.vehicleID == sessionVehicleID {
            return true
        }
        guard custom.definition.isVehicleSpecific else { return true }
        guard let resolvedModelCode else { return false }
        return matchingPolicy.normalizedModelCode(custom.definition.vehicleModelCode) == resolvedModelCode
    }

    /// 同一 `OBDPIDRequest` に対する独自PIDの優先順位（対象車両固有優先・更新日時降順）を判定します。
    ///
    /// 責務: 共通定義より車両固有定義を優先して復元精度を高めます。
    private func isPreferredCustom(
        _ candidate: CustomOBDPIDDefinition,
        over existing: CustomOBDPIDDefinition,
        sessionVehicleID: VehicleID?
    ) -> Bool {
        let candidateOwnedByVehicle = sessionVehicleID != nil && candidate.vehicleID == sessionVehicleID
        let existingOwnedByVehicle = sessionVehicleID != nil && existing.vehicleID == sessionVehicleID
        if candidateOwnedByVehicle != existingOwnedByVehicle {
            return candidateOwnedByVehicle
        }
        return candidate.updatedAt > existing.updatedAt
    }

    /// Rawログ列から `.verified` 除外・変化統計集計・`responseHeader` 復元を行ったエントリ配列を構築します。
    ///
    /// 責務: 未定義応答（`missingDefinition`）と `.experimental` 定義を区別し、変化順で整列して返します。
    private func buildEntries(
        from rawEntries: [ConnectionSessionRawLogEntry],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition],
        customDefinitions: [OBDPIDRequest: CustomOBDPIDDefinition]
    ) -> [PIDDiscoverySessionRawHexEntry] {
        let sorted = rawEntries.sorted { $0.sequence < $1.sequence }
        let grouped = Dictionary(grouping: sorted, by: \.request)

        var observations: [PIDDiscoveryObservation] = []
        var metadataByRequest: [OBDPIDRequest: DefinitionMetadata] = [:]

        for (request, entries) in grouped {
            guard let metadata = resolveMetadata(
                for: request,
                resolvedDefinitions: resolvedDefinitions,
                customDefinitions: customDefinitions
            ) else {
                continue
            }
            guard let lastObservedAt = entries.map(\.observedAt).max() else { continue }
            observations.append(
                PIDDiscoveryObservation(
                    service: request.service,
                    pid: request.pid,
                    header: request.header,
                    responseHeader: metadata.responseHeader,
                    payloadHistory: entries.map(\.payload),
                    lastObservedAt: lastObservedAt
                )
            )
            metadataByRequest[request] = metadata
        }

        return observationPolicy.summarize(observations: observations).compactMap { candidate in
            guard let metadata = metadataByRequest[candidate.request] else { return nil }
            return PIDDiscoverySessionRawHexEntry(
                service: candidate.service,
                pid: candidate.pid,
                header: candidate.header,
                responseHeader: candidate.responseHeader,
                distinctValueCount: candidate.distinctValueCount,
                changeCount: candidate.changeCount,
                sampleCount: candidate.sampleCount,
                latestHexPayload: candidate.latestHexPayload,
                hasExistingDefinition: metadata.hasExistingDefinition,
                originKind: metadata.originKind,
                existingNameKey: metadata.existingNameKey,
                lastObservedAt: candidate.lastObservedAt
            )
        }
    }

    /// 対象リクエストが抽出対象（`.experimental` または未定義）かを判定し、メタデータを構築します。
    ///
    /// 責務: 有効な `.verified` 定義を除外し、`.experimental` と `missingDefinition` を区別して `responseHeader` を復元します。
    private func resolveMetadata(
        for request: OBDPIDRequest,
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition],
        customDefinitions: [OBDPIDRequest: CustomOBDPIDDefinition]
    ) -> DefinitionMetadata? {
        let publicDef = resolvedDefinitions[request]
        let activePublicDef = (publicDef?.isDeprecated == false) ? publicDef : nil
        if activePublicDef?.verificationStatus == .verified {
            return nil
        }

        let experimentalDef = (activePublicDef?.verificationStatus == .experimental) ? activePublicDef : nil
        let customDef = customDefinitions[request]
        let responseHeader = experimentalDef?.responseHeader ?? customDef?.definition.responseHeader
        let originKind = experimentalDef?.originKind ?? customDef?.definition.originKind

        return DefinitionMetadata(
            hasExistingDefinition: experimentalDef != nil,
            responseHeader: responseHeader,
            originKind: originKind,
            existingNameKey: experimentalDef?.nameKey
        )
    }
}
