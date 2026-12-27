import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceDamageMarkerGroup` の部位別集約とロケール対応文字列生成を検証します。
final class MaintenanceDamageMarkerGroupTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    /// テスト用マーカーを生成する補助メソッドです。
    ///
    /// 責務: 記録 ID・場所・種類・発見日時を指定したマーカーを組み立てます。
    private func makeMarker(
        location: MaintenanceDamageLocation,
        kind: MaintenanceDamageKind? = .scratch,
        discoveredAt: Date = F.date(2026, 3, 15)
    ) -> MaintenanceDamageMarker {
        MaintenanceDamageMarker(
            recordID: MaintenanceRecordID(),
            location: location,
            kind: kind,
            discoveredAt: discoveredAt
        )
    }

    /// 空のマーカー配列を集約すると空配列が返ることを検証します。
    ///
    /// 責務: 境界値（0 件入力）で空グループ配列になることを確認します。
    func testGroupedReturnsEmptyArrayWhenInputIsEmpty() {
        let groups = MaintenanceDamageMarkerGroup.grouped(from: [])
        XCTAssertTrue(groups.isEmpty)
    }

    /// 部位が重複しないマーカー配列は各 1 件のグループになり、`isMultiple` が偽であることを検証します。
    ///
    /// 責務: 単一マーカーグループの構造・識別子・入力順保持を確認します。
    func testGroupedWithDistinctLocationsPreservesOrderAndMarksSingle() {
        let first = makeMarker(location: .hood)
        let second = makeMarker(location: .roof)

        let groups = MaintenanceDamageMarkerGroup.grouped(from: [first, second])

        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.map(\.id), [.hood, .roof])
        XCTAssertEqual(groups.map(\.location), [.hood, .roof])
        XCTAssertEqual(groups[0].markers, [first])
        XCTAssertEqual(groups[1].markers, [second])
        XCTAssertFalse(groups[0].isMultiple)
        XCTAssertFalse(groups[1].isMultiple)
    }

    /// 同一部位に複数マーカーがある場合、初出部位順と部位内の入力順を保持して集約されることを検証します。
    ///
    /// 責務: 重複集約時に新着順（入力順）が崩れず、`isMultiple` が正しく切り替わることを確認します。
    func testGroupedAggregatesSameLocationWhilePreservingFirstSeenAndInputOrder() {
        let hoodNewest = makeMarker(location: .hood, kind: .dent, discoveredAt: F.date(2026, 4, 10))
        let roofOnly = makeMarker(location: .roof, kind: .crack, discoveredAt: F.date(2026, 4, 5))
        let hoodMiddle = makeMarker(location: .hood, kind: .scratch, discoveredAt: F.date(2026, 4, 2))
        let trunkOnly = makeMarker(location: .trunk, kind: .paintPeel, discoveredAt: F.date(2026, 4, 1))
        let hoodOldest = makeMarker(location: .hood, kind: nil, discoveredAt: F.date(2026, 3, 20))

        let groups = MaintenanceDamageMarkerGroup.grouped(
            from: [hoodNewest, roofOnly, hoodMiddle, trunkOnly, hoodOldest]
        )

        XCTAssertEqual(groups.map(\.location), [.hood, .roof, .trunk])
        XCTAssertEqual(groups[0].markers, [hoodNewest, hoodMiddle, hoodOldest])
        XCTAssertTrue(groups[0].isMultiple)
        XCTAssertEqual(groups[1].markers, [roofOnly])
        XCTAssertFalse(groups[1].isMultiple)
        XCTAssertEqual(groups[2].markers, [trunkOnly])
        XCTAssertFalse(groups[2].isMultiple)
    }

    /// `menuItemTitle(for:locale:)` が傷の種類あり・なしの両方で 3 言語ロケールに従って整形されることを検証します。
    ///
    /// 責務: `ja_JP`・`en_US`・`es_ES` で種類名・日付書式・フォールバック文言が正しく切り替わることを確認します。
    func testMenuItemTitleFormatsLocalizedKindAndDateAcrossThreeLocales() {
        let discoveredAt = F.date(2026, 3, 15)
        let scratchMarker = makeMarker(location: .hood, kind: .scratch, discoveredAt: discoveredAt)
        let unknownMarker = makeMarker(location: .hood, kind: nil, discoveredAt: discoveredAt)

        let jaLocale = Locale(identifier: "ja_JP")
        let enLocale = Locale(identifier: "en_US")
        let esLocale = Locale(identifier: "es_ES")

        let jaScratch = MaintenanceDamageMarkerGroup.menuItemTitle(for: scratchMarker, locale: jaLocale)
        let enScratch = MaintenanceDamageMarkerGroup.menuItemTitle(for: scratchMarker, locale: enLocale)
        let esScratch = MaintenanceDamageMarkerGroup.menuItemTitle(for: scratchMarker, locale: esLocale)

        XCTAssertTrue(jaScratch.contains("擦り傷"), jaScratch)
        XCTAssertTrue(enScratch.contains("Scratch"), enScratch)
        XCTAssertTrue(esScratch.contains("Arañazo"), esScratch)
        XCTAssertEqual(Set([jaScratch, enScratch, esScratch]).count, 3)

        let jaUnknown = MaintenanceDamageMarkerGroup.menuItemTitle(for: unknownMarker, locale: jaLocale)
        let enUnknown = MaintenanceDamageMarkerGroup.menuItemTitle(for: unknownMarker, locale: enLocale)
        let esUnknown = MaintenanceDamageMarkerGroup.menuItemTitle(for: unknownMarker, locale: esLocale)

        XCTAssertTrue(jaUnknown.contains("損傷"), jaUnknown)
        XCTAssertTrue(enUnknown.contains("Damage"), enUnknown)
        XCTAssertTrue(esUnknown.contains("Daño"), esUnknown)
        XCTAssertFalse(jaUnknown.contains("maintenance.damage.marker"), jaUnknown)
        XCTAssertEqual(Set([jaUnknown, enUnknown, esUnknown]).count, 3)

        for title in [jaScratch, enScratch, esScratch, jaUnknown, enUnknown, esUnknown] {
            XCTAssertTrue(title.contains("2026"), title)
            XCTAssertFalse(title.contains("%1$@"), title)
            XCTAssertFalse(title.contains("%2$@"), title)
        }
    }

    /// `accessibilityLabel(for:locale:)` が単一時は場所名のみ、複数時は件数付きで 3 言語整形されることを検証します。
    ///
    /// 責務: 単一境界と複数件でのラベル形式が `ja`・`en`・`es` で正しく切り替わることを確認します。
    func testAccessibilityLabelFormatsSingleAndMultipleGroupsAcrossThreeLocales() {
        let singleGroup = MaintenanceDamageMarkerGroup(
            location: .hood,
            markers: [makeMarker(location: .hood)]
        )
        let multipleGroup = MaintenanceDamageMarkerGroup(
            location: .hood,
            markers: [makeMarker(location: .hood), makeMarker(location: .hood)]
        )

        let jaLocale = Locale(identifier: "ja_JP")
        let enLocale = Locale(identifier: "en_US")
        let esLocale = Locale(identifier: "es_ES")

        XCTAssertEqual(MaintenanceDamageMarkerGroup.accessibilityLabel(for: singleGroup, locale: jaLocale), "ボンネット")
        XCTAssertEqual(MaintenanceDamageMarkerGroup.accessibilityLabel(for: singleGroup, locale: enLocale), "Hood")
        XCTAssertEqual(MaintenanceDamageMarkerGroup.accessibilityLabel(for: singleGroup, locale: esLocale), "Capó")

        XCTAssertEqual(
            MaintenanceDamageMarkerGroup.accessibilityLabel(for: multipleGroup, locale: jaLocale),
            "ボンネット、未修理2件"
        )
        XCTAssertEqual(
            MaintenanceDamageMarkerGroup.accessibilityLabel(for: multipleGroup, locale: enLocale),
            "Hood, 2 unrepaired"
        )
        XCTAssertEqual(
            MaintenanceDamageMarkerGroup.accessibilityLabel(for: multipleGroup, locale: esLocale),
            "Capó, 2 sin reparar"
        )
    }
}
