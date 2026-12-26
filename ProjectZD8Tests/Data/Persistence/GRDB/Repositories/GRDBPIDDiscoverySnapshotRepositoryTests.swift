import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBPIDDiscoverySnapshotRepository` と `UnavailablePIDDiscoverySnapshotRepository` の永続化・境界・異常系を検証します。
@MainActor
final class GRDBPIDDiscoverySnapshotRepositoryTests: XCTestCase {
    /// 空配列保存の無操作、ソート順（変化数・ユニーク数・サンプル数降順→キー昇順）、複合主キーupsertを検証します。
    ///
    /// 責務: スナップショットの登録・更新・優先順読込が仕様通りに動作することを確認します。
    func testSaveSnapshotSortsAndUpsertsCompositeKeys() throws {
        let repository = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: DatabaseQueue())
        try repository.saveSnapshot([], for: "account-a", vehicleID: vehicleID)
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: vehicleID), [])

        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let top = makeCandidate(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8,
            distinct: 5, change: 8, sample: 10, payload: [0x12, 0x34], selected: true, observedAt: t1
        )
        let tieHigherDistinct = makeCandidate(
            service: 0x01, pid: 0x0D, header: nil, responseHeader: nil,
            distinct: 4, change: 3, sample: 5, payload: [0x20], selected: false, observedAt: t1
        )
        let tieLowerKey = makeCandidate(
            service: 0x01, pid: 0x0C, header: nil, responseHeader: nil,
            distinct: 2, change: 3, sample: 5, payload: [0x0A, 0x0B], selected: false, observedAt: t1
        )
        let tieHeader = makeCandidate(
            service: 0x21, pid: 0x17, header: 0x7E0, responseHeader: 0x7E8,
            distinct: 2, change: 3, sample: 5, payload: [0x99], selected: false, observedAt: t1
        )

        try repository.saveSnapshot(
            [tieHeader, tieLowerKey, top, tieHigherDistinct],
            for: "account-a",
            vehicleID: vehicleID
        )
        let loaded = try repository.candidates(for: "account-a", vehicleID: vehicleID)
        XCTAssertEqual(loaded, [top, tieHigherDistinct, tieLowerKey, tieHeader])

        let updatedTop = makeCandidate(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8,
            distinct: 9, change: 12, sample: 20, payload: [0xFF], selected: false, observedAt: t2
        )
        try repository.saveSnapshot([updatedTop], for: "account-a", vehicleID: vehicleID)

        let afterUpsert = try repository.candidates(for: "account-a", vehicleID: vehicleID)
        XCTAssertEqual(afterUpsert.count, 4)
        XCTAssertEqual(afterUpsert.first, updatedTop)
    }

    /// 複合主キーの `accountIdentifier`・`vehicleID`・`headerKey`・`responseHeaderKey` が互いに独立分離されることを検証します。
    ///
    /// 責務: 同一 `(service, pid)` でもアカウント・車両・送信/受信ヘッダーが異なれば別レコードとして保持されることを確認します。
    func testCompositePrimaryKeyIsolatesAccountVehicleHeaderAndResponseHeader() throws {
        let repository = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: DatabaseQueue())
        let noHeader = makeCandidate(service: 0x22, pid: 0x1029, header: nil, responseHeader: nil, payload: [0x01])
        let txOnly = makeCandidate(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: nil, payload: [0x02])
        let txAndRxA = makeCandidate(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8, payload: [0x03])
        let txAndRxB = makeCandidate(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B9, payload: [0x04])
        let otherVehicle = makeCandidate(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8, payload: [0x05])
        let otherAccount = makeCandidate(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8, payload: [0x06])

        try repository.saveSnapshot([noHeader, txOnly, txAndRxA, txAndRxB], for: "account-a", vehicleID: vehicleID)
        try repository.saveSnapshot([otherVehicle], for: "account-a", vehicleID: otherVehicleID)
        try repository.saveSnapshot([otherAccount], for: "account-b", vehicleID: vehicleID)

        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: vehicleID), [noHeader, txOnly, txAndRxA, txAndRxB])
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: otherVehicleID), [otherVehicle])
        XCTAssertEqual(try repository.candidates(for: "account-b", vehicleID: vehicleID), [otherAccount])
    }

    /// `replaceSnapshot` が対象スコープのみを置換し、途中失敗時はロールバックすることを検証します。
    ///
    /// 責務: 原子的全件置換と空置換、および制約違反時のロールバック保証を確認します。
    func testReplaceSnapshotIsAtomicAndIsolatesScope() throws {
        let repository = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: DatabaseQueue())
        let initial = makeCandidate(service: 0x01, pid: 0x0C, payload: [0x10])
        let retainedOtherVehicle = makeCandidate(service: 0x01, pid: 0x0D, payload: [0x20])
        let retainedOtherAccount = makeCandidate(service: 0x01, pid: 0x0E, payload: [0x30])
        try repository.saveSnapshot([initial], for: "account-a", vehicleID: vehicleID)
        try repository.saveSnapshot([retainedOtherVehicle], for: "account-a", vehicleID: otherVehicleID)
        try repository.saveSnapshot([retainedOtherAccount], for: "account-b", vehicleID: vehicleID)

        let replacement = makeCandidate(service: 0x22, pid: 0x1200, header: 0x7E0, payload: [0xAA], selected: true)
        try repository.replaceSnapshot([replacement], for: "account-a", vehicleID: vehicleID)
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: vehicleID), [replacement])
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: otherVehicleID), [retainedOtherVehicle])
        XCTAssertEqual(try repository.candidates(for: "account-b", vehicleID: vehicleID), [retainedOtherAccount])

        let validBeforeInvalid = makeCandidate(service: 0x01, pid: 0x05, payload: [0x50])
        let invalidC4 = makeCandidate(service: 0x01, pid: 256, payload: [0x01])
        XCTAssertThrowsError(try repository.replaceSnapshot([validBeforeInvalid, invalidC4], for: "account-a", vehicleID: vehicleID))
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: vehicleID), [replacement])

        try repository.replaceSnapshot([], for: "account-a", vehicleID: vehicleID)
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: vehicleID), [])
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: otherVehicleID), [retainedOtherVehicle])
    }

    /// 車両削除・アカウント全消去・空アカウント照会/削除の境界動作を検証します。
    ///
    /// 責務: スコープ別の物理削除と空アカウント識別子時の安全な無操作を確認します。
    func testDeleteAllForVehicleAndAccountIsolatesScopes() throws {
        let repository = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: DatabaseQueue())
        let c1 = makeCandidate(service: 0x01, pid: 0x0C)
        let c2 = makeCandidate(service: 0x01, pid: 0x0D)
        let c3 = makeCandidate(service: 0x22, pid: 0x1001, header: 0x7E0)
        try repository.saveSnapshot([c1], for: "account-a", vehicleID: vehicleID)
        try repository.saveSnapshot([c2], for: "account-a", vehicleID: otherVehicleID)
        try repository.saveSnapshot([c3], for: "account-b", vehicleID: vehicleID)

        XCTAssertEqual(try repository.candidates(for: "", vehicleID: vehicleID), [])
        try repository.deleteAll(forVehicleID: vehicleID, accountIdentifier: "")
        try repository.deleteAll(for: "")
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: vehicleID), [c1])

        try repository.deleteAll(forVehicleID: vehicleID, accountIdentifier: "account-a")
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: vehicleID), [])
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: otherVehicleID), [c2])
        XCTAssertEqual(try repository.candidates(for: "account-b", vehicleID: vehicleID), [c3])

        try repository.deleteAll(for: "account-a")
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: otherVehicleID), [])
        XCTAssertEqual(try repository.candidates(for: "account-b", vehicleID: vehicleID), [c3])
    }

    /// 空アカウント書込拒否、C-4 `0x01`/`0x21` PID上限、`0x22` 上限、11bit CANヘッダー境界、負数カウント拒否を検証します。
    ///
    /// 責務: スキーマ制約によって不正な探索候補が永続化されないことを確認します。
    func testSaveAndReplaceRejectInvalidAccountAndBoundaryViolations() throws {
        let repository = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: DatabaseQueue())
        let valid01Max = makeCandidate(service: 0x01, pid: 0xFF)
        let valid21Max = makeCandidate(service: 0x21, pid: 0xFF, header: 0x7FF, responseHeader: 0x7FF)
        let valid22Max = makeCandidate(service: 0x22, pid: 0xFFFF, header: 0x000, responseHeader: 0x000)

        XCTAssertThrowsError(try repository.saveSnapshot([valid01Max], for: "", vehicleID: vehicleID))
        XCTAssertThrowsError(try repository.replaceSnapshot([valid01Max], for: "", vehicleID: vehicleID))

        try repository.saveSnapshot([valid01Max, valid21Max, valid22Max], for: "account-a", vehicleID: vehicleID)
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: vehicleID).count, 3)

        let invalidCandidates: [PIDDiscoveryCandidate] = [
            makeCandidate(service: 0x01, pid: 256),
            makeCandidate(service: 0x21, pid: 256, header: 0x7E0),
            makeCandidate(service: 0x2E, pid: 0x01),
            makeCandidate(service: 0x22, pid: 0x1029, header: 0x800),
            makeCandidate(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x800),
            makeCandidate(service: 0x01, pid: 0x0C, distinct: -1),
            makeCandidate(service: 0x01, pid: 0x0C, change: -1),
            makeCandidate(service: 0x01, pid: 0x0C, sample: -1)
        ]
        for invalid in invalidCandidates {
            XCTAssertThrowsError(try repository.saveSnapshot([invalid], for: "account-a", vehicleID: vehicleID))
        }
        XCTAssertEqual(try repository.candidates(for: "account-a", vehicleID: vehicleID).count, 3)
    }

    /// SQLite制約を迂回した破損レコードが読込時に `DatabaseError` となり、Record変換でも弾かれることを検証します。
    ///
    /// 責務: `PIDDiscoverySnapshotRecord.makeDomainCandidate()` と `decodeRecords` の全防御分岐を確認します。
    func testCandidatesThrowsWhenStoredRowViolatesDomainInvariants() throws {
        let vehicleString = vehicleID.rawValue.uuidString.lowercased()
        let invalidRows: [(service: Int, pid: Int, header: Int?, headerKey: Int, resp: Int?, respKey: Int, distinct: Int, change: Int, sample: Int)] = [
            (300, 12, nil, -1, nil, -1, 1, 1, 1),
            (0x2E, 12, nil, -1, nil, -1, 1, 1, 1),
            (1, 70_000, nil, -1, nil, -1, 1, 1, 1),
            (1, 256, nil, -1, nil, -1, 1, 1, 1),
            (0x21, 256, 0x7E0, 0x7E0, nil, -1, 1, 1, 1),
            (1, 12, nil, 0, nil, -1, 1, 1, 1),
            (0x22, 0x1029, 0x7B0, -1, nil, -1, 1, 1, 1),
            (0x22, 0x1029, 0x800, 0x800, nil, -1, 1, 1, 1),
            (0x22, 0x1029, 0x7B0, 0x7B0, nil, 0, 1, 1, 1),
            (0x22, 0x1029, 0x7B0, 0x7B0, 0x800, 0x800, 1, 1, 1),
            (1, 12, nil, -1, nil, -1, -1, 1, 1),
            (1, 12, nil, -1, nil, -1, 1, -1, 1),
            (1, 12, nil, -1, nil, -1, 1, 1, -1)
        ]

        for row in invalidRows {
            let queue = try DatabaseQueue()
            let repository = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: queue)
            try insertRawRow(
                queue, account: "account-a", vehicleID: vehicleString,
                service: row.service, pid: row.pid, header: row.header, headerKey: row.headerKey,
                responseHeader: row.resp, responseHeaderKey: row.respKey,
                distinctValueCount: row.distinct, changeCount: row.change, sampleCount: row.sample
            )
            XCTAssertThrowsError(try repository.candidates(for: "account-a", vehicleID: vehicleID)) { error in
                XCTAssertTrue(error is DatabaseError)
            }
        }

        let badScopeRecord = PIDDiscoverySnapshotRecord(
            candidate: makeCandidate(service: 0x01, pid: 0x0C),
            accountIdentifier: "",
            vehicleID: vehicleID
        )
        XCTAssertNil(badScopeRecord.makeDomainCandidate())

        let badUUIDQueue = try DatabaseQueue()
        _ = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: badUUIDQueue)
        try insertRawRow(
            badUUIDQueue, account: "account-a", vehicleID: "not-a-uuid",
            service: 1, pid: 12, header: nil, headerKey: -1, responseHeader: nil, responseHeaderKey: -1,
            distinctValueCount: 1, changeCount: 1, sampleCount: 1
        )
        let fetched = try badUUIDQueue.read { try PIDDiscoverySnapshotRecord.fetchOne($0) }
        XCTAssertNil(fetched?.makeDomainCandidate())
    }

    /// `UnavailablePIDDiscoverySnapshotRepository` の全5操作が明示的にエラーを送出することを検証します。
    ///
    /// 責務: DB準備失敗時に空結果や成功へ握りつぶさず失敗が伝播することを確認します。
    func testUnavailableRepositoryThrowsOnAllOperations() throws {
        let repository = UnavailablePIDDiscoverySnapshotRepository()
        let candidate = makeCandidate(service: 0x01, pid: 0x0C)

        XCTAssertThrowsError(try repository.candidates(for: "account-a", vehicleID: vehicleID))
        XCTAssertThrowsError(try repository.saveSnapshot([candidate], for: "account-a", vehicleID: vehicleID))
        XCTAssertThrowsError(try repository.replaceSnapshot([candidate], for: "account-a", vehicleID: vehicleID))
        XCTAssertThrowsError(try repository.deleteAll(forVehicleID: vehicleID, accountIdentifier: "account-a"))
        XCTAssertThrowsError(try repository.deleteAll(for: "account-a"))
    }

    /// テスト用 `PIDDiscoveryCandidate` を生成します。
    ///
    /// 責務: 既定値付きの探索候補を簡潔に構築します。
    private func makeCandidate(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil,
        distinct: Int = 1,
        change: Int = 0,
        sample: Int = 1,
        payload: [UInt8] = [0x01],
        selected: Bool = false,
        observedAt: Date = Date(timeIntervalSince1970: 100)
    ) -> PIDDiscoveryCandidate {
        PIDDiscoveryCandidate(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            distinctValueCount: distinct,
            changeCount: change,
            sampleCount: sample,
            latestHexPayload: payload,
            isSelectedForSampling: selected,
            lastObservedAt: observedAt
        )
    }

    /// CHECK制約をバイパスして `pid_discovery_snapshots` へ生行を挿入します。
    ///
    /// 責務: 破損データの復号拒否パスを検証するためのDB行を作成します。
    private func insertRawRow(
        _ queue: DatabaseQueue,
        account: String,
        vehicleID: String,
        service: Int,
        pid: Int,
        header: Int?,
        headerKey: Int,
        responseHeader: Int?,
        responseHeaderKey: Int,
        distinctValueCount: Int,
        changeCount: Int,
        sampleCount: Int
    ) throws {
        try queue.writeWithoutTransaction { database in
            try database.execute(sql: "PRAGMA ignore_check_constraints = 1")
            try database.execute(
                sql: """
                    INSERT INTO pid_discovery_snapshots (
                        accountIdentifier, vehicleID, service, pid,
                        header, headerKey, responseHeader, responseHeaderKey,
                        distinctValueCount, changeCount, sampleCount,
                        latestHexPayload, isSelectedForSampling, lastObservedAt
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
                    """,
                arguments: [
                    account, vehicleID, service, pid,
                    header, headerKey, responseHeader, responseHeaderKey,
                    distinctValueCount, changeCount, sampleCount,
                    Data([0x01]), Date(timeIntervalSince1970: 100)
                ]
            )
            try database.execute(sql: "PRAGMA ignore_check_constraints = 0")
        }
    }

    /// 主テスト車両IDです。
    private var vehicleID: VehicleID { VehicleID(rawValue: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!) }
    /// 分離確認用車両IDです。
    private var otherVehicleID: VehicleID { VehicleID(rawValue: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!) }
}
