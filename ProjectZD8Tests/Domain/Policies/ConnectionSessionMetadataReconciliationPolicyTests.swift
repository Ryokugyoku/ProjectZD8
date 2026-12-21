import Foundation
import XCTest
@testable import ProjectZD8

/// `ConnectionSessionMetadataReconciliationPolicy` のメタデータ互換性・車両競合解決・停止確認単調マージを検証します。
final class ConnectionSessionMetadataReconciliationPolicyTests: XCTestCase {
    private static let vehicleA = ConnectionSessionVehicle(
        id: VehicleID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!),
        name: "BRZ",
        displayIdentifier: "ZD8-A"
    )
    private static let vehicleB = ConnectionSessionVehicle(
        id: VehicleID(rawValue: UUID(uuidString: "ffffffff-0000-0000-0000-000000000002")!),
        name: "GR86",
        displayIdentifier: "ZN8-B"
    )

    /// `stopReviewDecision` が全 4 パターンで `.userInitiated` へ単調増加マージされることを検証します。
    ///
    /// 責務: `nil/nil`、`nil/.userInitiated`、`.userInitiated/nil`、`.userInitiated/.userInitiated` の収束を確認します。
    func testReconcileMonotonicallyMergesStopReviewDecision() {
        let baseDate = Date(timeIntervalSince1970: 1_000)

        let bothNil = ConnectionSessionMetadataReconciliationPolicy.reconcile(
            existing: makeSession(startedAt: baseDate, stopReviewDecision: nil),
            transferred: makeSession(startedAt: baseDate, stopReviewDecision: nil)
        )
        XCTAssertNil(bothNil.stopReviewDecision)

        let localNilRemoteReviewed = ConnectionSessionMetadataReconciliationPolicy.reconcile(
            existing: makeSession(startedAt: baseDate, stopReviewDecision: nil),
            transferred: makeSession(startedAt: baseDate, stopReviewDecision: .userInitiated)
        )
        XCTAssertEqual(localNilRemoteReviewed.stopReviewDecision, .userInitiated)

        let localReviewedRemoteNil = ConnectionSessionMetadataReconciliationPolicy.reconcile(
            existing: makeSession(startedAt: baseDate, stopReviewDecision: .userInitiated),
            transferred: makeSession(startedAt: baseDate, stopReviewDecision: nil)
        )
        XCTAssertEqual(localReviewedRemoteNil.stopReviewDecision, .userInitiated)

        let bothReviewed = ConnectionSessionMetadataReconciliationPolicy.reconcile(
            existing: makeSession(startedAt: baseDate, stopReviewDecision: .userInitiated),
            transferred: makeSession(startedAt: baseDate, stopReviewDecision: .userInitiated)
        )
        XCTAssertEqual(bothReviewed.stopReviewDecision, .userInitiated)
    }

    /// 車両更新日時 LWW・片側設定・UUID 辞書順タイブレークと停止確認同時発生時の収束を検証します。
    ///
    /// 責務: リモート車両が新しい場合でもローカルの停止確認を保持しつつ新車両を採用し、同車両・同時刻タイブレークも決定的に解決することを確認します。
    func testReconcileResolvesVehicleLWWAndTieBreakWhilePreservingStopReview() {
        let older = Date(timeIntervalSince1970: 2_000)
        let newer = Date(timeIntervalSince1970: 3_000)
        let id = ConnectionSessionID()

        let local = makeSession(
            id: id,
            stopReviewDecision: .userInitiated,
            vehicle: Self.vehicleA,
            vehicleUpdatedAt: older
        )
        let remote = makeSession(
            id: id,
            stopReviewDecision: nil,
            vehicle: Self.vehicleB,
            vehicleUpdatedAt: newer
        )
        let reconciled = ConnectionSessionMetadataReconciliationPolicy.reconcile(existing: local, transferred: remote)
        XCTAssertEqual(reconciled.vehicle, Self.vehicleB)
        XCTAssertEqual(reconciled.vehicleUpdatedAt, newer)
        XCTAssertEqual(reconciled.stopReviewDecision, .userInitiated)

        let tieLocal = makeSession(id: id, vehicle: Self.vehicleA, vehicleUpdatedAt: newer)
        let tieRemote = makeSession(id: id, vehicle: Self.vehicleB, vehicleUpdatedAt: newer)
        let tieWinner = ConnectionSessionMetadataReconciliationPolicy.reconcileVehicle(
            existing: tieLocal,
            transferred: tieRemote
        )
        XCTAssertEqual(tieWinner.vehicle, Self.vehicleB)
        XCTAssertEqual(tieWinner.vehicleUpdatedAt, newer)

        let dateOnlyRemote = makeSession(id: id, vehicle: nil, vehicleUpdatedAt: newer)
        let dateOnlyLocal = makeSession(id: id, vehicle: nil, vehicleUpdatedAt: older)
        XCTAssertEqual(
            ConnectionSessionMetadataReconciliationPolicy.reconcileVehicle(
                existing: dateOnlyLocal,
                transferred: dateOnlyRemote
            ).vehicleUpdatedAt,
            newer
        )
    }

    /// `shouldPublishUpdatedVehicle` が片側保持・同等車両・LWW・タイブレークで正しい再公開要否を返すことを検証します。
    ///
    /// 責務: ローカル優位時のみ `true`、同等またはリモート優位・両方 `nil` 時は `false` を返すことを確認します。
    func testShouldPublishUpdatedVehicleDecisions() {
        let older = Date(timeIntervalSince1970: 2_000)
        let newer = Date(timeIntervalSince1970: 3_000)

        XCTAssertTrue(
            ConnectionSessionMetadataReconciliationPolicy.shouldPublishUpdatedVehicle(
                local: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: older),
                remote: makeSession(vehicle: nil, vehicleUpdatedAt: nil)
            )
        )
        XCTAssertFalse(
            ConnectionSessionMetadataReconciliationPolicy.shouldPublishUpdatedVehicle(
                local: makeSession(vehicle: nil, vehicleUpdatedAt: nil),
                remote: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: older)
            )
        )
        XCTAssertFalse(
            ConnectionSessionMetadataReconciliationPolicy.shouldPublishUpdatedVehicle(
                local: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: newer),
                remote: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: older)
            )
        )
        XCTAssertFalse(
            ConnectionSessionMetadataReconciliationPolicy.shouldPublishUpdatedVehicle(
                local: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: older),
                remote: makeSession(vehicle: Self.vehicleB, vehicleUpdatedAt: newer)
            )
        )
        XCTAssertTrue(
            ConnectionSessionMetadataReconciliationPolicy.shouldPublishUpdatedVehicle(
                local: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: newer),
                remote: makeSession(vehicle: Self.vehicleB, vehicleUpdatedAt: older)
            )
        )
        XCTAssertTrue(
            ConnectionSessionMetadataReconciliationPolicy.shouldPublishUpdatedVehicle(
                local: makeSession(vehicle: Self.vehicleB, vehicleUpdatedAt: nil),
                remote: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: nil)
            )
        )
    }

    /// `reconcile` の欠落付帯メタデータ補完と `areCompatibleArchivedMetadata` の境界を検証します。
    ///
    /// 責務: 欠落時の補完、VIN 大文字小文字無視一致、終了理由やオドメータ不一致の非互換検出を確認します。
    func testReconcileComplementsOptionalsAndCompatibilityCheckDetectsMismatches() {
        let id = ConnectionSessionID()
        let baseLocal = makeSession(id: id, observedVIN: "jf1zd8a11p9000001")
        var remote = makeSession(id: id, observedVIN: "JF1ZD8A11P9000001")
        remote.acquisitionDevice = ConnectionSessionAcquisitionDevice(platform: .iPhone, name: "iPhone")
        remote.startingOdometerKilometers = 1_000
        remote.endingOdometerKilometers = 1_050
        remote.distanceSourceModelCode = "ZD8"

        XCTAssertTrue(ConnectionSessionMetadataReconciliationPolicy.areCompatibleArchivedMetadata(baseLocal, remote))
        let complemented = ConnectionSessionMetadataReconciliationPolicy.reconcile(
            existing: baseLocal,
            transferred: remote
        )
        XCTAssertEqual(complemented.acquisitionDevice, remote.acquisitionDevice)
        XCTAssertEqual(complemented.startingOdometerKilometers, 1_000)
        XCTAssertEqual(complemented.endingOdometerKilometers, 1_050)
        XCTAssertEqual(complemented.distanceSourceModelCode, "ZD8")

        var differentReason = remote
        differentReason.endReason = .userDisconnected
        XCTAssertFalse(
            ConnectionSessionMetadataReconciliationPolicy.areCompatibleArchivedMetadata(baseLocal, differentReason)
        )

        var differentOdometer = remote
        var localWithOdometer = baseLocal
        localWithOdometer.startingOdometerKilometers = 999
        differentOdometer.startingOdometerKilometers = 1_000
        XCTAssertFalse(
            ConnectionSessionMetadataReconciliationPolicy.areCompatibleArchivedMetadata(
                localWithOdometer,
                differentOdometer
            )
        )
    }

    /// 検証用セッションを生成します。
    ///
    /// 責務: 停止確認・車両・更新日時のみ差し替えた終了済みセッションを返します。
    private func makeSession(
        id: ConnectionSessionID = ConnectionSessionID(),
        startedAt: Date = Date(timeIntervalSince1970: 1_000),
        stopReviewDecision: ConnectionSessionStopReviewDecision? = nil,
        vehicle: ConnectionSessionVehicle? = nil,
        vehicleUpdatedAt: Date? = nil,
        observedVIN: String? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            id: id,
            accountIdentifier: "account-a",
            startedAt: startedAt,
            vehicle: vehicle,
            observedVIN: observedVIN,
            vehicleUpdatedAt: vehicleUpdatedAt
        )
        session.endedAt = startedAt.addingTimeInterval(60)
        session.endReason = .vehicleNoResponse
        session.stopReviewDecision = stopReviewDecision
        return session
    }
}
