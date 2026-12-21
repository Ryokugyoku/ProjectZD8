import Foundation
import XCTest
@testable import ProjectZD8

/// `ConnectionSessionMetadataReconciliationPolicy` の走行KPI非破壊マージ規則と互換性許容を検証します。
final class ConnectionSessionMetadataReconciliationPolicyDrivingKPITests: XCTestCase {
    /// `reconcileDrivingKPI` が両方 `nil`・片側のみ保持・両方部分保持の全組合せで非破壊補完することを検証します。
    ///
    /// 責務: `nil` 補完・既存値維持・`computedAt` 最大値採用および補完時の可換性を確認します。
    func testReconcileDrivingKPICoversNilSingleAndPartialCombinations() {
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 2_000)

        XCTAssertNil(ConnectionSessionMetadataReconciliationPolicy.reconcileDrivingKPI(existing: nil, transferred: nil))

        let localOnly = ConnectionSessionDrivingKPI(maxRPM: 6_500, computedAt: older)
        XCTAssertEqual(
            ConnectionSessionMetadataReconciliationPolicy.reconcileDrivingKPI(existing: localOnly, transferred: nil),
            localOnly
        )
        XCTAssertEqual(
            ConnectionSessionMetadataReconciliationPolicy.reconcileDrivingKPI(existing: nil, transferred: localOnly),
            localOnly
        )

        let left = ConnectionSessionDrivingKPI(
            maxRPM: 6_200,
            maxOilTemperatureCelsius: -5,
            computedAt: older
        )
        let right = ConnectionSessionDrivingKPI(
            maxSpeedKilometersPerHour: 118,
            maxCoolantTemperatureCelsius: 94,
            computedAt: newer
        )
        let mergedLR = ConnectionSessionMetadataReconciliationPolicy.reconcileDrivingKPI(existing: left, transferred: right)
        let mergedRL = ConnectionSessionMetadataReconciliationPolicy.reconcileDrivingKPI(existing: right, transferred: left)

        let expected = ConnectionSessionDrivingKPI(
            maxRPM: 6_200,
            maxSpeedKilometersPerHour: 118,
            maxOilTemperatureCelsius: -5,
            maxCoolantTemperatureCelsius: 94,
            computedAt: newer
        )
        XCTAssertEqual(mergedLR, expected)
        XCTAssertEqual(mergedRL, expected)
    }

    /// 両側が異なる同一指標値を保持する場合に既存値（`existing`）が破壊されず `computedAt` は最大になることを検証します。
    ///
    /// 責務: 既存取得済み指標を転送値で消さない非破壊補完規則を確認します。
    func testReconcilePreservesExistingMetricsWhenBothSidesHaveValues() {
        let baseDate = Date(timeIntervalSince1970: 100)
        let id = ConnectionSessionID()
        let existingKPI = ConnectionSessionDrivingKPI(
            maxRPM: 6_800,
            maxSpeedKilometersPerHour: 120,
            maxOilTemperatureCelsius: 110,
            maxCoolantTemperatureCelsius: 92,
            computedAt: Date(timeIntervalSince1970: 500)
        )
        let transferredKPI = ConnectionSessionDrivingKPI(
            maxRPM: 5_000,
            maxSpeedKilometersPerHour: 90,
            maxOilTemperatureCelsius: 95,
            maxCoolantTemperatureCelsius: 88,
            computedAt: Date(timeIntervalSince1970: 800)
        )

        let existing = makeEndedSession(id: id, startedAt: baseDate, drivingKPI: existingKPI)
        let transferred = makeEndedSession(id: id, startedAt: baseDate, drivingKPI: transferredKPI)

        let reconciled = ConnectionSessionMetadataReconciliationPolicy.reconcile(
            existing: existing,
            transferred: transferred
        )

        XCTAssertEqual(
            reconciled.drivingKPI,
            ConnectionSessionDrivingKPI(
                maxRPM: 6_800,
                maxSpeedKilometersPerHour: 120,
                maxOilTemperatureCelsius: 110,
                maxCoolantTemperatureCelsius: 92,
                computedAt: Date(timeIntervalSince1970: 800)
            )
        )
    }

    /// `areCompatibleArchivedMetadata` が `drivingKPI` の有無や値の差異を許容することを検証します。
    ///
    /// 責務: 一方のみ集計済みやKPI値差異によって `integrityConflict` と誤判定されないことを確認します。
    func testAreCompatibleArchivedMetadataAllowsDrivingKPIDifferences() {
        let baseDate = Date(timeIntervalSince1970: 100)
        let id = ConnectionSessionID()
        let withoutKPI = makeEndedSession(id: id, startedAt: baseDate, drivingKPI: nil)
        let withKPI = makeEndedSession(
            id: id,
            startedAt: baseDate,
            drivingKPI: ConnectionSessionDrivingKPI(maxRPM: 7_000, computedAt: Date(timeIntervalSince1970: 500))
        )
        let withDifferentKPI = makeEndedSession(
            id: id,
            startedAt: baseDate,
            drivingKPI: ConnectionSessionDrivingKPI(maxSpeedKilometersPerHour: 100, computedAt: Date(timeIntervalSince1970: 900))
        )

        XCTAssertTrue(ConnectionSessionMetadataReconciliationPolicy.areCompatibleArchivedMetadata(withoutKPI, withKPI))
        XCTAssertTrue(ConnectionSessionMetadataReconciliationPolicy.areCompatibleArchivedMetadata(withKPI, withoutKPI))
        XCTAssertTrue(ConnectionSessionMetadataReconciliationPolicy.areCompatibleArchivedMetadata(withKPI, withDifferentKPI))
    }

    private func makeEndedSession(
        id: ConnectionSessionID,
        startedAt: Date,
        drivingKPI: ConnectionSessionDrivingKPI?
    ) -> ConnectionSession {
        var session = ConnectionSession(
            id: id,
            accountIdentifier: "account",
            startedAt: startedAt,
            drivingKPI: drivingKPI
        )
        session.endedAt = startedAt.addingTimeInterval(60)
        session.endReason = .userDisconnected
        return session
    }
}
