import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 接続履歴サマリー集計と検索クエリ絞り込みロジックを検証します。
@MainActor
final class ConnectionHistorySummaryMetricsTests: XCTestCase {
    /// 接続中セッションを除外し、全件の走行距離が未記録の場合は `nil` として `0 km` に潰さないことを検証します。
    ///
    /// 責務: `recordedDistanceKilometers == nil` のみで集計したとき `totalRecordedDistanceKilometers` が `nil` になることを確認します。
    func testMetricsPreserveNilDistanceWhenNoDistanceRecordedAndIgnoreActiveSessions() {
        let active = makeSession(startedAt: 100, duration: nil, reason: nil)
        let closedWithoutDistance = makeSession(
            startedAt: 200,
            duration: 90,
            reason: .connectionLost
        )

        let metrics = ConnectionHistorySummaryMetrics(sessions: [active, closedWithoutDistance])

        XCTAssertEqual(metrics.sessionCount, 1)
        XCTAssertEqual(metrics.totalDuration, 90)
        XCTAssertNil(metrics.totalRecordedDistanceKilometers)
        XCTAssertEqual(metrics.distanceRecordedSessionCount, 0)
        XCTAssertTrue(metrics.hasMissingDistanceRecords)
        XCTAssertEqual(metrics.attentionCount, 1)
    }

    /// 記録ありと未記録が混在するときは記録あり分の距離だけ合算し、未記録混在フラグを立てます。
    ///
    /// 責務: 一部未記録の混在集合および全件記録済み集合の距離集計と `hasMissingDistanceRecords` を確認します。
    func testMetricsAggregateMixedAndFullDistanceRecords() {
        let withDistance = makeSession(startedAt: 100, duration: 120, reason: .userDisconnected, distance: (1_000, 1_012.5))
        let withoutDistance = makeSession(startedAt: 300, duration: 60, reason: .userDisconnected)
        let secondWithDistance = makeSession(startedAt: 400, duration: 180, reason: .vehicleNoResponse, distance: (2_000, 2_007.5))

        let mixed = ConnectionHistorySummaryMetrics(sessions: [withDistance, withoutDistance])
        XCTAssertEqual(mixed.sessionCount, 2)
        XCTAssertEqual(mixed.totalDuration, 180)
        XCTAssertEqual(mixed.totalRecordedDistanceKilometers ?? -.infinity, 12.5, accuracy: 0.000_1)
        XCTAssertEqual(mixed.distanceRecordedSessionCount, 1)
        XCTAssertTrue(mixed.hasMissingDistanceRecords)
        XCTAssertEqual(mixed.attentionCount, 0)

        let full = ConnectionHistorySummaryMetrics(sessions: [withDistance, secondWithDistance])
        XCTAssertEqual(full.sessionCount, 2)
        XCTAssertEqual(full.totalRecordedDistanceKilometers ?? -.infinity, 20.0, accuracy: 0.000_1)
        XCTAssertEqual(full.distanceRecordedSessionCount, 2)
        XCTAssertFalse(full.hasMissingDistanceRecords)
        XCTAssertEqual(full.attentionCount, 1)
    }

    /// 今月サマリーは基準日と同じ年月のセッションだけを集計します。
    ///
    /// 責務: 前月・翌月・前年同月のセッションを除外して基準月のみ集計することを確認します。
    func testCurrentMonthFiltersToSameYearAndMonth() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let reference = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12)))
        let sameMonth = makeSession(
            startedAt: try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 9))).timeIntervalSince1970,
            duration: 300,
            reason: .userDisconnected,
            distance: (100, 110)
        )
        let previousMonth = makeSession(
            startedAt: try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 5, day: 31, hour: 23))).timeIntervalSince1970,
            duration: 600,
            reason: .userDisconnected
        )
        let previousYearSameMonth = makeSession(
            startedAt: try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 6, day: 15, hour: 12))).timeIntervalSince1970,
            duration: 900,
            reason: .userDisconnected
        )

        let metrics = ConnectionHistorySummaryMetrics.currentMonth(
            from: [sameMonth, previousMonth, previousYearSameMonth],
            referenceDate: reference,
            calendar: calendar
        )

        XCTAssertEqual(metrics.sessionCount, 1)
        XCTAssertEqual(metrics.totalDuration, 300)
        XCTAssertEqual(metrics.totalRecordedDistanceKilometers ?? -.infinity, 10.0, accuracy: 0.000_1)
    }

    /// 検索クエリが空または空白のみなら全件を返し、非空なら車両名・識別値・VIN・端末名・短縮IDに大小文字無視で一致します。
    ///
    /// 責務: `filter(_:matchingQuery:)` と `filterGroups(_:matchingQuery:)` の全検索対象パターンを確認します。
    func testFilterMatchesAllSearchableFieldsAndGroups() {
        let fixedID = ConnectionSessionID(rawValue: UUID(uuidString: "A1B2C3D4-0000-0000-0000-000000000001")!)
        let vehicleA = ConnectionSessionVehicle(id: VehicleID(), name: "Subaru BRZ", displayIdentifier: "PLATE-86")
        let vehicleB = ConnectionSessionVehicle(id: VehicleID(), name: "Toyota GR86", displayIdentifier: "ZN8-99")
        let s1 = makeSession(
            id: fixedID,
            startedAt: 100,
            duration: 60,
            reason: .userDisconnected,
            vehicle: vehicleA,
            observedVIN: "JF1ZD8XYZ00011122",
            deviceName: "Ryoku-iPhone"
        )
        let s2 = makeSession(
            startedAt: 200,
            duration: 60,
            reason: .userDisconnected,
            vehicle: vehicleB,
            observedVIN: "JF1ZN8ABC99988877",
            deviceName: "Test-MacBook"
        )
        let sessions = [s1, s2]

        XCTAssertEqual(ConnectionHistorySummaryMetrics.filter(sessions, matchingQuery: "  \n ").map(\.id), [s1.id, s2.id])
        XCTAssertEqual(ConnectionHistorySummaryMetrics.filter(sessions, matchingQuery: " brz ").map(\.id), [s1.id])
        XCTAssertEqual(ConnectionHistorySummaryMetrics.filter(sessions, matchingQuery: "plate-86").map(\.id), [s1.id])
        XCTAssertEqual(ConnectionHistorySummaryMetrics.filter(sessions, matchingQuery: "zd8xyz").map(\.id), [s1.id])
        XCTAssertEqual(ConnectionHistorySummaryMetrics.filter(sessions, matchingQuery: "macbook").map(\.id), [s2.id])
        XCTAssertEqual(ConnectionHistorySummaryMetrics.filter(sessions, matchingQuery: "a1b2c3d4").map(\.id), [s1.id])
        XCTAssertTrue(ConnectionHistorySummaryMetrics.filter(sessions, matchingQuery: "not-matched").isEmpty)

        let groups = [
            ConnectionHistoryVehicleGroup(id: .registered(vehicleA.id), vehicle: vehicleA, sessions: [s1]),
            ConnectionHistoryVehicleGroup(id: .registered(vehicleB.id), vehicle: vehicleB, sessions: [s2]),
        ]
        XCTAssertEqual(ConnectionHistorySummaryMetrics.filterGroups(groups, matchingQuery: "").count, 2)
        let filteredGroups = ConnectionHistorySummaryMetrics.filterGroups(groups, matchingQuery: "gr86")
        XCTAssertEqual(filteredGroups.map(\.id), [.registered(vehicleB.id)])
        XCTAssertEqual(filteredGroups.first?.sessions.map(\.id), [s2.id])
    }

    /// 検証用セッションを生成します。
    ///
    /// 責務: 終了日時・走行距離・検索対象フィールドを任意に指定したセッションを返します。
    private func makeSession(
        id: ConnectionSessionID = ConnectionSessionID(),
        startedAt: TimeInterval,
        duration: TimeInterval?,
        reason: ConnectionSessionEndReason?,
        vehicle: ConnectionSessionVehicle? = nil,
        observedVIN: String? = nil,
        deviceName: String? = nil,
        distance: (Double, Double)? = nil
    ) -> ConnectionSession {
        let start = Date(timeIntervalSince1970: startedAt)
        var session = ConnectionSession(
            id: id,
            accountIdentifier: "account",
            startedAt: start,
            vehicle: vehicle,
            acquisitionDevice: deviceName.map { ConnectionSessionAcquisitionDevice(platform: .iPhone, name: $0) },
            observedVIN: observedVIN
        )
        if let duration {
            session.endedAt = start.addingTimeInterval(duration)
        }
        session.endReason = reason
        if let distance {
            session.startingOdometerKilometers = distance.0
            session.endingOdometerKilometers = distance.1
        }
        return session
    }
}
