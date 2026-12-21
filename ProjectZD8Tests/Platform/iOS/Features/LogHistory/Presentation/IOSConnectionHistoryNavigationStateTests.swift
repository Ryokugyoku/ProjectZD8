import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// iPhone 接続履歴タブの階層ナビゲーション整合（`reconcile`）を検証します。
@MainActor
final class IOSConnectionHistoryNavigationStateTests: XCTestCase {
    /// 表示中の車両グループとセッションがすべて存在するときはナビゲーションパスを維持します。
    ///
    /// 責務: 有効な車両一覧＋セッション詳細の経路が `reconcile` で変化しないことを確認します。
    func testReconcilePreservesValidPath() {
        let groupID = ConnectionHistoryVehicleGroupID.registered(VehicleID())
        let sessionID = ConnectionSessionID()
        var navigation = IOSConnectionHistoryNavigationState(
            path: [.vehicleSessions(groupID), .sessionDetail(sessionID)]
        )

        navigation.reconcile(
            availableSessionIDs: [sessionID],
            availableGroupIDs: [groupID]
        )

        XCTAssertEqual(navigation.path, [.vehicleSessions(groupID), .sessionDetail(sessionID)])
    }

    /// 詳細表示中のセッションが削除され、親グループに他セッションが残る場合は車両一覧へ戻ります。
    ///
    /// 責務: 無効になった `.sessionDetail` だけがポップされ、直前の `.vehicleSessions` が維持されることを確認します。
    func testReconcilePopsDeletedSessionDetailBackToVehicleSessions() {
        let groupID = ConnectionHistoryVehicleGroupID.registered(VehicleID())
        let deletedID = ConnectionSessionID()
        let remainingID = ConnectionSessionID()
        var navigation = IOSConnectionHistoryNavigationState(
            path: [.vehicleSessions(groupID), .sessionDetail(deletedID)]
        )

        navigation.reconcile(
            availableSessionIDs: [remainingID],
            availableGroupIDs: [groupID]
        )

        XCTAssertEqual(navigation.path, [.vehicleSessions(groupID)])
    }

    /// 車両グループ内の最後のセッション削除などでグループ自体が消滅した場合はルートへ戻ります。
    ///
    /// 責務: 無効になった `.vehicleSessions` 以降（配下の詳細を含む）がすべてポップされることを確認します。
    func testReconcilePopsToRootWhenVehicleGroupDisappears() {
        let groupID = ConnectionHistoryVehicleGroupID.unassigned
        let sessionID = ConnectionSessionID()
        var fromDetail = IOSConnectionHistoryNavigationState(
            path: [.vehicleSessions(groupID), .sessionDetail(sessionID)]
        )
        var fromGroup = IOSConnectionHistoryNavigationState(
            path: [.vehicleSessions(groupID)]
        )

        fromDetail.reconcile(availableSessionIDs: [sessionID], availableGroupIDs: [])
        fromGroup.reconcile(availableSessionIDs: [], availableGroupIDs: [])

        XCTAssertTrue(fromDetail.path.isEmpty)
        XCTAssertTrue(fromGroup.path.isEmpty)
    }

    /// ルートから直接開いた詳細セッションが削除された場合もルートへ戻ります。
    ///
    /// 責務: `.sessionDetail` 単独経路でセッションが消えたときに空配列へ戻ることを確認します。
    func testReconcilePopsRootSessionDetailWhenDeleted() {
        let sessionID = ConnectionSessionID()
        var navigation = IOSConnectionHistoryNavigationState(path: [.sessionDetail(sessionID)])

        navigation.reconcile(availableSessionIDs: [], availableGroupIDs: [])

        XCTAssertTrue(navigation.path.isEmpty)
    }

    /// 空のナビゲーションパスに対して `reconcile` を呼んでも空のまま安全に終了します。
    ///
    /// 責務: ルート滞在中における境界条件を確認します。
    func testReconcileOnEmptyPathRemainsEmpty() {
        var navigation = IOSConnectionHistoryNavigationState(path: [])

        navigation.reconcile(availableSessionIDs: [], availableGroupIDs: [])

        XCTAssertTrue(navigation.path.isEmpty)
    }

    /// 車両コンディション・性能総括ルートの重複抑止、維持、およびグループ消失時の安全ポップを検証します。
    ///
    /// 責務: `.vehicleCondition(VehicleID)` が登録車両グループ存在時のみ維持され、消滅時は親グループごとポップされることを確認します。
    func testVehicleConditionRouteOpenPreserveAndPopOnGroupDisappearance() {
        let vehicleID = VehicleID()
        let groupID = ConnectionHistoryVehicleGroupID.registered(vehicleID)
        var navigation = IOSConnectionHistoryNavigationState()

        navigation.openVehicleCondition(for: vehicleID)
        navigation.openVehicleCondition(for: vehicleID)
        XCTAssertEqual(navigation.path, [.vehicleCondition(vehicleID)])
        XCTAssertEqual(navigation.activeVehicleConditionID, vehicleID)

        navigation.reconcile(availableSessionIDs: [], availableGroupIDs: [groupID])
        XCTAssertEqual(navigation.path, [.vehicleCondition(vehicleID)])

        navigation.reconcile(availableSessionIDs: [], availableGroupIDs: [])
        XCTAssertTrue(navigation.path.isEmpty)
        XCTAssertNil(navigation.activeVehicleConditionID)

        navigation.path = [.vehicleSessions(groupID), .vehicleCondition(vehicleID)]
        navigation.reconcile(availableSessionIDs: [], availableGroupIDs: [.unassigned])
        XCTAssertTrue(navigation.path.isEmpty)
    }
}
