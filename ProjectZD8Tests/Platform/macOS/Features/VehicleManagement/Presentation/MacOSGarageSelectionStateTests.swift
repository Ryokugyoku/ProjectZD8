#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSGarageSelectionState` の検索絞込・選択維持・フォールバックを検証します。
@MainActor
final class MacOSGarageSelectionStateTests: XCTestCase {
    /// 検索結果に基づく選択維持、除外／削除時の先頭フォールバック、空一覧時 `nil` を検証します。
    ///
    /// 責務: 2 ペイン一覧詳細の選択 ID 同期と詳細車両解決の全分岐を確認します。
    func testFilteredVehiclesSelectionResolutionAndSynchronization() {
        let first = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")
        let second = VehicleProfile(vin: "JN1GANR34", name: "GT-R")
        let all = [first, second]

        let filtered = MacOSGarageSelectionState.filteredVehicles(in: all, query: "gt-r")
        XCTAssertEqual(filtered, [second])

        // 絞り込み結果に現在の選択 ID が残っていれば維持
        XCTAssertEqual(MacOSGarageSelectionState.resolvedSelectedVehicle(in: all, selectedID: second.id), second)
        XCTAssertEqual(MacOSGarageSelectionState.synchronizedSelectionID(in: all, selectedID: second.id), second.id)

        // 絞り込み・削除で選択 ID が消えたら先頭へフォールバック
        XCTAssertEqual(MacOSGarageSelectionState.resolvedSelectedVehicle(in: filtered, selectedID: first.id), second)
        XCTAssertEqual(MacOSGarageSelectionState.synchronizedSelectionID(in: filtered, selectedID: first.id), second.id)

        // 選択 ID が nil のときは先頭
        XCTAssertEqual(MacOSGarageSelectionState.resolvedSelectedVehicle(in: all, selectedID: nil), first)

        // 一覧が空なら nil
        XCTAssertNil(MacOSGarageSelectionState.resolvedSelectedVehicle(in: [], selectedID: first.id))
        XCTAssertNil(MacOSGarageSelectionState.synchronizedSelectionID(in: [], selectedID: first.id))
    }
}
#endif
