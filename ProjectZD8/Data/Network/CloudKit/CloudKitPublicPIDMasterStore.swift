import CloudKit
import CryptoKit
import Foundation
import os
import ZD8Domain

/// CloudKit Public DB から車両型式別の共通 PID マスタ差分を取得し、受入検証済み定義のみを返します。
///
/// iCloud 未サインイン端末でも読取可能な `publicCloudDatabase` を参照します。
nonisolated final class CloudKitPublicPIDMasterStore: PublicPIDMasterRemotePort, Sendable {
    /// CloudKit Public DB 上の共通 PID マスタレコード種別です。
    static let recordType = "PIDMasterDefinition"
    /// 既定の CloudKit コンテナ識別子です。
    static let containerIdentifier = "iCloud.Ryokugyoku.ProjectZD8"
    /// クエリを継続するページ数の上限です。
    static let maximumQueryPageCount = 1_000
    /// 検証異常・クエリ警告を出力するロガーです。
    private static let logger = Logger(subsystem: DiagnosticsLogSubsystem.identifier, category: "ProductDatabasePersistence")

    /// クエリ継続カーソルを本番 CloudKit とテスト用スタブで透過的に扱う表現です。
    enum QueryCursor: @unchecked Sendable {
        /// 本番 `CKDatabase` が返す継続カーソルです。
        case cloudKit(CKQueryOperation.Cursor)
        /// 単体テストで複数ページ継続を再現するための識別子です。
        case stub(String)
    }

    /// クエリ 1 ページ分の結果です。
    typealias QueryPage = (
        matchResults: [(CKRecord.ID, Result<CKRecord, any Error>)],
        queryCursor: QueryCursor?
    )

    /// ページ単位の CloudKit クエリ実行境界です（テスト時に差し替え可能）。
    struct QueryExecutor: Sendable {
        /// 初回ページを取得する処理です。
        let fetchFirstPage: @Sendable (CKQuery) async throws -> QueryPage
        /// カーソルから続きのページを取得する処理です。
        let fetchNextPage: @Sendable (QueryCursor) async throws -> QueryPage
    }

    /// CloudKit レコード上のフィールド名定数です。
    private enum Field {
        static let vehicleModelCode = "vehicleModelCode"
        static let revision = "revision"
        static let service = "service"
        static let pid = "pid"
        static let header = "header"
        static let responseHeader = "responseHeader"
        static let canonicalMetricKey = "canonicalMetricKey"
        static let category = "category"
        static let transmissionType = "transmissionType"
        static let modelYearFrom = "modelYearFrom"
        static let modelYearTo = "modelYearTo"
        static let vinPrefix = "vinPrefix"
        static let nameKey = "nameKey"
        static let requiredByteCount = "requiredByteCount"
        static let formula = "formula"
        static let unit = "unit"
        static let minimumValue = "minimumValue"
        static let maximumValue = "maximumValue"
        static let priority = "priority"
        static let pollingTier = "pollingTier"
        static let verificationStatus = "verificationStatus"
        static let isDeprecated = "isDeprecated"
        static let originKind = "originKind"
        static let sourceURI = "sourceURI"
        static let summaryKey = "summaryKey"
        static let highValueKey = "highValueKey"
        static let lowValueKey = "lowValueKey"
        static let correlationKey = "correlationKey"
    }

    /// Public DB からのレコード読込中に発生した変換失敗です。
    private enum RecordMappingError: Error {
        case missingRequiredField(String)
        case invalidFieldRange(String)
    }

    /// テストまたは明示の構成で使う CloudKit コンテナです。
    private let injectedContainer: CKContainer?
    /// 差し替え可能なクエリ実行境界です。
    private let injectedQueryExecutor: QueryExecutor?
    /// レコード種別不在判定ポリシーです。
    private let missingRecordTypePolicy = CloudKitMissingRecordTypePolicy()
    /// Public DB 定義受入バリデータです。
    private let validationPolicy = PIDDefinitionValidationPolicy()
    /// 車両型式正規化ポリシーです。
    private let matchingPolicy = VehicleConnectionMatchingPolicy()

    /// Public DB ストアを生成します。
    ///
    /// 責務: `publicCloudDatabase` の取得先とテスト用クエリ境界を遅延利用の形で固定します。
    /// - Parameters:
    ///   - container: Public DB を提供するコンテナ。省略時は `iCloud.Ryokugyoku.ProjectZD8`。
    ///   - queryExecutor: 単体テスト用のページング実行境界。省略時は本番 `publicCloudDatabase`。
    nonisolated init(container: CKContainer? = nil, queryExecutor: QueryExecutor? = nil) {
        injectedContainer = container
        injectedQueryExecutor = queryExecutor
    }

    /// 正規化済み `definitionKey` から一意で決定的な CloudKit `recordName` を生成します。
    ///
    /// 責務: 管理投入・重複排除で共通使用する `pidm-<sha256>` 形式の決定識別子を返します。
    /// - Parameter definitionKey: 8 列正規化から生成した一意キー。
    /// - Returns: `pidm-` 接頭辞付きの小文字 16 進 SHA-256 レコード名。
    nonisolated static func recordName(forDefinitionKey definitionKey: String) -> String {
        let digest = SHA256.hash(data: Data(definitionKey.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return "pidm-\(digest)"
    }

    /// 指定車両型式について `afterRevision` より新しい PID 定義マスタを Public DB から取得します。
    ///
    /// 責務: ページング取得・`CKError.unknownItem` 空扱い・`CKRetryAfter` 変換・受入検証と不正境界追跡を行います。
    /// - Parameters:
    ///   - vehicleModelCode: 正規化対象または正規化済みの車両型式コード。
    ///   - afterRevision: 既に同期済みの改訂番号。
    /// - Returns: 検証済み定義一覧と不正レコード最小改訂番号。
    /// - Throws: レート制限（`PublicPIDMasterRemoteError`）、ページ超過、またはその他 CloudKit エラー。
    func fetchDefinitions(
        vehicleModelCode: String,
        afterRevision: Int
    ) async throws -> PublicPIDMasterFetchResult {
        guard let normalizedCode = matchingPolicy.normalizedModelCode(vehicleModelCode) else {
            return PublicPIDMasterFetchResult(validDefinitions: [])
        }
        let predicate = NSPredicate(
            format: "%K == %@ AND %K > %lld",
            Field.vehicleModelCode,
            normalizedCode,
            Field.revision,
            Int64(afterRevision)
        )
        let query = CKQuery(recordType: Self.recordType, predicate: predicate)
        query.sortDescriptors = [NSSortDescriptor(key: Field.revision, ascending: true)]
        let records = try await fetchAllRecords(matching: query)
        return validateRecords(records, expectedModelCode: normalizedCode)
    }

    /// クエリに一致する全ページの `CKRecord` を取得します。
    ///
    /// 責務: 初回 `unknownItem` を空配列とし、`CKRetryAfter` を含む制限エラーを `PublicPIDMasterRemoteError` へ写像します。
    private func fetchAllRecords(matching query: CKQuery) async throws -> [CKRecord] {
        do {
            guard var page = try await fetchFirstPageIfPresent(matching: query) else {
                return []
            }
            var output = try Self.unwrapPageRecords(page.matchResults)
            let executor = resolvedQueryExecutor
            for _ in 1..<Self.maximumQueryPageCount {
                guard let cursor = page.queryCursor else {
                    return output
                }
                page = try await executor.fetchNextPage(cursor)
                output.append(contentsOf: try Self.unwrapPageRecords(page.matchResults))
            }
            guard page.queryCursor == nil else {
                throw PublicPIDMasterRemoteError.paginationLimitExceeded
            }
            return output
        } catch let error as CKError {
            throw Self.mappedRemoteError(from: error)
        }
    }

    /// 初回ページを取得し、レコード種別不在時は `nil` へ変換します。
    ///
    /// 責務: 未作成の Public DB スキーマに対して失敗を投げず空応答扱いにします。
    private func fetchFirstPageIfPresent(matching query: CKQuery) async throws -> QueryPage? {
        do {
            return try await resolvedQueryExecutor.fetchFirstPage(query)
        } catch where missingRecordTypePolicy.isMissingRecordType(error) {
            return nil
        }
    }

    /// 取得レコード群を検証し、正常定義と不正レコード最小改訂番号へ振り分けます。
    ///
    /// 責務: 不正レコード単体のみ破棄して警告ログを残し、連続正常 `revision` 境界を正確に伝達します。
    private func validateRecords(
        _ records: [CKRecord],
        expectedModelCode: String
    ) -> PublicPIDMasterFetchResult {
        var validDefinitions: [OBDPIDDefinition] = []
        var lowestRejectedRevision: Int?
        var rejectedCount = 0

        for record in records {
            do {
                let definition = try mapRecord(record)
                try validationPolicy.validatePublicMaster(definition)
                guard matchingPolicy.normalizedModelCode(definition.vehicleModelCode) == expectedModelCode else {
                    throw PIDDefinitionValidationError.invalidVehicleModelCode
                }
                validDefinitions.append(definition)
            } catch {
                rejectedCount += 1
                let candidateRevision = max(0, (record[Field.revision] as? NSNumber)?.intValue ?? 0)
                lowestRejectedRevision = lowestRejectedRevision.map { min($0, candidateRevision) } ?? candidateRevision
                let recordName = record.recordID.recordName
                Self.logger.warning(
                    "Rejected Public PID master record \(recordName, privacy: .public): \(String(describing: error), privacy: .public)"
                )
            }
        }
        return PublicPIDMasterFetchResult(
            validDefinitions: validDefinitions,
            lowestRejectedRevision: lowestRejectedRevision,
            rejectedCount: rejectedCount
        )
    }

    /// 1 件の `CKRecord` を `OBDPIDDefinition` へ変換します。
    ///
    /// 責務: 数値範囲・必須項目・列挙型を検査して `cloudkitPublic` 由来定義を構築します。
    private func mapRecord(_ record: CKRecord) throws -> OBDPIDDefinition {
        let serviceInt = try requiredInt(Field.service, in: record)
        let pidInt = try requiredInt(Field.pid, in: record)
        let revision = try requiredInt(Field.revision, in: record)
        guard (0...255).contains(serviceInt), (0...65535).contains(pidInt) else {
            throw RecordMappingError.invalidFieldRange("service/pid")
        }
        let header = try optionalUInt16(Field.header, in: record)
        let responseHeader = try optionalUInt16(Field.responseHeader, in: record)
        let modelCode = try requiredString(Field.vehicleModelCode, in: record)
        let nameKey = try requiredString(Field.nameKey, in: record)
        let sourceURI = try requiredString(Field.sourceURI, in: record)
        let transmissionType = try enumField(Field.transmissionType, in: record, defaultValue: OBDPIDTransmissionFilter.any)
        let pollingTier = try enumField(Field.pollingTier, in: record, defaultValue: OBDPIDPollingTier.normal)
        let verificationStatus = try enumField(
            Field.verificationStatus,
            in: record,
            defaultValue: OBDPIDVerificationStatus.verified
        )
        let originKind = try enumField(
            Field.originKind,
            in: record,
            defaultValue: OBDPIDOriginKind.officialAdmin
        )
        let modelYearFrom = try optionalInt(Field.modelYearFrom, in: record)
        let modelYearTo = try optionalInt(Field.modelYearTo, in: record)
        let requiredByteCount = try optionalInt(Field.requiredByteCount, in: record)
        let priority = try optionalInt(Field.priority, in: record) ?? 1
        let category = optionalNonEmptyString(Field.category, in: record)
            .flatMap(OBDPIDCategory.init(rawValue:))
        return OBDPIDDefinition(
            service: UInt8(serviceInt),
            pid: UInt16(pidInt),
            header: header,
            responseHeader: responseHeader,
            vehicleModelCode: matchingPolicy.normalizedModelCode(modelCode) ?? modelCode,
            canonicalMetricKey: optionalNonEmptyString(Field.canonicalMetricKey, in: record),
            category: category,
            transmissionType: transmissionType,
            modelYearFrom: modelYearFrom,
            modelYearTo: modelYearTo,
            vinPrefix: optionalNonEmptyString(Field.vinPrefix, in: record),
            nameKey: nameKey,
            requiredByteCount: requiredByteCount,
            formula: optionalNonEmptyString(Field.formula, in: record),
            unit: (record[Field.unit] as? String) ?? "",
            minimumValue: (record[Field.minimumValue] as? NSNumber)?.doubleValue,
            maximumValue: (record[Field.maximumValue] as? NSNumber)?.doubleValue,
            priority: priority,
            pollingTier: pollingTier,
            verificationStatus: verificationStatus,
            isDeprecated: boolField(Field.isDeprecated, in: record),
            masterSource: .cloudkitPublic,
            sourceURI: sourceURI,
            revision: revision,
            summaryKey: optionalNonEmptyString(Field.summaryKey, in: record) ?? "obd.pid.help.unconfirmed.summary",
            highValueKey: optionalNonEmptyString(Field.highValueKey, in: record) ?? "obd.pid.help.unconfirmed.high",
            lowValueKey: optionalNonEmptyString(Field.lowValueKey, in: record) ?? "obd.pid.help.unconfirmed.low",
            correlationKey: optionalNonEmptyString(Field.correlationKey, in: record) ?? "obd.pid.help.unconfirmed.correlation",
            originKind: originKind
        )
    }

    /// 必須整数フィールドを厳密な整数チェック（`Bool` / 浮動小数点数除外）付きで取り出します。
    private func requiredInt(_ key: String, in record: CKRecord) throws -> Int {
        guard let value = try optionalInt(key, in: record) else {
            throw RecordMappingError.missingRequiredField(key)
        }
        return value
    }

    /// 任意の整数フィールドを取り出し、`Bool`・浮動小数点数・非数値が格納されている場合は拒否します。
    private func optionalInt(_ key: String, in record: CKRecord) throws -> Int? {
        guard let rawValue = record[key] else { return nil }
        guard let number = rawValue as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else {
            throw RecordMappingError.invalidFieldRange(key)
        }
        let typeChar = UnicodeScalar(UInt8(bitPattern: number.objCType.pointee))
        guard typeChar != "f", typeChar != "d" else {
            throw RecordMappingError.invalidFieldRange(key)
        }
        let doubleValue = number.doubleValue
        guard doubleValue.isFinite, doubleValue.rounded(.towardZero) == doubleValue else {
            throw RecordMappingError.invalidFieldRange(key)
        }
        guard let exact = Int(exactly: number.int64Value) else {
            throw RecordMappingError.invalidFieldRange(key)
        }
        return exact
    }

    /// 必須文字列フィールドを取り出します。
    private func requiredString(_ key: String, in record: CKRecord) throws -> String {
        guard let value = record[key] as? String, !value.isEmpty else {
            throw RecordMappingError.missingRequiredField(key)
        }
        return value
    }

    /// 任意の非空文字列フィールドを取り出します。
    private func optionalNonEmptyString(_ key: String, in record: CKRecord) -> String? {
        guard let value = record[key] as? String, !value.isEmpty else {
            return nil
        }
        return value
    }

    /// 任意の 16bit 符号なし整数フィールドを取り出します。
    private func optionalUInt16(_ key: String, in record: CKRecord) throws -> UInt16? {
        guard let intValue = try optionalInt(key, in: record) else { return nil }
        guard (0...Int(UInt16.max)).contains(intValue) else {
            throw RecordMappingError.invalidFieldRange(key)
        }
        return UInt16(intValue)
    }

    /// 文字列 RawRepresentable フィールドを変換し、未設定時は既定値を返します。
    private func enumField<Value: RawRepresentable>(
        _ key: String,
        in record: CKRecord,
        defaultValue: Value
    ) throws -> Value where Value.RawValue == String {
        guard let raw = record[key] as? String else { return defaultValue }
        guard let resolved = Value(rawValue: raw) else {
            throw RecordMappingError.invalidFieldRange(key)
        }
        return resolved
    }

    /// Bool または Int64 数値で表現された真偽値フィールドを読み取ります。
    private func boolField(_ key: String, in record: CKRecord) -> Bool {
        if let flag = record[key] as? Bool { return flag }
        if let number = record[key] as? NSNumber { return number.int64Value != 0 }
        return false
    }

    /// 1 ページ分のクエリ結果から成功レコード群を取り出します。
    private static func unwrapPageRecords(
        _ matchResults: [(CKRecord.ID, Result<CKRecord, any Error>)]
    ) throws -> [CKRecord] {
        try matchResults.map { try $0.1.get() }
    }

    /// CloudKit のレート制限・一時利用不可エラーを Domain 境界エラーへ変換します。
    private static func mappedRemoteError(from error: CKError) -> any Error {
        if error.code == .serviceUnavailable || error.code == .requestRateLimited || error.retryAfterSeconds != nil {
            return PublicPIDMasterRemoteError.rateLimited(
                retryAfterSeconds: error.retryAfterSeconds,
                errorCode: "ck_\(error.code.rawValue)"
            )
        }
        return error
    }

    /// 本番 `publicCloudDatabase` またはテスト注入されたクエリ実行境界を返します。
    private var resolvedQueryExecutor: QueryExecutor {
        if let injectedQueryExecutor { return injectedQueryExecutor }
        let database = publicDatabase
        return QueryExecutor(
            fetchFirstPage: { query in
                let page = try await database.records(matching: query)
                return (page.matchResults, page.queryCursor.map(QueryCursor.cloudKit))
            },
            fetchNextPage: { cursor in
                guard case let .cloudKit(cloudKitCursor) = cursor else {
                    throw PublicPIDMasterRemoteError.paginationLimitExceeded
                }
                let page = try await database.records(continuingMatchFrom: cloudKitCursor)
                return (page.matchResults, page.queryCursor.map(QueryCursor.cloudKit))
            }
        )
    }

    /// 利用時に解決する CloudKit の `publicCloudDatabase` です。
    private var publicDatabase: CKDatabase {
        (injectedContainer ?? CKContainer(identifier: Self.containerIdentifier)).publicCloudDatabase
    }
}
