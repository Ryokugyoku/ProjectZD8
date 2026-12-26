import Foundation
import ZD8Domain

/// 実車観測に基づくPID信頼性報告を日次上限検証の上でアウトボックスへ登録します。
@MainActor
struct SubmitPIDReliabilityReportUseCase {
    /// 同一 `definitionKey` に対する24時間以内の報告上限件数です。
    static let dailyPerDefinitionLimit = 3
    /// アカウント全体に対する24時間以内の報告上限件数です。
    static let dailyTotalLimit = 20
    /// 日次報告上限を集計する遡及時間幅（24時間）です。
    private static let quotaWindowSeconds: TimeInterval = 86_400

    /// 信頼性報告登録処理で明示的に通知する入力・上限エラーです。
    enum Error: Swift.Error, Equatable {
        /// アカウント識別子が空のため報告登録を実行できません。
        case emptyAccountIdentifier
        /// 対象PID定義に有効な車種型式コードが設定されていません。
        case invalidVehicleModelCode
        /// 観測サンプル数が負の値です。
        case invalidObservedSampleCount
        /// 匿名報告者識別子が空文字のため報告を構築できません。
        case invalidReporterFingerprint
        /// 対象数式ダイジェストが空文字のため報告を構築できません。
        case invalidFormulaDigest
        /// 過去24時間の全定義合計報告数が日次上限（20件）に達しています。
        case dailyTotalReportQuotaExceeded(limit: Int)
        /// 過去24時間の同一 `definitionKey` 報告数が日次上限（3件）に達しています。
        case dailyDefinitionReportQuotaExceeded(definitionKey: String, limit: Int)
    }

    /// 信頼性報告の登録に必要な入力値です。
    nonisolated struct Request: Equatable, Sendable {
        /// 報告対象とする車種専用OBD PID定義です。
        let definition: OBDPIDDefinition
        /// 実車観測の成否・結果種別です。
        let outcome: PIDReliabilityReportOutcome
        /// 外部基準計器（参照メーター等）での裏取り有無（自己申告）です。
        let hasReferenceMeterVerification: Bool
        /// 観測したサンプル件数（0以上）です。
        let observedSampleCount: Int
        /// 明示的に指定する対象数式ダイジェストです（`nil` 時は定義から算出）。
        let reportedFormulaDigestOverride: String?

        /// 信頼性報告リクエストを生成します。
        ///
        /// 責務: 対象定義・観測結果・参照器裏取り自己申告・サンプル数を不変値として保持します。
        /// - Parameters:
        ///   - definition: 報告対象のOBD PID定義。
        ///   - outcome: 実車観測の結果種別。
        ///   - hasReferenceMeterVerification: 自己申告による参照器確認有無。
        ///   - observedSampleCount: 観測サンプル件数。
        ///   - reportedFormulaDigestOverride: 任意の上書き数式ダイジェスト。
        init(
            definition: OBDPIDDefinition,
            outcome: PIDReliabilityReportOutcome,
            hasReferenceMeterVerification: Bool = false,
            observedSampleCount: Int,
            reportedFormulaDigestOverride: String? = nil
        ) {
            self.definition = definition
            self.outcome = outcome
            self.hasReferenceMeterVerification = hasReferenceMeterVerification
            self.observedSampleCount = observedSampleCount
            self.reportedFormulaDigestOverride = reportedFormulaDigestOverride
        }
    }

    /// アウトボックス登録および日次履歴参照境界です。
    private let cacheRepository: any PIDReliabilityCacheRepository
    /// ドメイン分離済み匿名報告者指紋の生成クロージャです。
    private let reporterFingerprint: @Sendable (String) -> String
    /// 数式ダイジェスト生成用のSHA-256（小文字16進）変換クロージャです。
    private let sha256Hex: @Sendable (String) -> String
    /// 車両型式コードの正規化ポリシーです。
    private let matchingPolicy: VehicleConnectionMatchingPolicy
    /// 報告日時・作成日時の生成処理です。
    private let now: @Sendable () -> Date
    /// 追記専用レコード名（`prep-<UUID>`）およびアウトボックスIDのUUID生成処理です。
    private let makeUUID: @Sendable () -> UUID

    /// 信頼性報告ユースケースを生成します。
    ///
    /// 責務: アウトボックス永続化境界・匿名指紋生成器・SHA-256注入を固定して報告登録処理を初期化します。
    /// - Parameters:
    ///   - cacheRepository: アウトボックスおよびキャッシュ永続化境界。
    ///   - reporterFingerprint: アカウント識別子から公開用匿名指紋を導出するクロージャ。
    ///   - sha256Hex: 正規化文字列を小文字16進SHA-256へ変換するクロージャ。
    ///   - matchingPolicy: 車種型式コード正規化ポリシー。
    ///   - now: 現在日時供給元。
    ///   - makeUUID: UUID生成器。
    init(
        cacheRepository: any PIDReliabilityCacheRepository,
        reporterFingerprint: @escaping @Sendable (String) -> String,
        sha256Hex: @escaping @Sendable (String) -> String,
        matchingPolicy: VehicleConnectionMatchingPolicy = .init(),
        now: @escaping @Sendable () -> Date = Date.init,
        makeUUID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.cacheRepository = cacheRepository
        self.reporterFingerprint = reporterFingerprint
        self.sha256Hex = sha256Hex
        self.matchingPolicy = matchingPolicy
        self.now = now
        self.makeUUID = makeUUID
    }

    /// 信頼性報告を検証し、`prep-<UUID>` を事前採番してアウトボックスへ登録します。
    ///
    /// 責務: 同一定義1日3件・全体1日20件の日次上限と入力契約を検証し、`prep-<UUID>` 付きで永続化します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - request: 信頼性報告リクエスト。
    /// - Returns: アウトボックスへ登録された `CommunityPIDReliabilityReport`。
    /// - Throws: 入力不正・日次上限超過・永続書込エラー。
    @discardableResult
    func submit(
        accountIdentifier: String,
        request: Request
    ) throws -> CommunityPIDReliabilityReport {
        try validateAccountAndInput(accountIdentifier: accountIdentifier, request: request)
        guard let normalizedModelCode = matchingPolicy.normalizedModelCode(
            request.definition.vehicleModelCode
        ) else {
            throw Error.invalidVehicleModelCode
        }

        let currentNow = now()
        let definitionKey = request.definition.definitionKey
        try ensureDailyReportQuotas(
            for: accountIdentifier,
            definitionKey: definitionKey,
            at: currentNow
        )

        let fingerprint = try resolveReporterFingerprint(for: accountIdentifier)
        let formulaDigest = try resolveFormulaDigest(for: request)
        let report = makeReport(
            definitionKey: definitionKey,
            vehicleModelCode: normalizedModelCode,
            fingerprint: fingerprint,
            formulaDigest: formulaDigest,
            request: request,
            at: currentNow
        )

        try enqueueReport(
            report,
            accountIdentifier: accountIdentifier,
            formulaDigest: formulaDigest,
            at: currentNow
        )
        return report
    }

    /// アカウント識別子とサンプル数の基本契約を検査します。
    ///
    /// 責務: 空アカウント識別子および負の観測サンプル数を境界入口で拒否します。
    private func validateAccountAndInput(
        accountIdentifier: String,
        request: Request
    ) throws {
        let trimmedAccount = accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAccount.isEmpty else {
            throw Error.emptyAccountIdentifier
        }
        guard request.observedSampleCount >= 0 else {
            throw Error.invalidObservedSampleCount
        }
    }

    /// 過去24時間の報告件数が全体20件・同一 `definitionKey` 3件の上限未満であることを確認します。
    ///
    /// 責務: 全体スパムおよび特定定義への連続集中報告を防ぐ2段階クォータを検証します。
    private func ensureDailyReportQuotas(
        for accountIdentifier: String,
        definitionKey: String,
        at currentNow: Date
    ) throws {
        let since = currentNow.addingTimeInterval(-Self.quotaWindowSeconds)
        let recentEntries = try cacheRepository.outboxEntries(
            for: accountIdentifier,
            kind: .report,
            since: since
        )
        guard recentEntries.count < Self.dailyTotalLimit else {
            throw Error.dailyTotalReportQuotaExceeded(limit: Self.dailyTotalLimit)
        }

        let decoder = JSONDecoder()
        let sameDefinitionCount = recentEntries.reduce(into: 0) { count, entry in
            guard let decoded = try? decoder.decode(
                CommunityPIDReliabilityReport.self,
                from: entry.payloadData
            ),
            decoded.definitionKey == definitionKey else {
                return
            }
            count += 1
        }
        guard sameDefinitionCount < Self.dailyPerDefinitionLimit else {
            throw Error.dailyDefinitionReportQuotaExceeded(
                definitionKey: definitionKey,
                limit: Self.dailyPerDefinitionLimit
            )
        }
    }

    /// 注入された生成器から空でない公開用匿名指紋を取得します。
    ///
    /// 責務: Application層へハッシュ実装を持ち込まず、非空の匿名報告者識別子を確保します。
    private func resolveReporterFingerprint(for accountIdentifier: String) throws -> String {
        let fingerprint = reporterFingerprint(accountIdentifier)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fingerprint.isEmpty else {
            throw Error.invalidReporterFingerprint
        }
        return fingerprint
    }

    /// 上書き指定または対象PID定義から非空の正規化数式ダイジェストを導出します。
    ///
    /// 責務: 同期・集計層と同一の数式ダイジェスト規則を適用し、空値を拒否します。
    private func resolveFormulaDigest(for request: Request) throws -> String {
        let overrideValue = request.reportedFormulaDigestOverride?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let digest = if let overrideValue, !overrideValue.isEmpty {
            overrideValue
        } else {
            SynchronizeCommunityPIDUseCase.makeFormulaDigest(
                for: request.definition,
                sha256Hex: sha256Hex
            ).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !digest.isEmpty else {
            throw Error.invalidFormulaDigest
        }
        return digest
    }

    /// 事前採番 `prep-<UUID>` 付きの `CommunityPIDReliabilityReport` を構築します。
    ///
    /// 責務: 追記専用レコード名・正規化型式・報告シグナルを不変ペイロードへ組み立てます。
    private func makeReport(
        definitionKey: String,
        vehicleModelCode: String,
        fingerprint: String,
        formulaDigest: String,
        request: Request,
        at currentNow: Date
    ) -> CommunityPIDReliabilityReport {
        let reportID = makeUUID()
        let signal = PIDReliabilitySignal(
            reporterFingerprint: fingerprint,
            outcome: request.outcome,
            hasReferenceMeterVerification: request.hasReferenceMeterVerification,
            observedSampleCount: request.observedSampleCount,
            reportedFormulaDigest: formulaDigest,
            reportedAt: currentNow
        )
        return CommunityPIDReliabilityReport(
            id: reportID,
            recordName: CommunityPIDReliabilityReport.makeRecordName(for: reportID),
            definitionKey: definitionKey,
            vehicleModelCode: vehicleModelCode,
            signal: signal
        )
    }

    /// 構築した信頼性報告を `.queued` 状態でアウトボックスへ永続化します。
    ///
    /// 責務: オフライン時も再送できるよう不透明 `prep-<UUID>` と JSON ペイロードを保存します。
    private func enqueueReport(
        _ report: CommunityPIDReliabilityReport,
        accountIdentifier: String,
        formulaDigest: String,
        at currentNow: Date
    ) throws {
        let payloadData = try JSONEncoder().encode(report)
        let entry = CommunityPIDOutboxEntry(
            id: makeUUID(),
            accountIdentifier: accountIdentifier,
            customPIDID: nil,
            kind: .report,
            submissionDigest: formulaDigest,
            recordName: report.recordName,
            payloadData: payloadData,
            status: .queued,
            retryCount: 0,
            lastError: nil,
            createdAt: currentNow,
            updatedAt: currentNow
        )
        try cacheRepository.enqueueOutboxEntry(entry)
    }
}
