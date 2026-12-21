import CloudKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CloudKitDrivingEnvironmentSnapshotRepository` の保存・取得・整合性検証・削除をテストします。
@MainActor
final class CloudKitDrivingEnvironmentSnapshotRepositoryTests: XCTestCase {
    /// テスト用アカウント識別子です。
    private static let account = "account-alpha"
    /// テスト用アカウント fingerprint です。
    private static let fingerprint = CloudKitRecordDigest.accountFingerprint(for: account)

    /// 差し替え用のメモリ内 CloudKit ストアです。
    private var store: InMemoryCloudKitPrivateRecordStore!
    /// 検証対象リポジトリです。
    private var repository: CloudKitDrivingEnvironmentSnapshotRepository!
    /// テスト用一時ファイルの置き場です。
    private var tempDirectory: URL!

    /// 責務: テストごとに独立したストアと一時ディレクトリを準備します。
    override func setUp() async throws {
        try await super.setUp()
        store = InMemoryCloudKitPrivateRecordStore()
        repository = CloudKitDrivingEnvironmentSnapshotRepository(store: store)
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CloudKitDrivingEnvTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    /// 責務: テスト中に作成した一時ディレクトリを後片付けします。
    override func tearDown() async throws {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        try await super.tearDown()
    }

    /// `save` によるレコード保存・一時ファイル削除・上書き保存・`fetch` 往復復元を検証します。
    ///
    /// 責務: 全メタデータ設定、保存後一時ファイル削除、再保存での上書き、ダイジェスト検証後の完全復元を確認します。
    func testSaveOverwritesAndFetchRestoresSnapshot() async throws {
        let sessionID = ConnectionSessionID()
        let first = try makeSnapshot(sessionID: sessionID, distance: 5_000)
        try await repository.save(first)
        XCTAssertEqual(store.overwriteCount, 1)
        XCTAssertEqual(store.overwrittenAssetURLs.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.overwrittenAssetURLs[0].path))

        let updated = try makeSnapshot(sessionID: sessionID, distance: 12_000)
        try await repository.save(updated)
        XCTAssertEqual(store.overwriteCount, 2)
        XCTAssertEqual(store.storedRecords.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.overwrittenAssetURLs[1].path))

        let record = try XCTUnwrap(store.storedRecords.values.first)
        let savedBytes = try XCTUnwrap(store.overwrittenAssetBytes.last)
        XCTAssertEqual(record["manifestDigest"] as? String, CloudKitRecordDigest.sha256Hex(savedBytes))
        record["payloadAsset"] = CKAsset(fileURL: try writeTempAsset(savedBytes))

        let fetched = try await repository.fetch(sessionID: sessionID, accountIdentifier: Self.account)
        XCTAssertEqual(fetched, updated)
    }

    /// `fetch` が未存在レコードで `nil` を返し、改ざんや境界違反を `.integrityConflict` で拒否することを検証します。
    ///
    /// 責務: 未保存 `nil`、アセット改ざん、別アカウントレコード、別セッション、形式版不一致のすべてを検証します。
    func testFetchReturnsNilWhenMissingAndRejectsTamperingOrMismatch() async throws {
        let sessionID = ConnectionSessionID()
        let missing = try await repository.fetch(sessionID: sessionID, accountIdentifier: Self.account)
        XCTAssertNil(missing)

        let snapshot = try makeSnapshot(sessionID: sessionID, distance: 5_000)
        let validBytes = try DrivingEnvironmentSnapshotPayload.encode(snapshot, accountFingerprint: Self.fingerprint)
        let tamperedBytes = try DrivingEnvironmentSnapshotPayload.encode(
            try makeSnapshot(sessionID: sessionID, distance: 9_999),
            accountFingerprint: Self.fingerprint
        )
        let validDigest = CloudKitRecordDigest.sha256Hex(validBytes)

        // 1. アセットバイト列改ざん（manifestDigest 不一致）
        let tamperedRecord = DrivingEnvironmentSnapshotPayload.makeRecord(
            sessionID: sessionID,
            accountFingerprint: Self.fingerprint,
            manifestDigest: validDigest,
            fetchedAt: snapshot.fetchedAt,
            assetURL: try writeTempAsset(tamperedBytes)
        )
        store.seed(tamperedRecord)
        await assertFetchThrowsIntegrityConflict(sessionID: sessionID)

        // 2. 別アカウントのレコード混入
        let disguisedForeign = DrivingEnvironmentSnapshotPayload.makeRecord(
            sessionID: sessionID,
            accountFingerprint: Self.fingerprint,
            manifestDigest: validDigest,
            fetchedAt: snapshot.fetchedAt,
            assetURL: try writeTempAsset(validBytes)
        )
        disguisedForeign["accountFingerprint"] = CloudKitRecordDigest.accountFingerprint(for: "account-beta")
        store.seed(disguisedForeign)
        await assertFetchThrowsIntegrityConflict(sessionID: sessionID)

        // 3. 別セッションおよび形式版不一致
        let validRecord = DrivingEnvironmentSnapshotPayload.makeRecord(
            sessionID: sessionID,
            accountFingerprint: Self.fingerprint,
            manifestDigest: validDigest,
            fetchedAt: snapshot.fetchedAt,
            assetURL: try writeTempAsset(validBytes)
        )
        validRecord["sessionID"] = ConnectionSessionID().rawValue.uuidString.lowercased()
        store.seed(validRecord)
        await assertFetchThrowsIntegrityConflict(sessionID: sessionID)

        validRecord["sessionID"] = sessionID.rawValue.uuidString.lowercased()
        validRecord["payloadFormatVersion"] = NSNumber(value: 2)
        store.seed(validRecord)
        await assertFetchThrowsIntegrityConflict(sessionID: sessionID)
    }

    /// `delete` が対象レコードだけを削除し冪等に動作すること、および `deleteAll` が自アカウント種別だけを消すことを検証します。
    ///
    /// 責務: 単一削除の他レコード保持・冪等性と、全削除のアカウント・レコード種別分離・Asset 非取得クエリを確認します。
    func testDeleteAndDeleteAllScopeToAccountAndRecordType() async throws {
        let s1 = ConnectionSessionID()
        let s2 = ConnectionSessionID()
        let otherAccount = "account-beta"
        let otherFingerprint = CloudKitRecordDigest.accountFingerprint(for: otherAccount)

        try await repository.save(try makeSnapshot(sessionID: s1))
        try await repository.save(try makeSnapshot(sessionID: s2))
        let foreignRecord = DrivingEnvironmentSnapshotPayload.makeRecord(
            sessionID: s1,
            accountFingerprint: otherFingerprint,
            manifestDigest: String(repeating: "a", count: 64),
            fetchedAt: Date(timeIntervalSince1970: 1_700_000_000),
            assetURL: try writeTempAsset(Data("{}".utf8))
        )
        let otherTypeRecord = CKRecord(
            recordType: "ConnectionSessionLocationTrack",
            recordID: CKRecord.ID(recordName: "track-\(s1.rawValue.uuidString.lowercased())")
        )
        otherTypeRecord["accountFingerprint"] = Self.fingerprint
        store.seed(foreignRecord)
        store.seed(otherTypeRecord)

        try await repository.delete(sessionID: s1, accountIdentifier: Self.account)
        try await repository.delete(sessionID: s1, accountIdentifier: Self.account)
        XCTAssertEqual(store.storedRecords.count, 3)

        try await repository.deleteAll(for: Self.account)
        XCTAssertEqual(Set(store.storedRecords.keys), [foreignRecord.recordID, otherTypeRecord.recordID])
        let desiredKeys = try XCTUnwrap(store.queryDesiredKeysHistory.last ?? nil)
        XCTAssertFalse(desiredKeys.contains(DrivingEnvironmentSnapshotPayload.payloadAssetKey))
    }

    /// ストアから送出されたエラーが `save`・`fetch`・`delete`・`deleteAll` から包まれず伝播することを検証します。
    ///
    /// 責務: `CloudKitAccountDeletionFailureClassifier` 等で分類できるよう生エラーが維持されることを確認します。
    func testStoreErrorsPropagateUnwrappedAcrossOperations() async throws {
        let sessionID = ConnectionSessionID()

        store.overwriteError = .overwrite
        await assertThrowsStoreError(.overwrite) {
            try await self.repository.save(try self.makeSnapshot(sessionID: sessionID))
        }
        store.overwriteError = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(store.overwrittenAssetURLs.last).path))

        store.fetchError = .fetch
        await assertThrowsStoreError(.fetch) {
            _ = try await self.repository.fetch(sessionID: sessionID, accountIdentifier: Self.account)
        }
        store.fetchError = nil

        store.deleteError = .delete
        await assertThrowsStoreError(.delete) {
            try await self.repository.delete(sessionID: sessionID, accountIdentifier: Self.account)
        }
        store.deleteError = nil

        try await repository.save(try makeSnapshot(sessionID: sessionID))
        store.queryError = .query
        await assertThrowsStoreError(.query) {
            try await self.repository.deleteAll(for: Self.account)
        }
        store.queryError = nil

        store.deleteError = .delete
        await assertThrowsStoreError(.delete) {
            try await self.repository.deleteAll(for: Self.account)
        }
    }

    // MARK: - Helpers

    /// テスト用スナップショットを構築します。
    ///
    /// 責務: 風向投影を含む 1 件の有効スナップショットを生成します。
    private func makeSnapshot(
        sessionID: ConnectionSessionID,
        distance: Double = 5_000
    ) throws -> DrivingEnvironmentSnapshot {
        let sample = DrivingEnvironmentSample(
            sequence: 0,
            coordinate: try XCTUnwrap(GeoCoordinate(latitude: 35.6812, longitude: 139.7671)),
            observedAt: Date(timeIntervalSince1970: 1_700_000_000.25),
            distanceFromStartMeters: distance,
            headingDegrees: 180,
            temperatureCelsius: 20.0,
            windProjection: DrivingEnvironmentWindProjection(
                headwindMetersPerSecond: 2.0,
                crosswindMetersPerSecond: -1.0,
                relativeAngleDegrees: 25.0
            )
        )
        return try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: Self.account,
                fetchedAt: Date(timeIntervalSince1970: 1_700_000_100.5),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: distance,
                samples: [sample]
            )
        )
    }

    /// バイト列をテスト用一時ファイルへ書き出します。
    ///
    /// 責務: `CKAsset` 参照先となる一時ファイルをテスト専用ディレクトリに作成します。
    private func writeTempAsset(_ data: Data) throws -> URL {
        let url = tempDirectory.appendingPathComponent("\(UUID().uuidString).json")
        try data.write(to: url)
        return url
    }

    /// `fetch` が `.integrityConflict` を送出することを検証します。
    ///
    /// 責務: 改ざん・不一致データの取得が整合性エラーになることを確認します。
    private func assertFetchThrowsIntegrityConflict(
        sessionID: ConnectionSessionID,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await repository.fetch(sessionID: sessionID, accountIdentifier: Self.account)
            XCTFail("integrityConflict が送出されませんでした", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? DrivingEnvironmentError, .integrityConflict, file: file, line: line)
        }
    }

    /// 処理が指定のストア注入エラーを送出することを検証します。
    ///
    /// 責務: `InMemoryCloudKitPrivateRecordStore.InjectedError` が包まれずに伝播することを確認します。
    private func assertThrowsStoreError(
        _ expected: InMemoryCloudKitPrivateRecordStore.InjectedError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ body: () async throws -> Void
    ) async {
        do {
            try await body()
            XCTFail("エラーが送出されませんでした", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? InMemoryCloudKitPrivateRecordStore.InjectedError, expected, file: file, line: line)
        }
    }
}
