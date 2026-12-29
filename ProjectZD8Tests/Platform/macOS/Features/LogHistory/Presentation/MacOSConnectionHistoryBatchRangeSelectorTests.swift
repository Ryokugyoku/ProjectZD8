#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// macOS 履歴一覧におけるクリック・Command・Shift の複数選択解決を検証します。
@MainActor
final class MacOSConnectionHistoryBatchRangeSelectorTests: XCTestCase {
    /// テスト対象の範囲選択解決器です。
    private let selector = MacOSConnectionHistoryBatchRangeSelector()

    /// 通常クリックがトグル動作となり起点を更新することを検証します。
    ///
    /// 責務: 修飾キーなしのクリックで選択追加・解除と `.batchSelectionToggled` 生成が行われることを確認します。
    func testPlainClickTogglesSelectionAndUpdatesAnchor() {
        let ids = makeSessionIDs(count: 4)
        let initial = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [ids[0]],
            anchorSessionID: ids[0]
        )

        let selectResult = selector.resolveSelection(
            forClickOn: ids[2],
            visibleSessionIDs: ids,
            selection: initial,
            isCommandPressed: false,
            isShiftPressed: false
        )
        XCTAssertEqual(selectResult.selectedSessionIDs, [ids[0], ids[2]])
        XCTAssertEqual(selectResult.anchorSessionID, ids[2])
        XCTAssertEqual(
            selector.action(
                forClickOn: ids[2],
                visibleSessionIDs: ids,
                selection: initial,
                isCommandPressed: false,
                isShiftPressed: false
            ),
            .batchSelectionToggled(ids[2])
        )

        let deselectResult = selector.resolveSelection(
            forClickOn: ids[0],
            visibleSessionIDs: ids,
            selection: initial,
            isCommandPressed: false,
            isShiftPressed: false
        )
        XCTAssertTrue(deselectResult.selectedSessionIDs.isEmpty)
        XCTAssertEqual(deselectResult.anchorSessionID, ids[0])
    }

    /// Command クリックが既存選択を保ったまま対象行を個別トグルすることを検証します。
    ///
    /// 責務: Command 押下時の追加・解除およびアクション種別を確認します。
    func testCommandClickTogglesTargetPreservingOtherSelections() {
        let ids = makeSessionIDs(count: 4)
        let selection = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [ids[0], ids[1]],
            anchorSessionID: ids[1]
        )

        let added = selector.resolveSelection(
            forClickOn: ids[3],
            visibleSessionIDs: ids,
            selection: selection,
            isCommandPressed: true,
            isShiftPressed: false
        )
        XCTAssertEqual(added.selectedSessionIDs, [ids[0], ids[1], ids[3]])
        XCTAssertEqual(added.anchorSessionID, ids[3])

        let removed = selector.resolveSelection(
            forClickOn: ids[0],
            visibleSessionIDs: ids,
            selection: selection,
            isCommandPressed: true,
            isShiftPressed: false
        )
        XCTAssertEqual(removed.selectedSessionIDs, [ids[1]])
        XCTAssertEqual(removed.anchorSessionID, ids[0])
        XCTAssertEqual(
            selector.action(
                forClickOn: ids[0],
                visibleSessionIDs: ids,
                selection: selection,
                isCommandPressed: true,
                isShiftPressed: false
            ),
            .batchSelectionToggled(ids[0])
        )
    }

    /// Shift クリックによる順方向範囲選択が閉区間を置換し起点を維持することを検証します。
    ///
    /// 責務: 起点より後の行への Shift クリックで範囲外の既存選択が置換され、起点が変わらないことを確認します。
    func testShiftClickForwardSelectsClosedRangeAndKeepsAnchor() {
        let ids = makeSessionIDs(count: 5)
        let selection = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [ids[0], ids[1]],
            anchorSessionID: ids[1]
        )

        let updated = selector.resolveSelection(
            forClickOn: ids[3],
            visibleSessionIDs: ids,
            selection: selection,
            isCommandPressed: false,
            isShiftPressed: true
        )
        XCTAssertEqual(updated.selectedSessionIDs, [ids[1], ids[2], ids[3]])
        XCTAssertEqual(updated.anchorSessionID, ids[1])
        XCTAssertEqual(
            selector.action(
                forClickOn: ids[3],
                visibleSessionIDs: ids,
                selection: selection,
                isCommandPressed: false,
                isShiftPressed: true
            ),
            .batchSelectionReplaced([ids[1], ids[2], ids[3]], anchor: ids[1])
        )
    }

    /// Shift クリックによる逆方向範囲選択と単一行範囲選択を検証します。
    ///
    /// 責務: 起点より前の行および起点と同一行の Shift クリックが正しく閉区間選択になることを確認します。
    func testShiftClickReverseAndSingleItemRange() {
        let ids = makeSessionIDs(count: 5)
        let selection = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [ids[3]],
            anchorSessionID: ids[3]
        )

        let reverse = selector.resolveSelection(
            forClickOn: ids[1],
            visibleSessionIDs: ids,
            selection: selection,
            isCommandPressed: false,
            isShiftPressed: true
        )
        XCTAssertEqual(reverse.selectedSessionIDs, [ids[1], ids[2], ids[3]])
        XCTAssertEqual(reverse.anchorSessionID, ids[3])
        XCTAssertEqual(
            selector.action(
                forClickOn: ids[1],
                visibleSessionIDs: ids,
                selection: selection,
                isCommandPressed: false,
                isShiftPressed: true
            ),
            .batchSelectionReplaced([ids[1], ids[2], ids[3]], anchor: ids[3])
        )

        let single = selector.resolveSelection(
            forClickOn: ids[3],
            visibleSessionIDs: ids,
            selection: selection,
            isCommandPressed: false,
            isShiftPressed: true
        )
        XCTAssertEqual(single.selectedSessionIDs, [ids[3]])
        XCTAssertEqual(single.anchorSessionID, ids[3])
    }

    /// Command + Shift 併用時に既存選択へ範囲選択が和集合追加されることを検証します。
    ///
    /// 責務: 既存の離れた選択を残したまま新規範囲が加算され、`.batchSelectionReplaced` が返ることを確認します。
    func testCommandShiftClickUnionsRangeWithExistingSelection() {
        let ids = makeSessionIDs(count: 5)
        let selection = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [ids[0]],
            anchorSessionID: ids[2]
        )

        let updated = selector.resolveSelection(
            forClickOn: ids[4],
            visibleSessionIDs: ids,
            selection: selection,
            isCommandPressed: true,
            isShiftPressed: true
        )
        XCTAssertEqual(updated.selectedSessionIDs, [ids[0], ids[2], ids[3], ids[4]])
        XCTAssertEqual(updated.anchorSessionID, ids[2])
        XCTAssertEqual(
            selector.action(
                forClickOn: ids[4],
                visibleSessionIDs: ids,
                selection: selection,
                isCommandPressed: true,
                isShiftPressed: true
            ),
            .batchSelectionReplaced([ids[0], ids[2], ids[3], ids[4]], anchor: ids[2])
        )
    }

    /// 起点不在・起点やクリック先が一覧外・空一覧時にトグルへフォールバックすることを検証します。
    ///
    /// 責務: 範囲解決できない境界条件で安全に単一トグルと起点更新へ退避することを確認します。
    func testShiftClickFallsBackToToggleAtBoundaries() {
        let ids = makeSessionIDs(count: 3)
        let outOfListID = ConnectionSessionID()

        let noAnchorSelection = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [],
            anchorSessionID: nil
        )
        let noAnchorResolved = selector.resolveSelection(
            forClickOn: ids[1],
            visibleSessionIDs: ids,
            selection: noAnchorSelection,
            isCommandPressed: false,
            isShiftPressed: true
        )
        XCTAssertEqual(noAnchorResolved.selectedSessionIDs, [ids[1]])
        XCTAssertEqual(noAnchorResolved.anchorSessionID, ids[1])
        XCTAssertEqual(
            selector.action(
                forClickOn: ids[1],
                visibleSessionIDs: ids,
                selection: noAnchorSelection,
                isCommandPressed: false,
                isShiftPressed: true
            ),
            .batchSelectionToggled(ids[1])
        )

        let staleAnchorSelection = ConnectionHistoryBatchSelectionState(
            isSelectionMode: true,
            selectedSessionIDs: [ids[0]],
            anchorSessionID: outOfListID
        )
        let staleAnchorResolved = selector.resolveSelection(
            forClickOn: ids[2],
            visibleSessionIDs: ids,
            selection: staleAnchorSelection,
            isCommandPressed: false,
            isShiftPressed: true
        )
        XCTAssertEqual(staleAnchorResolved.selectedSessionIDs, [ids[0], ids[2]])
        XCTAssertEqual(staleAnchorResolved.anchorSessionID, ids[2])

        let emptyListResolved = selector.resolveSelection(
            forClickOn: outOfListID,
            visibleSessionIDs: [],
            selection: ConnectionHistoryBatchSelectionState(
                isSelectionMode: true,
                anchorSessionID: ids[0]
            ),
            isCommandPressed: false,
            isShiftPressed: true
        )
        XCTAssertEqual(emptyListResolved.selectedSessionIDs, [outOfListID])
        XCTAssertEqual(emptyListResolved.anchorSessionID, outOfListID)
    }

    /// テスト用の接続セッションID配列を指定件数生成します。
    ///
    /// 責務: 一覧順序検証に使う独立したID列を返します。
    private func makeSessionIDs(count: Int) -> [ConnectionSessionID] {
        (0..<count).map { _ in ConnectionSessionID() }
    }
}
#endif
