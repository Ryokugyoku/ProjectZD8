import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBConnectionSessionRepository` のアカウント消去向け車両ID収集（`vehicleIDs(for:)`）を検証します。
@MainActor
final class GRDBConnectionSessionRepositoryAccountErasureTests: XCTestCase {
    /// 対象アカウントの重複なし非 nil `VehicleID` だけを返し、他アカウントや `nil` を除外することを検証します。
    ///
    /// 責務: 複数セッションでの重複排除、`vehicle == nil` 除外、アカウント分離、未存在アカウントの空配列を確認します。
    func testVehicleIDsReturnsUniqueNonNilVehicleIDsForTargetAccountOnly() throws {
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        let vehicle1 = VehicleProfile(vin: "VIN-1", name: "BRZ-1")
        let vehicle2 = VehicleProfile(vin: "VIN-2", name: "BRZ-2")
        let otherVehicle = VehicleProfile(vin: "VIN-3", name: "BRZ-3")

        try fixtures.repository.save(
            ConnectionSession(
                accountIdentifier: "account-a",
                startedAt: Date(timeIntervalSince1970: 100),
                vehicle: ConnectionSessionVehicle(profile: vehicle1)
            )
        )
        try fixtures.repository.save(
            ConnectionSession(
                accountIdentifier: "account-a",
                startedAt: Date(timeIntervalSince1970: 200),
                vehicle: ConnectionSessionVehicle(profile: vehicle1)
            )
        )
        try fixtures.repository.save(
            ConnectionSession(
                accountIdentifier: "account-a",
                startedAt: Date(timeIntervalSince1970: 300),
                vehicle: ConnectionSessionVehicle(profile: vehicle2)
            )
        )
        try fixtures.repository.save(
            ConnectionSession(
                accountIdentifier: "account-a",
                startedAt: Date(timeIntervalSince1970: 400),
                vehicle: nil
            )
        )
        try fixtures.repository.save(
            ConnectionSession(
                accountIdentifier: "account-b",
                startedAt: Date(timeIntervalSince1970: 500),
                vehicle: ConnectionSessionVehicle(profile: otherVehicle)
            )
        )

        let ids = try fixtures.repository.vehicleIDs(for: "account-a")

        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(Set(ids), [vehicle1.id, vehicle2.id])
        XCTAssertTrue(try fixtures.repository.vehicleIDs(for: "unknown-account").isEmpty)
    }

    /// 破損した UUID 文字列の `vehicleID` 行があっても例外にせず有効な `VehicleID` のみを返すことを検証します。
    ///
    /// 責務: `compactMap` による不正 UUID 除外分岐によりアカウント削除が中断されないことを確認します。
    func testVehicleIDsSkipsMalformedUUIDRows() throws {
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        let validVehicle = VehicleProfile(vin: "VIN-VALID", name: "Valid")
        let validSession = ConnectionSession(
            accountIdentifier: "account-a",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: ConnectionSessionVehicle(profile: validVehicle)
        )
        let malformedSession = ConnectionSession(
            accountIdentifier: "account-a",
            startedAt: Date(timeIntervalSince1970: 200),
            vehicle: nil
        )
        try fixtures.repository.save(validSession)
        try fixtures.repository.save(malformedSession)
        try fixtures.updateSessionRow(
            [
                Column("vehicleID").set(to: "not-a-valid-uuid"),
                Column("vehicleName").set(to: "Broken"),
                Column("vehicleDisplayIdentifier").set(to: "VIN-BROKEN")
            ],
            id: malformedSession.id
        )

        let ids = try fixtures.repository.vehicleIDs(for: "account-a")

        XCTAssertEqual(ids, [validVehicle.id])
    }
}
