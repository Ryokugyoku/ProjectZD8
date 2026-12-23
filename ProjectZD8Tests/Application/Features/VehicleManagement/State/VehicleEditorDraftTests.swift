import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleEditorDraft` の初期化・ピッカー日時復元・往復保存変換を検証します。
@MainActor
final class VehicleEditorDraftTests: XCTestCase {
    /// 既存の型式コードと UTC 00:00 満了日が編集往復時にタイムゾーンズレなく保持されることを検証します。
    ///
    /// 責務: `America/Los_Angeles` 等の負オフセット環境でも日付の 1 日ズレやサイレント消失が起きないことを確認します。
    func testRoundTripPreservesModelCodeInspectionDateAndAllProfileFields() throws {
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let storedDueDate = try XCTUnwrap(utcCalendar.date(from: DateComponents(year: 2027, month: 5, day: 20)))

        var laCalendar = Calendar(identifier: .gregorian)
        laCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))

        let prefs = VehicleAnalysisPreferences(oilThermalProfile: .preset(for: .heavyDuty))
        let original = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A0000000001",
            obdIdentifier: "OBD-1",
            name: "BRZ",
            manufacturer: "SUBARU",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50,
            modelYear: 2024,
            note: "Track",
            photoData: Data([1, 2, 3]),
            isDefault: true,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            deletedAt: nil,
            analysisPreferences: prefs,
            modelCode: "ZD8",
            inspectionDueDate: storedDueDate
        )

        var draft = VehicleEditorDraft(vehicle: original, calendar: laCalendar)
        XCTAssertEqual(draft.modelCodeInput, "ZD8")
        XCTAssertTrue(draft.hasInspectionDueDate)
        let components = laCalendar.dateComponents([.year, .month, .day], from: draft.inspectionPickerDate)
        XCTAssertEqual(components.year, 2027)
        XCTAssertEqual(components.month, 5)
        XCTAssertEqual(components.day, 20)

        draft.modelCodeInput = "  ZN8  "
        let rebuilt = draft.makeProfile(isVINEditable: false, calendar: laCalendar)
        XCTAssertEqual(rebuilt.id, original.id)
        XCTAssertEqual(rebuilt.vin, original.vin)
        XCTAssertEqual(rebuilt.obdIdentifier, original.obdIdentifier)
        XCTAssertEqual(rebuilt.modelCode, "ZN8")
        XCTAssertEqual(rebuilt.inspectionDueDate, storedDueDate)
        XCTAssertEqual(rebuilt.photoData, original.photoData)
        XCTAssertEqual(rebuilt.tankCapacityLiters, original.tankCapacityLiters)
        XCTAssertEqual(rebuilt.modelYear, original.modelYear)
        XCTAssertEqual(rebuilt.analysisPreferences, prefs)
    }

    /// 検査期限のトグル解除・空型式・手動 VIN 入力が保存プロフィールへ正しく反映されることを検証します。
    ///
    /// 責務: `hasInspectionDueDate == false` での期限クリア、空白型式の `nil` 正規化、手動 VIN 採用を確認します。
    func testClearInspectionBlankModelCodeAndManualVIN() throws {
        var tokyoCalendar = Calendar(identifier: .gregorian)
        tokyoCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let referenceDate = try XCTUnwrap(tokyoCalendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 23)))

        let original = VehicleProfile(
            vin: "",
            name: "Manual Car",
            modelCode: "ZC6",
            inspectionDueDate: Date(timeIntervalSince1970: 1_800_000_000)
        )

        var draft = VehicleEditorDraft(vehicle: original, calendar: tokyoCalendar, referenceDate: referenceDate)
        draft.vinInput = "JF1ZC6B0000000099"
        draft.modelCodeInput = "   "
        draft.hasInspectionDueDate = false

        let cleared = draft.makeProfile(isVINEditable: true, calendar: tokyoCalendar)
        XCTAssertEqual(cleared.vin, "JF1ZC6B0000000099")
        XCTAssertNil(cleared.modelCode)
        XCTAssertNil(cleared.inspectionDueDate)

        var emptyDraft = VehicleEditorDraft(
            vehicle: VehicleProfile(vin: "", name: "New"),
            calendar: tokyoCalendar,
            referenceDate: referenceDate
        )
        XCTAssertFalse(emptyDraft.hasInspectionDueDate)
        emptyDraft.hasInspectionDueDate = true
        let enabled = emptyDraft.makeProfile(isVINEditable: false, calendar: tokyoCalendar)
        XCTAssertEqual(
            enabled.inspectionDueDate,
            VehicleInspectionDeadlineStatus.normalizedStorageDate(from: referenceDate, in: tokyoCalendar)
        )
    }
}
