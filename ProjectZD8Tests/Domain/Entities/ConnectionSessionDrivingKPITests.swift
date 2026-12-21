import Foundation
import XCTest
@testable import ProjectZD8

/// `ConnectionSessionDrivingKPI` の値正規化・`hasAnyMetric`・JSON復号および `ConnectionSession` 後方互換を検証します。
final class ConnectionSessionDrivingKPITests: XCTestCase {
    /// `init` が非有限値（`NaN`, `infinity`, `-infinity`）を `nil` へ正規化し、負の有限温度を保持することを検証します。
    ///
    /// 責務: 氷点下温度や `0` を壊さず非有限値だけを除去する値型不変条件を確認します。
    func testInitNormalizesNonFiniteValuesAndPreservesNegativeTemperatures() {
        let computedAt = Date(timeIntervalSince1970: 1_700_000_000)

        let nonFinite = ConnectionSessionDrivingKPI(
            maxRPM: .nan,
            maxSpeedKilometersPerHour: .infinity,
            maxOilTemperatureCelsius: -.infinity,
            maxCoolantTemperatureCelsius: .signalingNaN,
            computedAt: computedAt
        )
        XCTAssertNil(nonFinite.maxRPM)
        XCTAssertNil(nonFinite.maxSpeedKilometersPerHour)
        XCTAssertNil(nonFinite.maxOilTemperatureCelsius)
        XCTAssertNil(nonFinite.maxCoolantTemperatureCelsius)
        XCTAssertEqual(nonFinite.computedAt, computedAt)
        XCTAssertFalse(nonFinite.hasAnyMetric)

        let subZeroAndZero = ConnectionSessionDrivingKPI(
            maxRPM: 0,
            maxSpeedKilometersPerHour: 0,
            maxOilTemperatureCelsius: -40,
            maxCoolantTemperatureCelsius: -12.5,
            computedAt: computedAt
        )
        XCTAssertEqual(subZeroAndZero.maxRPM, 0)
        XCTAssertEqual(subZeroAndZero.maxSpeedKilometersPerHour, 0)
        XCTAssertEqual(subZeroAndZero.maxOilTemperatureCelsius, -40)
        XCTAssertEqual(subZeroAndZero.maxCoolantTemperatureCelsius, -12.5)
        XCTAssertTrue(subZeroAndZero.hasAnyMetric)
    }

    /// `hasAnyMetric` が4指標それぞれ単独保持時も `true`、全 `nil` 時のみ `false` となることを検証します。
    ///
    /// 責務: 4指標の論理和判定に抜けや短絡不備がないことを確認します。
    func testHasAnyMetricReflectsPresenceOfEachMetric() {
        let computedAt = Date(timeIntervalSince1970: 100)
        XCTAssertFalse(ConnectionSessionDrivingKPI(computedAt: computedAt).hasAnyMetric)
        XCTAssertTrue(ConnectionSessionDrivingKPI(maxRPM: 1_500, computedAt: computedAt).hasAnyMetric)
        XCTAssertTrue(ConnectionSessionDrivingKPI(maxSpeedKilometersPerHour: 60, computedAt: computedAt).hasAnyMetric)
        XCTAssertTrue(ConnectionSessionDrivingKPI(maxOilTemperatureCelsius: 90, computedAt: computedAt).hasAnyMetric)
        XCTAssertTrue(ConnectionSessionDrivingKPI(maxCoolantTemperatureCelsius: 85, computedAt: computedAt).hasAnyMetric)
    }

    /// `init(from:)` がJSON復号経路でも非有限値を `nil` へ正規化し、部分キーおよび欠落必須キーを適切に扱うことを検証します。
    ///
    /// 責務: 外部JSONに `NaN` / `Infinity` 文字列が含まれても安全に `nil` 化され、`computedAt` 欠落時は失敗することを確認します。
    func testDecodeFromJSONNormalizesNonFiniteStringsAndRequiresComputedAt() throws {
        let json = """
        {
            "maxRPM": "NaN",
            "maxSpeedKilometersPerHour": "Infinity",
            "maxOilTemperatureCelsius": "-Infinity",
            "maxCoolantTemperatureCelsius": -25.5,
            "computedAt": 1234.5
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity",
            negativeInfinity: "-Infinity",
            nan: "NaN"
        )

        let decoded = try decoder.decode(ConnectionSessionDrivingKPI.self, from: Data(json.utf8))

        XCTAssertNil(decoded.maxRPM)
        XCTAssertNil(decoded.maxSpeedKilometersPerHour)
        XCTAssertNil(decoded.maxOilTemperatureCelsius)
        XCTAssertEqual(decoded.maxCoolantTemperatureCelsius, -25.5)
        XCTAssertEqual(decoded.computedAt, Date(timeIntervalSince1970: 1234.5))
        XCTAssertTrue(decoded.hasAnyMetric)

        let missingComputedAt = #"{"maxRPM": 4500}"#
        XCTAssertThrowsError(try decoder.decode(ConnectionSessionDrivingKPI.self, from: Data(missingComputedAt.utf8)))
    }

    /// `ConnectionSession` が `drivingKPI` キー欠落の旧JSONから `nil` として後方互換復号でき、保持時は往復一致することを検証します。
    ///
    /// 責務: 旧アプリが生成したCloudKitメタデータJSONの復号互換性と新形式のJSON往復不変性を確認します。
    func testConnectionSessionDecodesLegacyJSONWithoutDrivingKPIAndRoundTripsWithKPI() throws {
        let kpi = ConnectionSessionDrivingKPI(
            maxRPM: 7_200,
            maxSpeedKilometersPerHour: 112.5,
            maxOilTemperatureCelsius: 118,
            maxCoolantTemperatureCelsius: 96.5,
            computedAt: Date(timeIntervalSince1970: 2_000)
        )
        var session = ConnectionSession(
            accountIdentifier: "account-1",
            startedAt: Date(timeIntervalSince1970: 1_000),
            drivingKPI: kpi
        )
        session.endedAt = Date(timeIntervalSince1970: 1_500)
        session.endReason = .userDisconnected

        let encoded = try JSONEncoder().encode(session)
        let roundTripped = try JSONDecoder().decode(ConnectionSession.self, from: encoded)
        XCTAssertEqual(roundTripped, session)

        var legacyObject = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyObject.removeValue(forKey: "drivingKPI")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let decodedLegacy = try JSONDecoder().decode(ConnectionSession.self, from: legacyData)

        XCTAssertNil(decodedLegacy.drivingKPI)
        XCTAssertEqual(decodedLegacy.id, session.id)
        XCTAssertEqual(decodedLegacy.accountIdentifier, session.accountIdentifier)
        XCTAssertEqual(decodedLegacy.endedAt, session.endedAt)
        XCTAssertEqual(decodedLegacy.endReason, .userDisconnected)
    }
}
