import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionRoadRegulationPrefectureAvailability` の正規化・合算・判定プロパティを検証します。
final class SessionRoadRegulationPrefectureAvailabilityTests: XCTestCase {
    /// 責務: 指定の数値からテスト用の都道府県コードを作ります。
    private static func prefecture(_ rawCode: Int) -> JapanesePrefectureCode {
        RoadRegulationTestValues.prefecture(rawCode)
    }

    /// 責務: `.empty` は未取得・要更新がともに空で、案内対象が無いと判定されることを確かめます。
    func testEmptyHasNoActionablePrefecturesAndZeroCounts() {
        let availability = SessionRoadRegulationPrefectureAvailability.empty

        XCTAssertTrue(availability.missingPrefectureCodes.isEmpty)
        XCTAssertTrue(availability.outdatedPrefectureCodes.isEmpty)
        XCTAssertTrue(availability.targetPrefectureCodes.isEmpty)
        XCTAssertFalse(availability.hasActionablePrefectures)
        XCTAssertEqual(availability.missingCount, 0)
        XCTAssertEqual(availability.outdatedCount, 0)
        XCTAssertEqual(availability.targetCount, 0)
    }

    /// 責務: 生成時に未取得県・要更新県の重複が除かれ、県コード昇順に正規化されることを確かめます。
    func testInitDeduplicatesAndSortsPrefectureCodes() {
        let tokyo = Self.prefecture(13)
        let kanagawa = Self.prefecture(14)
        let chiba = Self.prefecture(12)
        let saitama = Self.prefecture(11)

        let availability = SessionRoadRegulationPrefectureAvailability(
            missingPrefectureCodes: [kanagawa, tokyo, kanagawa],
            outdatedPrefectureCodes: [chiba, saitama, chiba]
        )

        XCTAssertEqual(availability.missingPrefectureCodes, [tokyo, kanagawa])
        XCTAssertEqual(availability.outdatedPrefectureCodes, [saitama, chiba])
        XCTAssertEqual(availability.targetPrefectureCodes, [saitama, chiba, tokyo, kanagawa])
        XCTAssertEqual(availability.missingCount, 2)
        XCTAssertEqual(availability.outdatedCount, 2)
        XCTAssertEqual(availability.targetCount, 4)
        XCTAssertTrue(availability.hasActionablePrefectures)
    }

    /// 責務: 未取得と要更新に同じ県コードが渡っても `targetPrefectureCodes` と `targetCount` で重複排除されることを確かめます。
    func testTargetPrefectureCodesDeduplicatesAcrossMissingAndOutdated() {
        let tokyo = Self.prefecture(13)
        let kanagawa = Self.prefecture(14)
        let shizuoka = Self.prefecture(22)

        let availability = SessionRoadRegulationPrefectureAvailability(
            missingPrefectureCodes: [shizuoka, tokyo],
            outdatedPrefectureCodes: [kanagawa, tokyo]
        )

        XCTAssertEqual(availability.targetPrefectureCodes, [tokyo, kanagawa, shizuoka])
        XCTAssertEqual(availability.targetCount, 3)
        XCTAssertEqual(availability.missingCount, 2)
        XCTAssertEqual(availability.outdatedCount, 2)
    }

    /// 責務: 未取得のみ・要更新のみのいずれでも `hasActionablePrefectures` が `true` になることを確かめます。
    func testHasActionablePrefecturesWhenOnlyMissingOrOnlyOutdated() {
        let tokyo = Self.prefecture(13)
        let onlyMissing = SessionRoadRegulationPrefectureAvailability(missingPrefectureCodes: [tokyo])
        let onlyOutdated = SessionRoadRegulationPrefectureAvailability(outdatedPrefectureCodes: [tokyo])

        XCTAssertTrue(onlyMissing.hasActionablePrefectures)
        XCTAssertEqual(onlyMissing.missingCount, 1)
        XCTAssertEqual(onlyMissing.outdatedCount, 0)
        XCTAssertEqual(onlyMissing.targetCount, 1)

        XCTAssertTrue(onlyOutdated.hasActionablePrefectures)
        XCTAssertEqual(onlyOutdated.missingCount, 0)
        XCTAssertEqual(onlyOutdated.outdatedCount, 1)
        XCTAssertEqual(onlyOutdated.targetCount, 1)
    }
}
