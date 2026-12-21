import CloudKit
import Foundation
import ZD8Domain

/// 走行環境スナップショットを CloudKit の private database へ保存・取得・削除するリポジトリです。
///
/// 1 セッションの走行環境を 1 件の `ConnectionSessionDrivingEnvironment` レコードとして保存し、
/// JSON 本体は `CKAsset`、整合性検証用の SHA-256 は `manifestDigest` へ格納します。
/// ストアのエラーは `CloudKitAccountDeletionFailureClassifier` 等で分類できるよう包まずにそのまま送出します。
@MainActor
final class CloudKitDrivingEnvironmentSnapshotRepository: DrivingEnvironmentRemoteStorePort {
    /// CloudKit の private database を差し替え可能にする抽象ストアです。
    private let store: any CloudKitPrivateRecordStore
    /// Asset 用一時ファイルを配置するファイル境界です。
    private let fileManager: FileManager

    /// 依存を注入してリポジトリを生成します。
    ///
    /// 責務: private database ストア境界と一時ファイル管理境界を固定します。生成時点では CloudKit へ通信しません。
    /// - Parameters:
    ///   - store: private database 操作境界。既定は `CKDatabasePrivateRecordStore()`。
    ///   - fileManager: Asset 一時ファイル操作境界。既定は `.default`。
    init(
        store: any CloudKitPrivateRecordStore = CKDatabasePrivateRecordStore(),
        fileManager: FileManager = .default
    ) {
        self.store = store
        self.fileManager = fileManager
    }

    /// 走行環境スナップショットを CloudKit へ保存します。
    ///
    /// 責務: JSON 符号化と SHA-256 算出をメイン外で実行し、一時ファイル経由の `CKAsset` で同レコード ID を上書き保存します。
    /// - Parameter snapshot: 保存する走行環境スナップショット。
    /// - Throws: 符号化・一時ファイル書き込み・CloudKit 保存のいずれかに失敗した場合のエラー。
    func save(_ snapshot: DrivingEnvironmentSnapshot) async throws {
        let fingerprint = CloudKitRecordDigest.accountFingerprint(for: snapshot.accountIdentifier)
        let (data, digest) = try await Self.encode(snapshot, accountFingerprint: fingerprint)
        let temporaryURL = fileManager.temporaryDirectory
            .appendingPathComponent("driving-environment-\(UUID().uuidString).json")
        defer { try? fileManager.removeItem(at: temporaryURL) }
        try data.write(to: temporaryURL, options: .atomic)
        let record = DrivingEnvironmentSnapshotPayload.makeRecord(
            sessionID: snapshot.sessionID,
            accountFingerprint: fingerprint,
            manifestDigest: digest,
            fetchedAt: snapshot.fetchedAt,
            assetURL: temporaryURL
        )
        try await store.overwrite(record)
    }

    /// 指定セッション・アカウントの走行環境スナップショットを CloudKit から取得して検証します。
    ///
    /// 責務: レコードメタデータと Asset バイト列の SHA-256 一致・内容妥当性を検証した上でスナップショットを復元します。
    /// - Parameters:
    ///   - sessionID: 取得対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウントの識別子。
    /// - Returns: 検証済みの走行環境スナップショット。レコードが存在しない場合は `nil`。
    /// - Throws: ダイジェスト不一致や破損データの場合は `DrivingEnvironmentError.integrityConflict`、
    ///   その他読み込み・CloudKit 失敗はそのまま送出。
    func fetch(sessionID: ConnectionSessionID, accountIdentifier: String) async throws -> DrivingEnvironmentSnapshot? {
        let fingerprint = CloudKitRecordDigest.accountFingerprint(for: accountIdentifier)
        let recordID = DrivingEnvironmentSnapshotPayload.recordID(
            sessionID: sessionID,
            accountFingerprint: fingerprint
        )
        guard let record = try await store.record(for: recordID, desiredKeys: nil) else {
            return nil
        }
        let validatedAsset = try DrivingEnvironmentSnapshotPayload.validatedAsset(
            from: record,
            expectedSessionID: sessionID,
            expectedAccountFingerprint: fingerprint
        )
        return try await Self.decodeAndVerify(
            assetURL: validatedAsset.assetURL,
            expectedDigest: validatedAsset.manifestDigest,
            expectedSessionID: sessionID,
            expectedAccountIdentifier: accountIdentifier,
            expectedAccountFingerprint: fingerprint
        )
    }

    /// 1 セッション分の走行環境レコードを CloudKit から削除します。
    ///
    /// 責務: 安定したレコード ID を対象に削除を実行し、レコードが存在しない場合も冪等に成功させます。
    /// - Parameters:
    ///   - sessionID: 削除対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウントの識別子。
    /// - Throws: レコード不在以外の CloudKit 削除エラー。
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) async throws {
        let fingerprint = CloudKitRecordDigest.accountFingerprint(for: accountIdentifier)
        let recordID = DrivingEnvironmentSnapshotPayload.recordID(
            sessionID: sessionID,
            accountFingerprint: fingerprint
        )
        try await store.deleteRecordIfPresent(recordID)
    }

    /// 指定アカウントに属する全走行環境レコードを CloudKit から削除します。
    ///
    /// 責務: `accountFingerprint` 一致クエリで Asset 無し列挙を行い、所有一致する各レコードを 1 件ずつ削除します。
    /// - Parameter accountIdentifier: 削除対象の Apple アカウント識別子。
    /// - Throws: CloudKit 検索または削除エラー（失敗時も再試行により残りを削除可能です）。
    func deleteAll(for accountIdentifier: String) async throws {
        let fingerprint = CloudKitRecordDigest.accountFingerprint(for: accountIdentifier)
        let records = try await store.records(
            ofType: DrivingEnvironmentSnapshotPayload.recordType,
            whereField: DrivingEnvironmentSnapshotPayload.accountFingerprintKey,
            equals: fingerprint,
            desiredKeys: [DrivingEnvironmentSnapshotPayload.accountFingerprintKey]
        )
        for record in records where DrivingEnvironmentSnapshotPayload.isOwnedRecord(record, accountFingerprint: fingerprint) {
            try await store.deleteRecordIfPresent(record.recordID)
        }
    }

    /// 指定アカウントで CloudKit に存在する互換環境レコードのセッション識別子集合を返します。
    ///
    /// 責務: `payloadAsset` を取得しない軽量クエリで所有権・形式版・セッション UUID を検証し、互換版のセッション ID だけを列挙します。
    /// - Parameter accountIdentifier: 照会対象の Apple アカウント識別子。
    /// - Returns: CloudKit 上で取得可能なセッション識別子集合。
    /// - Throws: 所有権不正・形式版欠落・UUID 不正の場合は `DrivingEnvironmentError.integrityConflict`、
    ///   CloudKit 検索エラーはそのまま送出。
    func remoteSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        let fingerprint = CloudKitRecordDigest.accountFingerprint(for: accountIdentifier)
        let records = try await store.records(
            ofType: DrivingEnvironmentSnapshotPayload.recordType,
            whereField: DrivingEnvironmentSnapshotPayload.accountFingerprintKey,
            equals: fingerprint,
            desiredKeys: [
                DrivingEnvironmentSnapshotPayload.accountFingerprintKey,
                DrivingEnvironmentSnapshotPayload.sessionIDKey,
                DrivingEnvironmentSnapshotPayload.payloadFormatVersionKey
            ]
        )
        var sessionIDs: Set<ConnectionSessionID> = []
        for record in records {
            guard DrivingEnvironmentSnapshotPayload.isOwnedRecord(record, accountFingerprint: fingerprint) else {
                throw DrivingEnvironmentError.integrityConflict
            }
            guard let version = (record[DrivingEnvironmentSnapshotPayload.payloadFormatVersionKey] as? NSNumber)?.int64Value else {
                throw DrivingEnvironmentError.integrityConflict
            }
            guard version == DrivingEnvironmentSnapshotPayload.currentFormatVersion else {
                continue
            }
            guard let rawSessionID = record[DrivingEnvironmentSnapshotPayload.sessionIDKey] as? String,
                  let uuid = UUID(uuidString: rawSessionID) else {
                throw DrivingEnvironmentError.integrityConflict
            }
            sessionIDs.insert(ConnectionSessionID(rawValue: uuid))
        }
        return sessionIDs
    }

    /// スナップショットの JSON 符号化と SHA-256 算出をメインスレッド外で実行します。
    ///
    /// 責務: ペイロード符号化と整合性検証用ダイジェスト算出を `Task.detached` でバックグラウンドスレッドへ逃がします。
    /// - Parameters:
    ///   - snapshot: 符号化する走行環境スナップショット。
    ///   - accountFingerprint: 所有アカウントの SHA-256 fingerprint。
    /// - Returns: JSON バイト列と SHA-256 小文字 16 進ダイジェストの組。
    /// - Throws: JSON 符号化または整合性確認・キャンセルのエラー。
    private nonisolated static func encode(
        _ snapshot: DrivingEnvironmentSnapshot,
        accountFingerprint: String
    ) async throws -> (data: Data, digest: String) {
        try await Task.detached(priority: .userInitiated) {
            let data = try DrivingEnvironmentSnapshotPayload.encode(snapshot, accountFingerprint: accountFingerprint)
            return (data, CloudKitRecordDigest.sha256Hex(data))
        }.value
    }

    /// Asset のバイト列を読み込み、SHA-256 検証後にスナップショットへ復号します。
    ///
    /// 責務: ファイル読み込み・ダイジェスト照合・JSON 復号を `Task.detached` でメインスレッド外で行います。
    /// - Parameters:
    ///   - assetURL: 取得した Asset ファイルの場所。
    ///   - expectedDigest: レコードに記載されていた期待 SHA-256 ダイジェスト。
    ///   - expectedSessionID: 要求したセッション識別子。
    ///   - expectedAccountIdentifier: 要求したアカウント識別子。
    ///   - expectedAccountFingerprint: 要求したアカウントの SHA-256 fingerprint。
    /// - Returns: 検証済みの走行環境スナップショット。
    /// - Throws: ダイジェスト不一致や内容不正は `DrivingEnvironmentError.integrityConflict`、読み込み・キャンセル失敗はそのまま送出。
    private nonisolated static func decodeAndVerify(
        assetURL: URL,
        expectedDigest: String,
        expectedSessionID: ConnectionSessionID,
        expectedAccountIdentifier: String,
        expectedAccountFingerprint: String
    ) async throws -> DrivingEnvironmentSnapshot {
        try await Task.detached(priority: .userInitiated) {
            let data = try Data(contentsOf: assetURL)
            guard CloudKitRecordDigest.sha256Hex(data) == expectedDigest else {
                throw DrivingEnvironmentError.integrityConflict
            }
            return try DrivingEnvironmentSnapshotPayload.decode(
                data,
                expectedSessionID: expectedSessionID,
                expectedAccountIdentifier: expectedAccountIdentifier,
                expectedAccountFingerprint: expectedAccountFingerprint
            )
        }.value
    }
}
