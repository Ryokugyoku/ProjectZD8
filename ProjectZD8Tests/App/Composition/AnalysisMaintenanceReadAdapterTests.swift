import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisMaintenanceReadAdapter` の 4 ドメイン分離・削除/損傷除外・オイルメタデータ抽出を検証します。
final class AnalysisMaintenanceReadAdapterTests: XCTestCase {
    private let account = "maint-adapter-account"
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 削除済み・損傷記録を除外し、4 ドメイン分離された次回目安および最新エンジンオイル仕様が返ることを検証します。
    func testLoadSummaryExcludesDeletedAndDamageAndMapsFourDomainsAndOilMetadata() async throws {
        let vehicleID = VehicleID()
        let repo = MaintenanceModelRepositoryFake(records: makeSampleRecords(vehicleID: vehicleID))

        let adapter = AnalysisMaintenanceReadAdapter(repository: repo)
        let summary = try await adapter.loadSummary(
            vehicleID: vehicleID,
            accountIdentifier: account,
            currentOdometerKilometers: 14_800,
            referenceDate: baseDate
        )

        XCTAssertEqual(summary.latestEngineOilMetadata?.viscosityCode, "5w40")
        XCTAssertEqual(summary.latestEngineOilMetadata?.oilStandard, "API SP")
        XCTAssertEqual(summary.latestEngineOilMetadata?.productName, "Pro Oil")
        XCTAssertEqual(summary.dueItems.count, 1)
        XCTAssertEqual(summary.dueItems.first?.level, .soon)
        XCTAssertEqual(summary.dueItems(in: .engine).count, 1)
        XCTAssertEqual(summary.dueItems(in: .thermalManagement).count, 1)
        XCTAssertTrue(summary.dueItems(in: .drivetrain).isEmpty)
        XCTAssertTrue(summary.dueItems(in: .electrical).isEmpty)
        XCTAssertEqual(summary.recordItems(in: .engine).count, 2)
        XCTAssertTrue(summary.recordItems(in: .drivetrain).isEmpty)
        XCTAssertEqual(summary.attentionCount, 1)
    }

    /// `AnalysisMaintenanceDueLevel` の優先順位・ローカライズキーおよび項目 DTO を検証します。
    func testDueLevelMetadataAndSummaryProperties() {
        XCTAssertEqual(AnalysisMaintenanceDueLevel.overdue.sortRank, 0)
        XCTAssertEqual(AnalysisMaintenanceDueLevel.soon.sortRank, 1)
        XCTAssertEqual(AnalysisMaintenanceDueLevel.ok.sortRank, 2)
        XCTAssertEqual(AnalysisMaintenanceDueLevel.overdue.localizationKey, "maintenance.due.overdue")
        XCTAssertEqual(AnalysisMaintenanceDueLevel.soon.localizationKey, "maintenance.due.soon")
        XCTAssertEqual(AnalysisMaintenanceDueLevel.ok.localizationKey, "maintenance.due.ok")
    }

    /// テスト用の整備記録（旧オイル・最新オイル・削除済みオイル・損傷報告）を生成します。
    private func makeSampleRecords(vehicleID: VehicleID) -> [MaintenanceRecord] {
        let oldOil = MaintenanceRecord(
            vehicleID: vehicleID,
            title: "Old Oil",
            performedAt: baseDate.addingTimeInterval(-86_400 * 100),
            odometerKilometers: 5_000,
            status: .completed,
            workItems: [
                MaintenanceWorkItem(
                    workType: .periodicReplacement,
                    partID: MaintenanceCatalogPartID(rawValue: "engine.lubrication.engine_oil"),
                    fieldValues: [
                        MaintenanceFieldID(rawValue: "viscosity"): .choice("0w20"),
                        MaintenanceFieldID(rawValue: "oil_standard"): .text("API SN")
                    ]
                )
            ]
        )
        let latestOil = MaintenanceRecord(
            vehicleID: vehicleID,
            title: "Latest Oil",
            performedAt: baseDate.addingTimeInterval(-86_400 * 10),
            odometerKilometers: 10_000,
            status: .completed,
            workItems: [
                MaintenanceWorkItem(
                    workType: .periodicReplacement,
                    partID: MaintenanceCatalogPartID(rawValue: "engine.lubrication.engine_oil"),
                    fieldValues: [
                        MaintenanceFieldID(rawValue: "viscosity"): .choice("5w40"),
                        MaintenanceFieldID(rawValue: "oil_standard"): .text("API SP"),
                        MaintenanceFieldID.productName: .text("Pro Oil")
                    ]
                )
            ]
        )
        let deletedOil = MaintenanceRecord(
            vehicleID: vehicleID,
            title: "Deleted Oil",
            performedAt: baseDate,
            odometerKilometers: 12_000,
            status: .completed,
            workItems: [
                MaintenanceWorkItem(
                    workType: .periodicReplacement,
                    partID: MaintenanceCatalogPartID(rawValue: "engine.lubrication.engine_oil"),
                    fieldValues: [MaintenanceFieldID(rawValue: "viscosity"): .choice("15w50")]
                )
            ],
            deletedAt: baseDate
        )
        let damageRecord = MaintenanceRecord(
            vehicleID: vehicleID,
            title: "Scratch",
            performedAt: baseDate,
            odometerKilometers: 20_000,
            status: .completed,
            damage: MaintenanceDamageReport(
                kind: .scratch,
                size: .small,
                cause: .unknown,
                status: .unrepaired
            )
        )
        return [oldOil, latestOil, deletedOil, damageRecord]
    }
}
