import Foundation
import ZD8Domain

/// 端末内で検証済みの車種専用独自OBD PID定義をコミュニティ投稿アウトボックスへ登録します。
@MainActor
struct SubmitCommunityPIDUseCase {
    /// 1アカウントあたりの24時間コミュニティ投稿上限件数です。
    static let dailySubmissionLimit = 10
    /// 日次投稿上限を集計する遡及時間幅（24時間）です。
    private static let quotaWindowSeconds: TimeInterval = 86_400

    /// コミュニティ投稿登録処理で明示的に通知する入力・制約エラーです。
    enum Error: Swift.Error, Equatable {
        /// アカウント識別子が空のため投稿登録を実行できません。
        case emptyAccountIdentifier
        /// 指定IDの独自PID定義が存在しないか、既に論理削除済みです。
        case customDefinitionNotFound
        /// 外部DB転載禁止および匿名公開への同意チェックが完了していません。
        case licenseAttestationRequired
        /// 過去24時間の投稿数が日次上限に達しています。
        case dailySubmissionQuotaExceeded(limit: Int)
        /// 匿名投稿者識別子が空文字のため投稿を構築できません。
        case invalidReporterFingerprint
        /// 重複判定ダイジェストが空文字のため投稿を構築できません。
        case invalidSubmissionDigest
    }

    /// コミュニティ投稿実行に必要な入力値です。
    nonisolated struct Request: Equatable, Sendable {
        /// 投稿対象とするローカル独自PID定義のUUIDです。
        let customPIDID: UUID
        /// 投稿規約・匿名公開・外部DB転載禁止への明示同意フラグです。
        let hasAcceptedLicenseAttestation: Bool
        /// 投稿時に上書き設定する一次資料または実車検証記録のURIです（`nil` 時は既存値を使用）。
        let sourceURI: String?
        /// 投稿時に上書き設定する表示名です（`nil` 時は既存値を使用）。
        let displayName: String?
        /// 投稿時に上書き設定する補足メモです（`nil` 時は既存値を使用）。
        let notes: String?
        /// 投稿時に上書き添付する代表生応答バイト列です（`nil` 時は既存値を使用）。
        let sampleHexPayload: [UInt8]?
        /// 投稿時に上書き設定する共通指標キーです（`nil` 時は既存値を使用）。
        let canonicalMetricKey: String?
        /// 投稿時に上書き設定する5系統カテゴリです（`nil` 時は既存値を使用）。
        let category: OBDPIDCategory?

        /// コミュニティ投稿リクエストを生成します。
        ///
        /// 責務: 対象独自PID識別子・ライセンス同意状態・任意の投稿時補正項目を保持します。
        /// - Parameters:
        ///   - customPIDID: 投稿対象のローカル独自PID UUID。
        ///   - hasAcceptedLicenseAttestation: ライセンス・匿名公開同意の有無。
        ///   - sourceURI: 上書きする検証資料URI。
        ///   - displayName: 上書きする表示名。
        ///   - notes: 上書きする補足メモ。
        ///   - sampleHexPayload: 上書きする代表生応答バイト列。
        ///   - canonicalMetricKey: 上書きする共通指標キー。
        ///   - category: 上書きする5系統カテゴリ。
        init(
            customPIDID: UUID,
            hasAcceptedLicenseAttestation: Bool,
            sourceURI: String? = nil,
            displayName: String? = nil,
            notes: String? = nil,
            sampleHexPayload: [UInt8]? = nil,
            canonicalMetricKey: String? = nil,
            category: OBDPIDCategory? = nil
        ) {
            self.customPIDID = customPIDID
            self.hasAcceptedLicenseAttestation = hasAcceptedLicenseAttestation
            self.sourceURI = sourceURI
            self.displayName = displayName
            self.notes = notes
            self.sampleHexPayload = sampleHexPayload
            self.canonicalMetricKey = canonicalMetricKey
            self.category = category
        }
    }

    /// 独自PID定義のローカル永続化境界です。
    private let customPIDRepository: any CustomOBDPIDDefinitionRepository
    /// アウトボックス登録および日次履歴参照境界です。
    private let cacheRepository: any PIDReliabilityCacheRepository
    /// ドメイン分離済み匿名投稿者指紋の生成クロージャです。
    private let reporterFingerprint: @Sendable (String) -> String
    /// 重複判定ダイジェスト生成用のSHA-256（小文字16進）変換クロージャです。
    private let sha256Hex: @Sendable (String) -> String
    /// 投稿候補の公開安全性・禁止ドメイン検査ポリシーです。
    private let validationPolicy: PIDDefinitionValidationPolicy
    /// 同意日時・作成日時の生成処理です。
    private let now: @Sendable () -> Date
    /// 不透明レコード名およびアウトボックスIDのUUID生成処理です。
    private let makeUUID: @Sendable () -> UUID

    /// コミュニティ投稿ユースケースを生成します。
    ///
    /// 責務: 永続化境界・匿名指紋生成器・SHA-256注入・検証ポリシーを固定して投稿登録処理を初期化します。
    /// - Parameters:
    ///   - customPIDRepository: 独自PID定義のローカル永続化境界。
    ///   - cacheRepository: アウトボックスおよびキャッシュ永続化境界。
    ///   - reporterFingerprint: アカウント識別子から公開用匿名指紋を導出するクロージャ。
    ///   - sha256Hex: 正規化文字列を小文字16進SHA-256へ変換するクロージャ。
    ///   - validationPolicy: 投稿候補バリデータ。
    ///   - now: 現在日時供給元。
    ///   - makeUUID: UUID生成器。
    init(
        customPIDRepository: any CustomOBDPIDDefinitionRepository,
        cacheRepository: any PIDReliabilityCacheRepository,
        reporterFingerprint: @escaping @Sendable (String) -> String,
        sha256Hex: @escaping @Sendable (String) -> String,
        validationPolicy: PIDDefinitionValidationPolicy = .init(),
        now: @escaping @Sendable () -> Date = Date.init,
        makeUUID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.customPIDRepository = customPIDRepository
        self.cacheRepository = cacheRepository
        self.reporterFingerprint = reporterFingerprint
        self.sha256Hex = sha256Hex
        self.validationPolicy = validationPolicy
        self.now = now
        self.makeUUID = makeUUID
    }

    /// 独自PIDを検証し、`csub-<UUID>` を事前採番して投稿アウトボックスへ登録します。
    ///
    /// 責務: ライセンス同意・日次上限10件・`validateCustomSubmission` を検証後にアウトボックス登録と `.pending` 更新を行います。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - request: コミュニティ投稿リクエスト。
    /// - Returns: アウトボックスへ登録された `CommunityPIDSubmission`。
    /// - Throws: 入力不備・同意未了・日次上限超過・`PIDDefinitionValidationError`・永続化エラー。
    @discardableResult
    func submit(
        accountIdentifier: String,
        request: Request
    ) throws -> CommunityPIDSubmission {
        try requireNonEmptyAccountIdentifier(accountIdentifier)
        guard request.hasAcceptedLicenseAttestation else {
            throw Error.licenseAttestationRequired
        }
        guard let customDefinition = try customPIDRepository.definition(
            id: request.customPIDID,
            for: accountIdentifier
        ) else {
            throw Error.customDefinitionNotFound
        }

        let currentNow = now()
        try ensureDailyQuotaAvailable(for: accountIdentifier, at: currentNow)
        let fingerprint = try resolveReporterFingerprint(for: accountIdentifier)
        let submission = try makeValidatedSubmission(
            from: customDefinition,
            request: request,
            fingerprint: fingerprint,
            at: currentNow
        )

        try enqueueSubmissionAndMarkPending(
            submission,
            customPIDID: customDefinition.id,
            accountIdentifier: accountIdentifier,
            at: currentNow
        )
        return submission
    }

    /// アカウント識別子が空文字でないことを検証します。
    ///
    /// 責務: 未サインインまたは空白のみのアカウント識別子を入口で遮断します。
    private func requireNonEmptyAccountIdentifier(_ accountIdentifier: String) throws {
        let trimmed = accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw Error.emptyAccountIdentifier
        }
    }

    /// 過去24時間の投稿アウトボックス件数が日次上限（10件）未満であることを確認します。
    ///
    /// 責務: 過剰投稿やスパムを防ぐため24時間窓の投稿件数クォータを強制します。
    private func ensureDailyQuotaAvailable(
        for accountIdentifier: String,
        at currentNow: Date
    ) throws {
        let since = currentNow.addingTimeInterval(-Self.quotaWindowSeconds)
        let recentEntries = try cacheRepository.outboxEntries(
            for: accountIdentifier,
            kind: .submission,
            since: since
        )
        guard recentEntries.count < Self.dailySubmissionLimit else {
            throw Error.dailySubmissionQuotaExceeded(limit: Self.dailySubmissionLimit)
        }
    }

    /// 注入された生成器から空でない公開用匿名指紋を取得します。
    ///
    /// 責務: Application層へハッシュ実装を持ち込まず、非空の匿名識別子を確保します。
    private func resolveReporterFingerprint(for accountIdentifier: String) throws -> String {
        let fingerprint = reporterFingerprint(accountIdentifier)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fingerprint.isEmpty else {
            throw Error.invalidReporterFingerprint
        }
        return fingerprint
    }

    /// ローカル独自PIDと投稿時補正値から `CommunityPIDSubmission` を構築し規約検証します。
    ///
    /// 責務: `csub-<UUID>` 採番・ライセンス同意証跡 `v1` 付与・`validateCustomSubmission` 強制を行います。
    private func makeValidatedSubmission(
        from customDefinition: CustomOBDPIDDefinition,
        request: Request,
        fingerprint: String,
        at currentNow: Date
    ) throws -> CommunityPIDSubmission {
        let candidateDefinition = makeCandidateOBDPIDDefinition(
            from: customDefinition.definition,
            request: request
        )
        let digest = try makeSubmissionDigest(for: candidateDefinition)
        let submissionID = makeUUID()
        let submission = CommunityPIDSubmission(
            id: submissionID,
            recordName: CommunityPIDSubmission.makeRecordName(for: submissionID),
            submissionDigest: digest,
            reporterFingerprint: fingerprint,
            definition: candidateDefinition,
            displayName: request.displayName ?? customDefinition.displayName,
            notes: request.notes ?? customDefinition.notes,
            sampleHexPayload: request.sampleHexPayload ?? customDefinition.sampleHexPayload,
            licenseAttestationVersion: CommunityPIDSubmission.currentLicenseAttestationVersion,
            licenseAttestedAt: currentNow,
            reviewStatus: .pending,
            promotedRevision: nil,
            approvedFormulaDigest: nil,
            submittedAt: currentNow
        )
        try validationPolicy.validateCustomSubmission(submission)
        return submission
    }

    /// 投稿用の `OBDPIDDefinition` を `.experimental`・`.cloudkitPublic` として組み立てます。
    ///
    /// 責務: 投稿時の上書き属性（`sourceURI` 等）を反映し、昇格前の公開候補属性を整えます。
    private func makeCandidateOBDPIDDefinition(
        from base: OBDPIDDefinition,
        request: Request
    ) -> OBDPIDDefinition {
        let resolvedSourceURI = request.sourceURI?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveSourceURI = (resolvedSourceURI?.isEmpty == false ? resolvedSourceURI : nil)
            ?? base.sourceURI
        return OBDPIDDefinition(
            service: base.service,
            pid: base.pid,
            header: base.header,
            responseHeader: base.responseHeader,
            vehicleModelCode: base.vehicleModelCode,
            canonicalMetricKey: request.canonicalMetricKey ?? base.canonicalMetricKey,
            category: request.category ?? base.category,
            transmissionType: base.transmissionType,
            modelYearFrom: base.modelYearFrom,
            modelYearTo: base.modelYearTo,
            vinPrefix: base.vinPrefix,
            nameKey: base.nameKey,
            requiredByteCount: base.requiredByteCount,
            formula: base.formula,
            unit: base.unit,
            minimumValue: base.minimumValue,
            maximumValue: base.maximumValue,
            priority: base.priority,
            pollingTier: base.pollingTier,
            verificationStatus: .experimental,
            isDeprecated: false,
            masterSource: .cloudkitPublic,
            sourceURI: effectiveSourceURI,
            revision: base.revision,
            summaryKey: base.summaryKey,
            highValueKey: base.highValueKey,
            lowValueKey: base.lowValueKey,
            correlationKey: base.correlationKey,
            originKind: base.originKind
        )
    }

    /// 重複検出用の正規化 `submissionDigest`（8列キー・受信ヘッダー・数式・単位）を生成します。
    ///
    /// 責務: 決定的な正規化文字列を注入SHA-256クロージャへ渡して非空ダイジェストを算出します。
    private func makeSubmissionDigest(for definition: OBDPIDDefinition) throws -> String {
        let normalizedFormula = (definition.formula ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUnit = definition.unit.trimmingCharacters(in: .whitespacesAndNewlines)
        let responseHeaderText = definition.responseHeader.map(String.init) ?? "null"
        let canonicalSource = [
            "definitionKey=\(definition.definitionKey)",
            "responseHeader=\(responseHeaderText)",
            "formula=\(normalizedFormula)",
            "unit=\(normalizedUnit)"
        ].joined(separator: "\n")

        let digest = sha256Hex(canonicalSource).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !digest.isEmpty else {
            throw Error.invalidSubmissionDigest
        }
        return digest
    }

    /// アウトボックス登録と独自PID投稿状態の `.pending` 更新を整合実行します。
    ///
    /// 責務: 状態更新失敗時は直前に積んだアウトボックス待機行を取り消して不整合を残しません。
    private func enqueueSubmissionAndMarkPending(
        _ submission: CommunityPIDSubmission,
        customPIDID: UUID,
        accountIdentifier: String,
        at currentNow: Date
    ) throws {
        let payloadData = try JSONEncoder().encode(submission)
        let entry = CommunityPIDOutboxEntry(
            id: makeUUID(),
            accountIdentifier: accountIdentifier,
            customPIDID: customPIDID,
            kind: .submission,
            submissionDigest: submission.submissionDigest,
            recordName: submission.recordName,
            payloadData: payloadData,
            status: .queued,
            retryCount: 0,
            lastError: nil,
            createdAt: currentNow,
            updatedAt: currentNow
        )
        try cacheRepository.enqueueOutboxEntry(entry)
        do {
            try customPIDRepository.updateCommunityStatus(
                id: customPIDID,
                for: accountIdentifier,
                status: .pending,
                recordName: submission.recordName,
                updatedAt: currentNow
            )
        } catch {
            try? cacheRepository.cancelQueuedOutboxEntry(id: entry.id, for: accountIdentifier)
            throw error
        }
    }
}
