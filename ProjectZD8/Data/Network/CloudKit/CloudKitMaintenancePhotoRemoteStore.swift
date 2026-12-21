import CloudKit
import Foundation
import ZD8Domain

/// 整備写真の画像を、1枚ずつ別の CloudKit レコード(Asset)として private database へ保存します。
@MainActor
final class CloudKitMaintenancePhotoRemoteStore: MaintenancePhotoRemoteStore {
    /// 整備写真のレコード種別です。
    static let recordType = "MaintenancePhoto"
    /// アカウントの指紋を保持するフィールド名です。
    static let accountFingerprintKey = "accountFingerprint"
    /// 写真 ID(小文字)を保持するフィールド名です。
    static let photoIDKey = "photoID"
    /// 画像の Asset を保持するフィールド名です。
    static let photoAssetKey = "photoAsset"

    /// private database を表す口です。
    private let recordStore: any CloudKitPrivateRecordStore
    /// Asset 用の一時ファイルを扱う境界です。
    private let fileManager: FileManager

    /// 依存を固定して作ります。
    ///
    /// 責務: 保存先と一時ファイルの境界を結び付けます。CloudKit にはまだ触れません。
    /// - Parameters:
    ///   - recordStore: private database を表す口。
    ///   - fileManager: Asset 用の一時ファイルを扱う境界。
    init(recordStore: any CloudKitPrivateRecordStore, fileManager: FileManager = .default) {
        self.recordStore = recordStore
        self.fileManager = fileManager
    }

    /// 遠隔にある写真の ID を返します。
    ///
    /// 責務: Asset を取得せず(`desiredKeys: []`)、1件ずつ有無を確かめます。
    /// - Parameters:
    ///   - ids: 確かめる写真 ID。
    ///   - accountIdentifier: 対象アカウント。
    /// - Returns: 遠隔に存在する写真 ID。
    /// - Throws: CloudKit の失敗。
    func existingPhotoIDs(among ids: Set<UUID>, for accountIdentifier: String) async throws -> Set<UUID> {
        var existing: Set<UUID> = []
        for id in ids {
            let record = try await recordStore.record(
                for: recordID(photoID: id, accountIdentifier: accountIdentifier),
                desiredKeys: []
            )
            if record != nil {
                existing.insert(id)
            }
        }
        return existing
    }

    /// 写真1枚の画像を保存します。
    ///
    /// 責務: 画像を一時ファイル経由で Asset にし、同じレコード名へ上書きします。一時ファイルは必ず消します。
    /// - Parameters:
    ///   - photo: 保存する写真。
    ///   - accountIdentifier: 対象アカウント。
    /// - Throws: 一時ファイルまたは CloudKit の失敗。
    func uploadPhoto(_ photo: MaintenancePhoto, for accountIdentifier: String) async throws {
        let temporaryURL = fileManager.temporaryDirectory
            .appendingPathComponent("maintenance-photo-\(UUID().uuidString).bin")
        defer { try? fileManager.removeItem(at: temporaryURL) }
        try photo.data.write(to: temporaryURL, options: .atomic)
        let record = CKRecord(
            recordType: Self.recordType,
            recordID: recordID(photoID: photo.id, accountIdentifier: accountIdentifier)
        )
        record[Self.accountFingerprintKey] = CloudKitAccountFingerprint.value(for: accountIdentifier) as CKRecordValue
        record[Self.photoIDKey] = photo.id.uuidString.lowercased() as CKRecordValue
        record[Self.photoAssetKey] = CKAsset(fileURL: temporaryURL)
        try await recordStore.overwrite(record)
    }

    /// 写真の画像を取得します。
    ///
    /// 責務: 指定した写真の Asset を読みます。遠隔に無い写真は結果に含めません。
    /// - Parameters:
    ///   - ids: 取得する写真 ID。
    ///   - accountIdentifier: 対象アカウント。
    /// - Returns: 写真 ID ごとの画像。
    /// - Throws: CloudKit または Asset の読み込みの失敗。
    func photoData(for ids: Set<UUID>, accountIdentifier: String) async throws -> [UUID: Data] {
        var result: [UUID: Data] = [:]
        for id in ids {
            guard let record = try await recordStore.record(
                for: recordID(photoID: id, accountIdentifier: accountIdentifier),
                desiredKeys: nil
            ), let url = (record[Self.photoAssetKey] as? CKAsset)?.fileURL else {
                continue
            }
            result[id] = try Data(contentsOf: url)
        }
        return result
    }

    /// 指定した写真を遠隔から消します。
    ///
    /// 責務: 1枚ずつ削除します。無い写真は成功として扱います。
    /// - Parameters:
    ///   - ids: 消す写真 ID。
    ///   - accountIdentifier: 対象アカウント。
    /// - Throws: CloudKit の削除の失敗。
    func deletePhotos(_ ids: Set<UUID>, for accountIdentifier: String) async throws {
        for id in ids {
            try await recordStore.deleteRecordIfPresent(recordID(photoID: id, accountIdentifier: accountIdentifier))
        }
    }

    /// アカウントの写真をすべて消します。
    ///
    /// 責務: `accountFingerprint ==` のクエリで全件を取り、1件ずつ削除します。
    /// - Parameter accountIdentifier: 対象アカウント。
    /// - Throws: CloudKit のクエリまたは削除の失敗。
    func deleteAllPhotos(for accountIdentifier: String) async throws {
        let records = try await recordStore.records(
            ofType: Self.recordType,
            whereField: Self.accountFingerprintKey,
            equals: CloudKitAccountFingerprint.value(for: accountIdentifier),
            desiredKeys: []
        )
        for record in records {
            try await recordStore.deleteRecordIfPresent(record.recordID)
        }
    }

    /// 写真のレコード ID を作ります。
    ///
    /// 責務: `maintenance-photo-<指紋>-<写真IDの小文字>` を返します。
    private func recordID(photoID: UUID, accountIdentifier: String) -> CKRecord.ID {
        let fingerprint = CloudKitAccountFingerprint.value(for: accountIdentifier)
        return CKRecord.ID(recordName: "maintenance-photo-\(fingerprint)-\(photoID.uuidString.lowercased())")
    }
}
