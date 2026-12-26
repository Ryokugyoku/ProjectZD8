import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehiclePIDSettingsPresentation` のコード整形・候補ラベル判定・再探索許可・インラインバナー解決を検証します。
@MainActor
final class VehiclePIDSettingsPresentationTests: XCTestCase {
    /// Service/PID/ヘッダー要求の短縮 16 進コード整形を検証します。
    ///
    /// 責務: 標準 1 バイト PID、拡張 Service 0x22 DID、1 バイト超 PID、ヘッダー付き要求の各フォーマットを確認します。
    func testShortRequestCodeFormatsStandardExtendedAndHeaderedRequests() {
        let standard = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let extendedService22 = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        let extendedPidNoHeader = OBDPIDRequest(service: 0x21, pid: 0x01A0)

        XCTAssertEqual(VehiclePIDSettingsPresentation.shortRequestCode(standard), "01:0C")
        XCTAssertEqual(VehiclePIDSettingsPresentation.shortRequestCode(extendedService22), "7B0·22:1029")
        XCTAssertEqual(VehiclePIDSettingsPresentation.shortRequestCode(extendedPidNoHeader), "21:01A0")
    }

    /// 重複グループ候補の標準／車種専用ラベル種別判定を検証します。
    ///
    /// 責務: 標準 PID・有効な型式付き車種専用 PID・空白のみ型式のフォールバックを確認します。
    func testCandidateLabelResolvesStandardAndVehicleSpecificCandidates() {
        let standardCandidate = VehiclePIDCanonicalMetricGroup.Candidate(
            item: VehiclePIDSelectionItem(
                id: OBDPIDRequest(service: 0x01, pid: 0x0D),
                nameKey: "pid.speed",
                isEnabled: true,
                vehicleModelCode: nil,
                canonicalMetricKey: "vehicle_speed"
            ),
            isRecommended: true
        )
        let vehicleSpecificCandidate = VehiclePIDCanonicalMetricGroup.Candidate(
            item: VehiclePIDSelectionItem(
                id: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
                nameKey: "pid.zd8_speed",
                isEnabled: false,
                vehicleModelCode: " zd8 ",
                canonicalMetricKey: "vehicle_speed"
            ),
            isRecommended: false
        )
        let blankModelCodeCandidate = VehiclePIDCanonicalMetricGroup.Candidate(
            item: VehiclePIDSelectionItem(
                id: OBDPIDRequest(service: 0x22, pid: 0x1030, header: 0x7E0),
                nameKey: "pid.other",
                isEnabled: false,
                vehicleModelCode: "   ",
                canonicalMetricKey: "vehicle_speed"
            ),
            isRecommended: false
        )

        XCTAssertEqual(
            VehiclePIDSettingsPresentation.candidateLabel(for: standardCandidate),
            .standard(code: "01:0D")
        )
        XCTAssertEqual(
            VehiclePIDSettingsPresentation.candidateLabel(for: vehicleSpecificCandidate),
            .vehicleSpecific(modelCode: "ZD8", code: "7B0·22:1029")
        )
        XCTAssertEqual(
            VehiclePIDSettingsPresentation.candidateLabel(for: blankModelCodeCandidate),
            .standard(code: "7E0·22:1030")
        )
    }

    /// 手動 PID 再探索ボタンの有効・無効条件を全境界値で検証します。
    ///
    /// 責務: 車両 ID 不在・接続/記録中・再探索進行中のいずれかで無効化されることを確認します。
    func testCanTriggerReprobeEnforcesVehiclePresenceIdleAndNonRecording() {
        let vehicleID = VehicleID()
        XCTAssertTrue(
            VehiclePIDSettingsPresentation.canTriggerReprobe(
                vehicleID: vehicleID,
                isConnectionActive: false,
                isReprobingPIDs: false
            )
        )
        XCTAssertFalse(
            VehiclePIDSettingsPresentation.canTriggerReprobe(
                vehicleID: nil,
                isConnectionActive: false,
                isReprobingPIDs: false
            )
        )
        XCTAssertFalse(
            VehiclePIDSettingsPresentation.canTriggerReprobe(
                vehicleID: vehicleID,
                isConnectionActive: true,
                isReprobingPIDs: false
            )
        )
        XCTAssertFalse(
            VehiclePIDSettingsPresentation.canTriggerReprobe(
                vehicleID: vehicleID,
                isConnectionActive: false,
                isReprobingPIDs: true
            )
        )
    }

    /// シート内インラインバナーのエラー優先・空白トリム・非表示フォールバックを検証します。
    ///
    /// 責務: エラー優先解決、空文字や空白のみの無視、完了通知のフォールバックを確認します。
    func testInlineStatusBannerPrioritizesErrorAndIgnoresBlankKeys() {
        XCTAssertEqual(
            VehiclePIDSettingsPresentation.inlineStatusBanner(
                errorKey: "garage.pid_settings.reprobe.not_connected",
                noticeKey: "garage.pid_settings.reprobe.completed"
            ),
            .error("garage.pid_settings.reprobe.not_connected")
        )
        XCTAssertEqual(
            VehiclePIDSettingsPresentation.inlineStatusBanner(
                errorKey: "   ",
                noticeKey: " garage.pid_settings.reprobe.completed "
            ),
            .notice("garage.pid_settings.reprobe.completed")
        )
        XCTAssertNil(
            VehiclePIDSettingsPresentation.inlineStatusBanner(
                errorKey: nil,
                noticeKey: ""
            )
        )
        XCTAssertNil(
            VehiclePIDSettingsPresentation.inlineStatusBanner(
                errorKey: nil,
                noticeKey: nil
            )
        )
    }

    /// `localizedNameResolver(for:)` が未知キーに対しても安全に文字列を返すことを検証します。
    ///
    /// 責務: ロケール切替環境でもクラッシュや空文字化せずキー解決が動作することを確認します。
    func testLocalizedNameResolverHandlesExplicitAndCurrentLocales() {
        let jaResolver = VehiclePIDSettingsPresentation.localizedNameResolver(for: Locale(identifier: "ja"))
        let enResolver = VehiclePIDSettingsPresentation.localizedNameResolver(for: Locale(identifier: "en"))

        XCTAssertFalse(jaResolver("garage.pid_settings.title").isEmpty)
        XCTAssertFalse(enResolver("garage.pid_settings.title").isEmpty)
        XCTAssertEqual(enResolver("nonexistent.pid.key"), "nonexistent.pid.key")
    }

    /// `VehiclePIDSettingsCategory` の順序・識別子・タイトルキーと `categorySymbol(for:)` の全 6 ケースを検証します。
    ///
    /// 責務: 5 系統＋`.other` の固定表示順、`id`/`titleKey`、全 SF Symbol マッピングの完全一致を確認します。
    func testCategoryMetadataAndSymbolsCoverAllSixCategoriesInOrder() {
        let expectedCategories: [VehiclePIDSettingsCategory] = [
            .classified(.engine),
            .classified(.thermalManagement),
            .classified(.drivetrain),
            .classified(.drivingBehavior),
            .classified(.electrical),
            .other
        ]
        XCTAssertEqual(VehiclePIDSettingsCategory.allCases, expectedCategories)
        XCTAssertEqual(
            VehiclePIDSettingsCategory.allCases.map(\.id),
            ["engine", "thermalManagement", "drivetrain", "drivingBehavior", "electrical", "other"]
        )
        XCTAssertEqual(
            VehiclePIDSettingsCategory.allCases.map(\.titleKey),
            [
                "telemetry.category.engine",
                "telemetry.category.thermalManagement",
                "telemetry.category.drivetrain",
                "telemetry.category.drivingBehavior",
                "telemetry.category.electrical",
                "telemetry.category.other"
            ]
        )
        XCTAssertEqual(
            VehiclePIDSettingsCategory.allCases.map(VehiclePIDSettingsPresentation.categorySymbol(for:)),
            [
                "engine.combustion",
                "thermometer.medium",
                "gearshape.2",
                "road.lanes",
                "bolt.car",
                "ellipsis.circle"
            ]
        )
    }

    /// `VehiclePIDSettingsCategory` の全 6 件のタイトルキーが 3 言語（ja/en/es）で実在・非空・未訳なし・重複なしであることを検証します。
    ///
    /// 責務: `telemetry.category.other` を含む全カテゴリのローカライズ欠落・未訳コピーを防ぐカタログ契約を担保します。
    func testCategoryTitleKeysExistInAllLanguagesAndAreDistinct() throws {
        let checker = try LocalizableCatalogChecker()
        let keys = VehiclePIDSettingsCategory.allCases.map(\.titleKey)
        checker.assertDistinct(keys, expectedCount: 6)
        checker.assertAll(keys)
    }
}
