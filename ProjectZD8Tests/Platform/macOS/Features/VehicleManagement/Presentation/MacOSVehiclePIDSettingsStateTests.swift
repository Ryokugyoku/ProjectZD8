#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSVehiclePIDSettingsState` の 5 系統サイドバー集計・選択カテゴリ補正・空状態判定を検証します。
@MainActor
final class MacOSVehiclePIDSettingsStateTests: XCTestCase {
    /// 5 系統サイドバー項目が定義順に生成され、重複グループ・単独項目の件数と有効数を集計することを検証します。
    ///
    /// 責務: 全 5 系統の順序維持、有効状態集計、未存在系統の 0 件扱いを確認します。
    func testSidebarItemsAggregateCountsInFixedCategoryOrder() {
        let engineRPM = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x0C),
            nameKey: "pid.rpm",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .engine
        )
        let coolantStd = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x05),
            nameKey: "pid.coolant",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .thermalManagement,
            canonicalMetricKey: "coolant_temperature"
        )
        let coolantCustom = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1005, header: 0x7E0),
            nameKey: "pid.coolant_custom",
            isEnabled: false,
            vehicleModelCode: "ZD8",
            category: .thermalManagement,
            canonicalMetricKey: "coolant_temperature"
        )
        let voltagePaused = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x42),
            nameKey: "pid.voltage",
            isEnabled: false,
            vehicleModelCode: nil,
            category: .electrical
        )

        let sections = VehiclePIDSelectionContent.categorizedSections(
            from: [engineRPM, coolantStd, coolantCustom, voltagePaused],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )

        let sidebarItems = MacOSVehiclePIDSettingsState.sidebarItems(from: sections)
        XCTAssertEqual(sidebarItems.map(\.id), OBDPIDCategory.allCases)
        XCTAssertEqual(sidebarItems[0].entryCount, 1)
        XCTAssertEqual(sidebarItems[0].enabledEntryCount, 1)
        XCTAssertEqual(sidebarItems[0].titleKey, "telemetry.category.engine")
        XCTAssertEqual(sidebarItems[1].entryCount, 1)
        XCTAssertEqual(sidebarItems[1].enabledEntryCount, 1)
        XCTAssertEqual(sidebarItems[2].entryCount, 0)
        XCTAssertEqual(sidebarItems[3].entryCount, 0)
        XCTAssertEqual(sidebarItems[4].entryCount, 1)
        XCTAssertEqual(sidebarItems[4].enabledEntryCount, 0)
    }

    /// 選択中カテゴリが空のとき最初の非空カテゴリへ補正し、全空時は現在選択を維持することを検証します。
    ///
    /// 責務: 検索・フィルタ適用時の自動フォーカス移動と全空境界の安全性を確認します。
    func testResolvedSelectedCategoryFallsBackToFirstNonEmptyAndPreservesWhenAllEmpty() {
        let thermalItem = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x05),
            nameKey: "pid.coolant",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .thermalManagement
        )
        let populatedSections = VehiclePIDSelectionContent.categorizedSections(
            from: [thermalItem],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )
        let emptySections = VehiclePIDSelectionContent.categorizedSections(
            from: [],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )

        XCTAssertEqual(
            MacOSVehiclePIDSettingsState.resolvedSelectedCategory(current: .engine, in: populatedSections),
            .thermalManagement
        )
        XCTAssertEqual(
            MacOSVehiclePIDSettingsState.resolvedSelectedCategory(current: .thermalManagement, in: populatedSections),
            .thermalManagement
        )
        XCTAssertEqual(
            MacOSVehiclePIDSettingsState.resolvedSelectedCategory(current: .drivetrain, in: emptySections),
            .drivetrain
        )
    }

    /// 指定カテゴリのエントリ取り出しと全空状態判定を検証します。
    ///
    /// 責務: 一致エントリ取得・欠落カテゴリ空配列返却・`hasNoMatchingEntries` の真偽両分岐を確認します。
    func testEntriesLookupAndHasNoMatchingEntries() {
        let electricalItem = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x42),
            nameKey: "pid.voltage",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .electrical
        )
        let sections = VehiclePIDSelectionContent.categorizedSections(
            from: [electricalItem],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )
        let emptySections = VehiclePIDSelectionContent.categorizedSections(
            from: [],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )

        XCTAssertEqual(MacOSVehiclePIDSettingsState.entries(for: .electrical, in: sections).count, 1)
        XCTAssertTrue(MacOSVehiclePIDSettingsState.entries(for: .engine, in: sections).isEmpty)
        XCTAssertFalse(MacOSVehiclePIDSettingsState.hasNoMatchingEntries(in: sections))
        XCTAssertTrue(MacOSVehiclePIDSettingsState.hasNoMatchingEntries(in: emptySections))
    }
}
#endif
