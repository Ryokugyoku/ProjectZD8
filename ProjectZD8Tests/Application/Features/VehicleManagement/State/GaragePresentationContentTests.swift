import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GaragePresentationContent` の全表示ロジック・境界値・分岐を検証します。
@MainActor
final class GaragePresentationContentTests: XCTestCase {
    /// `summaryMetrics` が登録台数・総セッション数・接続中台数を集計することを検証します。
    ///
    /// 責務: 空配列および複数車両の活動集計が正しく合計されることを確認します。
    func testSummaryMetricsAggregatesCountsAndConnectedVehicles() {
        let v1 = VehicleProfile(vin: "V1", name: "BRZ")
        let v2 = VehicleProfile(vin: "V2", name: "GR86")
        let v3 = VehicleProfile(vin: "V3", name: "WRX")
        let activities: [VehicleID: VehicleActivitySummary] = [
            v1.id: VehicleActivitySummary(sessionCount: 3, isConnected: true),
            v2.id: VehicleActivitySummary(sessionCount: 2, isConnected: false)
        ]

        let metrics = GaragePresentationContent.summaryMetrics(vehicles: [v1, v2, v3], activityByVehicleID: activities)
        XCTAssertEqual(metrics, .init(vehicleCount: 3, totalSessionCount: 5, connectedCount: 1))
        XCTAssertEqual(
            GaragePresentationContent.summaryMetrics(vehicles: [], activityByVehicleID: activities),
            .init(vehicleCount: 0, totalSessionCount: 0, connectedCount: 0)
        )
    }

    /// `displayTitle`・`subtitleText`・`durationText` の整形とフォールバックを検証します。
    ///
    /// 責務: 名称→識別子→未設定キー、副題の中点結合、時間表記境界値（0/59s/60s/90m/負値）を確認します。
    func testDisplayTitleSubtitleAndDurationFormatting() {
        XCTAssertEqual(
            GaragePresentationContent.displayTitle(for: VehicleProfile(vin: "VIN", name: "  BRZ  ")),
            .verbatim("BRZ")
        )
        XCTAssertEqual(
            GaragePresentationContent.displayTitle(for: VehicleProfile(vin: "JF1ZD8", name: "   ")),
            .verbatim("JF1ZD8")
        )
        XCTAssertEqual(
            GaragePresentationContent.displayTitle(for: VehicleProfile(vin: "", obdIdentifier: nil, name: "")),
            .localizedKey("garage.unnamed_vehicle")
        )

        let full = VehicleProfile(vin: "V", name: "BRZ", manufacturer: "SUBARU", engineModel: "FA24", modelYear: 2024)
        XCTAssertEqual(GaragePresentationContent.subtitleText(for: full), "SUBARU • FA24 • 2024")
        let partial = VehicleProfile(vin: "V", name: "BRZ", manufacturer: " ", engineModel: "FA24", modelYear: nil)
        XCTAssertEqual(GaragePresentationContent.subtitleText(for: partial), "FA24")
        XCTAssertNil(GaragePresentationContent.subtitleText(for: VehicleProfile(vin: "V", name: "BRZ")))

        let english = Locale(identifier: "en_US_POSIX")
        XCTAssertEqual(GaragePresentationContent.durationText(-10, locale: english), "0 min")
        XCTAssertEqual(GaragePresentationContent.durationText(59, locale: english), "0 min")
        XCTAssertEqual(GaragePresentationContent.durationText(60, locale: english), "1 min")
        XCTAssertEqual(GaragePresentationContent.durationText(5400, locale: english), "1 hr, 30 min")
    }

    /// `durationText(_:locale:)` の境界値と `ja_JP` / `en_US` / `es_ES` ロケール追従を検証します。
    ///
    /// 責務: 負値・0秒・1分未満・59分・ちょうど1時間・9時間39分・28時間14分の各境界値と規定ロケールフォールバックを確認します。
    func testDurationTextBoundariesAndLocales() {
        let japanese = Locale(identifier: "ja_JP")
        XCTAssertEqual(GaragePresentationContent.durationText(-1, locale: japanese), "0分")
        XCTAssertEqual(GaragePresentationContent.durationText(0, locale: japanese), "0分")
        XCTAssertEqual(GaragePresentationContent.durationText(59, locale: japanese), "0分")
        XCTAssertEqual(GaragePresentationContent.durationText(60, locale: japanese), "1分")
        XCTAssertEqual(GaragePresentationContent.durationText(3_599, locale: japanese), "59分")
        XCTAssertEqual(GaragePresentationContent.durationText(3_600, locale: japanese), "1時間 0分")
        XCTAssertEqual(GaragePresentationContent.durationText(34_740, locale: japanese), "9時間 39分")
        XCTAssertEqual(GaragePresentationContent.durationText(101_640, locale: japanese), "28時間 14分")

        let english = Locale(identifier: "en_US")
        XCTAssertEqual(GaragePresentationContent.durationText(0, locale: english), "0 min")
        XCTAssertEqual(GaragePresentationContent.durationText(59, locale: english), "0 min")
        XCTAssertEqual(GaragePresentationContent.durationText(60, locale: english), "1 min")
        XCTAssertEqual(GaragePresentationContent.durationText(3_599, locale: english), "59 min")
        XCTAssertEqual(GaragePresentationContent.durationText(3_600, locale: english), "1 hr, 0 min")
        XCTAssertEqual(GaragePresentationContent.durationText(34_740, locale: english), "9 hr, 39 min")
        XCTAssertEqual(GaragePresentationContent.durationText(101_640, locale: english), "28 hr, 14 min")

        let spanish = Locale(identifier: "es_ES")
        XCTAssertEqual(GaragePresentationContent.durationText(3_600, locale: spanish), "1 h y 0 min")
        XCTAssertEqual(GaragePresentationContent.durationText(34_740, locale: spanish), "9 h y 39 min")

        XCTAssertFalse(GaragePresentationContent.durationText(120).isEmpty)
    }

    /// `resolvedBundle(for:baseBundle:)` のバンドル解決とフォールバック分岐を検証します。
    ///
    /// 責務: カスタムバンドル維持、現在ロケール時の `.main` 返却、および明示ロケール指定時の `.lproj` 解決を確認します。
    func testResolvedBundleResolutionAndFallbacks() {
        let customBundle = Bundle(for: GaragePresentationContentTests.self)
        XCTAssertEqual(
            GaragePresentationContent.resolvedBundle(for: Locale(identifier: "ja_JP"), baseBundle: customBundle),
            customBundle
        )
        XCTAssertEqual(
            GaragePresentationContent.resolvedBundle(for: .autoupdatingCurrent, baseBundle: .main),
            Bundle.main
        )
        XCTAssertEqual(
            GaragePresentationContent.resolvedBundle(for: .current, baseBundle: .main),
            Bundle.main
        )

        let jaBundle = GaragePresentationContent.resolvedBundle(for: Locale(identifier: "ja_JP"))
        XCTAssertEqual(jaBundle.localizedString(forKey: "garage.duration.zero", value: nil, table: nil), "0分")

        let jaLanguageOnlyBundle = GaragePresentationContent.resolvedBundle(for: Locale(identifier: "ja"))
        XCTAssertEqual(jaLanguageOnlyBundle.localizedString(forKey: "garage.duration.zero", value: nil, table: nil), "0分")

        let enBundle = GaragePresentationContent.resolvedBundle(for: Locale(identifier: "en_US"))
        XCTAssertEqual(enBundle.localizedString(forKey: "garage.duration.zero", value: nil, table: nil), "0 min")

        let esBundle = GaragePresentationContent.resolvedBundle(for: Locale(identifier: "es_ES"))
        XCTAssertEqual(esBundle.localizedString(forKey: "garage.toolbar.edit", value: nil, table: nil), "Editar vehículo")

        let fallbackBundle = GaragePresentationContent.resolvedBundle(for: Locale(identifier: "zz_ZZ"))
        XCTAssertFalse(fallbackBundle.localizedString(forKey: "garage.duration.zero", value: nil, table: nil).isEmpty)
    }

    /// `filteredVehicles` が全対象フィールドで大文字小文字を区別せず検索することを検証します。
    ///
    /// 責務: 空文字全返却と、名称・メーカー・エンジン・型式コード・VIN・OBD 識別子の一致判定を確認します。
    func testFilteredVehiclesMatchesAllFieldsCaseInsensitively() {
        let v1 = VehicleProfile(
            vin: "JF1ZD8A11P9000001",
            name: "My Car",
            manufacturer: "Subaru",
            engineModel: "FA24",
            modelCode: "ZD8-A"
        )
        let v2 = VehicleProfile(vin: "", obdIdentifier: "OBD-SPECIAL", name: "Track", modelCode: "ZC6")
        let list = [v1, v2]

        XCTAssertEqual(GaragePresentationContent.filteredVehicles(list, query: "   "), list)
        XCTAssertEqual(GaragePresentationContent.filteredVehicles(list, query: "my car"), [v1])
        XCTAssertEqual(GaragePresentationContent.filteredVehicles(list, query: "SUBARU"), [v1])
        XCTAssertEqual(GaragePresentationContent.filteredVehicles(list, query: "fa24"), [v1])
        XCTAssertEqual(GaragePresentationContent.filteredVehicles(list, query: "zd8a11"), [v1])
        XCTAssertEqual(GaragePresentationContent.filteredVehicles(list, query: "zc6"), [v2])
        XCTAssertEqual(GaragePresentationContent.filteredVehicles(list, query: "special"), [v2])
        XCTAssertTrue(GaragePresentationContent.filteredVehicles(list, query: "not-found").isEmpty)
    }

    /// VIN 編集可否・識別子ラベル・プレビュー識別子・動力/エネルギーキー・保存可否を検証します。
    ///
    /// 責務: 編集可否境界、プレビュー文字列、全enum キー解決、空白保存抑止を確認します。
    func testEditorHelpersLabelsAndCanSaveProfile() {
        XCTAssertTrue(GaragePresentationContent.isVINEditable(isRegistration: true, registrationOrigin: .garageManual))
        XCTAssertFalse(GaragePresentationContent.isVINEditable(isRegistration: true, registrationOrigin: .connectionIdentification))
        XCTAssertFalse(GaragePresentationContent.isVINEditable(isRegistration: false, registrationOrigin: .garageManual))

        let vinVehicle = VehicleProfile(vin: "JF1ZD8", name: "BRZ")
        let obdVehicle = VehicleProfile(vin: "", obdIdentifier: "OBD-99", name: "BRZ")
        let emptyVehicle = VehicleProfile(vin: "", obdIdentifier: nil, name: "BRZ")

        XCTAssertEqual(GaragePresentationContent.identifierFieldLabelKey(for: emptyVehicle, isVINEditable: true), "garage.field.vin")
        XCTAssertEqual(GaragePresentationContent.identifierFieldLabelKey(for: obdVehicle, isVINEditable: false), "garage.field.obd_identifier")
        XCTAssertEqual(GaragePresentationContent.identifierFieldLabelKey(for: vinVehicle, isVINEditable: false), "garage.field.vin")

        XCTAssertEqual(GaragePresentationContent.displayIdentifierText(for: emptyVehicle), "—")
        XCTAssertEqual(GaragePresentationContent.displayIdentifierText(for: obdVehicle), "OBD-99")
        XCTAssertEqual(GaragePresentationContent.editorPreviewIdentifierText(for: emptyVehicle, isVINEditable: true, vinInput: " jf1 "), "JF1")
        XCTAssertEqual(GaragePresentationContent.editorPreviewIdentifierText(for: emptyVehicle, isVINEditable: true, vinInput: "  "), "—")
        XCTAssertEqual(GaragePresentationContent.editorPreviewIdentifierText(for: obdVehicle, isVINEditable: false, vinInput: "IGNORED"), "OBD-99")

        for kind in VehiclePowertrainKind.allCases {
            XCTAssertTrue(GaragePresentationContent.powertrainLabelKey(for: kind).hasPrefix("garage.powertrain."))
        }
        for source in VehicleEnergySource.allCases {
            XCTAssertTrue(GaragePresentationContent.energyLabelKey(for: source).hasPrefix("garage.energy."))
        }

        XCTAssertTrue(GaragePresentationContent.canSaveProfile(name: "BRZ", isSaving: false))
        XCTAssertFalse(GaragePresentationContent.canSaveProfile(name: "  ", isSaving: false))
        XCTAssertFalse(GaragePresentationContent.canSaveProfile(name: "BRZ", isSaving: true))
    }

    /// `statusBanner` と `unregisteredConnectionBanner` の優先順位と表示条件を検証します。
    ///
    /// 責務: ステータスバナー優先順位（エラー > 識別中 > 接続準備 > 読込中 > 同期済 > nil）と途中登録バナーの表示条件を確認します。
    func testStatusBannerPriorityAndUnregisteredConnectionBanner() {
        var state = VehicleManagementState()
        XCTAssertNil(GaragePresentationContent.statusBanner(for: state))

        state.hasLoadedVehicles = true
        XCTAssertEqual(GaragePresentationContent.statusBanner(for: state), .synced)

        state.phase = .loading
        XCTAssertEqual(GaragePresentationContent.statusBanner(for: state), .loading)

        state.phase = .readyToConnect
        state.connectionVehicle = VehicleProfile(vin: "JF1ZD8", name: "BRZ")
        XCTAssertEqual(GaragePresentationContent.statusBanner(for: state), .readyToConnect(identifier: "JF1ZD8"))

        state.phase = .identifying
        XCTAssertEqual(GaragePresentationContent.statusBanner(for: state), .identifying)

        state.failureKey = "garage.error.timeout"
        state.identificationFailureStage = .adapterReset
        XCTAssertEqual(
            GaragePresentationContent.statusBanner(for: state),
            .error(key: "garage.error.timeout", diagnosticCode: "ATZ")
        )

        // 途中登録バナー
        var bannerState = VehicleManagementState()
        bannerState.phase = .idle
        bannerState.activeUnregisteredIdentification = VehicleIdentificationSnapshot(
            vin: nil,
            obdIdentifier: " OBD-CONN ",
            fields: [],
            observedAt: Date()
        )
        XCTAssertEqual(
            GaragePresentationContent.unregisteredConnectionBanner(for: bannerState),
            .init(identifier: "OBD-CONN")
        )

        bannerState.phase = .readyToConnect
        bannerState.activeUnregisteredIdentification = VehicleIdentificationSnapshot(
            vin: "   ",
            obdIdentifier: nil,
            fields: [],
            observedAt: Date()
        )
        XCTAssertEqual(
            GaragePresentationContent.unregisteredConnectionBanner(for: bannerState),
            .init(identifier: nil)
        )

        bannerState.phase = .registering
        XCTAssertNil(GaragePresentationContent.unregisteredConnectionBanner(for: bannerState))
    }

    /// `inspectionDeadlinePresentation` が未設定時は `nil`、設定時は国別ラベル・UTC年月日・4段階ステータス文言を返すことを検証します。
    ///
    /// 責務: ロケール追従バンドル解決・超過/当日/残日数フォーマット・UTC 日付整形の正確性を確認します。
    func testInspectionDeadlinePresentationFormattingAndLocalization() throws {
        let withoutDue = VehicleProfile(vin: "V1", name: "No Due")
        XCTAssertNil(GaragePresentationContent.inspectionDeadlinePresentation(for: withoutDue))

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let dueDate = try XCTUnwrap(utcCalendar.date(from: DateComponents(year: 2026, month: 10, day: 15)))
        let vehicle = VehicleProfile(vin: "V2", name: "BRZ", inspectionDueDate: dueDate)

        var tokyoCalendar = Calendar(identifier: .gregorian)
        tokyoCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))

        let todayRef = try XCTUnwrap(tokyoCalendar.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 23)))
        let jaJP = Locale(identifier: "ja_JP")
        let dueToday = try XCTUnwrap(GaragePresentationContent.inspectionDeadlinePresentation(
            for: vehicle,
            referenceDate: todayRef,
            calendar: tokyoCalendar,
            locale: jaJP
        ))
        XCTAssertEqual(dueToday.labelKey, "garage.inspection.label.jp")
        XCTAssertEqual(dueToday.status, .dueSoon(days: 0))
        XCTAssertEqual(dueToday.statusText, "本日期限")
        XCTAssertEqual(dueToday.formattedDate, "2026/10/15")

        let overdueRef = try XCTUnwrap(tokyoCalendar.date(from: DateComponents(year: 2026, month: 10, day: 18, hour: 1)))
        let enGB = Locale(identifier: "en_GB")
        let overdue = try XCTUnwrap(GaragePresentationContent.inspectionDeadlinePresentation(
            for: vehicle,
            referenceDate: overdueRef,
            calendar: tokyoCalendar,
            locale: enGB
        ))
        XCTAssertEqual(overdue.labelKey, "garage.inspection.label.gb")
        XCTAssertEqual(overdue.status, .overdue(days: 3))
        XCTAssertEqual(overdue.statusText, "3 d overdue")

        let upcomingRef = try XCTUnwrap(tokyoCalendar.date(from: DateComponents(year: 2026, month: 9, day: 10, hour: 9)))
        let esES = Locale(identifier: "es_ES")
        let upcoming = try XCTUnwrap(GaragePresentationContent.inspectionDeadlinePresentation(
            for: vehicle,
            referenceDate: upcomingRef,
            calendar: tokyoCalendar,
            locale: esES
        ))
        XCTAssertEqual(upcoming.labelKey, "garage.inspection.label.generic")
        XCTAssertEqual(upcoming.status, .upcoming(days: 35))
        XCTAssertEqual(upcoming.statusText, "Faltan 35 días")

        let dueSoonRef = try XCTUnwrap(tokyoCalendar.date(from: DateComponents(year: 2026, month: 10, day: 5, hour: 9)))
        let dueSoon = try XCTUnwrap(GaragePresentationContent.inspectionDeadlinePresentation(
            for: vehicle,
            referenceDate: dueSoonRef,
            calendar: tokyoCalendar,
            locale: Locale(identifier: "de_DE")
        ))
        XCTAssertEqual(dueSoon.labelKey, "garage.inspection.label.de")
        XCTAssertEqual(dueSoon.status, .dueSoon(days: 10))
        XCTAssertEqual(dueSoon.statusText, "10 days left")

        let scheduledRef = try XCTUnwrap(tokyoCalendar.date(from: DateComponents(year: 2026, month: 7, day: 17, hour: 9)))
        let scheduled = try XCTUnwrap(GaragePresentationContent.inspectionDeadlinePresentation(
            for: vehicle,
            referenceDate: scheduledRef,
            calendar: tokyoCalendar,
            locale: Locale(identifier: "fr_FR")
        ))
        XCTAssertEqual(scheduled.labelKey, "garage.inspection.label.fr")
        XCTAssertEqual(scheduled.status, .scheduled(days: 90))
        XCTAssertEqual(scheduled.statusText, "90 days left")
    }

    /// `displayModelCode` が空白正規化と空文字の `nil` 化を行うことを検証します。
    ///
    /// 責務: `nil`・空白のみ・前後空白付き型式コードの表示用正規化を確認します。
    func testDisplayModelCodeNormalization() {
        XCTAssertNil(GaragePresentationContent.displayModelCode(for: VehicleProfile(vin: "V1", name: "A")))
        XCTAssertNil(GaragePresentationContent.displayModelCode(for: VehicleProfile(vin: "V1", name: "A", modelCode: "  \n ")))
        XCTAssertEqual(
            GaragePresentationContent.displayModelCode(for: VehicleProfile(vin: "V1", name: "A", modelCode: "  ZD8  ")),
            "ZD8"
        )
    }
}
