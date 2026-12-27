#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSGarageVehicleCardPresentation` の操作メニュー構成・識別子生成・最小タップ寸法を検証します。
final class IOSGarageVehicleCardPresentationTests: XCTestCase {
    /// `menuSections(for:)` が通常操作 3 件と破壊的操作 1 件の 2 セクションを期待順で返すことを検証します。
    ///
    /// 責務: メニュー構成、キー、SF Symbol、破壊的フラグ、および既存 UI テスト互換識別子が仕様通りであることを確認します。
    func testMenuSectionsStructureOrderAndProperties() throws {
        let uuid = try XCTUnwrap(UUID(uuidString: "12345678-90ab-cdef-1234-567890abcdef"))
        let vehicleID = VehicleID(rawValue: uuid)
        let expectedUUID = "12345678-90AB-CDEF-1234-567890ABCDEF"

        let sections = IOSGarageVehicleCardPresentation.menuSections(for: vehicleID)

        XCTAssertEqual(sections.map(\.id), ["primary", "destructive"])

        let primarySection = try XCTUnwrap(sections.first)
        XCTAssertEqual(primarySection.items, [
            IOSGarageVehicleCardPresentation.MenuItem(
                id: .openAnalysisHub,
                titleKey: "analysis.hub.entry.button",
                systemImage: "chart.xyaxis.line",
                isDestructive: false,
                accessibilityIdentifier: "ios-garage-analysis-hub-\(expectedUUID)"
            ),
            IOSGarageVehicleCardPresentation.MenuItem(
                id: .pidSettings,
                titleKey: "garage.pid_settings.open",
                systemImage: "waveform.path.ecg",
                isDestructive: false,
                accessibilityIdentifier: "ios-garage-pid-settings-\(expectedUUID)"
            ),
            IOSGarageVehicleCardPresentation.MenuItem(
                id: .edit,
                titleKey: "garage.edit",
                systemImage: "slider.horizontal.3",
                isDestructive: false,
                accessibilityIdentifier: "ios-garage-edit-\(expectedUUID)"
            ),
        ])

        let destructiveSection = try XCTUnwrap(sections.last)
        XCTAssertEqual(destructiveSection.items, [
            IOSGarageVehicleCardPresentation.MenuItem(
                id: .delete,
                titleKey: "garage.delete.action",
                systemImage: "trash",
                isDestructive: true,
                accessibilityIdentifier: "ios-garage-delete-\(expectedUUID)"
            ),
        ])
    }

    /// `menuSections(for:)` が `ActionKind.allCases` を過不足・重複なく網羅することを検証します。
    ///
    /// 責務: 新規 `ActionKind` 追加時のメニュー組み込み漏れや識別子・キー重複を防ぎます。
    func testMenuSectionsCoverAllActionKindsWithoutDuplicates() {
        let items = IOSGarageVehicleCardPresentation.menuSections(for: VehicleID()).flatMap(\.items)

        XCTAssertEqual(items.count, IOSGarageVehicleCardPresentation.ActionKind.allCases.count)
        XCTAssertEqual(Set(items.map(\.id)), Set(IOSGarageVehicleCardPresentation.ActionKind.allCases))
        XCTAssertEqual(Set(items.map(\.titleKey)).count, items.count)
        XCTAssertEqual(Set(items.map(\.accessibilityIdentifier)).count, items.count)
        XCTAssertEqual(
            items.filter(\.isDestructive).map(\.id),
            [.delete]
        )
    }

    /// カード・型式バッジ・メニューの各アクセシビリティ識別子が車両 ID 境界値で一意かつ規定形式であることを検証します。
    ///
    /// 責務: ゼロ UUID や異なる車両 ID 間で識別子衝突が起きず、規定接頭辞と大文字 UUID 形式が保たれることを確認します。
    func testAccessibilityIdentifiersFormatAndUniqueness() throws {
        let zeroUUID = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000000"))
        let zeroVehicleID = VehicleID(rawValue: zeroUUID)
        let otherVehicleID = VehicleID()

        let menuID = IOSGarageVehicleCardPresentation.menuAccessibilityIdentifier(for: zeroVehicleID)
        let cardID = IOSGarageVehicleCardPresentation.cardAccessibilityIdentifier(for: zeroVehicleID)
        let modelCodeID = IOSGarageVehicleCardPresentation.modelCodeAccessibilityIdentifier(for: zeroVehicleID)

        XCTAssertEqual(menuID, "ios-garage-actions-menu-00000000-0000-0000-0000-000000000000")
        XCTAssertEqual(cardID, "ios-garage-vehicle-00000000-0000-0000-0000-000000000000")
        XCTAssertEqual(modelCodeID, "ios-garage-model-code-00000000-0000-0000-0000-000000000000")

        let itemIDs = IOSGarageVehicleCardPresentation.menuSections(for: zeroVehicleID)
            .flatMap(\.items)
            .map(\.accessibilityIdentifier)
        let allIDsForVehicle = [menuID, cardID, modelCodeID] + itemIDs
        XCTAssertEqual(Set(allIDsForVehicle).count, 7)

        XCTAssertNotEqual(
            menuID,
            IOSGarageVehicleCardPresentation.menuAccessibilityIdentifier(for: otherVehicleID)
        )
        XCTAssertNotEqual(
            cardID,
            IOSGarageVehicleCardPresentation.cardAccessibilityIdentifier(for: otherVehicleID)
        )
        XCTAssertNotEqual(
            modelCodeID,
            IOSGarageVehicleCardPresentation.modelCodeAccessibilityIdentifier(for: otherVehicleID)
        )
    }

    /// メニューラベルキーと最小タップ領域寸法が Apple HIG 基準を満たすことを検証します。
    ///
    /// 責務: アクセシビリティラベルキーの一致と 44pt 以上のタップ領域定数維持を確認します。
    func testMenuAccessibilityLabelKeyAndTapTargetMetric() {
        XCTAssertEqual(
            IOSGarageVehicleCardPresentation.menuAccessibilityLabelKey,
            "garage.vehicle_actions.menu.label"
        )
        XCTAssertEqual(IOSGarageMetrics.actionMenuMinTapSize, 44)
        XCTAssertGreaterThanOrEqual(IOSGarageMetrics.actionMenuMinTapSize, 44)
    }

    /// `MenuSection` の同値性比較が同一車両 ID で一致し、異なる車両 ID で不一致になることを検証します。
    ///
    /// 責務: SwiftUI 差分描画やキャッシュ比較の前提となる `Equatable` 契約を確認します。
    func testMenuSectionsEquatableAcrossVehicleIDs() {
        let firstID = VehicleID()
        let secondID = VehicleID()

        XCTAssertEqual(
            IOSGarageVehicleCardPresentation.menuSections(for: firstID),
            IOSGarageVehicleCardPresentation.menuSections(for: firstID)
        )
        XCTAssertNotEqual(
            IOSGarageVehicleCardPresentation.menuSections(for: firstID),
            IOSGarageVehicleCardPresentation.menuSections(for: secondID)
        )
    }
}
#endif
