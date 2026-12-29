import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 履歴一覧の複数選択状態管理を検証します。
@MainActor
final class ConnectionHistoryBatchSelectionStateTests: XCTestCase {
    /// 初期状態と明示指定イニシャライザの値を検証します。
    ///
    /// 責務: 既定生成が非選択・空集合となり、引数付き生成で指定値が保持されることを確認します。
    func testInitialDefaultsAndParameterizedInit() {
        let defaultState = ConnectionHistoryBatchSelectionState()
        XCTAssertFalse(defaultState.isSelectionMode)
        XCTAssertTrue(defaultState.selectedSessionIDs.isEmpty)
        XCTAssertNil(defaultState.anchorSessionID)
        XCTAssertEqual(defaultState.selectedCount, 0)
        XCTAssertFalse(defaultState.hasSelection)

        let id1 = ConnectionSessionID()
        let id2 = ConnectionSessionID()
        let customState = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [id1, id2],
            anchorSessionID: id1
        )
        XCTAssertTrue(customState.isSelectionMode)
        XCTAssertEqual(customState.selectedCount, 2)
        XCTAssertTrue(customState.hasSelection)
        XCTAssertTrue(customState.isSelected(id1))
        XCTAssertTrue(customState.isSelected(id2))
        XCTAssertFalse(customState.isSelected(ConnectionSessionID()))
        XCTAssertEqual(customState.anchorSessionID, id1)
    }

    /// 選択モード開始と終了時に選択IDおよび起点が安全に消去されることを検証します。
    ///
    /// 責務: `exitSelectionMode()` でモード終了と同時に選択集合・起点が残らないことを確認します。
    func testEnterAndExitSelectionModeClearsSelectionAndAnchor() {
        var state = ConnectionHistoryBatchSelectionState()
        let id1 = ConnectionSessionID()

        state.enterSelectionMode()
        XCTAssertTrue(state.isSelectionMode)

        state.toggle(id1)
        XCTAssertEqual(state.selectedSessionIDs, [id1])
        XCTAssertEqual(state.anchorSessionID, id1)

        state.exitSelectionMode()
        XCTAssertFalse(state.isSelectionMode)
        XCTAssertTrue(state.selectedSessionIDs.isEmpty)
        XCTAssertNil(state.anchorSessionID)
        XCTAssertFalse(state.hasSelection)
    }

    /// `toggle(_:)` が追加・削除を切り替え、常に直近操作IDへ起点を更新することを検証します。
    ///
    /// 責務: 選択追加と選択解除のいずれでも `anchorSessionID` が対象IDに更新されることを確認します。
    func testToggleAddsRemovesAndUpdatesAnchor() {
        var state = ConnectionHistoryBatchSelectionState(isSelectionMode: true)
        let id1 = ConnectionSessionID()
        let id2 = ConnectionSessionID()

        state.toggle(id1)
        XCTAssertEqual(state.selectedSessionIDs, [id1])
        XCTAssertEqual(state.anchorSessionID, id1)

        state.toggle(id2)
        XCTAssertEqual(state.selectedSessionIDs, [id1, id2])
        XCTAssertEqual(state.anchorSessionID, id2)

        state.toggle(id1)
        XCTAssertEqual(state.selectedSessionIDs, [id2])
        XCTAssertEqual(state.anchorSessionID, id1)
    }

    /// `replaceSelection(_:anchor:)` による集合置換と起点更新・リセットを検証します。
    ///
    /// 責務: 起点指定時と省略時（`nil` リセット）の双方で期待どおりに状態が更新されることを確認します。
    func testReplaceSelectionWithAndWithoutAnchor() {
        var state = ConnectionHistoryBatchSelectionState(isSelectionMode: true)
        let id1 = ConnectionSessionID()
        let id2 = ConnectionSessionID()
        let id3 = ConnectionSessionID()

        state.replaceSelection([id1, id2], anchor: id1)
        XCTAssertEqual(state.selectedSessionIDs, [id1, id2])
        XCTAssertEqual(state.anchorSessionID, id1)

        state.replaceSelection([id3])
        XCTAssertEqual(state.selectedSessionIDs, [id3])
        XCTAssertNil(state.anchorSessionID)
    }

    /// `selectAll(visibleSessionIDs:)` と `deselectAll()` の挙動と起点整合を検証します。
    ///
    /// 責務: 重複IDを排除した全選択、対象外起点のクリア、選択モードを維持した全解除を確認します。
    func testSelectAllAndDeselectAll() {
        let id1 = ConnectionSessionID()
        let id2 = ConnectionSessionID()
        let staleAnchor = ConnectionSessionID()
        var state = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [staleAnchor],
            anchorSessionID: staleAnchor
        )

        state.selectAll(visibleSessionIDs: [id1, id2, id1])
        XCTAssertEqual(state.selectedSessionIDs, [id1, id2])
        XCTAssertEqual(state.selectedCount, 2)
        XCTAssertNil(state.anchorSessionID)

        state.anchorSessionID = id1
        state.selectAll(visibleSessionIDs: [id1, id2])
        XCTAssertEqual(state.anchorSessionID, id1)

        state.deselectAll()
        XCTAssertTrue(state.isSelectionMode)
        XCTAssertTrue(state.selectedSessionIDs.isEmpty)
        XCTAssertNil(state.anchorSessionID)
    }

    /// `reconcile(validSessionIDs:)` が一覧から消えたIDと無効な起点を除外することを検証します。
    ///
    /// 責務: 削除やフィルタ変更後の再整合で、有効IDと有効起点だけが保持されることを確認します。
    func testReconcileRemovesInvalidIDsAndInvalidAnchor() {
        let id1 = ConnectionSessionID()
        let id2 = ConnectionSessionID()
        let id3 = ConnectionSessionID()
        var state = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [id1, id2],
            anchorSessionID: id2
        )

        state.reconcile(validSessionIDs: [id1, id3])
        XCTAssertEqual(state.selectedSessionIDs, [id1])
        XCTAssertNil(state.anchorSessionID)

        state.anchorSessionID = id1
        state.reconcile(validSessionIDs: [id1, id3])
        XCTAssertEqual(state.selectedSessionIDs, [id1])
        XCTAssertEqual(state.anchorSessionID, id1)
    }

    /// `selectedSessions(in:)` が入力配列の並び順を維持したまま選択済み実体を抽出することを検証します。
    ///
    /// 責務: `Set` の順不同性に影響されず、呼び出し側配列の順で選択セッションが返されることを確認します。
    func testSelectedSessionsPreservesInputOrder() {
        let s1 = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 10))
        let s2 = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 20))
        let s3 = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 30))
        let state = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [s3.id, s1.id]
        )

        let extracted = state.selectedSessions(in: [s1, s2, s3])
        XCTAssertEqual(extracted.map(\.id), [s1.id, s3.id])
    }
}
