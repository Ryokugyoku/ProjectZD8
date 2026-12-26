#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSVehiclePIDSettingsState` の 6 カテゴリ（5 系統＋`.other`）サイドバー集計・選択カテゴリ補正・空状態判定を検証します。
@MainActor
final class MacOSVehiclePIDSettingsStateTests: XCTestCase {
    /// 6 カテゴリサイドバー項目が定義順に生成され、重複グループ・単独項目・`.other` の件数と有効数を集計することを検証します。
    ///
    /// 責務: 全 6 カテゴリの順序維持、`.other` の `titleKey`・件数集計、未存在系統の 0 件扱いを確認します。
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
        let otherEnabled = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7E0),
            nameKey: "pid.other.enabled",
            isEnabled: true,
            vehicleModelCode: "ZD8"
        )
        let otherPaused = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x109A, header: 0x7E0),
            nameKey: "pid.other.paused",
            isEnabled: false,
            vehicleModelCode: "ZD8"
        )

        let sections = VehiclePIDSelectionContent.categorizedSections(
            from: [engineRPM, coolantStd, coolantCustom, voltagePaused, otherEnabled, otherPaused],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )

        let sidebarItems = MacOSVehiclePIDSettingsState.sidebarItems(from: sections)
        XCTAssertEqual(sidebarItems.map(\.id), VehiclePIDSettingsCategory.allCases)
        XCTAssertEqual(sidebarItems[0].entryCount, 1)
        XCTAssertEqual(sidebarItems[0].enabledEntryCount, 1)
        XCTAssertEqual(sidebarItems[0].titleKey, "telemetry.category.engine")
        XCTAssertEqual(sidebarItems[1].entryCount, 1)
        XCTAssertEqual(sidebarItems[1].enabledEntryCount, 1)
        XCTAssertEqual(sidebarItems[2].entryCount, 0)
        XCTAssertEqual(sidebarItems[3].entryCount, 0)
        XCTAssertEqual(sidebarItems[4].entryCount, 1)
        XCTAssertEqual(sidebarItems[4].enabledEntryCount, 0)
        XCTAssertEqual(sidebarItems[5].id, .other)
        XCTAssertEqual(sidebarItems[5].titleKey, "telemetry.category.other")
        XCTAssertEqual(sidebarItems[5].entryCount, 2)
        XCTAssertEqual(sidebarItems[5].enabledEntryCount, 1)
    }

    /// 選択中カテゴリが空のとき最初の非空カテゴリ（`.other` 含む）へ補正し、全 6 系統空時は現在選択を維持することを検証します。
    ///
    /// 責務: 検索・フィルタ適用時の自動フォーカス移動（`.other` のみ非空含む）と全空境界の安全性を確認します。
    func testResolvedSelectedCategoryFallsBackToFirstNonEmptyAndPreservesWhenAllEmpty() {
        let thermalItem = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x05),
            nameKey: "pid.coolant",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .thermalManagement
        )
        let otherItem = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7E0),
            nameKey: "pid.other",
            isEnabled: true,
            vehicleModelCode: "ZD8"
        )
        let populatedSections = VehiclePIDSelectionContent.categorizedSections(
            from: [thermalItem],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )
        let otherOnlySections = VehiclePIDSelectionContent.categorizedSections(
            from: [otherItem],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )
        let emptySections = VehiclePIDSelectionContent.categorizedSections(
            from: [],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )

        XCTAssertEqual(
            MacOSVehiclePIDSettingsState.resolvedSelectedCategory(current: .classified(.engine), in: populatedSections),
            .classified(.thermalManagement)
        )
        XCTAssertEqual(
            MacOSVehiclePIDSettingsState.resolvedSelectedCategory(current: .classified(.thermalManagement), in: populatedSections),
            .classified(.thermalManagement)
        )
        XCTAssertEqual(
            MacOSVehiclePIDSettingsState.resolvedSelectedCategory(current: .classified(.engine), in: otherOnlySections),
            .other
        )
        XCTAssertEqual(
            MacOSVehiclePIDSettingsState.resolvedSelectedCategory(current: .classified(.drivetrain), in: emptySections),
            .classified(.drivetrain)
        )
        XCTAssertEqual(
            MacOSVehiclePIDSettingsState.resolvedSelectedCategory(current: .other, in: emptySections),
            .other
        )
    }

    /// 指定カテゴリのエントリ取り出し（`.other` 含む）と全空状態判定を検証します。
    ///
    /// 責務: 一致エントリ取得・`.other` からの未分類のみ抽出・欠落カテゴリ空配列返却・`hasNoMatchingEntries` の真偽両分岐を確認します。
    func testEntriesLookupAndHasNoMatchingEntries() {
        let electricalItem = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x42),
            nameKey: "pid.voltage",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .electrical
        )
        let otherItem = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7E0),
            nameKey: "pid.other",
            isEnabled: true,
            vehicleModelCode: "ZD8"
        )
        let sections = VehiclePIDSelectionContent.categorizedSections(
            from: [electricalItem, otherItem],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )
        let emptySections = VehiclePIDSelectionContent.categorizedSections(
            from: [],
            includeEmptyCategories: true,
            localizedName: { $0 }
        )

        XCTAssertEqual(MacOSVehiclePIDSettingsState.entries(for: .classified(.electrical), in: sections).count, 1)
        XCTAssertEqual(MacOSVehiclePIDSettingsState.entries(for: .other, in: sections), [.single(otherItem)])
        XCTAssertTrue(MacOSVehiclePIDSettingsState.entries(for: .classified(.engine), in: sections).isEmpty)
        XCTAssertFalse(MacOSVehiclePIDSettingsState.hasNoMatchingEntries(in: sections))
        XCTAssertTrue(MacOSVehiclePIDSettingsState.hasNoMatchingEntries(in: emptySections))
    }
}
#endif
