import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBVehicleRepository` の v10 スキーマ、複合 PK アカウント分離、墓石管理、冪等削除を検証します。
@MainActor
final class GRDBVehicleRepositoryTests: XCTestCase {
    /// 車両プロフィールの往復保存と `updatedAt` 降順ソート、および墓石除外を検証します。
    ///
    /// 責務: `loadVehicles` が未削除車両のみを更新日時降順で返し、`allVehiclesIncludingDeleted` が墓石を含むことを確認します。
    func testSaveLoadAndAllVehiclesIncludingDeletedOrdering() async throws {
        let repository = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let older = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A11P9000001",
            name: "Older",
            photoData: Data([0x01, 0x02]),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let newer = VehicleProfile(
            id: VehicleID(),
            vin: "",
            obdIdentifier: "OBD-NEW",
            name: "Newer",
            updatedAt: Date(timeIntervalSince1970: 200)
        )
        let deleted = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A11P9000002",
            name: "Deleted",
            updatedAt: Date(timeIntervalSince1970: 300),
            deletedAt: Date(timeIntervalSince1970: 300)
        )

        try await repository.saveVehicle(older, for: "account-a")
        try await repository.saveVehicle(newer, for: "account-a")
        try await repository.saveVehicle(deleted, for: "account-a")

        let active = try await repository.loadVehicles(for: "account-a")
        XCTAssertEqual(active.map(\.id), [newer.id, older.id])
        XCTAssertEqual(active.last?.photoData, Data([0x01, 0x02]))

        let all = try await repository.allVehiclesIncludingDeleted(for: "account-a")
        XCTAssertEqual(all.map(\.id), [deleted.id, newer.id, older.id])
    }

    /// 複合 PK `(accountIdentifier, id)` により同一 `VehicleID` でもアカウント間で完全に分離されることを検証します。
    ///
    /// 責務: 別アカウントで同じ `VehicleID` を保存・削除しても他方のデータが上書き・削除されないことを確認します。
    func testCompositePrimaryKeyIsolatesSameVehicleIDAcrossAccounts() async throws {
        let repository = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let sharedID = VehicleID()
        let vehicleA = VehicleProfile(id: sharedID, vin: "VIN-A", name: "Account A", updatedAt: Date(timeIntervalSince1970: 100))
        let vehicleB = VehicleProfile(id: sharedID, vin: "VIN-B", name: "Account B", updatedAt: Date(timeIntervalSince1970: 200))

        try await repository.saveVehicle(vehicleA, for: "account-a")
        try await repository.saveVehicle(vehicleB, for: "account-b")
        try await repository.deleteVehicle(id: sharedID, for: "account-a")

        let remainingA = try await repository.loadVehicles(for: "account-a")
        XCTAssertTrue(remainingA.isEmpty)
        let remainingB = try await repository.loadVehicles(for: "account-b")
        XCTAssertEqual(remainingB, [vehicleB])
    }

    /// `deleteVehicle` が未存在時は `VehicleRepositoryError.notFound` を投げ、既存車両は墓石化して写真を消去し、再呼び出しは冪等成功することを検証します。
    ///
    /// 責務: 存在チェック、初回墓石化（`deletedAt`・`updatedAt`・`photoData = nil`）、2回目の冪等成功を確認します。
    func testDeleteVehicleThrowsNotFoundMarksTombstoneAndIsIdempotent() async throws {
        let deleteDate = Date(timeIntervalSince1970: 500)
        let repository = try GRDBVehicleRepository(databaseQueue: DatabaseQueue(), now: { deleteDate })
        let missingID = VehicleID()

        do {
            try await repository.deleteVehicle(id: missingID, for: "account-a")
            XCTFail("未存在車両の削除はエラーを送出する必要があります")
        } catch {
            XCTAssertEqual(error as? VehicleRepositoryError, .notFound)
        }

        let target = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A11P9000010",
            name: "BRZ",
            photoData: Data([0xAA, 0xBB]),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        try await repository.saveVehicle(target, for: "account-a")

        try await repository.deleteVehicle(id: target.id, for: "account-a")
        let activeAfterDelete = try await repository.loadVehicles(for: "account-a")
        XCTAssertTrue(activeAfterDelete.isEmpty)

        let allStored = try await repository.allVehiclesIncludingDeleted(for: "account-a")
        let stored = try XCTUnwrap(allStored.first)
        XCTAssertEqual(stored.deletedAt, deleteDate)
        XCTAssertEqual(stored.updatedAt, deleteDate)
        XCTAssertNil(stored.photoData)

        // 2回目の呼び出しは冪等に成功する
        try await repository.deleteVehicle(id: target.id, for: "account-a")
        let storedAgain = try await repository.allVehiclesIncludingDeleted(for: "account-a")
        XCTAssertEqual(storedAgain.count, 1)
        XCTAssertEqual(storedAgain.first?.deletedAt, deleteDate)
    }

    /// `replaceAll` が対象アカウントのみを全置換し、`deleteAllVehicles` が墓石を含めて物理削除することを検証します。
    ///
    /// 責務: 一括置換とアカウント単位の全削除が他アカウントへ影響しないことを確認します。
    func testReplaceAllAndDeleteAllVehiclesAreAccountScoped() async throws {
        let repository = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let a1 = VehicleProfile(vin: "VIN-A1", name: "A1", updatedAt: Date(timeIntervalSince1970: 10))
        let a2 = VehicleProfile(vin: "VIN-A2", name: "A2", updatedAt: Date(timeIntervalSince1970: 20), deletedAt: Date(timeIntervalSince1970: 20))
        let b1 = VehicleProfile(vin: "VIN-B1", name: "B1", updatedAt: Date(timeIntervalSince1970: 30))

        try await repository.saveVehicle(a1, for: "account-a")
        try await repository.saveVehicle(b1, for: "account-b")

        try await repository.replaceAll([a2], for: "account-a")
        let replacedA = try await repository.allVehiclesIncludingDeleted(for: "account-a")
        let keptB = try await repository.allVehiclesIncludingDeleted(for: "account-b")
        XCTAssertEqual(replacedA, [a2])
        XCTAssertEqual(keptB, [b1])

        try await repository.deleteAllVehicles(for: "account-a")
        let clearedA = try await repository.allVehiclesIncludingDeleted(for: "account-a")
        let stillKeptB = try await repository.allVehiclesIncludingDeleted(for: "account-b")
        XCTAssertTrue(clearedA.isEmpty)
        XCTAssertEqual(stillKeptB, [b1])
    }

    /// `analysisPreferences` の SQLite 往復保存と、`deleteVehicle` 墓石化時の `photoData` / `analysisPreferences` クリアを検証します。
    ///
    /// 責務: オイル熱負荷しきい値・トランスミッション設定の往復永続化と、削除墓石構築時の付帯設定消去を確認します。
    func testSaveLoadRoundTripsAnalysisPreferencesAndDeleteClearsThemOnTombstone() async throws {
        let deleteDate = Date(timeIntervalSince1970: 800)
        let repository = try GRDBVehicleRepository(databaseQueue: DatabaseQueue(), now: { deleteDate })
        let preferences = VehicleAnalysisPreferences(
            oilThermalProfile: OilThermalThresholdProfile(
                warningTemperatureCelsius: 112.5,
                severeTemperatureCelsius: 124.5,
                coldRunThresholdCelsius: 66.0,
                sourcePresetKind: .custom
            ),
            transmissionProfile: TransmissionAnalysisProfile(
                mode: .stepped,
                finalDriveRatio: 4.1,
                gearRatios: [3.626, 2.188, 1.541, 1.213, 1.0, 0.767],
                tireCircumferenceMeters: 1.985,
                presetCode: "ZD8-MT"
            )
        )
        let vehicle = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A11P9000777",
            name: "BRZ Custom",
            photoData: Data([0x10, 0x20, 0x30]),
            updatedAt: Date(timeIntervalSince1970: 500),
            analysisPreferences: preferences
        )

        try await repository.saveVehicle(vehicle, for: "account-a")
        let loaded = try await repository.loadVehicles(for: "account-a")
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.analysisPreferences, preferences)
        XCTAssertEqual(loaded.first?.photoData, Data([0x10, 0x20, 0x30]))

        try await repository.deleteVehicle(id: vehicle.id, for: "account-a")
        let activeAfterDelete = try await repository.loadVehicles(for: "account-a")
        XCTAssertTrue(activeAfterDelete.isEmpty)

        let allStored = try await repository.allVehiclesIncludingDeleted(for: "account-a")
        let tombstone = try XCTUnwrap(allStored.first)
        XCTAssertEqual(tombstone.deletedAt, deleteDate)
        XCTAssertEqual(tombstone.updatedAt, deleteDate)
        XCTAssertNil(tombstone.photoData)
        XCTAssertNil(tombstone.analysisPreferences)
    }

    /// `vehicles.payload` に `analysisPreferences` キーを持たない旧 JSON が保存された既存 DB 行を正常に復号できることを検証します。
    ///
    /// 責務: アプリ更新前の既存 SQLite 行を読み出した際に `analysisPreferences == nil` として後方互換復元されることを確認します。
    func testLoadVehiclesDecodesLegacyPayloadWithoutAnalysisPreferencesKey() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBVehicleRepository(databaseQueue: queue)
        let vehicleID = VehicleID()
        let updatedAt = Date(timeIntervalSince1970: 1_234)

        let legacyTemplate = VehicleProfile(
            id: vehicleID,
            vin: "JF1ZD8A11P9000555",
            obdIdentifier: "OBD-LEGACY",
            name: "Legacy BRZ",
            manufacturer: "SUBARU",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolineRegular],
            tankCapacityLiters: 50.0,
            modelYear: 2022,
            note: "旧形式レコード",
            isDefault: true,
            updatedAt: updatedAt,
            deletedAt: nil,
            analysisPreferences: nil
        )
        let encoded = try JSONEncoder().encode(legacyTemplate)
        var jsonObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        jsonObject.removeValue(forKey: "analysisPreferences")
        XCTAssertNil(jsonObject["analysisPreferences"])
        let legacyPayload = try JSONSerialization.data(withJSONObject: jsonObject)

        try await queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO vehicles (id, accountIdentifier, vin, obdIdentifier, updatedAt, deletedAt, payload)
                    VALUES (?, ?, ?, ?, ?, NULL, ?)
                    """,
                arguments: [
                    vehicleID.rawValue.uuidString.lowercased(),
                    "account-legacy",
                    "JF1ZD8A11P9000555",
                    "OBD-LEGACY",
                    updatedAt,
                    legacyPayload
                ]
            )
        }

        let loaded = try await repository.loadVehicles(for: "account-legacy")
        XCTAssertEqual(loaded.count, 1)
        let restored = try XCTUnwrap(loaded.first)
        XCTAssertEqual(restored.id, vehicleID)
        XCTAssertEqual(restored.name, "Legacy BRZ")
        XCTAssertEqual(restored.manufacturer, "SUBARU")
        XCTAssertEqual(restored.engineModel, "FA24")
        XCTAssertEqual(restored.note, "旧形式レコード")
        XCTAssertNil(restored.analysisPreferences)
    }

    /// `modelCode` と `inspectionDueDate` の往復保存および `deleteVehicle` 墓石化時のクリアを検証します。
    ///
    /// 責務: 型式コードと法定検査期限が SQLite へ保持され、削除墓石構築時に `nil` へ消去されることを確認します。
    func testSaveLoadRoundTripsModelCodeAndInspectionDueDateAndDeleteClearsThem() async throws {
        let deleteDate = Date(timeIntervalSince1970: 950)
        let repository = try GRDBVehicleRepository(databaseQueue: DatabaseQueue(), now: { deleteDate })
        let dueDate = Date(timeIntervalSince1970: 1_798_761_600)
        let vehicle = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZC6A11G9000123",
            name: "BRZ ZC6",
            updatedAt: Date(timeIntervalSince1970: 500),
            modelCode: "ZC6",
            inspectionDueDate: dueDate
        )

        try await repository.saveVehicle(vehicle, for: "account-a")
        let loaded = try await repository.loadVehicles(for: "account-a")
        XCTAssertEqual(loaded.first?.modelCode, "ZC6")
        XCTAssertEqual(loaded.first?.inspectionDueDate, dueDate)

        try await repository.deleteVehicle(id: vehicle.id, for: "account-a")
        let allStored = try await repository.allVehiclesIncludingDeleted(for: "account-a")
        let tombstone = try XCTUnwrap(allStored.first)
        XCTAssertEqual(tombstone.deletedAt, deleteDate)
        XCTAssertNil(tombstone.modelCode)
        XCTAssertNil(tombstone.inspectionDueDate)
    }

    /// `deleteVehicle` の墓石設定時に `collectsExperimentalPIDs` が `false` へリセットされることを検証します。
    ///
    /// 責務: `collectsExperimentalPIDs == true` の車両を削除した際、墓石レコードに残留しないことを確認します。
    func testDeleteVehicleResetsCollectsExperimentalPIDsOnTombstone() async throws {
        let deleteDate = Date(timeIntervalSince1970: 1_100)
        let repository = try GRDBVehicleRepository(databaseQueue: DatabaseQueue(), now: { deleteDate })
        let vehicle = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A11P9000999",
            name: "BRZ Experimental",
            updatedAt: Date(timeIntervalSince1970: 500),
            collectsExperimentalPIDs: true
        )

        try await repository.saveVehicle(vehicle, for: "account-a")
        let saved = try await repository.loadVehicles(for: "account-a")
        XCTAssertEqual(saved.first?.collectsExperimentalPIDs, true)

        try await repository.deleteVehicle(id: vehicle.id, for: "account-a")
        let allAfterFirstDelete = try await repository.allVehiclesIncludingDeleted(for: "account-a")
        let tombstone = try XCTUnwrap(allAfterFirstDelete.first)
        XCTAssertEqual(tombstone.deletedAt, deleteDate)
        XCTAssertFalse(tombstone.collectsExperimentalPIDs)

        // 冪等な再削除後も false が維持される
        try await repository.deleteVehicle(id: vehicle.id, for: "account-a")
        let allAfterSecondDelete = try await repository.allVehiclesIncludingDeleted(for: "account-a")
        let tombstoneAgain = try XCTUnwrap(allAfterSecondDelete.first)
        XCTAssertFalse(tombstoneAgain.collectsExperimentalPIDs)
    }
}
