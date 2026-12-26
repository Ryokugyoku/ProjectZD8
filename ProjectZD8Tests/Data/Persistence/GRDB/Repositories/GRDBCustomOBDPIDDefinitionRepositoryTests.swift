import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBCustomOBDPIDDefinitionRepository` と `UnavailableCustomOBDPIDDefinitionRepository` を検証します。
@MainActor
final class GRDBCustomOBDPIDDefinitionRepositoryTests: XCTestCase {
    private let accountA = "account-a"
    private let accountB = "account-b"
    private let vehicleA = VehicleID(rawValue: UUID(uuidString: "A0000000-0000-0000-0000-000000000001")!)
    private let vehicleB = VehicleID(rawValue: UUID(uuidString: "B0000000-0000-0000-0000-000000000002")!)

    /// 登録・更新・単一取得・一覧取得（車両絞り込みと共通定義含有）の往復を検証します。
    ///
    /// 責務: 全属性が損失なく永続化・復元され、`updatedAt` 降順と `includeShared` 切替が正しく機能することを確認します。
    func testCRUDOperationsAndVehicleFiltering() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)

        let vehicleADef = makeCustomDefinition(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            account: accountA,
            vehicleID: vehicleA,
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            responseHeader: 0x7B8,
            modelCode: "ZD8",
            displayName: "Steering Angle",
            updatedAt: t1
        )
        let sharedDef = makeCustomDefinition(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!,
            account: accountA,
            vehicleID: nil,
            service: 0x01,
            pid: 0x05,
            displayName: "Coolant Shared",
            updatedAt: t2
        )
        let vehicleBDef = makeCustomDefinition(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000003")!,
            account: accountA,
            vehicleID: vehicleB,
            displayName: "Vehicle B Only",
            updatedAt: t2
        )
        let otherAccountDef = makeCustomDefinition(
            id: UUID(uuidString: "40000000-0000-0000-0000-000000000004")!,
            account: accountB,
            vehicleID: vehicleA,
            displayName: "Other Account",
            updatedAt: t2
        )

        try repository.upsert(vehicleADef)
        try repository.upsert(sharedDef)
        try repository.upsert(vehicleBDef)
        try repository.upsert(otherAccountDef)

        XCTAssertEqual(try repository.definition(id: vehicleADef.id, for: accountA), vehicleADef)
        XCTAssertNil(try repository.definition(id: vehicleADef.id, for: accountB))
        XCTAssertNil(try repository.definition(id: vehicleADef.id, for: ""))
        XCTAssertEqual(try repository.activeDefinitions(for: ""), [])

        let allA = try repository.activeDefinitions(for: accountA)
        XCTAssertEqual(allA.map(\.id), [sharedDef.id, vehicleBDef.id, vehicleADef.id])

        let withShared = try repository.activeDefinitions(for: accountA, vehicleID: vehicleA, includeShared: true)
        XCTAssertEqual(withShared.map(\.id), [sharedDef.id, vehicleADef.id])

        let withoutShared = try repository.activeDefinitions(for: accountA, vehicleID: vehicleA, includeShared: false)
        XCTAssertEqual(withoutShared.map(\.id), [vehicleADef.id])
        XCTAssertEqual(try repository.activeDefinitions(for: "", vehicleID: vehicleA, includeShared: true), [])

        let updatedDef = makeCustomDefinition(
            id: vehicleADef.id,
            account: accountA,
            vehicleID: vehicleA,
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            responseHeader: 0x7B8,
            modelCode: "ZD8",
            displayName: "Steering Updated",
            isDraft: false,
            updatedAt: t2.addingTimeInterval(500)
        )
        try repository.upsert(updatedDef)
        XCTAssertEqual(try repository.definition(id: vehicleADef.id, for: accountA)?.displayName, "Steering Updated")
        XCTAssertEqual(try repository.definition(id: vehicleADef.id, for: accountA)?.isDraft, false)
    }

    /// `upsert` 時のアカウント境界・ローカル独自不変条件ガードおよび `updateCommunityStatus` の状態遷移を検証します。
    ///
    /// 責務: 空アカウント・他アカウントID上書き・非localCustom定義の拒否と、投稿状態の単調更新・不在エラーを確認します。
    func testUpsertGuardsAndCommunityStatusTransitions() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 1_000)

        let emptyAccountDef = makeCustomDefinition(account: "", displayName: "No Account", updatedAt: now)
        XCTAssertThrowsError(try repository.upsert(emptyAccountDef))

        let nonLocalDef = CustomOBDPIDDefinition(
            accountIdentifier: accountA,
            definition: OBDPIDDefinition(
                service: 0x01,
                pid: 0x0C,
                nameKey: "obd.pid.01.0C.name",
                requiredByteCount: 2,
                formula: "(A*256+B)/4",
                unit: "rpm",
                minimumValue: 0,
                maximumValue: 16_383.75,
                verificationStatus: .verified,
                masterSource: .bundled,
                sourceURI: "https://example.com",
                revision: 1,
                originKind: .officialAdmin
            ),
            displayName: "Official",
            updatedAt: now
        )
        XCTAssertThrowsError(try repository.upsert(nonLocalDef))

        let ownedByA = makeCustomDefinition(account: accountA, displayName: "Owned A", updatedAt: now)
        try repository.upsert(ownedByA)
        let hijackByB = makeCustomDefinition(id: ownedByA.id, account: accountB, displayName: "Hijack", updatedAt: now)
        XCTAssertThrowsError(try repository.upsert(hijackByB))

        let tPending = now.addingTimeInterval(100)
        try repository.updateCommunityStatus(
            id: ownedByA.id,
            for: accountA,
            status: .pending,
            recordName: "csub-123",
            updatedAt: tPending
        )
        let pendingRow = try XCTUnwrap(repository.definition(id: ownedByA.id, for: accountA))
        XCTAssertEqual(pendingRow.communitySubmissionStatus, .pending)
        XCTAssertEqual(pendingRow.communityRecordName, "csub-123")
        XCTAssertEqual(pendingRow.updatedAt, tPending)

        try repository.updateCommunityStatus(
            id: ownedByA.id,
            for: accountA,
            status: .approved,
            recordName: "csub-123",
            updatedAt: now
        )
        let approvedRow = try XCTUnwrap(repository.definition(id: ownedByA.id, for: accountA))
        XCTAssertEqual(approvedRow.communitySubmissionStatus, .approved)
        XCTAssertEqual(approvedRow.updatedAt, tPending)

        XCTAssertThrowsError(
            try repository.updateCommunityStatus(id: ownedByA.id, for: "", status: .rejected, recordName: nil, updatedAt: now)
        )
        XCTAssertThrowsError(
            try repository.updateCommunityStatus(
                id: ownedByA.id,
                for: accountB,
                status: .rejected,
                recordName: nil,
                updatedAt: now
            )
        )
    }

    /// `markDeleted` が単一トランザクションで削除墓石を記録し、未送信アウトボックスのみを原子削除することを検証します。
    ///
    /// 責務: `queued`/`failed`/`uploading` が除去され、`sent` 済みと他PID・他アカウント行が保持されることを確認します。
    func testMarkDeletedRecordsTombstoneAndPurgesOnlyUnsentOutboxEntries() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 2_000)

        let target = makeCustomDefinition(account: accountA, vehicleID: vehicleA, displayName: "Target", updatedAt: now)
        let otherPID = makeCustomDefinition(account: accountA, vehicleID: vehicleA, displayName: "Keep", updatedAt: now)
        try repository.upsert(target)
        try repository.upsert(otherPID)

        let queuedID = UUID()
        let failedID = UUID()
        let uploadingID = UUID()
        let sentID = UUID()
        let otherPIDOutboxID = UUID()
        let otherAccountOutboxID = UUID()

        try cacheRepo.enqueueOutboxEntry(makeOutbox(id: queuedID, account: accountA, customPIDID: target.id, status: .queued, at: now))
        try cacheRepo.enqueueOutboxEntry(makeOutbox(id: failedID, account: accountA, customPIDID: target.id, status: .failed, at: now))
        try cacheRepo.enqueueOutboxEntry(makeOutbox(id: uploadingID, account: accountA, customPIDID: target.id, status: .uploading, at: now))
        try cacheRepo.enqueueOutboxEntry(makeOutbox(id: sentID, account: accountA, customPIDID: target.id, status: .sent, at: now))
        try cacheRepo.enqueueOutboxEntry(makeOutbox(id: otherPIDOutboxID, account: accountA, customPIDID: otherPID.id, status: .queued, at: now))
        try cacheRepo.enqueueOutboxEntry(makeOutbox(id: otherAccountOutboxID, account: accountB, customPIDID: target.id, status: .queued, at: now))

        XCTAssertThrowsError(try repository.markDeleted(id: target.id, for: "", deletedAt: now))

        let deletedAt = now.addingTimeInterval(300)
        try repository.markDeleted(id: target.id, for: accountA, deletedAt: deletedAt)

        XCTAssertNil(try repository.definition(id: target.id, for: accountA))
        XCTAssertEqual(try repository.activeDefinitions(for: accountA).map(\.id), [otherPID.id])
        XCTAssertThrowsError(
            try repository.updateCommunityStatus(id: target.id, for: accountA, status: .approved, recordName: nil, updatedAt: deletedAt)
        )

        let remainingA = try cacheRepo.outboxEntries(for: accountA, kind: nil, since: nil).map(\.id)
        XCTAssertEqual(Set(remainingA), [sentID, otherPIDOutboxID])
        let remainingB = try cacheRepo.outboxEntries(for: accountB, kind: nil, since: nil).map(\.id)
        XCTAssertEqual(remainingB, [otherAccountOutboxID])

        let storedTombstone = try queue.read { database in
            try CustomOBDPIDDefinitionRecord.fetchOne(database, key: target.id.uuidString.lowercased())
        }
        XCTAssertEqual(storedTombstone?.deletedAt, deletedAt)
        XCTAssertEqual(storedTombstone?.updatedAt, deletedAt)
    }

    /// 車両削除時に該当車両専用定義と未送信アウトボックスだけを削除し、`vehicleID == nil` 共通定義と他アカウントを保持することを検証します。
    ///
    /// 責務: `deleteAll(forVehicleID:accountIdentifier:)` のスコープ分離と全車両共通定義の残置を確認します。
    func testDeleteAllForVehiclePreservesSharedDefinitionsAndOtherAccounts() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 3_000)

        let targetDef = makeCustomDefinition(account: accountA, vehicleID: vehicleA, displayName: "A Vehicle", updatedAt: now)
        let sharedDef = makeCustomDefinition(account: accountA, vehicleID: nil, displayName: "A Shared", updatedAt: now)
        let otherVehDef = makeCustomDefinition(account: accountA, vehicleID: vehicleB, displayName: "A VehicleB", updatedAt: now)
        let accountBDef = makeCustomDefinition(account: accountB, vehicleID: vehicleA, displayName: "B Vehicle", updatedAt: now)

        try repository.upsert(targetDef)
        try repository.upsert(sharedDef)
        try repository.upsert(otherVehDef)
        try repository.upsert(accountBDef)

        let targetQueued = UUID()
        let targetSent = UUID()
        let sharedQueued = UUID()
        try cacheRepo.enqueueOutboxEntry(makeOutbox(id: targetQueued, account: accountA, customPIDID: targetDef.id, status: .queued, at: now))
        try cacheRepo.enqueueOutboxEntry(makeOutbox(id: targetSent, account: accountA, customPIDID: targetDef.id, status: .sent, at: now))
        try cacheRepo.enqueueOutboxEntry(makeOutbox(id: sharedQueued, account: accountA, customPIDID: sharedDef.id, status: .queued, at: now))

        try repository.deleteAll(forVehicleID: vehicleA, accountIdentifier: "")
        try repository.deleteAll(forVehicleID: vehicleA, accountIdentifier: accountA)

        XCTAssertEqual(Set(try repository.activeDefinitions(for: accountA).map(\.id)), [sharedDef.id, otherVehDef.id])
        XCTAssertEqual(try repository.activeDefinitions(for: accountB).map(\.id), [accountBDef.id])
        XCTAssertEqual(
            Set(try cacheRepo.outboxEntries(for: accountA, kind: nil, since: nil).map(\.id)),
            [targetSent, sharedQueued]
        )
    }

    /// アカウント全消去が `vehicleID == nil` を含む対象アカウント全行を物理削除し、他アカウントへ非干渉であることを検証します。
    ///
    /// 責務: `deleteAll(for:)` による対象アカウント完全消去と他アカウント保全を確認します。
    func testDeleteAllForAccountErasureDoesNotAffectOtherAccount() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 4_000)

        let defA1 = makeCustomDefinition(account: accountA, vehicleID: vehicleA, displayName: "A1", updatedAt: now)
        let defA2 = makeCustomDefinition(account: accountA, vehicleID: nil, displayName: "A2", updatedAt: now)
        let defB = makeCustomDefinition(account: accountB, vehicleID: vehicleA, displayName: "B1", updatedAt: now)
        try repository.upsert(defA1)
        try repository.upsert(defA2)
        try repository.upsert(defB)

        try repository.deleteAll(for: "")
        try repository.deleteAll(for: accountA)

        XCTAssertEqual(try repository.activeDefinitions(for: accountA), [])
        let rawCountA = try queue.read { database in
            try Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM custom_obd_pid_definitions WHERE accountIdentifier = ?",
                arguments: [accountA]
            )
        }
        XCTAssertEqual(rawCountA, 0)
        XCTAssertEqual(try repository.activeDefinitions(for: accountB).map(\.id), [defB.id])
    }

    /// DB内の破損レコード復号時に `DatabaseError` を送出し、`CustomOBDPIDDefinitionRecord` が不正行を拒否することを検証します。
    ///
    /// 責務: UUID文字列不正時に握りつぶさず失敗が返されることを確認します。
    func testCorruptCustomRecordThrowsOnDecode() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 5_000)

        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO custom_obd_pid_definitions (
                        id, accountIdentifier, vehicleID, definitionKey, service, pid,
                        displayName, unit, originKind, sampleHexPayload, updatedAt
                    ) VALUES ('not-a-uuid', ?, 'bad-veh', 'k1', 1, 12, 'Bad', 'rpm', 'localCustom', ?, ?)
                    """,
                arguments: [accountA, Data(), now]
            )
        }

        XCTAssertThrowsError(try repository.activeDefinitions(for: accountA))
    }

    /// `UnavailableCustomOBDPIDDefinitionRepository` の全メソッドが明示的エラーを返すことを検証します。
    ///
    /// 責務: DB準備失敗時の代替境界が擬似成功せず全8メソッドでエラーを送出することを確認します。
    func testUnavailableRepositoryThrowsOnAllOperations() {
        let repository = UnavailableCustomOBDPIDDefinitionRepository()
        let def = makeCustomDefinition(account: accountA, displayName: "Test", updatedAt: Date(timeIntervalSince1970: 100))

        XCTAssertThrowsError(try repository.activeDefinitions(for: accountA))
        XCTAssertThrowsError(try repository.activeDefinitions(for: accountA, vehicleID: vehicleA, includeShared: true))
        XCTAssertThrowsError(try repository.definition(id: def.id, for: accountA))
        XCTAssertThrowsError(try repository.upsert(def))
        XCTAssertThrowsError(try repository.markDeleted(id: def.id, for: accountA, deletedAt: Date()))
        XCTAssertThrowsError(
            try repository.updateCommunityStatus(id: def.id, for: accountA, status: .pending, recordName: nil, updatedAt: Date())
        )
        XCTAssertThrowsError(try repository.deleteAll(forVehicleID: vehicleA, accountIdentifier: accountA))
        XCTAssertThrowsError(try repository.deleteAll(for: accountA))
    }

    /// 検証用の `CustomOBDPIDDefinition` を生成します。
    ///
    /// 責務: ローカル独自PID不変条件を満たすテストフィクスチャを返します。
    private func makeCustomDefinition(
        id: UUID = UUID(),
        account: String,
        vehicleID: VehicleID? = nil,
        service: UInt8 = 0x01,
        pid: UInt16 = 0x0C,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil,
        modelCode: String? = nil,
        displayName: String,
        isDraft: Bool = true,
        updatedAt: Date
    ) -> CustomOBDPIDDefinition {
        let definition = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            vehicleModelCode: modelCode,
            canonicalMetricKey: "custom_metric",
            category: .drivingBehavior,
            transmissionType: .mt,
            modelYearFrom: 2022,
            modelYearTo: 2025,
            vinPrefix: "JF1",
            requiredByteCount: 2,
            formula: "s16(A, B) * 0.1",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            pollingTier: .high,
            revision: 1
        )
        return CustomOBDPIDDefinition(
            id: id,
            accountIdentifier: account,
            vehicleID: vehicleID,
            definition: definition,
            displayName: displayName,
            notes: "Confirmed on car",
            sampleHexPayload: [0x01, 0x20],
            isDraft: isDraft,
            communitySubmissionStatus: .notSubmitted,
            communityRecordName: nil,
            updatedAt: updatedAt
        )
    }

    /// 検証用の `CommunityPIDOutboxEntry` を生成します。
    ///
    /// 責務: 独自PID論理削除連動を検証するためのアウトボックスエントリを返します。
    private func makeOutbox(
        id: UUID,
        account: String,
        customPIDID: UUID,
        status: CommunityPIDOutboxStatus,
        at date: Date
    ) -> CommunityPIDOutboxEntry {
        CommunityPIDOutboxEntry(
            id: id,
            accountIdentifier: account,
            customPIDID: customPIDID,
            kind: .submission,
            submissionDigest: "digest-\(id.uuidString.lowercased())",
            recordName: "csub-\(id.uuidString.lowercased())",
            payloadData: Data([0x01, 0x02]),
            status: status,
            retryCount: status == .failed ? 1 : 0,
            lastError: status == .failed ? "timeout" : nil,
            createdAt: date,
            updatedAt: date
        )
    }
}
