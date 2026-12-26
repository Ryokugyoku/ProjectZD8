import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionRecord` の永続化列変換と `makeDomainSession()` の全復元分岐を検証します。
final class ConnectionSessionRecordTests: XCTestCase {
    /// 全項目を設定したセッションのレコード変換と Domain 復元が往復一致します。
    ///
    /// 責務: 車両・`vehicleUpdatedAt`・`metadataPendingPublish`・停止確認・受領証・端末情報を含む全列が正しく往復することを確認します。
    func testRecordRoundTripsFullSessionAndPendingPublishFlag() throws {
        let updatedAt = Date(timeIntervalSince1970: 1_500)
        let importedAt = Date(timeIntervalSince1970: 1_600)
        let accessedAt = Date(timeIntervalSince1970: 1_700)
        var session = ConnectionSession(
            id: ConnectionSessionID(),
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: ConnectionSessionVehicle(id: VehicleID(), name: "BRZ", displayIdentifier: "ZD8"),
            acquisitionDevice: ConnectionSessionAcquisitionDevice(platform: .iPhone, name: "iPhone 16"),
            observedVIN: "JF1ZD8ABC12345678",
            vehicleUpdatedAt: updatedAt
        )
        session.endedAt = Date(timeIntervalSince1970: 200)
        session.endReason = .connectionLost
        session.stopReviewDecision = .userInitiated
        session.startingOdometerKilometers = 1_200.5
        session.endingOdometerKilometers = 1_250.25
        session.distanceSourceModelCode = "ZD8"
        session.drivingKPI = ConnectionSessionDrivingKPI(
            maxRPM: 6_800,
            maxSpeedKilometersPerHour: 120.5,
            maxOilTemperatureCelsius: 98.0,
            maxCoolantTemperatureCelsius: 90.0,
            computedAt: Date(timeIntervalSince1970: 1_800)
        )
        session.acquisitionLoadSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 240.0,
            completedBatchCount: 120,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 28,
            highFrequencyPIDCount: 9,
            isRateDegradedOrHighLoad: true,
            isEstimatedFromRawLogs: true
        )
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 12,
            byteCount: 240,
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "digest-full",
            macImportReceipt: ConnectionSessionMacImportReceipt(
                deviceID: "mac-1",
                deviceName: "Mac Studio",
                importedAt: importedAt,
                manifestDigest: "digest-full"
            ),
            lastAccessedAt: accessedAt
        )

        let record = ConnectionSessionRecord(session: session, metadataPendingPublish: true)

        XCTAssertTrue(record.metadataPendingPublish)
        XCTAssertEqual(record.acquisitionLoadIsEstimatedFromRawLogs, true)
        XCTAssertEqual(record.vehicleUpdatedAt, updatedAt)
        XCTAssertEqual(record.makeDomainSession(), session)
    }

    /// 最小構成のセッション（未終了・車両なし・受領証なし・端末なし）が `makeDomainSession()` で正しく復元されます。
    ///
    /// 責務: 全任意列が `nil`、Raw 状態が `.empty`/`.notUploaded`、`metadataPendingPublish` 既定値 `false` の分岐を確認します。
    func testRecordRoundTripsMinimalOpenSession() {
        let session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100)
        )

        let record = ConnectionSessionRecord(session: session)

        XCTAssertFalse(record.metadataPendingPublish)
        XCTAssertNil(record.vehicleUpdatedAt)
        XCTAssertEqual(record.makeDomainSession(), session)
    }

    /// Raw 状態と Cloud 状態の全列挙値が `makeDomainSession()` で復元されます。
    ///
    /// 責務: `.removed` や `.failed` / `.pending` などの状態組合わせが欠落なく復元されることを確認します。
    func testRecordRestoresRemovedAndFailedStates() {
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 150)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 3,
            byteCount: 30,
            localState: .removed,
            cloudState: .failed,
            manifestDigest: "digest-failed",
            macImportReceipt: nil,
            lastAccessedAt: nil
        )

        let restored = ConnectionSessionRecord(session: session).makeDomainSession()

        XCTAssertEqual(restored, session)
    }

    /// 不正な識別子や未知の列挙値を含むレコードは `makeDomainSession()` が `nil` を返します。
    ///
    /// 責務: `id`・`localRawState`・`cloudSyncState`・`endReason`・`stopReviewDecision` の各異常系分岐を網羅します。
    func testMakeDomainSessionReturnsNilForInvalidRequiredOrEnumColumns() throws {
        let invalidCases: [(String, Any)] = [
            ("id", "invalid-uuid"),
            ("localRawState", "unknown_local"),
            ("cloudSyncState", "unknown_cloud"),
            ("endReason", "unknown_reason"),
            ("stopReviewDecision", "unknown_decision")
        ]

        for (key, value) in invalidCases {
            let record = try mutatedRecord { $0[key] = value }
            XCTAssertNil(record.makeDomainSession(), "key: \(key)")
        }
    }

    /// 車両・受領証・取得元端末の部分欠落や不正値は該当サブオブジェクトのみ `nil` としてセッションを復元します。
    ///
    /// 責務: `decodedVehicle`・`decodedMacImportReceipt`・`acquisitionDevice` の各部分欠落・無効値分岐を確認します。
    func testMakeDomainSessionTreatsIncompleteOrInvalidOptionalGroupsAsNil() throws {
        let invalidVehicleID = try mutatedRecord { $0["vehicleID"] = "not-a-uuid" }
        XCTAssertNil(try XCTUnwrap(invalidVehicleID.makeDomainSession()).vehicle)

        let missingVehicleName = try mutatedRecord { $0.removeValue(forKey: "vehicleName") }
        XCTAssertNil(try XCTUnwrap(missingVehicleName.makeDomainSession()).vehicle)

        let missingReceiptField = try mutatedRecord { $0.removeValue(forKey: "macImportedManifestDigest") }
        XCTAssertNil(try XCTUnwrap(missingReceiptField.makeDomainSession()).rawLogSummary.macImportReceipt)

        let invalidPlatform = try mutatedRecord { $0["acquisitionPlatform"] = "watchOS" }
        XCTAssertNil(try XCTUnwrap(invalidPlatform.makeDomainSession()).acquisitionDevice)

        let emptyDeviceName = try mutatedRecord { $0["acquisitionDeviceName"] = "" }
        XCTAssertNil(try XCTUnwrap(emptyDeviceName.makeDomainSession()).acquisitionDevice)
    }

    /// 取得負荷要約の全フィールドと任意値・欠落・不正値の復元境界を検証します。
    ///
    /// 責務: 未集計時は `nil`、必須6列揃い時は任意レート有無を含めて復元、一部欠落や負値時は `nil` にフォールバックすることを確認します。
    func testAcquisitionLoadSummaryRoundTripAndValidationBoundaries() throws {
        var minimalLoadSession = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        minimalLoadSession.acquisitionLoadSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 60.0,
            completedBatchCount: 30,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: nil,
            hasExtendedHeaderPID: false,
            activePIDCount: 5,
            highFrequencyPIDCount: 0,
            isRateDegradedOrHighLoad: false
        )
        let minimalRestored = ConnectionSessionRecord(session: minimalLoadSession).makeDomainSession()
        XCTAssertEqual(minimalRestored, minimalLoadSession)

        let missingRequiredColumn = try mutatedRecord { dictionary in
            dictionary.removeValue(forKey: "acquisitionLoadCompletedBatchCount")
        }
        XCTAssertNil(try XCTUnwrap(missingRequiredColumn.makeDomainSession()).acquisitionLoadSummary)

        let negativeElapsed = try mutatedRecord { dictionary in
            dictionary["acquisitionLoadValidElapsedSeconds"] = -1.0
        }
        XCTAssertNil(try XCTUnwrap(negativeElapsed.makeDomainSession()).acquisitionLoadSummary)

        var emptyLoadSession = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        emptyLoadSession.acquisitionLoadSummary = nil
        let emptyRecord = ConnectionSessionRecord(session: emptyLoadSession)
        XCTAssertNil(emptyRecord.acquisitionLoadValidElapsedSeconds)
        XCTAssertNil(emptyRecord.acquisitionLoadCompletedBatchCount)
        XCTAssertNil(emptyRecord.acquisitionLoadAverageRoundDurationSeconds)
        XCTAssertNil(emptyRecord.acquisitionLoadEffectiveStandardHighRateHz)
        XCTAssertNil(emptyRecord.acquisitionLoadHasExtendedHeaderPID)
        XCTAssertNil(emptyRecord.acquisitionLoadActivePIDCount)
        XCTAssertNil(emptyRecord.acquisitionLoadHighFrequencyPIDCount)
        XCTAssertNil(emptyRecord.acquisitionLoadIsRateDegradedOrHighLoad)
        XCTAssertNil(emptyRecord.acquisitionLoadIsEstimatedFromRawLogs)
        XCTAssertNil(try XCTUnwrap(emptyRecord.makeDomainSession()).acquisitionLoadSummary)

        // 旧行等で acquisitionLoadIsEstimatedFromRawLogs が NULL の場合は false へ復元される
        let nullEstimatedFlag = try mutatedRecord { dictionary in
            dictionary.removeValue(forKey: "acquisitionLoadIsEstimatedFromRawLogs")
        }
        let restoredFromNullFlag = try XCTUnwrap(nullEstimatedFlag.makeDomainSession()?.acquisitionLoadSummary)
        XCTAssertFalse(restoredFromNullFlag.isEstimatedFromRawLogs)

        // acquisitionLoadIsEstimatedFromRawLogs が true でも必須列が欠落していれば全体が nil になる
        let invalidWithTrueEstimated = try mutatedRecord { dictionary in
            dictionary["acquisitionLoadIsEstimatedFromRawLogs"] = true
            dictionary["acquisitionLoadActivePIDCount"] = -1
        }
        XCTAssertNil(try XCTUnwrap(invalidWithTrueEstimated.makeDomainSession()).acquisitionLoadSummary)
    }

    /// `ConnectionSessionRecord(session:)` へ負値や NaN・Infinity を含む負荷要約を渡した際に非負正規化されることを検証します。
    ///
    /// 責務: 書込側コンストラクタが任意列の異常値を `nil` へ正規化し、必須列異常時は全体 `nil` に丸め込むこと（m-2）を確認します。
    func testRecordInitNormalizesNegativeAndNonFiniteAcquisitionLoadSummary() throws {
        var partialInvalid = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        partialInvalid.acquisitionLoadSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 180.0,
            completedBatchCount: 60,
            averageRoundDurationSeconds: -0.5,
            effectiveStandardHighRateHz: .nan,
            hasExtendedHeaderPID: true,
            activePIDCount: 20,
            highFrequencyPIDCount: 5,
            isRateDegradedOrHighLoad: false
        )
        let partialRecord = ConnectionSessionRecord(session: partialInvalid)
        XCTAssertEqual(partialRecord.acquisitionLoadValidElapsedSeconds, 180.0)
        XCTAssertNil(partialRecord.acquisitionLoadAverageRoundDurationSeconds)
        XCTAssertNil(partialRecord.acquisitionLoadEffectiveStandardHighRateHz)
        let restoredPartial = try XCTUnwrap(partialRecord.makeDomainSession()?.acquisitionLoadSummary)
        XCTAssertNil(restoredPartial.averageRoundDurationSeconds)
        XCTAssertNil(restoredPartial.effectiveStandardHighRateHz)
        XCTAssertEqual(restoredPartial.validElapsedSeconds, 180.0)

        var requiredInvalid = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        requiredInvalid.acquisitionLoadSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: .infinity,
            completedBatchCount: -10,
            averageRoundDurationSeconds: .infinity,
            effectiveStandardHighRateHz: -1.0,
            hasExtendedHeaderPID: false,
            activePIDCount: -1,
            highFrequencyPIDCount: -2,
            isRateDegradedOrHighLoad: false
        )
        let invalidRecord = ConnectionSessionRecord(session: requiredInvalid)
        XCTAssertNil(invalidRecord.acquisitionLoadValidElapsedSeconds)
        XCTAssertNil(invalidRecord.acquisitionLoadCompletedBatchCount)
        XCTAssertNil(invalidRecord.acquisitionLoadAverageRoundDurationSeconds)
        XCTAssertNil(invalidRecord.acquisitionLoadEffectiveStandardHighRateHz)
        XCTAssertNil(invalidRecord.acquisitionLoadActivePIDCount)
        XCTAssertNil(invalidRecord.acquisitionLoadHighFrequencyPIDCount)
        XCTAssertNil(try XCTUnwrap(invalidRecord.makeDomainSession()).acquisitionLoadSummary)
    }

    // MARK: - Helper

    /// 有効な全項目レコードを JSON 経由で部分改変して生成します。
    ///
    /// 責務: メンバーワイズイニシャライザを持たない `ConnectionSessionRecord` の任意列へ異常・境界値を注入します。
    private func mutatedRecord(_ mutate: (inout [String: Any]) -> Void) throws -> ConnectionSessionRecord {
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: ConnectionSessionVehicle(id: VehicleID(), name: "BRZ", displayIdentifier: "ZD8"),
            acquisitionDevice: ConnectionSessionAcquisitionDevice(platform: .iPhone, name: "iPhone"),
            vehicleUpdatedAt: Date(timeIntervalSince1970: 120)
        )
        session.endedAt = Date(timeIntervalSince1970: 200)
        session.endReason = .connectionLost
        session.stopReviewDecision = .userInitiated
        session.acquisitionLoadSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 180.0,
            completedBatchCount: 90,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 25,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 2,
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "digest",
            macImportReceipt: ConnectionSessionMacImportReceipt(
                deviceID: "mac",
                deviceName: "Mac",
                importedAt: Date(timeIntervalSince1970: 180),
                manifestDigest: "digest"
            )
        )
        let encoded = try JSONEncoder().encode(ConnectionSessionRecord(session: session, metadataPendingPublish: false))
        var dictionary = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        mutate(&dictionary)
        let data = try JSONSerialization.data(withJSONObject: dictionary)
        return try JSONDecoder().decode(ConnectionSessionRecord.self, from: data)
    }
}
