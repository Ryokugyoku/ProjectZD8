import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionDetailLoadPresentation` の表示変換・未計測 `"—"` 表記・注意/導線ガードを検証します。
final class ConnectionSessionDetailLoadPresentationTests: XCTestCase {
    private let posixLocale = Locale(identifier: "en_US")

    /// `acquisitionLoadSummary == nil` のとき `nil` を返してカード非表示とすることを検証します。
    ///
    /// 責務: 未計測・旧セッション・別端末同期セッションを `0` や正常扱いへ誤誘導しないことを確認します。
    func testReturnsNilWhenAcquisitionLoadSummaryIsMissing() {
        let session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        XCTAssertNil(ConnectionSessionDetailLoadPresentation.make(from: session, locale: posixLocale))
    }

    /// `effectiveStandardHighRateHz` や `averageRoundDurationSeconds` が `nil` または異常値のとき `"—"` を返すことを検証します。
    ///
    /// 責務: 未計測レートや非有限値が `0.0` に潰されず `"—"` と空単位になることを確認します。
    func testMissingOrNonFiniteRatesFormatAsDashWithoutUnit() throws {
        let nilRates = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 45.0,
            completedBatchCount: 15,
            averageRoundDurationSeconds: nil,
            effectiveStandardHighRateHz: nil,
            hasExtendedHeaderPID: false,
            activePIDCount: 3,
            highFrequencyPIDCount: 0,
            isRateDegradedOrHighLoad: false
        )
        let sessionNil = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            acquisitionLoadSummary: nilRates
        )
        let presentation = try XCTUnwrap(
            ConnectionSessionDetailLoadPresentation.make(from: sessionNil, locale: posixLocale)
        )
        XCTAssertEqual(presentation.highRateValueText, "—")
        XCTAssertEqual(presentation.highRateUnitText, "")
        XCTAssertEqual(presentation.averageRoundValueText, "—")
        XCTAssertEqual(presentation.averageRoundUnitText, "")
        XCTAssertEqual(presentation.validElapsedText, "45s")
        XCTAssertEqual(presentation.completedBatchCountText, "15")

        let nanRates = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: -5.0,
            completedBatchCount: -2,
            averageRoundDurationSeconds: .nan,
            effectiveStandardHighRateHz: -0.5,
            hasExtendedHeaderPID: false,
            activePIDCount: 1,
            highFrequencyPIDCount: 0,
            isRateDegradedOrHighLoad: false
        )
        let sessionNaN = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            acquisitionLoadSummary: nanRates
        )
        let nanPresentation = try XCTUnwrap(
            ConnectionSessionDetailLoadPresentation.make(from: sessionNaN, locale: posixLocale)
        )
        XCTAssertEqual(nanPresentation.highRateValueText, "—")
        XCTAssertEqual(nanPresentation.averageRoundValueText, "—")
        XCTAssertEqual(nanPresentation.validElapsedText, "0s")
        XCTAssertEqual(nanPresentation.completedBatchCountText, "0")
    }

    /// 4条件成立かつ車両紐付け時のみ注意キーとシアン「車両 PID 設定を見直す」導線が有効になることを検証します。
    ///
    /// 責務: `isRateDegradedOrHighLoad == true` かつ `vehicle != nil` で注意・導線が出現し、`vehicle == nil` では導線が隠れることを確認します。
    func testDegradedWithAndWithoutVehicleControlsNoticeAndPIDSettingsAction() throws {
        let vehicle = ConnectionSessionVehicle(id: VehicleID(), name: "BRZ", displayIdentifier: "ZD8")
        let degraded = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 185.0,
            completedBatchCount: 120,
            averageRoundDurationSeconds: 1.54,
            effectiveStandardHighRateHz: 0.68,
            hasExtendedHeaderPID: true,
            activePIDCount: 28,
            highFrequencyPIDCount: 9,
            isRateDegradedOrHighLoad: true
        )

        let withVehicle = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: vehicle,
            acquisitionLoadSummary: degraded
        )
        let presWithVehicle = try XCTUnwrap(
            ConnectionSessionDetailLoadPresentation.make(from: withVehicle, locale: posixLocale)
        )
        XCTAssertEqual(presWithVehicle.sectionTitleKey, "history.detail.load.title")
        XCTAssertEqual(presWithVehicle.statusBadgeKey, "history.detail.load.status.degraded")
        XCTAssertTrue(presWithVehicle.isRateDegradedOrHighLoad)
        XCTAssertEqual(presWithVehicle.noticeTitleKey, "history.detail.load.notice.title")
        XCTAssertEqual(presWithVehicle.noticeBodyKey, "history.detail.load.notice.body")
        XCTAssertEqual(presWithVehicle.reviewPIDSettingsVehicleID, vehicle.id)
        XCTAssertEqual(presWithVehicle.reviewPIDSettingsActionKey, "history.detail.load.action.review_pid_settings")
        XCTAssertEqual(presWithVehicle.highRateValueText, "0.7")
        XCTAssertEqual(presWithVehicle.highRateUnitText, "Hz")
        XCTAssertEqual(presWithVehicle.averageRoundValueText, "1.54")
        XCTAssertEqual(presWithVehicle.averageRoundUnitText, "s")
        XCTAssertEqual(presWithVehicle.validElapsedText, "3m 5s")
        XCTAssertEqual(presWithVehicle.completedBatchCountText, "120")
        XCTAssertEqual(presWithVehicle.completedBatchCountUnitKey, "history.detail.load.batches_unit")

        let withoutVehicle = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: nil,
            acquisitionLoadSummary: degraded
        )
        let presWithoutVehicle = try XCTUnwrap(
            ConnectionSessionDetailLoadPresentation.make(from: withoutVehicle, locale: posixLocale)
        )
        XCTAssertTrue(presWithoutVehicle.isRateDegradedOrHighLoad)
        XCTAssertEqual(presWithoutVehicle.noticeTitleKey, "history.detail.load.notice.title")
        XCTAssertNil(presWithoutVehicle.reviewPIDSettingsVehicleID)
        XCTAssertNil(presWithoutVehicle.reviewPIDSettingsActionKey)
    }

    /// 4条件不成立時は通常表示となり、注意文言・PID設定見直し導線がすべて `nil` になることを検証します。
    ///
    /// 責務: 正常セッション（車両紐付けあり）で警告色や不要な設定見直し導線が出ないことを確認します。
    func testNormalLoadSessionHidesNoticeAndReviewAction() throws {
        let vehicle = ConnectionSessionVehicle(id: VehicleID(), name: "BRZ", displayIdentifier: "ZD8")
        let normal = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 3_665.0,
            completedBatchCount: 1_500,
            averageRoundDurationSeconds: 0.8,
            effectiveStandardHighRateHz: 1.25,
            hasExtendedHeaderPID: false,
            activePIDCount: 12,
            highFrequencyPIDCount: 4,
            isRateDegradedOrHighLoad: false
        )
        let session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: vehicle,
            acquisitionLoadSummary: normal
        )

        let presentation = try XCTUnwrap(
            ConnectionSessionDetailLoadPresentation.make(from: session, locale: posixLocale)
        )
        XCTAssertEqual(presentation.statusBadgeKey, "history.detail.load.status.measured")
        XCTAssertFalse(presentation.isRateDegradedOrHighLoad)
        XCTAssertNil(presentation.noticeTitleKey)
        XCTAssertNil(presentation.noticeBodyKey)
        XCTAssertNil(presentation.reviewPIDSettingsVehicleID)
        XCTAssertNil(presentation.reviewPIDSettingsActionKey)
        XCTAssertEqual(presentation.highRateValueText, "1.2")
        XCTAssertEqual(presentation.averageRoundValueText, "0.80")
        XCTAssertEqual(presentation.validElapsedText, "1h 1m 5s")
        XCTAssertEqual(presentation.completedBatchCountText, "1,500")
        XCTAssertFalse(presentation.isEstimatedFromRawLogs)
        XCTAssertNil(presentation.estimationFootnoteKey)
    }

    /// `isEstimatedFromRawLogs` の真偽に応じて `estimationFootnoteKey` の有無が切り替わることを検証します。
    ///
    /// 責務: Rawログ事後推定サマリーのみ注記キー `"history.detail.load.estimated_note"` が設定され、実測値では `nil` となることを確認します。
    func testIsEstimatedFromRawLogsControlsEstimationFootnoteKey() throws {
        let estimatedNormal = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 200.0,
            completedBatchCount: 100,
            averageRoundDurationSeconds: 1.0,
            effectiveStandardHighRateHz: 1.0,
            hasExtendedHeaderPID: false,
            activePIDCount: 10,
            highFrequencyPIDCount: 4,
            isRateDegradedOrHighLoad: false,
            isEstimatedFromRawLogs: true
        )
        let sessionEstimated = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            acquisitionLoadSummary: estimatedNormal
        )
        let estimatedPres = try XCTUnwrap(
            ConnectionSessionDetailLoadPresentation.make(from: sessionEstimated, locale: posixLocale)
        )
        XCTAssertTrue(estimatedPres.isEstimatedFromRawLogs)
        XCTAssertEqual(estimatedPres.estimationFootnoteKey, "history.detail.load.estimated_note")
        XCTAssertFalse(estimatedPres.isRateDegradedOrHighLoad)
        XCTAssertNil(estimatedPres.noticeTitleKey)

        let measuredDegraded = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 200.0,
            completedBatchCount: 40,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 25,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true,
            isEstimatedFromRawLogs: false
        )
        let sessionMeasured = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            acquisitionLoadSummary: measuredDegraded
        )
        let measuredPres = try XCTUnwrap(
            ConnectionSessionDetailLoadPresentation.make(from: sessionMeasured, locale: posixLocale)
        )
        XCTAssertFalse(measuredPres.isEstimatedFromRawLogs)
        XCTAssertNil(measuredPres.estimationFootnoteKey)
        XCTAssertTrue(measuredPres.isRateDegradedOrHighLoad)
    }
}
