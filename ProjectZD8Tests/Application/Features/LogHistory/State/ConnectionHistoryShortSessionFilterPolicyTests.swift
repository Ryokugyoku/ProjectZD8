import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 短時間・短距離セッション絞り込みポリシーと状態連動を検証します。
@MainActor
final class ConnectionHistoryShortSessionFilterPolicyTests: XCTestCase {
    /// テストで共有する判定ポリシーです。
    private let policy = ConnectionHistoryShortSessionFilterPolicy()
    /// テスト基準となる開始時刻です。
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 記録時間120秒未満・120秒ちょうどの境界値判定を検証します。
    ///
    /// 責務: 119.9秒は短時間として非表示対象、120.0秒かつ距離0.5km以上は表示対象になることを確認します。
    func testDurationBoundaryAt120Seconds() {
        let justBelow = makeSession(duration: 119.9, startOdometer: 100.0, endOdometer: 105.0)
        let exactBoundary = makeSession(duration: 120.0, startOdometer: 100.0, endOdometer: 100.5)
        let longNilDistance = makeSession(duration: 120.0, startOdometer: nil, endOdometer: nil)

        XCTAssertTrue(policy.isShortSession(justBelow))
        XCTAssertFalse(policy.isShortSession(exactBoundary))
        XCTAssertFalse(policy.isShortSession(longNilDistance))
    }

    /// 記録距離0.5km未満・0.5kmちょうどの境界値判定を検証します。
    ///
    /// 責務: 2分以上でも距離が0.49kmや0.0kmなら短距離として除外し、0.5kmちょうどは維持することを確認します。
    func testDistanceBoundaryAtHalfKilometer() {
        let zeroDistance = makeSession(duration: 300.0, startOdometer: 100.0, endOdometer: 100.0)
        let justBelow = makeSession(duration: 300.0, startOdometer: 100.0, endOdometer: 100.49)
        let exactBoundary = makeSession(duration: 300.0, startOdometer: 100.0, endOdometer: 100.5)

        XCTAssertTrue(policy.isShortSession(zeroDistance))
        XCTAssertTrue(policy.isShortSession(justBelow))
        XCTAssertFalse(policy.isShortSession(exactBoundary))
    }

    /// 距離未取得（`nil`）の長時間走行を誤って非表示にしないことを検証します。
    ///
    /// 責務: オドメーター未取得または逆転で距離が `nil` の場合、時間条件のみが適用されることを確認します。
    func testNilDistanceDoesNotHideSufficientDurationSession() {
        let nilDistanceLong = makeSession(duration: 180.0, startOdometer: nil, endOdometer: nil)
        let partialOdometerLong = makeSession(duration: 180.0, startOdometer: 100.0, endOdometer: nil)
        let reversedOdometerLong = makeSession(duration: 180.0, startOdometer: 100.0, endOdometer: 99.0)
        let nilDistanceShort = makeSession(duration: 119.0, startOdometer: nil, endOdometer: nil)

        XCTAssertNil(nilDistanceLong.recordedDistanceKilometers)
        XCTAssertNil(reversedOdometerLong.recordedDistanceKilometers)
        XCTAssertFalse(policy.isShortSession(nilDistanceLong))
        XCTAssertFalse(policy.isShortSession(partialOdometerLong))
        XCTAssertFalse(policy.isShortSession(reversedOdometerLong))
        XCTAssertTrue(policy.isShortSession(nilDistanceShort))
    }

    /// 未終了セッションや終了時刻逆転の防御的境界を検証します。
    ///
    /// 責務: `endedAt == nil` は除外対象にせず、時刻逆転時は経過0秒として短時間扱いになることを確認します。
    func testActiveAndReversedTimestampDefense() {
        let activeSession = makeSession(duration: nil, startOdometer: 100.0, endOdometer: 100.1)
        let reversedTimeSession = makeSession(duration: -30.0, startOdometer: 100.0, endOdometer: 105.0)

        XCTAssertFalse(policy.isShortSession(activeSession))
        XCTAssertTrue(policy.isShortSession(reversedTimeSession))
    }

    /// `hiddenCount(in:)` が短時間・短距離セッションのみを正確に数えることを検証します。
    ///
    /// 責務: 空配列および混在配列に対して非表示件数が一致することを確認します。
    func testHiddenCountAggregatesMatchingSessions() {
        XCTAssertEqual(policy.hiddenCount(in: []), 0)

        let sessions = [
            makeSession(duration: 60.0, startOdometer: 10.0, endOdometer: 12.0),
            makeSession(duration: 300.0, startOdometer: 10.0, endOdometer: 10.2),
            makeSession(duration: 300.0, startOdometer: nil, endOdometer: nil),
            makeSession(duration: 120.0, startOdometer: 10.0, endOdometer: 10.5),
            makeSession(duration: nil, startOdometer: nil, endOdometer: nil)
        ]

        XCTAssertEqual(policy.hiddenCount(in: sessions), 2)
    }

    /// `ConnectionHistoryState` のフィルタ有効フラグ・絞り込み一覧・非表示件数との連動を検証します。
    ///
    /// 責務: フィルタOFF時は全件表示かつ非表示件数0、ON時は他フィルタ適用後の短時間ログのみ除外して件数を返すことを確認します。
    func testStateFilterIntegrationAndHiddenCount() {
        let vehicle = ConnectionSessionVehicle(
            id: VehicleID(),
            name: "BRZ",
            displayIdentifier: "ZD8"
        )
        let groupID = ConnectionHistoryVehicleGroupID.registered(vehicle.id)
        let shortUser = makeSession(
            duration: 90.0,
            startOdometer: nil,
            endOdometer: nil,
            endReason: .userDisconnected,
            vehicle: vehicle
        )
        let shortLost = makeSession(
            duration: 300.0,
            startOdometer: 50.0,
            endOdometer: 50.3,
            endReason: .connectionLost,
            vehicle: vehicle
        )
        let longNilDistance = makeSession(
            duration: 600.0,
            startOdometer: nil,
            endOdometer: nil,
            endReason: .userDisconnected,
            vehicle: vehicle
        )
        var state = ConnectionHistoryState(
            phase: .loaded,
            sessions: [shortUser, shortLost, longNilDistance],
            hidesShortSessions: false
        )

        XCTAssertFalse(state.hasActiveFilters)
        XCTAssertEqual(state.hiddenShortSessionCount(for: groupID), 0)
        XCTAssertEqual(state.filteredSessions(for: groupID).count, 3)

        state.hidesShortSessions = true
        XCTAssertTrue(state.hasActiveFilters)
        XCTAssertEqual(state.hiddenShortSessionCount(for: groupID), 2)
        XCTAssertEqual(state.filteredSessions(for: groupID).map(\.id), [longNilDistance.id])

        state.endReasonFilter = .userDisconnected
        XCTAssertEqual(state.hiddenShortSessionCount(for: groupID), 1)
        XCTAssertEqual(state.filteredSessions(for: groupID).map(\.id), [longNilDistance.id])
    }

    /// 検証用の接続セッションを生成します。
    ///
    /// 責務: 記録時間・オドメーター・終了理由・車両情報を指定したテスト用セッションを返します。
    /// - Parameters:
    ///   - duration: 開始からの経過秒数。`nil` の場合は未終了セッションとして扱います。
    ///   - startOdometer: 開始時累積走行距離（km）。
    ///   - endOdometer: 終了時累積走行距離（km）。
    ///   - endReason: セッション終了理由。
    ///   - vehicle: 関連付ける車両表示情報。
    /// - Returns: 条件に応じた接続セッション。
    private func makeSession(
        duration: TimeInterval?,
        startOdometer: Double?,
        endOdometer: Double?,
        endReason: ConnectionSessionEndReason = .userDisconnected,
        vehicle: ConnectionSessionVehicle? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account-1",
            startedAt: baseDate,
            vehicle: vehicle
        )
        if let duration {
            session.endedAt = baseDate.addingTimeInterval(duration)
            session.endReason = endReason
        }
        session.startingOdometerKilometers = startOdometer
        session.endingOdometerKilometers = endOdometer
        return session
    }
}
