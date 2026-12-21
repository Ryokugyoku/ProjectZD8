import CloudKit
import Foundation
import ZD8Domain

/// CloudKit private database へ車両カタログを JSON Asset として保存します。
@MainActor
final class CloudKitVehicleRemoteStore: VehicleRemoteStore {
    /// 車両カタログの CloudKit レコード種別です。
    private static let recordType = "VehicleCatalog"
    /// JSON Asset を保持するフィールド名です。
    private static let catalogAssetKey = "catalogAsset"
    /// レコード1件を取得する境界です。
    private let fetchRecord: @MainActor (CKRecord.ID) async throws -> CKRecord?
    /// 楽観ロック付きでレコード1件を保存する境界です。
    private let saveRecord: @MainActor (CKRecord) async throws -> CKRecord
    /// レコード1件を削除する境界です。
    private let deleteRecord: @MainActor (CKRecord.ID) async throws -> Void
    /// Asset 一時ファイルを操作する境界です。
    private let fileManager: FileManager
    /// 保存の直前にアカウントの削除済みの印を確認する処理です。印があれば投げ、未設定なら確認しません。
    private let accountDeletionCheck: (@MainActor (String) async throws -> Void)?
    /// 楽観ロック用に直近取得・保存した `CKRecord` をアカウント単位で保持します。
    private var cachedRecords: [String: CKRecord] = [:]

    /// CloudKit コンテナとファイル境界を注入して生成します。
    ///
    /// 責務: 車両カタログの遠隔保存先、一時 Asset 操作先、アカウント削除確認境界を固定します。
    /// - Parameters:
    ///   - container: private database を提供する CloudKit コンテナ。
    ///   - fileManager: Asset 一時ファイルの操作境界。
    ///   - accountDeletionCheck: 保存直前に削除済みの印を確認する処理。省略時は確認しません。
    convenience init(
        container: CKContainer? = nil,
        fileManager: FileManager = .default,
        accountDeletionCheck: (@MainActor (String) async throws -> Void)? = nil
    ) {
        self.init(
            fetchRecord: { recordID in
                let database = (container ?? CKContainer.default()).privateCloudDatabase
                do {
                    return try await database.record(for: recordID)
                } catch let error as CKError where error.code == .unknownItem {
                    return nil
                }
            },
            saveRecord: { record in
                let database = (container ?? CKContainer.default()).privateCloudDatabase
                return try await database.save(record)
            },
            deleteRecord: { recordID in
                let database = (container ?? CKContainer.default()).privateCloudDatabase
                do {
                    _ = try await database.deleteRecord(withID: recordID)
                } catch let error as CKError where error.code == .unknownItem {
                    // 既に削除済みなら目的状態を満たします。
                }
            },
            fileManager: fileManager,
            accountDeletionCheck: accountDeletionCheck
        )
    }

    /// テスト用またはカスタム Record 操作境界を注入して生成します。
    ///
    /// 責務: レコード取得・楽観ロック保存・削除の各境界を差し替え可能な形で固定します。
    /// - Parameters:
    ///   - fetchRecord: 指定 ID の `CKRecord` を取得する処理。不在時は `nil`。
    ///   - saveRecord: 指定 `CKRecord` を楽観ロック付きで保存する処理。
    ///   - deleteRecord: 指定 ID のレコードを削除する処理。
    ///   - fileManager: Asset 一時ファイルの操作境界。
    ///   - accountDeletionCheck: 保存直前に削除済みの印を確認する処理。
    init(
        fetchRecord: @escaping @MainActor (CKRecord.ID) async throws -> CKRecord?,
        saveRecord: @escaping @MainActor (CKRecord) async throws -> CKRecord,
        deleteRecord: @escaping @MainActor (CKRecord.ID) async throws -> Void,
        fileManager: FileManager = .default,
        accountDeletionCheck: (@MainActor (String) async throws -> Void)? = nil
    ) {
        self.fetchRecord = fetchRecord
        self.saveRecord = saveRecord
        self.deleteRecord = deleteRecord
        self.fileManager = fileManager
        self.accountDeletionCheck = accountDeletionCheck
    }

    /// CloudKit から削除墓石を含む車両カタログと変更タグを取得します。
    ///
    /// 責務: 1件のアカウント用 Asset を車両一覧へ復号し、楽観ロック用に `CKRecord` を保持します。
    /// - Parameter accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Returns: 遠隔車両一覧と変更タグ。未作成時は空配列と `nil`。
    /// - Throws: CloudKit 読込または JSON 復号に失敗した場合のエラー。
    func fetchCatalog(for accountIdentifier: String) async throws -> VehicleRemoteCatalogSnapshot {
        guard let record = try await fetchRecord(Self.recordID(for: accountIdentifier)) else {
            cachedRecords[accountIdentifier] = nil
            return VehicleRemoteCatalogSnapshot(vehicles: [], changeTag: nil)
        }
        cachedRecords[accountIdentifier] = record
        guard let asset = record[Self.catalogAssetKey] as? CKAsset,
              let url = asset.fileURL else {
            return VehicleRemoteCatalogSnapshot(vehicles: [], changeTag: record.recordChangeTag)
        }
        let vehicles = try JSONDecoder().decode([VehicleProfile].self, from: Data(contentsOf: url))
        return VehicleRemoteCatalogSnapshot(vehicles: vehicles, changeTag: record.recordChangeTag)
    }

    /// 削除墓石を含む車両カタログを楽観ロック付きで CloudKit Asset へ保存します。
    ///
    /// 責務: 保存直前の無条件再フェッチを行わず、取得時の `CKRecord` と `expectedChangeTag` を用いて競合検知付きで保存します。
    /// - Parameters:
    ///   - vehicles: 保存する車両集合（墓石含む）。
    ///   - expectedChangeTag: 取得時点の変更タグ。新規作成時は `nil`。
    ///   - accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Throws: 競合時は `VehicleRemoteStoreError.conflict`、その他アカウント削除確認・JSON・CloudKit 失敗時のエラー。
    func saveCatalog(
        _ vehicles: [VehicleProfile],
        expectedChangeTag: String?,
        for accountIdentifier: String
    ) async throws {
        try await accountDeletionCheck?(accountIdentifier)
        let record = try recordForSave(expectedChangeTag: expectedChangeTag, accountIdentifier: accountIdentifier)
        let sorted = vehicles.sorted { $0.updatedAt > $1.updatedAt }
        let data = try JSONEncoder().encode(sorted)
        let temporaryURL = fileManager.temporaryDirectory
            .appendingPathComponent("vehicle-catalog-\(UUID().uuidString).json")
        try data.write(to: temporaryURL, options: .atomic)
        defer { try? fileManager.removeItem(at: temporaryURL) }

        record[Self.catalogAssetKey] = CKAsset(fileURL: temporaryURL)
        record["updatedAt"] = Date() as CKRecordValue
        do {
            let saved = try await saveRecord(record)
            cachedRecords[accountIdentifier] = saved
        } catch let error as CKError where error.code == .serverRecordChanged {
            throw VehicleRemoteStoreError.conflict
        }
    }

    /// 指定アカウントの CloudKit 車両カタログを削除します。
    ///
    /// 責務: 1件のアカウントに属する車両カタログレコードを CloudKit から削除し、キャッシュ済みレコードも破棄します。
    /// - Parameter accountIdentifier: 削除対象の Apple アカウント識別子。
    /// - Throws: CloudKit レコード削除に失敗した場合のエラー。
    func deleteAllVehicleData(for accountIdentifier: String) async throws {
        cachedRecords[accountIdentifier] = nil
        try await deleteRecord(Self.recordID(for: accountIdentifier))
    }

    /// 保存に使用する `CKRecord` を `expectedChangeTag` と照合して決定します。
    ///
    /// 責務: 取得済みレコードの変更タグ整合を検証し、未整合なら楽観ロック競合エラーを送出します。
    /// - Parameters:
    ///   - expectedChangeTag: 取得時点の変更タグ。新規作成時は `nil`。
    ///   - accountIdentifier: 保存対象のアカウント識別子。
    /// - Returns: 保存へ渡す `CKRecord`。
    /// - Throws: 取得済みタグと一致しない場合の `VehicleRemoteStoreError.conflict`。
    private func recordForSave(expectedChangeTag: String?, accountIdentifier: String) throws -> CKRecord {
        if let expectedChangeTag {
            guard let cached = cachedRecords[accountIdentifier], cached.recordChangeTag == expectedChangeTag else {
                throw VehicleRemoteStoreError.conflict
            }
            return cached
        }
        guard cachedRecords[accountIdentifier] == nil else {
            throw VehicleRemoteStoreError.conflict
        }
        return CKRecord(recordType: Self.recordType, recordID: Self.recordID(for: accountIdentifier))
    }

    /// Apple 識別子を平文保存しない車両カタログの CloudKit レコード ID へ変換します。
    ///
    /// 責務: 1件の Apple 識別子を車両カタログ用の不可逆レコード名へ変換します。
    /// - Parameter accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Returns: private database 内で安定するレコード ID。
    static func recordID(for accountIdentifier: String) -> CKRecord.ID {
        CKRecord.ID(recordName: "vehicle-catalog-\(CloudKitAccountFingerprint.value(for: accountIdentifier))")
    }
}
