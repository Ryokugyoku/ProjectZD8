import Foundation
import ZD8Domain

/// コミュニティ投稿・信頼性報告アウトボックスの送信、TTLキャッシュ同期、スコア算出、重複優先順位解決を行います。
@MainActor
struct SynchronizeCommunityPIDUseCase {
    /// 取得済み投稿・報告キャッシュの既定TTL（1時間）です。
    static let defaultCacheTTL: TimeInterval = 3_600
    /// アウトボックス項目の既定最大再試行回数です。
    static let defaultMaxRetryCount = 5
    /// 信頼性報告クエリの既定最大取得件数です。
    static let defaultReportFetchLimit = 200

    /// アウトボックス一括送信の結果サマリーです。
    nonisolated struct OutboxSyncSummary: Equatable, Sendable {
        /// 送信成功（NS-1 冪等確認含む）により `.sent` へ遷移した件数です。
        let sentCount: Int
        /// 送信失敗により `.failed` へ遷移した件数です。
        let failedCount: Int
        /// 再試行上限到達により今回送信を見送った件数です。
        let skippedExhaustedCount: Int
        /// レート制限受信時に遠隔から指示された待機秒数です（未受信時は `nil`）。
        let rateLimitedRetryAfterSeconds: TimeInterval?
        /// 協調キャンセルにより途中で中断された場合は `true` です。
        let cancelled: Bool
    }

    /// 同一 `definitionKey` の重複解決後のカタログ表示項目です。
    nonisolated struct ResolvedPIDCatalogEntry: Equatable, Sendable {
        /// 優先順位ルールに基づき代表採用されたPID定義です。
        let definition: OBDPIDDefinition
        /// 代表採用が端末独自PIDの場合のローカルエンティティです（公式/承認済み時は `nil`）。
        let customDefinition: CustomOBDPIDDefinition?
        /// 公式またはコミュニティ承認済み版が優先採用され、同キーのローカル独自PIDが非破壊並存している場合は `true` です。
        let isPromotedLocalDuplicate: Bool
        /// 非破壊で並存している同キーのローカル独自PID一覧です（整理バッジ表示用）。
        let supersededLocalDefinitions: [CustomOBDPIDDefinition]
    }

    /// `flushOutbox` 実行中の件数集計ワークスペースです。
    private struct FlushCounters {
        var sentCount = 0
        var failedCount = 0
        var skippedExhaustedCount = 0
        var rateLimitedRetryAfterSeconds: TimeInterval?
        var cancelled = false
    }

    /// 同一 `definitionKey` 内の候補定義を一時集約するバケットです。
    private struct KeyCandidateBucket {
        var publicCandidates: [OBDPIDDefinition] = []
        var localCandidates: [CustomOBDPIDDefinition] = []
    }

    private let remotePort: any CommunityPIDSubmissionRemotePort
    private let cacheRepository: any PIDReliabilityCacheRepository
    private let customPIDRepository: (any CustomOBDPIDDefinitionRepository)?
    private let sha256Hex: @Sendable (String) -> String
    private let scoringPolicy: PIDReliabilityScoringPolicy
    private let matchingPolicy: VehicleConnectionMatchingPolicy
    private let maxRetryCount: Int
    private let now: @Sendable () -> Date

    /// コミュニティPID同期ユースケースを生成します。
    ///
    /// 責務: 遠隔ポート・キャッシュ/アウトボックス・独自PID状態連携・スコア算出依存を注入します。
    init(
        remotePort: any CommunityPIDSubmissionRemotePort,
        cacheRepository: any PIDReliabilityCacheRepository,
        customPIDRepository: (any CustomOBDPIDDefinitionRepository)? = nil,
        sha256Hex: @escaping @Sendable (String) -> String,
        scoringPolicy: PIDReliabilityScoringPolicy = .init(),
        matchingPolicy: VehicleConnectionMatchingPolicy = .init(),
        maxRetryCount: Int = defaultMaxRetryCount,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.remotePort = remotePort
        self.cacheRepository = cacheRepository
        self.customPIDRepository = customPIDRepository
        self.sha256Hex = sha256Hex
        self.scoringPolicy = scoringPolicy
        self.matchingPolicy = matchingPolicy
        self.maxRetryCount = max(1, maxRetryCount)
        self.now = now
    }

    /// スタック復旧後に待機・再試行対象のアウトボックスエントリを順次送信します。
    ///
    /// 責務: `recoverStuckUploadingEntries` 実行後にリトライ上限内の項目を送信し、成功（NS-1含む）・失敗・キャンセルを永続化します。
    @discardableResult
    func flushOutbox(for accountIdentifier: String) async throws -> OutboxSyncSummary {
        let trimmedAccount = accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAccount.isEmpty else {
            return OutboxSyncSummary(sentCount: 0, failedCount: 0, skippedExhaustedCount: 0, rateLimitedRetryAfterSeconds: nil, cancelled: false)
        }

        try cacheRepository.recoverStuckUploadingEntries(for: trimmedAccount, updatedAt: now())
        let pendingEntries = try cacheRepository.pendingOutboxEntries(for: trimmedAccount)
        var counters = FlushCounters()

        for entry in pendingEntries {
            if Task.isCancelled { counters.cancelled = true; break }
            if entry.retryCount >= maxRetryCount { counters.skippedExhaustedCount += 1; continue }
            let shouldStop = try await processOutboxEntry(entry, accountIdentifier: trimmedAccount, counters: &counters)
            if shouldStop { break }
        }
        return OutboxSyncSummary(
            sentCount: counters.sentCount,
            failedCount: counters.failedCount,
            skippedExhaustedCount: counters.skippedExhaustedCount,
            rateLimitedRetryAfterSeconds: counters.rateLimitedRetryAfterSeconds,
            cancelled: counters.cancelled
        )
    }

    /// 指定車両型式のコミュニティPID投稿一覧をTTLキャッシュ尊重で同期取得します。
    ///
    /// 責務: キャッシュヒット時は即返却し、ミスまたは強制更新時は公開DBから取得してキャッシュとローカル審査状態を更新します。
    func loadSubmissions(
        forVehicleModelCode modelCode: String?,
        accountIdentifier: String,
        forceRefresh: Bool = false,
        ttl: TimeInterval = defaultCacheTTL
    ) async throws -> [CommunityPIDSubmission] {
        guard let normalizedCode = matchingPolicy.normalizedModelCode(modelCode) else {
            return []
        }
        let trimmedAccount = accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentNow = now()
        if !forceRefresh,
           !trimmedAccount.isEmpty,
           let cached = try? cacheRepository.cachedSubmissions(
               forVehicleModelCode: normalizedCode,
               accountIdentifier: trimmedAccount,
               referenceNow: currentNow
           ) {
            return cached
        }

        let fetched = try await remotePort.fetchSubmissions(vehicleModelCode: normalizedCode)
        if !trimmedAccount.isEmpty {
            try? cacheRepository.saveCachedSubmissions(
                fetched,
                forVehicleModelCode: normalizedCode,
                accountIdentifier: trimmedAccount,
                fetchedAt: currentNow,
                expiresAt: currentNow.addingTimeInterval(max(0, ttl))
            )
            reconcileLocalSubmissionStatuses(with: fetched, accountIdentifier: trimmedAccount, at: currentNow)
        }
        return fetched
    }

    /// 指定PID定義の信頼性報告をTTLキャッシュ尊重で取得し、閉形式信頼性スコアを算出します。
    ///
    /// 責務: 365日遡及〜未来+24時間上限（C-5）で報告を取得・キャッシュし、`PIDReliabilityScoringPolicy` で評価します。
    func loadReliabilityScore(
        for definition: OBDPIDDefinition,
        targetFormulaDigestOverride: String? = nil,
        accountIdentifier: String,
        forceRefresh: Bool = false,
        ttl: TimeInterval = defaultCacheTTL,
        limit: Int = defaultReportFetchLimit
    ) async throws -> PIDReliabilityScore {
        let trimmedOverride = targetFormulaDigestOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetDigest = (trimmedOverride?.isEmpty == false ? trimmedOverride : nil)
            ?? Self.makeFormulaDigest(for: definition, sha256Hex: sha256Hex)
        let definitionKey = definition.definitionKey
        let trimmedAccount = accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentNow = now()

        if !forceRefresh,
           !trimmedAccount.isEmpty,
           let cached = try? cacheRepository.cachedReliabilityReports(
               forDefinitionKey: definitionKey,
               accountIdentifier: trimmedAccount,
               referenceNow: currentNow
           ) {
            return scoringPolicy.evaluate(signals: cached.map(\.signal), targetFormulaDigest: targetDigest, referenceNow: currentNow)
        }

        let earliestDate = currentNow.addingTimeInterval(-PIDReliabilityScoringPolicy.maxLookbackWindowSeconds)
        let latestDate = currentNow.addingTimeInterval(PIDReliabilityScoringPolicy.futureSkewToleranceSeconds)
        let fetched = try await remotePort.fetchReliabilityReports(
            definitionKey: definitionKey,
            reportedFormulaDigest: targetDigest,
            since: earliestDate,
            until: latestDate,
            limit: limit
        )
        if !trimmedAccount.isEmpty {
            let modelCode = matchingPolicy.normalizedModelCode(definition.vehicleModelCode) ?? ""
            try? cacheRepository.saveCachedReliabilityReports(
                fetched,
                forDefinitionKey: definitionKey,
                vehicleModelCode: modelCode,
                accountIdentifier: trimmedAccount,
                fetchedAt: currentNow,
                expiresAt: currentNow.addingTimeInterval(max(0, ttl))
            )
        }
        return scoringPolicy.evaluate(signals: fetched.map(\.signal), targetFormulaDigest: targetDigest, referenceNow: currentNow)
    }

    /// 同一車両型式内の重複 `definitionKey` に対して公式・承認・独自の優先順位を解決します。
    ///
    /// 責務: 公式 `verified` > コミュニティ承認 `verified` > 公式/承認 `experimental` > ローカル独自 `experimental` で代表を選びます。
    func resolveEffectiveDefinitions(
        publicDefinitions: [OBDPIDDefinition],
        localCustomDefinitions: [CustomOBDPIDDefinition],
        forVehicleModelCode modelCode: String? = nil
    ) -> [ResolvedPIDCatalogEntry] {
        let normalizedTarget = modelCode.flatMap { matchingPolicy.normalizedModelCode($0) }
        let grouped = groupCandidatesByDefinitionKey(
            publicDefinitions: publicDefinitions,
            localCustomDefinitions: localCustomDefinitions,
            normalizedModelCode: normalizedTarget
        )

        return grouped.values.compactMap { resolveBucket($0) }
            .sorted { lhs, rhs in
                if lhs.definition.originDisplayPriority != rhs.definition.originDisplayPriority {
                    return lhs.definition.originDisplayPriority > rhs.definition.originDisplayPriority
                }
                return lhs.definition.definitionKey < rhs.definition.definitionKey
            }
    }

    /// `PIDMasterVerifier` と同一規則の正規化数式ダイジェスト（SHA-256）を算出します。
    ///
    /// 責務: `formula`/`maximumValue`/`minimumValue`/`requiredByteCount`/`unit` の正規化JSONへ注入SHA-256を適用します。
    static func makeFormulaDigest(
        for definition: OBDPIDDefinition,
        sha256Hex: (String) -> String
    ) -> String {
        let encodeString: (String) -> String = { value in
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes]
            let data = (try? encoder.encode(value)) ?? Data("\"\"".utf8)
            return String(decoding: data, as: UTF8.self)
        }
        let formula = (definition.formula ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = definition.unit.trimmingCharacters(in: .whitespacesAndNewlines)
        let maxText = definition.maximumValue.flatMap { $0.isFinite ? String($0) : nil } ?? "null"
        let minText = definition.minimumValue.flatMap { $0.isFinite ? String($0) : nil } ?? "null"
        let bytesText = definition.requiredByteCount.map(String.init) ?? "null"
        let entries: [(String, String)] = [
            ("formula", encodeString(formula)),
            ("maximumValue", maxText),
            ("minimumValue", minText),
            ("requiredByteCount", bytesText),
            ("unit", encodeString(unit))
        ]
        let body = entries.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",")
        return sha256Hex("{\(body)}")
    }

    /// 単一アウトボックスエントリを送信中へ遷移させ、成功・失敗・キャンセルに応じた状態更新を行います。
    ///
    /// 責務: 送信開始・NS-1 冪等含むリモート送信・ローカル投稿状態同期・エラー/レート制限ハンドリングを実行します。
    private func processOutboxEntry(
        _ entry: CommunityPIDOutboxEntry,
        accountIdentifier: String,
        counters: inout FlushCounters
    ) async throws -> Bool {
        try cacheRepository.updateOutboxStatus(
            id: entry.id, for: accountIdentifier, status: .uploading,
            retryCount: entry.retryCount, lastError: entry.lastError, updatedAt: now()
        )
        do {
            try await dispatchOutboxEntry(entry, accountIdentifier: accountIdentifier)
            try cacheRepository.updateOutboxStatus(
                id: entry.id, for: accountIdentifier, status: .sent,
                retryCount: entry.retryCount, lastError: nil, updatedAt: now()
            )
            counters.sentCount += 1
            return false
        } catch is CancellationError {
            try? cacheRepository.updateOutboxStatus(
                id: entry.id, for: accountIdentifier, status: .queued,
                retryCount: entry.retryCount, lastError: entry.lastError, updatedAt: now()
            )
            counters.cancelled = true
            return true
        } catch {
            return handleOutboxFailure(error, entry: entry, accountIdentifier: accountIdentifier, counters: &counters)
        }
    }

    /// アウトボックスエントリの種別に応じてリモートポートへ送信し、必要時はローカル状態を更新します。
    ///
    /// 責務: `.submission` と `.report` のペイロード復号・リモート送信・投稿ステータス同期を分岐実行します。
    private func dispatchOutboxEntry(
        _ entry: CommunityPIDOutboxEntry,
        accountIdentifier: String
    ) async throws {
        let decoder = JSONDecoder()
        switch entry.kind {
        case .submission:
            let submission = try decoder.decode(CommunityPIDSubmission.self, from: entry.payloadData)
            let persisted = try await remotePort.submitDefinition(submission)
            if let customPIDID = entry.customPIDID,
               (try? customPIDRepository?.definition(id: customPIDID, for: accountIdentifier)) != nil {
                try? customPIDRepository?.updateCommunityStatus(
                    id: customPIDID,
                    for: accountIdentifier,
                    status: persisted.reviewStatus,
                    recordName: persisted.recordName,
                    updatedAt: now()
                )
            }
        case .report:
            let report = try decoder.decode(CommunityPIDReliabilityReport.self, from: entry.payloadData)
            try await remotePort.submitReliabilityReport(report)
        }
    }

    /// アウトボックス送信失敗時の再試行回数加算・`.failed` 更新・レート制限中断判定を行います。
    ///
    /// 責務: エラー詳細を永続化し、`rateLimited` 時は残りの送信を即時停止すべきことを返却します。
    private func handleOutboxFailure(
        _ error: any Error,
        entry: CommunityPIDOutboxEntry,
        accountIdentifier: String,
        counters: inout FlushCounters
    ) -> Bool {
        let nextRetry = entry.retryCount + 1
        try? cacheRepository.updateOutboxStatus(
            id: entry.id, for: accountIdentifier, status: .failed,
            retryCount: nextRetry, lastError: describeOutboxError(error), updatedAt: now()
        )
        counters.failedCount += 1
        if case let CommunityPIDSubmissionRemoteError.rateLimited(retryAfterSeconds, _) = error {
            counters.rateLimitedRetryAfterSeconds = retryAfterSeconds
            return true
        }
        return false
    }

    /// 取得した公開投稿一覧の審査結果（`.approved` / `.rejected` 等）をローカル独自PIDへ反映します。
    ///
    /// 責務: 一致する `communityRecordName` を持つローカル定義の審査状態のみを非破壊で最新化します。
    private func reconcileLocalSubmissionStatuses(
        with remoteSubmissions: [CommunityPIDSubmission],
        accountIdentifier: String,
        at currentNow: Date
    ) {
        guard let customPIDRepository,
              let localDefinitions = try? customPIDRepository.activeDefinitions(for: accountIdentifier) else {
            return
        }
        let remoteByRecordName = Dictionary(
            remoteSubmissions.map { ($0.recordName, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for local in localDefinitions {
            guard let recordName = local.communityRecordName,
                  let remote = remoteByRecordName[recordName],
                  local.communitySubmissionStatus != remote.reviewStatus else {
                continue
            }
            try? customPIDRepository.updateCommunityStatus(
                id: local.id,
                for: accountIdentifier,
                status: remote.reviewStatus,
                recordName: remote.recordName,
                updatedAt: currentNow
            )
        }
    }

    /// 公開定義とローカル独自定義を `definitionKey` ごとの候補バケットへ集約します。
    ///
    /// 責務: 論理削除済みローカル定義と指定型式不一致定義を除外し、キー単位の比較準備を行います。
    private func groupCandidatesByDefinitionKey(
        publicDefinitions: [OBDPIDDefinition],
        localCustomDefinitions: [CustomOBDPIDDefinition],
        normalizedModelCode: String?
    ) -> [String: KeyCandidateBucket] {
        var buckets: [String: KeyCandidateBucket] = [:]
        for definition in publicDefinitions where !definition.isDeprecated {
            if let normalizedModelCode,
               matchingPolicy.normalizedModelCode(definition.vehicleModelCode) != normalizedModelCode {
                continue
            }
            buckets[definition.definitionKey, default: KeyCandidateBucket()].publicCandidates.append(definition)
        }
        for custom in localCustomDefinitions where !custom.isDeleted {
            if let normalizedModelCode,
               matchingPolicy.normalizedModelCode(custom.definition.vehicleModelCode) != normalizedModelCode {
                continue
            }
            buckets[custom.definition.definitionKey, default: KeyCandidateBucket()].localCandidates.append(custom)
        }
        return buckets
    }

    /// 1つの `definitionKey` バケットから最優先の代表定義を選び、並存ローカル定義を紐付けます。
    ///
    /// 責務: 優先順位（公式verified > 承認verified > 公式/承認experimental > ローカルexperimental）と並存判定を決定します。
    private func resolveBucket(_ bucket: KeyCandidateBucket) -> ResolvedPIDCatalogEntry? {
        let sortedPublic = bucket.publicCandidates.sorted(by: isHigherPriorityPublicDefinition)
        let sortedLocal = bucket.localCandidates.sorted { $0.updatedAt > $1.updatedAt }

        if let bestPublic = sortedPublic.first, let bestLocal = sortedLocal.first {
            if bestPublic.originDisplayPriority >= bestLocal.definition.originDisplayPriority {
                return ResolvedPIDCatalogEntry(
                    definition: bestPublic,
                    customDefinition: nil,
                    isPromotedLocalDuplicate: bestPublic.verificationStatus == .verified,
                    supersededLocalDefinitions: sortedLocal
                )
            }
            return ResolvedPIDCatalogEntry(
                definition: bestLocal.definition,
                customDefinition: bestLocal,
                isPromotedLocalDuplicate: false,
                supersededLocalDefinitions: Array(sortedLocal.dropFirst())
            )
        }
        if let bestPublic = sortedPublic.first {
            return ResolvedPIDCatalogEntry(
                definition: bestPublic,
                customDefinition: nil,
                isPromotedLocalDuplicate: false,
                supersededLocalDefinitions: []
            )
        }
        guard let bestLocal = sortedLocal.first else { return nil }
        return ResolvedPIDCatalogEntry(
            definition: bestLocal.definition,
            customDefinition: bestLocal,
            isPromotedLocalDuplicate: false,
            supersededLocalDefinitions: Array(sortedLocal.dropFirst())
        )
    }

    /// 公開定義同士の優先順位比較（`originDisplayPriority` → `revision` → `priority` → `cloudkitPublic`）です。
    ///
    /// 責務: 同一 `definitionKey` 内で決定的に最優先の公開定義を選びます。
    private func isHigherPriorityPublicDefinition(
        _ lhs: OBDPIDDefinition,
        _ rhs: OBDPIDDefinition
    ) -> Bool {
        if lhs.originDisplayPriority != rhs.originDisplayPriority {
            return lhs.originDisplayPriority > rhs.originDisplayPriority
        }
        if lhs.revision != rhs.revision {
            return lhs.revision > rhs.revision
        }
        if lhs.priority != rhs.priority {
            return lhs.priority > rhs.priority
        }
        return lhs.masterSource == .cloudkitPublic && rhs.masterSource != .cloudkitPublic
    }

    /// エラーをアウトボックス保存用の簡潔な診断文字列へ整形します。
    ///
    /// 責務: レート制限エラーはコードと待機秒数を残し、その他エラーは型名・説明を安全に記録します。
    private func describeOutboxError(_ error: any Error) -> String {
        switch error {
        case let CommunityPIDSubmissionRemoteError.rateLimited(retryAfterSeconds, code):
            let retryText = retryAfterSeconds.map { String(Int($0.rounded())) } ?? "none"
            return "rate_limited:\(code):retry_after=\(retryText)"
        case CommunityPIDSubmissionRemoteError.paginationLimitExceeded:
            return "pagination_limit_exceeded"
        case CommunityPIDSubmissionRemoteError.invalidRemoteRecord:
            return "invalid_remote_record"
        default:
            return String(describing: error)
        }
    }
}
