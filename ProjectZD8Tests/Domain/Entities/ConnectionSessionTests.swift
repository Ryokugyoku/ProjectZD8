import Foundation
import XCTest
@testable import ProjectZD8

/// `ConnectionSession` の状態算出・走行距離差分・`vehicleUpdatedAt` の後方互換デコードを検証します。
final class ConnectionSessionTests: XCTestCase {
    /// `vehicleUpdatedAt` キーを持たない旧 JSON から復号すると `vehicleUpdatedAt` は `nil` になり、他の項目は保持されます。
    ///
    /// 責務: `vehicleUpdatedAt` 追加前の CloudKit メタデータ JSON を後方互換でデコードできることを確認します。
    func testDecodeLegacyJSONWithoutVehicleUpdatedAtKeyYieldsNil() throws {
        let updatedAt = Date(timeIntervalSince1970: 5_000)
        var original = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: ConnectionSessionVehicle(id: VehicleID(), name: "BRZ", displayIdentifier: "ZD8"),
            acquisitionDevice: ConnectionSessionAcquisitionDevice(platform: .iPhone, name: "iPhone"),
            observedVIN: "JF1ZD8ABC12345678",
            vehicleUpdatedAt: updatedAt
        )
        original.endedAt = Date(timeIntervalSince1970: 200)
        original.endReason = .userDisconnected

        let encoded = try JSONEncoder().encode(original)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNotNil(object["vehicleUpdatedAt"])
        object.removeValue(forKey: "vehicleUpdatedAt")
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(ConnectionSession.self, from: legacyData)

        XCTAssertNil(decoded.vehicleUpdatedAt)
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.vehicle, original.vehicle)
        XCTAssertEqual(decoded.observedVIN, "JF1ZD8ABC12345678")
    }

    /// `vehicleUpdatedAt` を設定したセッションが JSON の符号化・復号で一致して往復します。
    ///
    /// 責務: 後付け車両更新日時が `Codable` 往復で欠落せず保持されることを確認します。
    func testVehicleUpdatedAtRoundTripsThroughJSON() throws {
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_123.5)
        let original = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: ConnectionSessionVehicle(id: VehicleID(), name: "BRZ", displayIdentifier: "ZD8"),
            vehicleUpdatedAt: updatedAt
        )

        let decoded = try JSONDecoder().decode(
            ConnectionSession.self,
            from: JSONEncoder().encode(original)
        )

        XCTAssertEqual(decoded.vehicleUpdatedAt, updatedAt)
        XCTAssertEqual(decoded, original)
    }

    /// `status` が終了理由と停止確認結果の全分岐に応じて `.connected` / `.completed` / `.interrupted` を返します。
    ///
    /// 責務: 未終了・正常切断・ユーザー確認による完了昇格・通信断を正しく分類することを確認します。
    func testStatusReflectsEndReasonAndStopReviewDecision() {
        var session = ConnectionSession(accountIdentifier: "account")
        XCTAssertEqual(session.status, .connected)

        session.endReason = .userDisconnected
        XCTAssertEqual(session.status, .completed)

        session.endReason = .connectionLost
        XCTAssertEqual(session.status, .interrupted)

        session.stopReviewDecision = .userInitiated
        XCTAssertEqual(session.status, .completed)
    }

    /// `needsStopReview` が自動判別不能な終了かつ未確認の場合のみ `true` を返します。
    ///
    /// 責務: `.vehicleNoResponse`・`.connectionLost` と確認済み・その他終了理由の全分岐を確認します。
    func testNeedsStopReviewOnlyForUnreviewedAmbiguousEndReasons() {
        var session = ConnectionSession(accountIdentifier: "account")
        XCTAssertFalse(session.needsStopReview)

        for reason in [ConnectionSessionEndReason.vehicleNoResponse, .connectionLost] {
            session.stopReviewDecision = nil
            session.endReason = reason
            XCTAssertTrue(session.needsStopReview)

            session.stopReviewDecision = .userInitiated
            XCTAssertFalse(session.needsStopReview)
        }

        session.stopReviewDecision = nil
        for reason in [ConnectionSessionEndReason.userDisconnected, .acquisitionFailed, .superseded, .accountSignedOut, .unexpectedTermination] {
            session.endReason = reason
            XCTAssertFalse(session.needsStopReview)
        }
    }

    /// `recordedDistanceKilometers` が正常差分と境界値（欠落・非有限・負値・逆転）を正しく判定します。
    ///
    /// 責務: 0km境界・正常差分を有効とし、片側欠落・NaN/Infinity・負の開始値・終了逆転で `nil` を返すことを確認します。
    func testRecordedDistanceKilometersValidatesBoundsAndNonFiniteValues() {
        var session = ConnectionSession(accountIdentifier: "account")
        XCTAssertNil(session.recordedDistanceKilometers)

        session.startingOdometerKilometers = 100
        XCTAssertNil(session.recordedDistanceKilometers)

        session.endingOdometerKilometers = 125.5
        XCTAssertEqual(session.recordedDistanceKilometers, 25.5)

        session.startingOdometerKilometers = 0
        session.endingOdometerKilometers = 0
        XCTAssertEqual(session.recordedDistanceKilometers, 0)

        session.startingOdometerKilometers = 50
        session.endingOdometerKilometers = 49.9
        XCTAssertNil(session.recordedDistanceKilometers)

        session.startingOdometerKilometers = -1
        session.endingOdometerKilometers = 10
        XCTAssertNil(session.recordedDistanceKilometers)

        session.startingOdometerKilometers = .nan
        session.endingOdometerKilometers = 10
        XCTAssertNil(session.recordedDistanceKilometers)

        session.startingOdometerKilometers = 10
        session.endingOdometerKilometers = .infinity
        XCTAssertNil(session.recordedDistanceKilometers)
    }
}
