import CloudKit
import Foundation
import ZD8Domain

/// `CKContainer` の private database で `CloudKitPrivateRecordStore` を実現します。
///
/// クエリの最初のページが「レコードタイプが存在しない」(`CKError.unknownItem`)で失敗した場合だけ、空の結果を返します。
/// 存在しないタイプのレコードは1件も存在し得ないので、空は事実として正しく、失敗を潰すことにはなりません。
/// これをしないと、本番スキーマの反映前に `deleteAll` が失敗し、アカウント削除が完了しなくなります。
/// 判定は `CloudKitMissingRecordTypePolicy` に従い、ほかの失敗と2ページ目以降の失敗は包まずに投げます。
/// 返るコードが `unknownItem` であることは、実機と CloudKit の環境での確認が必要です。
@MainActor
final class CKDatabasePrivateRecordStore: CloudKitPrivateRecordStore {
    /// クエリを続けるページ数の上限です。超えた場合は異常として失敗にします。
    static let maximumQueryPageCount = 1_000

    /// クエリ継続カーソルを本番 CloudKit とテスト用スタブで透過的に扱う表現です。
    enum QueryCursor {
        /// 本番 `CKDatabase` が返す継続カーソルです。
        case cloudKit(CKQueryOperation.Cursor)
        /// 単体テストで複数ページ継続を再現するための識別子です。
        case stub(String)
    }

    /// クエリ1ページ分の結果です。
    typealias QueryPage = (
        matchResults: [(CKRecord.ID, Result<CKRecord, any Error>)],
        queryCursor: QueryCursor?
    )

    /// ページ単位の CloudKit クエリ実行境界です（テスト時に差し替え可能）。
    struct QueryExecutor: Sendable {
        /// 初回ページを取得する処理です。
        let fetchFirstPage: @MainActor (CKQuery, [CKRecord.FieldKey]?) async throws -> QueryPage
        /// カーソルから続きのページを取得する処理です。
        let fetchNextPage: @MainActor (QueryCursor, [CKRecord.FieldKey]?) async throws -> QueryPage
    }

    /// テストまたは明示の構成で使う CloudKit コンテナです。`nil` なら利用時に既定のコンテナを使います。
    private let injectedContainer: CKContainer?
    /// クエリ実行境界です。`nil` の場合は `privateDatabase` を使用します。
    private let injectedQueryExecutor: QueryExecutor?
    /// クエリの失敗がレコードタイプの不在かを判定する規則です。
    private let missingRecordTypePolicy = CloudKitMissingRecordTypePolicy()

    /// コンテナを固定して作ります。CloudKit にはまだ触れません。
    ///
    /// 責務: private database の取得先を、利用時まで遅らせて保持します。
    /// 値を保持するだけなので隔離せず、リポジトリの init の既定引数からも作れるようにします。
    /// - Parameters:
    ///   - container: private database を提供するコンテナ。`nil` は `CKContainer.default()`。
    ///   - queryExecutor: 単体テスト用のページ単位クエリ実行境界。`nil` は本番 `CKDatabase` を使用。
    nonisolated init(container: CKContainer? = nil, queryExecutor: QueryExecutor? = nil) {
        injectedContainer = container
        injectedQueryExecutor = queryExecutor
    }

    /// 1件のレコードを取得します。
    ///
    /// 責務: 指定 ID の取得結果を、存在しなければ `nil` に変えて返します。
    /// - Parameters:
    ///   - id: 取得するレコード ID。
    ///   - desiredKeys: 取得するフィールド。`nil` は全フィールド。
    /// - Returns: レコード。`unknownItem` の場合は `nil`。
    /// - Throws: それ以外の CloudKit の失敗。結果が返らない場合は `ConnectionSessionRepositoryError.invalidState`。
    func record(for id: CKRecord.ID, desiredKeys: [CKRecord.FieldKey]?) async throws -> CKRecord? {
        do {
            let results = try await privateDatabase.records(for: [id], desiredKeys: desiredKeys)
            guard let result = results[id] else {
                throw ConnectionSessionRepositoryError.invalidState
            }
            return try result.get()
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    /// レコードを全フィールドで上書き保存します。
    ///
    /// 責務: `savePolicy = .allKeys` で1件を保存し、そのレコードの結果を確かめます。
    /// - Parameter record: 保存するレコード。
    /// - Throws: CloudKit の保存の失敗。結果が返らない場合は `ConnectionSessionRepositoryError.invalidState`。
    func overwrite(_ record: CKRecord) async throws {
        let results = try await privateDatabase.modifyRecords(
            saving: [record],
            deleting: [],
            savePolicy: .allKeys
        )
        guard let result = results.saveResults[record.recordID] else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        _ = try result.get()
    }

    /// フィールドの一致で絞ったレコードを全ページ取得します。
    ///
    /// 責務: 最初のページとカーソルによる続きのページを、上限のページ数まで集めます。
    /// - Parameters:
    ///   - recordType: 取得するレコードタイプ。
    ///   - field: 比べるフィールド。
    ///   - value: 等しいとみなす値。
    ///   - desiredKeys: 取得するフィールド。続きのページにも同じ指定を使います。
    /// - Returns: 一致したすべてのレコード。
    /// - Throws: CloudKit のクエリの失敗。ページ数が上限を超えた場合は `ConnectionSessionRepositoryError.invalidState`。
    func records(
        ofType recordType: String,
        whereField field: CKRecord.FieldKey,
        equals value: String,
        desiredKeys: [CKRecord.FieldKey]?
    ) async throws -> [CKRecord] {
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(format: "%K == %@", field, value))
        guard var page = try await firstPage(of: query, desiredKeys: desiredKeys) else {
            return []
        }
        var output = try Self.records(in: page.matchResults)
        let executor = resolvedQueryExecutor
        for _ in 1..<Self.maximumQueryPageCount {
            guard let cursor = page.queryCursor else {
                return output
            }
            page = try await executor.fetchNextPage(cursor, desiredKeys)
            output.append(contentsOf: try Self.records(in: page.matchResults))
        }
        guard page.queryCursor == nil else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        return output
    }

    /// レコードがあれば削除します。
    ///
    /// 責務: 1件を削除し、`unknownItem` は成功として扱います。
    /// - Parameter id: 削除するレコード ID。
    /// - Throws: それ以外の CloudKit の削除の失敗。
    func deleteRecordIfPresent(_ id: CKRecord.ID) async throws {
        do {
            _ = try await privateDatabase.deleteRecord(withID: id)
        } catch let error as CKError where error.code == .unknownItem {
            return
        }
    }

    /// クエリの最初のページを取得します。
    ///
    /// 責務: レコードタイプが存在しない失敗だけを `nil`(空の結果)に変え、ほかの失敗は包まずに投げます。
    /// 存在しないタイプのレコードは1件も存在し得ないので、空は事実として正しい結果です。これをしないと、
    /// 本番スキーマの反映前に `deleteAll` が失敗し、アカウント削除が完了しなくなります。
    /// 返るコードが `unknownItem` であることは、実機と CloudKit の環境での確認が必要です。
    /// - Parameters:
    ///   - query: 実行するクエリ。
    ///   - desiredKeys: 取得するフィールド。
    /// - Returns: 最初のページ。レコードタイプが存在しなければ `nil`。
    /// - Throws: それ以外の CloudKit の失敗。
    private func firstPage(
        of query: CKQuery,
        desiredKeys: [CKRecord.FieldKey]?
    ) async throws -> QueryPage? {
        do {
            return try await resolvedQueryExecutor.fetchFirstPage(query, desiredKeys)
        } catch where missingRecordTypePolicy.isMissingRecordType(error) {
            return nil
        }
    }

    /// 本番 `CKDatabase` またはテスト注入されたクエリ実行境界を返します。
    ///
    /// 責務: 既定では `privateDatabase` を使ったページ取得クロージャを組み立てます。
    private var resolvedQueryExecutor: QueryExecutor {
        if let injectedQueryExecutor {
            return injectedQueryExecutor
        }
        let database = privateDatabase
        return QueryExecutor(
            fetchFirstPage: { query, desiredKeys in
                let page = try await database.records(matching: query, desiredKeys: desiredKeys)
                return (page.matchResults, page.queryCursor.map(QueryCursor.cloudKit))
            },
            fetchNextPage: { cursor, desiredKeys in
                guard case let .cloudKit(cloudKitCursor) = cursor else {
                    throw ConnectionSessionRepositoryError.invalidState
                }
                let page = try await database.records(continuingMatchFrom: cloudKitCursor, desiredKeys: desiredKeys)
                return (page.matchResults, page.queryCursor.map(QueryCursor.cloudKit))
            }
        )
    }

    /// 1ページ分のクエリ結果からレコードを取り出します。
    ///
    /// 責務: レコードごとの失敗を包まずに投げ、成功したレコードだけを並べます。
    /// - Parameter matchResults: 1ページ分の結果。
    /// - Returns: そのページのレコード。
    /// - Throws: レコードごとの CloudKit の失敗。
    private static func records(
        in matchResults: [(CKRecord.ID, Result<CKRecord, any Error>)]
    ) throws -> [CKRecord] {
        try matchResults.map { try $0.1.get() }
    }

    /// 利用時に解決する CloudKit の private database です。
    private var privateDatabase: CKDatabase {
        (injectedContainer ?? CKContainer.default()).privateCloudDatabase
    }
}
