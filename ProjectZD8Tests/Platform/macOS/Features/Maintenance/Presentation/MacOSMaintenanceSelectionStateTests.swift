#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSMaintenanceSelectionState` の検索絞込・選択維持・フォールバックを検証します。
@MainActor
final class MacOSMaintenanceSelectionStateTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    /// 車両・領域フィルタ・検索クエリの複合絞込と、詳細選択解決・正規化の全分岐を検証します。
    ///
    /// 責務: `filteredRecords`・`resolvedSelectedRecord`・`synchronizedSelectionID` の一致維持/先頭フォールバック/空配列 `nil` を確認します。
    func testFilteredRecordsSelectionResolutionAndSynchronization() {
        let engineRecord = MaintenanceRecord(
            vehicleID: F.vehicleA,
            title: "Engine Oil",
            workItems: [F.item(F.oil)]
        )
        let brakeRecord = MaintenanceRecord(
            vehicleID: F.vehicleA,
            title: "Brake Pad",
            workItems: [F.item(F.pads)]
        )
        let otherVehicleRecord = MaintenanceRecord(
            vehicleID: F.vehicleB,
            title: "Engine Oil B",
            workItems: [F.item(F.oil)]
        )

        var state = MaintenanceState()
        state.selectedVehicleID = F.vehicleA
        state.records = [engineRecord, brakeRecord, otherVehicleRecord]

        // 車両フィルタのみ（A の 2 件）
        let vehicleAAll = MacOSMaintenanceSelectionState.filteredRecords(in: state, query: "")
        XCTAssertEqual(vehicleAAll, [engineRecord, brakeRecord])

        // 領域フィルタ＋検索クエリ
        state.areaFilter = "brakes"
        let filteredBrakes = MacOSMaintenanceSelectionState.filteredRecords(in: state, query: "pad")
        XCTAssertEqual(filteredBrakes, [brakeRecord])

        // 選択 ID が候補内に残っていれば維持
        XCTAssertEqual(
            MacOSMaintenanceSelectionState.resolvedSelectedRecord(in: vehicleAAll, selectedID: brakeRecord.id),
            brakeRecord
        )
        XCTAssertEqual(
            MacOSMaintenanceSelectionState.synchronizedSelectionID(in: vehicleAAll, selectedID: brakeRecord.id),
            brakeRecord.id
        )

        // 絞り込みで元の選択 ID が外れたら先頭へフォールバック
        XCTAssertEqual(
            MacOSMaintenanceSelectionState.resolvedSelectedRecord(in: filteredBrakes, selectedID: engineRecord.id),
            brakeRecord
        )
        XCTAssertEqual(
            MacOSMaintenanceSelectionState.synchronizedSelectionID(in: filteredBrakes, selectedID: engineRecord.id),
            brakeRecord.id
        )

        // 選択 ID が nil の場合は先頭
        XCTAssertEqual(
            MacOSMaintenanceSelectionState.resolvedSelectedRecord(in: vehicleAAll, selectedID: nil),
            engineRecord
        )

        // 候補が空なら nil
        XCTAssertNil(MacOSMaintenanceSelectionState.resolvedSelectedRecord(in: [], selectedID: engineRecord.id))
        XCTAssertNil(MacOSMaintenanceSelectionState.synchronizedSelectionID(in: [], selectedID: engineRecord.id))
    }
}
#endif
