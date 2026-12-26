import CloudKit
import Foundation
import os
import ZD8Domain

/// CloudKit Public DB へコミュニティPID投稿・信頼性報告を Create-only 送信し、候補・報告一覧を取得します。
///
/// 既存 `PIDMasterDefinition` には一切書き込まず、`_icloud = Create` 専用の `CommunityPIDSubmission` と
/// `PIDReliabilityReport` のみを扱います。
nonisolated final class CloudKitCommunityPIDStore: CommunityPIDSubmissionRemotePort, Sendable {
    /// CloudKit Public DB 上のコミュニティPID投稿レコード種別です。
    static let submissionRecordType = "CommunityPIDSubmission"
    /// CloudKit Public DB 上のPID信頼性報告レコード種別です。
    static let reportRecordType = "PIDReliabilityReport"
    /// 既定の CloudKit コンテナ識別子です。
    static let containerIdentifier = CloudKitPublicPIDMasterStore.containerIdentifier
    /// クエリを継続するページ数の上限です。
    static let maximumQueryPageCount = 1_000
    /// クライアントが信頼性報告を取得する際の最大件数上限です。
    static let maximumReliabilityReportLimit = 200
    private static let logger = Logger(subsystem: DiagnosticsLogSubsystem.identifier, category: "ProductDatabasePersistence")

    /// クエリ継続カーソルを本番 CloudKit とテスト用スタブで透過的に扱う表現です。
    enum QueryCursor: @unchecked Sendable { case cloudKit(CKQueryOperation.Cursor); case stub(String) }

    /// クエリ 1 ページ分の結果です。
    typealias QueryPage = (matchResults: [(CKRecord.ID, Result<CKRecord, any Error>)], queryCursor: QueryCursor?)

    /// ページ単位クエリ・単体取得・Create-only 保存の実行境界です（テスト時に差し替え可能）。
    struct DatabaseOperations: Sendable {
        let fetchFirstPage: @Sendable (CKQuery, Int?) async throws -> QueryPage
        let fetchNextPage: @Sendable (QueryCursor, Int?) async throws -> QueryPage
        let fetchRecord: @Sendable (CKRecord.ID) async throws -> CKRecord?
        let saveRecord: @Sendable (CKRecord) async throws -> CKRecord
    }

    private enum SubField {
        static let submissionID = "submissionID", submissionDigest = "submissionDigest", reporterFingerprint = "reporterFingerprint"
        static let vehicleModelCode = "vehicleModelCode", service = "service", pid = "pid", header = "header", responseHeader = "responseHeader"
        static let canonicalMetricKey = "canonicalMetricKey", category = "category", transmissionType = "transmissionType"
        static let modelYearFrom = "modelYearFrom", modelYearTo = "modelYearTo", vinPrefix = "vinPrefix", nameKey = "nameKey"
        static let displayName = "displayName", notes = "notes", requiredByteCount = "requiredByteCount", formula = "formula", unit = "unit"
        static let minimumValue = "minimumValue", maximumValue = "maximumValue", pollingTier = "pollingTier", sourceURI = "sourceURI"
        static let sampleHexPayload = "sampleHexPayload", licenseAttestationVersion = "licenseAttestationVersion"
        static let licenseAttestedAt = "licenseAttestedAt", reviewStatus = "reviewStatus", promotedRevision = "promotedRevision"
        static let approvedFormulaDigest = "approvedFormulaDigest", submittedAt = "submittedAt"
    }

    private enum RepField {
        static let definitionKey = "definitionKey", vehicleModelCode = "vehicleModelCode", reporterFingerprint = "reporterFingerprint"
        static let reportedFormulaDigest = "reportedFormulaDigest", reportOutcome = "reportOutcome"
        static let hasReferenceMeterVerification = "hasReferenceMeterVerification", observedSampleCount = "observedSampleCount"
        static let reportedAt = "reportedAt"
    }

    private let injectedContainer: CKContainer?
    private let injectedOperations: DatabaseOperations?
    private let missingRecordTypePolicy = CloudKitMissingRecordTypePolicy()
    private let validationPolicy = PIDDefinitionValidationPolicy()
    private let matchingPolicy = VehicleConnectionMatchingPolicy()

    /// コミュニティPIDストアを生成します。
    ///
    /// 責務: `publicCloudDatabase` の取得先とテスト用操作境界を遅延利用の形で固定します。
    nonisolated init(container: CKContainer? = nil, databaseOperations: DatabaseOperations? = nil) {
        injectedContainer = container
        injectedOperations = databaseOperations
    }

    /// 車種専用コミュニティPID投稿を Create-only（`csub-<UUID>`）で公開DBへ登録します。
    ///
    /// 責務: 投稿規約検証後に `reviewStatus = "pending"` 固定で保存し、再試行衝突時は fetch 一致確認で冪等成功化します（NS-1）。
    func submitDefinition(_ submission: CommunityPIDSubmission) async throws -> CommunityPIDSubmission {
        try validationPolicy.validateCustomSubmission(submission)
        let requiredTexts = [submission.submissionDigest, submission.reporterFingerprint]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard submission.recordName.hasPrefix(CommunityPIDSubmission.recordNamePrefix),
              requiredTexts.allSatisfy({ !$0.isEmpty }),
              let normalizedModelCode = matchingPolicy.normalizedModelCode(submission.definition.vehicleModelCode) else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        let record = makeSubmissionRecord(from: submission, normalizedModelCode: normalizedModelCode)
        return try await saveCreateOnlyRecord(
            record: record,
            decode: { try self.mapSubmissionRecord($0) },
            matchesExpected: { ($0.recordName, $0.submissionDigest) == (submission.recordName, submission.submissionDigest) }
        )
    }

    /// 指定レコード名のコミュニティPID投稿を取得します。
    ///
    /// 責務: Create-only 再試行時の存在確認（NS-1）および単一投稿の審査状態照会を提供します。
    func fetchSubmission(recordName: String) async throws -> CommunityPIDSubmission? {
        guard let record = try await fetchSingleRecord(recordName: recordName) else { return nil }
        let submission = try mapSubmissionRecord(record)
        try validationPolicy.validateCustomSubmission(submission)
        return submission
    }

    /// 指定車両型式に紐づくコミュニティPID投稿一覧を取得します。
    ///
    /// 責務: ページング・`unknownItem` 空扱い・レート制限変換を行い、検証通過レコードのみ返却します。
    func fetchSubmissions(vehicleModelCode: String) async throws -> [CommunityPIDSubmission] {
        guard let normalizedCode = matchingPolicy.normalizedModelCode(vehicleModelCode) else { return [] }
        let predicate = NSPredicate(format: "%K == %@", SubField.vehicleModelCode, normalizedCode)
        let query = CKQuery(recordType: Self.submissionRecordType, predicate: predicate)
        query.sortDescriptors = [NSSortDescriptor(key: SubField.submittedAt, ascending: false)]
        let records = try await fetchAllRecords(matching: query, resultsLimit: nil)

        var output: [CommunityPIDSubmission] = []
        for record in records {
            do {
                let submission = try mapSubmissionRecord(record)
                try validationPolicy.validateCustomSubmission(submission)
                guard matchingPolicy.normalizedModelCode(submission.definition.vehicleModelCode) == normalizedCode else {
                    throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
                }
                output.append(submission)
            } catch {
                let name = record.recordID.recordName
                Self.logger.warning("Rejected CommunityPIDSubmission \(name, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        return output
    }

    /// 信頼性報告を追記専用（`prep-<UUID>`）で公開DBへ登録します。
    ///
    /// 責務: 必須フィールド検査後に保存し、再試行衝突時は fetch 一致確認で冪等成功化します（NS-1）。
    func submitReliabilityReport(_ report: CommunityPIDReliabilityReport) async throws {
        let requiredTexts = [report.definitionKey, report.signal.reporterFingerprint, report.signal.reportedFormulaDigest]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard report.recordName.hasPrefix(CommunityPIDReliabilityReport.recordNamePrefix),
              requiredTexts.allSatisfy({ !$0.isEmpty }),
              report.signal.observedSampleCount >= 0,
              let normalizedModelCode = matchingPolicy.normalizedModelCode(report.vehicleModelCode) else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        let record = CKRecord(recordType: Self.reportRecordType, recordID: CKRecord.ID(recordName: report.recordName))
        let refFlag = Int64(truncating: NSNumber(value: report.signal.hasReferenceMeterVerification))
        let pairs: [(String, CKRecordValue)] = [
            (RepField.definitionKey, report.definitionKey as CKRecordValue), (RepField.vehicleModelCode, normalizedModelCode as CKRecordValue),
            (RepField.reporterFingerprint, report.signal.reporterFingerprint as CKRecordValue),
            (RepField.reportedFormulaDigest, report.signal.reportedFormulaDigest as CKRecordValue),
            (RepField.reportOutcome, report.signal.outcome.rawValue as CKRecordValue), (RepField.hasReferenceMeterVerification, refFlag as CKRecordValue),
            (RepField.observedSampleCount, Int64(report.signal.observedSampleCount) as CKRecordValue),
            (RepField.reportedAt, report.signal.reportedAt as CKRecordValue)
        ]
        for (key, value) in pairs { record[key] = value }
        _ = try await saveCreateOnlyRecord(
            record: record,
            decode: { try self.mapReportRecord($0) },
            matchesExpected: {
                ($0.recordName, $0.definitionKey, $0.signal.reportedFormulaDigest, $0.signal.reporterFingerprint)
                    == (report.recordName, report.definitionKey, report.signal.reportedFormulaDigest, report.signal.reporterFingerprint)
            }
        )
    }

    /// 指定レコード名の信頼性報告を取得します。
    ///
    /// 責務: Create-only 再試行時の冪等存在確認（NS-1）を提供します。
    func fetchReliabilityReport(recordName: String) async throws -> CommunityPIDReliabilityReport? {
        guard let record = try await fetchSingleRecord(recordName: recordName) else { return nil }
        return try mapReportRecord(record)
    }

    /// 指定定義・数式ダイジェストに対する有効期間内の信頼性報告一覧を取得します。
    ///
    /// 責務: 過去ウィンドウ〜`until` 上限（C-5）を `reportedAt DESC`・最大200件で取得し、破損レコードを個別除外します。
    func fetchReliabilityReports(
        definitionKey: String,
        reportedFormulaDigest: String,
        since earliestDate: Date,
        until latestDate: Date,
        limit: Int
    ) async throws -> [CommunityPIDReliabilityReport] {
        let normalizedKey = definitionKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDigest = reportedFormulaDigest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedKey.isEmpty, !normalizedDigest.isEmpty, limit > 0, earliestDate <= latestDate else { return [] }
        let cappedLimit = min(limit, Self.maximumReliabilityReportLimit)
        let predicate = NSPredicate(
            format: "%K == %@ AND %K == %@ AND %K >= %@ AND %K <= %@",
            RepField.definitionKey, normalizedKey, RepField.reportedFormulaDigest, normalizedDigest,
            RepField.reportedAt, earliestDate as NSDate, RepField.reportedAt, latestDate as NSDate
        )
        let query = CKQuery(recordType: Self.reportRecordType, predicate: predicate)
        query.sortDescriptors = [NSSortDescriptor(key: RepField.reportedAt, ascending: false)]
        let records = try await fetchAllRecords(matching: query, resultsLimit: cappedLimit, stopOnRawCountLimit: false)

        var output: [CommunityPIDReliabilityReport] = []
        for record in records {
            do {
                let report = try mapReportRecord(record)
                guard report.definitionKey == normalizedKey, report.signal.reportedFormulaDigest == normalizedDigest else {
                    throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
                }
                output.append(report)
                if output.count >= cappedLimit { break }
            } catch {
                let name = record.recordID.recordName
                Self.logger.warning("Rejected PIDReliabilityReport \(name, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        return output
    }

    /// Create-only 保存を実行し、衝突再試行時は既存レコード確認により冪等成功化します。
    ///
    /// 責務: `serverRecordChanged` 等の衝突時に `recordID` を再取得し、期待値一致時のみ成功として返却します（NS-1）。
    private func saveCreateOnlyRecord<Decoded>(
        record: CKRecord,
        decode: (CKRecord) throws -> Decoded,
        matchesExpected: (Decoded) -> Bool
    ) async throws -> Decoded {
        let operations = resolvedDatabaseOperations
        do {
            return try decode(try await operations.saveRecord(record))
        } catch let error as CKError {
            if error.code == .serverRecordChanged || error.code == .permissionFailure,
               let existingRecord = try? await operations.fetchRecord(record.recordID),
               let existing = try? decode(existingRecord),
               matchesExpected(existing) {
                return existing
            }
            throw Self.mappedRemoteError(from: error)
        }
    }

    /// レコード名指定で単一 `CKRecord` を取得します。
    ///
    /// 責務: `unknownItem` を `nil` へ変換し、レート制限等の `CKError` を境界エラーへ写像します。
    private func fetchSingleRecord(recordName: String) async throws -> CKRecord? {
        let trimmed = recordName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            return try await resolvedDatabaseOperations.fetchRecord(CKRecord.ID(recordName: trimmed))
        } catch let error as CKError where missingRecordTypePolicy.isMissingRecordType(error) {
            return nil
        } catch let error as CKError {
            throw Self.mappedRemoteError(from: error)
        }
    }

    /// クエリに一致する全ページの `CKRecord` を上限付きで取得します。
    ///
    /// 責務: 初回 `unknownItem` 空扱い、ページ上限超過（1,000）検知、`resultsLimit` 打ち切り、レート制限変換を行います。
    private func fetchAllRecords(matching query: CKQuery, resultsLimit: Int?, stopOnRawCountLimit: Bool = true) async throws -> [CKRecord] {
        let operations = resolvedDatabaseOperations
        do {
            var page: QueryPage
            do { page = try await operations.fetchFirstPage(query, resultsLimit) } catch where missingRecordTypePolicy.isMissingRecordType(error) { return [] }
            var output = try page.matchResults.map { try $0.1.get() }
            for _ in 1..<Self.maximumQueryPageCount {
                if stopOnRawCountLimit, let resultsLimit, output.count >= resultsLimit { return Array(output.prefix(resultsLimit)) }
                guard let cursor = page.queryCursor else { return output }
                page = try await operations.fetchNextPage(cursor, resultsLimit)
                output.append(contentsOf: try page.matchResults.map { try $0.1.get() })
            }
            guard page.queryCursor == nil else { throw CommunityPIDSubmissionRemoteError.paginationLimitExceeded }
            return output
        } catch let error as CKError {
            throw Self.mappedRemoteError(from: error)
        }
    }

    /// `CommunityPIDSubmission` から Public DB 保存用 `CKRecord` を構築します。
    ///
    /// 責務: `reviewStatus = "pending"` 固定およびライセンス同意証跡の必須書込みを保証してレコードを組み立てます。
    private func makeSubmissionRecord(from submission: CommunityPIDSubmission, normalizedModelCode: String) -> CKRecord {
        let def = submission.definition
        let record = CKRecord(recordType: Self.submissionRecordType, recordID: CKRecord.ID(recordName: submission.recordName))
        let fields: [(String, CKRecordValue?)] = [
            (SubField.submissionID, submission.submissionID as CKRecordValue), (SubField.submissionDigest, submission.submissionDigest as CKRecordValue),
            (SubField.reporterFingerprint, submission.reporterFingerprint as CKRecordValue),
            (SubField.vehicleModelCode, normalizedModelCode as CKRecordValue),
            (SubField.service, Int64(def.service) as CKRecordValue), (SubField.pid, Int64(def.pid) as CKRecordValue),
            (SubField.header, def.header.map { Int64($0) as CKRecordValue }),
            (SubField.responseHeader, def.responseHeader.map { Int64($0) as CKRecordValue }),
            (SubField.canonicalMetricKey, def.canonicalMetricKey as CKRecordValue?), (SubField.category, def.category?.rawValue as CKRecordValue?),
            (SubField.transmissionType, def.transmissionType.rawValue as CKRecordValue),
            (SubField.modelYearFrom, def.modelYearFrom.map { Int64($0) as CKRecordValue }),
            (SubField.modelYearTo, def.modelYearTo.map { Int64($0) as CKRecordValue }),
            (SubField.vinPrefix, def.vinPrefix as CKRecordValue?), (SubField.nameKey, def.nameKey as CKRecordValue),
            (SubField.displayName, submission.displayName as CKRecordValue), (SubField.notes, submission.notes as CKRecordValue),
            (SubField.requiredByteCount, def.requiredByteCount.map { Int64($0) as CKRecordValue }),
            (SubField.formula, def.formula as CKRecordValue?), (SubField.unit, def.unit as CKRecordValue),
            (SubField.minimumValue, def.minimumValue as CKRecordValue?), (SubField.maximumValue, def.maximumValue as CKRecordValue?),
            (SubField.pollingTier, def.pollingTier.rawValue as CKRecordValue), (SubField.sourceURI, def.sourceURI as CKRecordValue),
            (SubField.sampleHexPayload, Data(submission.sampleHexPayload) as CKRecordValue),
            (SubField.licenseAttestationVersion, submission.licenseAttestationVersion as CKRecordValue),
            (SubField.licenseAttestedAt, submission.licenseAttestedAt as CKRecordValue?),
            (SubField.reviewStatus, CommunitySubmissionStatus.pending.rawValue as CKRecordValue),
            (SubField.submittedAt, submission.submittedAt as CKRecordValue)
        ]
        for (key, value) in fields { record[key] = value }
        return record
    }

    /// 受信した `CKRecord` から `CommunityPIDSubmission` を復元します。
    ///
    /// 責務: 必須フィールド・UUID・審査状態・同意日時を厳格検査してドメインエンティティを構築します。
    private func mapSubmissionRecord(_ record: CKRecord) throws -> CommunityPIDSubmission {
        guard let id = UUID(uuidString: try requiredString(SubField.submissionID, in: record)) else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        let submissionDigest = try requiredString(SubField.submissionDigest, in: record)
        let reporterFingerprint = try requiredString(SubField.reporterFingerprint, in: record)
        guard let normalizedModelCode = matchingPolicy.normalizedModelCode(try requiredString(SubField.vehicleModelCode, in: record)) else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        let displayName = try requiredString(SubField.displayName, in: record)
        let licenseVersion = try requiredString(SubField.licenseAttestationVersion, in: record)
        guard let licenseAttestedAt = record[SubField.licenseAttestedAt] as? Date,
              let submittedAt = record[SubField.submittedAt] as? Date else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        let reviewStatus = try enumField(SubField.reviewStatus, in: record, defaultValue: CommunitySubmissionStatus.pending) ?? .pending
        guard reviewStatus != .notSubmitted else { throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord }
        return CommunityPIDSubmission(
            id: id, recordName: record.recordID.recordName, submissionDigest: submissionDigest,
            reporterFingerprint: reporterFingerprint,
            definition: try mapSubmissionDefinition(from: record, normalizedModelCode: normalizedModelCode),
            displayName: displayName, notes: (record[SubField.notes] as? String) ?? "",
            sampleHexPayload: Array((record[SubField.sampleHexPayload] as? Data) ?? Data()),
            licenseAttestationVersion: licenseVersion, licenseAttestedAt: licenseAttestedAt,
            reviewStatus: reviewStatus, promotedRevision: try optionalInt(SubField.promotedRevision, in: record),
            approvedFormulaDigest: optionalNonEmptyString(SubField.approvedFormulaDigest, in: record), submittedAt: submittedAt
        )
    }

    /// 投稿 `CKRecord` から内包 `OBDPIDDefinition` を復元します。
    ///
    /// 責務: 数値型・列挙型・11bit ヘッダー範囲を検証し、投稿候補用の `.experimental` 定義を生成します。
    private func mapSubmissionDefinition(from record: CKRecord, normalizedModelCode: String) throws -> OBDPIDDefinition {
        guard let serviceInt = try optionalInt(SubField.service, in: record),
              let pidInt = try optionalInt(SubField.pid, in: record),
              let headerInt = try optionalInt(SubField.header, in: record),
              let service = UInt8(exactly: serviceInt), let pid = UInt16(exactly: pidInt), let header = UInt16(exactly: headerInt) else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        let responseHeaderInt = try optionalInt(SubField.responseHeader, in: record)
        let responseHeader = try responseHeaderInt.map { raw -> UInt16 in
            guard let exact = UInt16(exactly: raw) else { throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord }
            return exact
        }
        let category: OBDPIDCategory? = try enumField(SubField.category, in: record, defaultValue: nil)
        let transmission = try enumField(SubField.transmissionType, in: record, defaultValue: OBDPIDTransmissionFilter.any) ?? .any
        let pollingTier = try enumField(SubField.pollingTier, in: record, defaultValue: OBDPIDPollingTier.normal) ?? .normal
        let nameKey = optionalNonEmptyString(SubField.nameKey, in: record) ?? CustomOBDPIDDefinition.defaultLocalNameKey
        let sourceURI = optionalNonEmptyString(SubField.sourceURI, in: record) ?? "projectzd8://community-submission"
        return OBDPIDDefinition(
            service: service, pid: pid, header: header, responseHeader: responseHeader, vehicleModelCode: normalizedModelCode,
            canonicalMetricKey: optionalNonEmptyString(SubField.canonicalMetricKey, in: record), category: category,
            transmissionType: transmission, modelYearFrom: try optionalInt(SubField.modelYearFrom, in: record),
            modelYearTo: try optionalInt(SubField.modelYearTo, in: record), vinPrefix: optionalNonEmptyString(SubField.vinPrefix, in: record),
            nameKey: nameKey, requiredByteCount: try optionalInt(SubField.requiredByteCount, in: record),
            formula: optionalNonEmptyString(SubField.formula, in: record), unit: (record[SubField.unit] as? String) ?? "",
            minimumValue: (record[SubField.minimumValue] as? NSNumber)?.doubleValue,
            maximumValue: (record[SubField.maximumValue] as? NSNumber)?.doubleValue,
            priority: 1, pollingTier: pollingTier, verificationStatus: .experimental, isDeprecated: false,
            masterSource: .cloudkitPublic, sourceURI: sourceURI, revision: 1, originKind: .localCustom
        )
    }

    /// 受信した `CKRecord` から `CommunityPIDReliabilityReport` を復元します。
    ///
    /// 責務: 必須文字列・結果列挙・厳密整数/真偽値・日時を検査して信頼性報告を構築します。
    private func mapReportRecord(_ record: CKRecord) throws -> CommunityPIDReliabilityReport {
        let definitionKey = try requiredString(RepField.definitionKey, in: record)
        guard let normalizedModelCode = matchingPolicy.normalizedModelCode(try requiredString(RepField.vehicleModelCode, in: record)) else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        let reporterFingerprint = try requiredString(RepField.reporterFingerprint, in: record)
        let reportedFormulaDigest = try requiredString(RepField.reportedFormulaDigest, in: record)
        guard let outcome: PIDReliabilityReportOutcome = try enumField(RepField.reportOutcome, in: record, defaultValue: nil),
              let sampleCount = try optionalInt(RepField.observedSampleCount, in: record),
              sampleCount >= 0, let reportedAt = record[RepField.reportedAt] as? Date else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        let recordName = record.recordID.recordName
        let rawUUID = recordName.replacingOccurrences(of: CommunityPIDReliabilityReport.recordNamePrefix, with: "", options: .anchored)
        return CommunityPIDReliabilityReport(
            id: UUID(uuidString: rawUUID) ?? UUID(), recordName: recordName,
            definitionKey: definitionKey, vehicleModelCode: normalizedModelCode,
            signal: PIDReliabilitySignal(
                reporterFingerprint: reporterFingerprint, outcome: outcome,
                hasReferenceMeterVerification: try parseReferenceMeterFlag(in: record),
                observedSampleCount: sampleCount, reportedFormulaDigest: reportedFormulaDigest, reportedAt: reportedAt
            )
        )
    }

    /// `hasReferenceMeterVerification` フィールドを `Bool` または `0/1` 整数から厳密に読み取ります。
    ///
    /// 責務: 不正な数値・非真偽値を `invalidRemoteRecord` として拒否します。
    private func parseReferenceMeterFlag(in record: CKRecord) throws -> Bool {
        if let number = record[RepField.hasReferenceMeterVerification] as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
            return number.boolValue
        }
        guard let intFlag = try optionalInt(RepField.hasReferenceMeterVerification, in: record) else { return false }
        guard (0...1).contains(intFlag) else { throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord }
        return intFlag == 1
    }

    /// 任意の整数フィールドを取り出し、`Bool`・浮動小数点数・非数値が格納されている場合は拒否します。
    ///
    /// 責務: CloudKit フィールドの暗黙型変換による整数化を遮断し、厳密な整数のみ許可します。
    private func optionalInt(_ key: String, in record: CKRecord) throws -> Int? {
        guard let rawValue = record[key] else { return nil }
        guard let number = rawValue as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        let typeChar = UnicodeScalar(UInt8(bitPattern: number.objCType.pointee))
        guard typeChar != "f", typeChar != "d" else { throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord }
        let doubleValue = number.doubleValue
        guard doubleValue.isFinite, doubleValue.rounded(.towardZero) == doubleValue, let exact = Int(exactly: number.int64Value) else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        return exact
    }

    /// 必須の非空文字列フィールドを取り出します。
    ///
    /// 責務: 欠損または空文字の必須文字列を `invalidRemoteRecord` として拒否します。
    private func requiredString(_ key: String, in record: CKRecord) throws -> String {
        guard let value = record[key] as? String, !value.isEmpty else { throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord }
        return value
    }

    /// 任意の非空文字列フィールドを取り出します。
    ///
    /// 責務: 空文字または文字列以外を `nil` として扱います。
    private func optionalNonEmptyString(_ key: String, in record: CKRecord) -> String? {
        guard let value = record[key] as? String, !value.isEmpty else { return nil }
        return value
    }

    /// 文字列 RawRepresentable フィールドを変換し、未設定時は既定値を返します。
    ///
    /// 責務: 既知の列挙ケース以外の文字列が混入した場合に `invalidRemoteRecord` を送出します。
    private func enumField<Value: RawRepresentable>(
        _ key: String,
        in record: CKRecord,
        defaultValue: Value?
    ) throws -> Value? where Value.RawValue == String {
        guard let rawValue = record[key] else { return defaultValue }
        guard let raw = rawValue as? String, let resolved = Value(rawValue: raw) else {
            throw CommunityPIDSubmissionRemoteError.invalidRemoteRecord
        }
        return resolved
    }

    /// CloudKit のレート制限・一時利用不可エラーを Domain 境界エラーへ変換します。
    ///
    /// 責務: `CKRetryAfter` 秒数を保持したまま `CommunityPIDSubmissionRemoteError.rateLimited` へ写像します。
    private static func mappedRemoteError(from error: CKError) -> any Error {
        if error.code == .serviceUnavailable || error.code == .requestRateLimited || error.retryAfterSeconds != nil {
            return CommunityPIDSubmissionRemoteError.rateLimited(
                retryAfterSeconds: error.retryAfterSeconds,
                errorCode: "ck_\(error.code.rawValue)"
            )
        }
        return error
    }

    /// 本番 `publicCloudDatabase` またはテスト注入された実行境界を返します。
    private var resolvedDatabaseOperations: DatabaseOperations {
        if let injectedOperations { return injectedOperations }
        let database = publicDatabase
        return DatabaseOperations(
            fetchFirstPage: { query, resultsLimit in
                let limit = resultsLimit ?? CKQueryOperation.maximumResults
                let page = try await database.records(matching: query, desiredKeys: nil, resultsLimit: limit)
                return (page.matchResults, page.queryCursor.map(QueryCursor.cloudKit))
            },
            fetchNextPage: { cursor, resultsLimit in
                guard case let .cloudKit(cloudKitCursor) = cursor else { throw CommunityPIDSubmissionRemoteError.paginationLimitExceeded }
                let limit = resultsLimit ?? CKQueryOperation.maximumResults
                let page = try await database.records(continuingMatchFrom: cloudKitCursor, desiredKeys: nil, resultsLimit: limit)
                return (page.matchResults, page.queryCursor.map(QueryCursor.cloudKit))
            },
            fetchRecord: { recordID in
                do { return try await database.record(for: recordID) } catch let error as CKError where error.code == .unknownItem { return nil }
            },
            saveRecord: { try await database.save($0) }
        )
    }

    /// 利用時に解決する CloudKit の `publicCloudDatabase` です。
    private var publicDatabase: CKDatabase {
        (injectedContainer ?? CKContainer(identifier: Self.containerIdentifier)).publicCloudDatabase
    }
}
