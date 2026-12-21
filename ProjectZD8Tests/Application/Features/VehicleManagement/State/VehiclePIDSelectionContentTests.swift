import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehiclePIDSelectionContent` の絞り込み、検索、16 進表記整形を検証します。
@MainActor
final class VehiclePIDSelectionContentTests: XCTestCase {
    /// `FilterOption` の識別子・タイトルキー・一致判定と `enabledCount` を検証します。
    ///
    /// 責務: `all` / `enabled` / `disabled` の全分岐と有効件数カウントを確認します。
    func testFilterOptionAndEnabledCount() {
        let items = [
            VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x01, pid: 0x0C), nameKey: "pid.rpm", isEnabled: true, vehicleModelCode: nil),
            VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x01, pid: 0x0D), nameKey: "pid.speed", isEnabled: false, vehicleModelCode: nil),
            VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x21, pid: 0x02), nameKey: nil, isEnabled: true, vehicleModelCode: "ZD8")
        ]

        XCTAssertEqual(VehiclePIDSelectionContent.FilterOption.all.id, "all")
        XCTAssertEqual(VehiclePIDSelectionContent.FilterOption.enabled.titleKey, "garage.pid_settings.filter.enabled")
        XCTAssertEqual(VehiclePIDSelectionContent.FilterOption.disabled.titleKey, "garage.pid_settings.filter.disabled")
        XCTAssertEqual(VehiclePIDSelectionContent.FilterOption.all.titleKey, "garage.pid_settings.filter.all")
        XCTAssertEqual(VehiclePIDSelectionContent.enabledCount(in: items), 2)

        let enabledOnly = VehiclePIDSelectionContent.filteredItems(from: items, filter: .enabled, query: "") { $0 }
        XCTAssertEqual(enabledOnly.map(\.id.pid), [0x0C, 0x02])

        let disabledOnly = VehiclePIDSelectionContent.filteredItems(from: items, filter: .disabled, query: "") { $0 }
        XCTAssertEqual(disabledOnly.map(\.id.pid), [0x0D])
    }

    /// 名称・`MODE XX · PID YY`・16 進 PID 番号の各検索条件と `servicePIDText` を検証します。
    ///
    /// 責務: 大文字小文字無視の検索一致および `nameKey == nil` 項目の検索安全性を確認します。
    func testSearchQueryMatchingAndServicePIDText() {
        let rpm = VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x01, pid: 0x0C), nameKey: "pid.rpm", isEnabled: true, vehicleModelCode: nil)
        let custom = VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x21, pid: 0x0A), nameKey: nil, isEnabled: true, vehicleModelCode: "ZD8")
        let names = ["pid.rpm": "Engine RPM"]

        XCTAssertEqual(VehiclePIDSelectionContent.servicePIDText(rpm.id), "MODE 01 · PID 0C")
        XCTAssertEqual(VehiclePIDSelectionContent.servicePIDText(custom.id), "MODE 21 · PID 0A")

        let byName = VehiclePIDSelectionContent.filteredItems(from: [rpm, custom], filter: .all, query: " engine ", localizedName: { names[$0] ?? $0 })
        XCTAssertEqual(byName, [rpm])

        let byMode = VehiclePIDSelectionContent.filteredItems(from: [rpm, custom], filter: .all, query: "mode 21", localizedName: { names[$0] ?? $0 })
        XCTAssertEqual(byMode, [custom])

        let byHex = VehiclePIDSelectionContent.filteredItems(from: [rpm, custom], filter: .all, query: "0a", localizedName: { names[$0] ?? $0 })
        XCTAssertEqual(byHex, [custom])
    }
}
