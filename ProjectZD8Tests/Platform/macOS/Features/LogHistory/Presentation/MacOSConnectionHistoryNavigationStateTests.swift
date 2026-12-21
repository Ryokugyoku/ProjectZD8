#if os(macOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// macOS 接続履歴の 2 ペイン選択状態と一時的な階層遷移を検証します。
final class MacOSConnectionHistoryNavigationStateTests: XCTestCase {
    /// 詳細表示中のセッションが削除されたとき車両セッション一覧へ戻ることを検証します。
    ///
    /// 責務: 削除済みセッション詳細の遷移だけが経路から取り除かれることを確認します。
    func testDeletedPresentedSessionReturnsToVehicleSessionList() {
        let deletedSessionID = ConnectionSessionID()
        var subject = MacOSConnectionHistoryNavigationState()
        subject.path = [
            .vehicleSessions(.unassigned),
            .sessionDetail(deletedSessionID)
        ]

        subject.returnFromDeletedSession(availableSessionIDs: [])

        XCTAssertEqual(subject.path, [.vehicleSessions(.unassigned)])
    }

    /// 詳細表示中のセッションが残っているとき現在画面を維持することを検証します。
    ///
    /// 責務: 利用可能なセッション詳細の遷移経路が変更されないことを確認します。
    func testAvailablePresentedSessionKeepsDetailRoute() {
        let availableSessionID = ConnectionSessionID()
        var subject = MacOSConnectionHistoryNavigationState()
        subject.path = [
            .vehicleSessions(.unassigned),
            .sessionDetail(availableSessionID)
        ]

        subject.returnFromDeletedSession(availableSessionIDs: [availableSessionID])

        XCTAssertEqual(
            subject.path,
            [.vehicleSessions(.unassigned), .sessionDetail(availableSessionID)]
        )
    }

    /// 車両セッション一覧の表示中は別セッションの削除で戻らないことを検証します。
    ///
    /// 責務: セッション詳細以外の現在遷移を履歴更新後も維持することを確認します。
    func testVehicleSessionListDoesNotReturnToArchiveAfterDeletion() {
        var subject = MacOSConnectionHistoryNavigationState()
        subject.path = [.vehicleSessions(.unassigned)]

        subject.returnFromDeletedSession(availableSessionIDs: [])

        XCTAssertEqual(subject.path, [.vehicleSessions(.unassigned)])
    }

    /// 初回整合時は未選択状態から表示中一覧の先頭セッションを自動選択することを検証します。
    ///
    /// 責務: `selectedSessionID` が `nil` で表示候補がある場合に先頭 ID が選ばれることを確認します。
    func testReconcileSelectsFirstVisibleSessionWhenUnselected() {
        let firstID = ConnectionSessionID()
        let secondID = ConnectionSessionID()
        var subject = MacOSConnectionHistoryNavigationState()

        subject.reconcile(
            visibleSessionIDs: [firstID, secondID],
            availableSessionIDs: [firstID, secondID]
        )

        XCTAssertEqual(subject.selectedSessionID, firstID)
    }

    /// 選択中セッションが削除または検索除外された場合は次の先頭セッションへ再選択されることを検証します。
    ///
    /// 責務: 無効になった選択 ID を維持せず、表示可能一覧の先頭へ切り替わるとともに詳細スタックも戻すことを確認します。
    func testReconcileReselectsFirstWhenSelectedSessionDisappears() {
        let removedID = ConnectionSessionID()
        let fallbackID = ConnectionSessionID()
        var subject = MacOSConnectionHistoryNavigationState()
        subject.selectSession(removedID)
        subject.path = [.vehicleSessions(.unassigned), .sessionDetail(removedID)]

        subject.reconcile(
            visibleSessionIDs: [fallbackID],
            availableSessionIDs: [fallbackID],
            availableGroupIDs: [.unassigned]
        )

        XCTAssertEqual(subject.selectedSessionID, fallbackID)
        XCTAssertEqual(subject.path, [.vehicleSessions(.unassigned)])
    }

    /// 車両別一覧または詳細の表示中に当該車両の全セッションが削除された場合はルートへ戻ることを検証します。
    ///
    /// 責務: `availableGroupIDs` からグループが消えたとき、車両一覧以降と詳細の両方が取り除かれることを確認します。
    func testReconcileReturnsToRootWhenVehicleGroupDisappears() {
        let vehicleGroup = ConnectionHistoryVehicleGroupID.registered(VehicleID())
        let sessionID = ConnectionSessionID()

        var listState = MacOSConnectionHistoryNavigationState()
        listState.path = [.vehicleSessions(vehicleGroup)]
        listState.reconcile(
            visibleSessionIDs: [],
            availableSessionIDs: [],
            availableGroupIDs: []
        )
        XCTAssertTrue(listState.path.isEmpty)

        var detailState = MacOSConnectionHistoryNavigationState()
        detailState.path = [.vehicleSessions(vehicleGroup), .sessionDetail(sessionID)]
        detailState.reconcile(
            visibleSessionIDs: [],
            availableSessionIDs: [],
            availableGroupIDs: []
        )
        XCTAssertTrue(detailState.path.isEmpty)
    }

    /// 表示可能セッションが空になった場合は選択中セッションを `nil` にクリアすることを検証します。
    ///
    /// 責務: 検索結果 0 件や全件削除時に残留選択 ID を残さないことを確認します。
    func testReconcileClearsSelectionWhenVisibleSessionsAreEmpty() {
        let id = ConnectionSessionID()
        var subject = MacOSConnectionHistoryNavigationState()
        subject.selectSession(id)

        subject.reconcile(visibleSessionIDs: [], availableSessionIDs: [])

        XCTAssertNil(subject.selectedSessionID)
    }

    /// 選択中セッションが表示候補に残っている場合は選択を維持することを検証します。
    ///
    /// 責務: 先頭以外のセッションを選択していても、表示対象に含まれる限り保持されることを確認します。
    func testReconcileKeepsExistingSelectionWhenStillVisible() {
        let firstID = ConnectionSessionID()
        let secondID = ConnectionSessionID()
        var subject = MacOSConnectionHistoryNavigationState()
        subject.selectSession(secondID)

        subject.reconcile(
            visibleSessionIDs: [firstID, secondID],
            availableSessionIDs: [firstID, secondID]
        )

        XCTAssertEqual(subject.selectedSessionID, secondID)
    }

    /// `resolvedSelectedSession` が選択中一致・フォールバック・空一覧の各分岐を正しく解決することを検証します。
    ///
    /// 責務: 選択 ID 一致優先と非一致時の先頭フォールバック・空一覧 `nil` 返却を確認します。
    func testResolvedSelectedSessionResolvesMatchFallbackAndEmpty() {
        let first = makeSession(status: .completed, vehicleName: "BRZ")
        let second = makeSession(status: .completed, vehicleName: "GR86")
        var subject = MacOSConnectionHistoryNavigationState()
        subject.selectSession(second.id)

        XCTAssertEqual(subject.resolvedSelectedSession(in: [first, second])?.id, second.id)

        subject.selectSession(ConnectionSessionID())
        XCTAssertEqual(subject.resolvedSelectedSession(in: [first, second])?.id, first.id)
        XCTAssertNil(subject.resolvedSelectedSession(in: []))
    }

    /// 検索フィルタ、表示順連結、車両未関連付け件数の純粋ヘルパーが正しく動作することを検証します。
    ///
    /// 責務: 進行中と車両別グループの検索絞り込み、表示順連結、未関連付け件数取得を確認します。
    func testFilteringAndUnassignedCountHelpers() {
        let active = makeSession(status: .connected, vehicleName: "Subaru BRZ")
        let assigned = makeSession(status: .completed, vehicleName: "Subaru BRZ")
        let unassigned = makeSession(status: .completed, vehicleName: nil)
        var state = ConnectionHistoryState()
        state.sessions = [active, assigned, unassigned]

        let filteredActive = MacOSConnectionHistoryNavigationState.filteredActiveSessions(in: state, query: "BRZ")
        let filteredGroups = MacOSConnectionHistoryNavigationState.filteredVehicleGroups(in: state, query: "BRZ")
        let visible = MacOSConnectionHistoryNavigationState.visibleSessions(
            activeSessions: filteredActive,
            vehicleGroups: filteredGroups
        )

        XCTAssertEqual(filteredActive.map(\.id), [active.id])
        XCTAssertEqual(filteredGroups.flatMap(\.sessions).map(\.id), [assigned.id])
        XCTAssertEqual(visible.map(\.id), [active.id, assigned.id])
        XCTAssertEqual(MacOSConnectionHistoryNavigationState.unassignedSessionCount(in: state), 1)

        var emptyState = ConnectionHistoryState()
        emptyState.sessions = [assigned]
        XCTAssertEqual(MacOSConnectionHistoryNavigationState.unassignedSessionCount(in: emptyState), 0)

        var nav = MacOSConnectionHistoryNavigationState()
        nav.path = [.vehicleSessions(.unassigned), .sessionDetail(assigned.id)]
        nav.returnToVehicleSessionList()
        XCTAssertEqual(nav.path, [.vehicleSessions(.unassigned)])
        nav.returnToVehicleArchive()
        XCTAssertTrue(nav.path.isEmpty)
    }

    /// 車両コンディション・性能総括ルートが登録車両グループ存在時のみ維持され、消滅時は安全にポップされることを検証します。
    ///
    /// 責務: `.vehicleCondition(VehicleID)` の有効性検証と `activeVehicleConditionID` の更新を確認します。
    func testReconcilePreservesAndPopsVehicleConditionRoute() {
        let vehicleID = VehicleID()
        let groupID = ConnectionHistoryVehicleGroupID.registered(vehicleID)
        var subject = MacOSConnectionHistoryNavigationState()
        subject.path = [.vehicleSessions(groupID), .vehicleCondition(vehicleID)]
        XCTAssertEqual(subject.activeVehicleConditionID, vehicleID)

        subject.reconcile(
            visibleSessionIDs: [],
            availableSessionIDs: [],
            availableGroupIDs: [groupID]
        )
        XCTAssertEqual(subject.path, [.vehicleSessions(groupID), .vehicleCondition(vehicleID)])
        XCTAssertEqual(subject.activeVehicleConditionID, vehicleID)

        subject.reconcile(
            visibleSessionIDs: [],
            availableSessionIDs: [],
            availableGroupIDs: [.unassigned]
        )
        XCTAssertTrue(subject.path.isEmpty)
        XCTAssertNil(subject.activeVehicleConditionID)
    }

    /// テスト用セッションを生成します。
    private func makeSession(
        status: ConnectionSession.Status,
        vehicleName: String?
    ) -> ConnectionSession {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let vehicle = vehicleName.map {
            ConnectionSessionVehicle(id: VehicleID(), name: $0, displayIdentifier: "ZD8-\($0)")
        }
        var session = ConnectionSession(
            id: ConnectionSessionID(),
            accountIdentifier: "acc-1",
            startedAt: start,
            vehicle: vehicle
        )
        if status != .connected {
            session.endedAt = start.addingTimeInterval(300)
            session.endReason = status == .completed ? .userDisconnected : .connectionLost
        }
        return session
    }
}
#endif
