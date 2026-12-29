#if os(macOS)
import Foundation
import ZD8Domain

/// macOS 一覧でのクリックおよび修飾キー（Command / Shift）入力から複数選択の更新内容を解決する純粋型です。
struct MacOSConnectionHistoryBatchRangeSelector: Sendable {
    /// クリック操作の解決結果となる選択集合と起点セッション ID です。
    struct SelectionUpdate: Equatable, Sendable {
        /// 更新後に選択状態となる接続セッション ID 集合です。
        let selectedSessionIDs: Set<ConnectionSessionID>
        /// 次回の範囲選択の起点となる接続セッション ID です。
        let anchorSessionID: ConnectionSessionID?
    }

    /// 範囲選択条件が成立しているかを検証し、成立時は起点からクリック位置までの範囲集合と維持すべき起点を返します。
    ///
    /// 責務: Shift 押下かつ起点・クリック位置がいずれも表示一覧に存在する場合のみ閉区間範囲を算出します。
    /// - Parameters:
    ///   - clickedSessionID: クリックされた接続セッション ID。
    ///   - visibleSessionIDs: 現在一覧に表示されている接続セッション ID 列。
    ///   - anchorSessionID: 現在の範囲選択起点セッション ID。
    ///   - isShiftPressed: Shift キーが押下されているか。
    /// - Returns: 範囲選択が成立した場合は `(範囲ID集合, 維持する起点ID)`、非成立時は `nil`。
    private func resolvedRange(
        clickedSessionID: ConnectionSessionID,
        visibleSessionIDs: [ConnectionSessionID],
        anchorSessionID: ConnectionSessionID?,
        isShiftPressed: Bool
    ) -> (rangeIDs: Set<ConnectionSessionID>, anchor: ConnectionSessionID)? {
        guard isShiftPressed,
              let anchorID = anchorSessionID,
              let anchorIndex = visibleSessionIDs.firstIndex(of: anchorID),
              let clickedIndex = visibleSessionIDs.firstIndex(of: clickedSessionID) else {
            return nil
        }
        let lower = min(anchorIndex, clickedIndex)
        let upper = max(anchorIndex, clickedIndex)
        return (Set(visibleSessionIDs[lower...upper]), anchorID)
    }

    /// クリックと修飾キー状態から複数選択状態の次期スナップショットを純粋に算出します。
    ///
    /// 責務: Shift 範囲選択（Command 併用時は既存選択へ和集合追加）および通常/Command トグルを解決します。
    /// - Parameters:
    ///   - clickedSessionID: クリックされた接続セッション ID。
    ///   - visibleSessionIDs: 現在一覧に表示されている接続セッション ID 列。
    ///   - selection: 現在の複数選択状態。
    ///   - isCommandPressed: Command キーが押下されているか。
    ///   - isShiftPressed: Shift キーが押下されているか。
    /// - Returns: 更新後の選択集合と起点セッション ID。
    func resolveSelection(
        forClickOn clickedSessionID: ConnectionSessionID,
        visibleSessionIDs: [ConnectionSessionID],
        selection: ConnectionHistoryBatchSelectionState,
        isCommandPressed: Bool,
        isShiftPressed: Bool
    ) -> SelectionUpdate {
        if let range = resolvedRange(
            clickedSessionID: clickedSessionID,
            visibleSessionIDs: visibleSessionIDs,
            anchorSessionID: selection.anchorSessionID,
            isShiftPressed: isShiftPressed
        ) {
            let nextIDs = isCommandPressed
                ? selection.selectedSessionIDs.union(range.rangeIDs)
                : range.rangeIDs
            return SelectionUpdate(selectedSessionIDs: nextIDs, anchorSessionID: range.anchor)
        }
        var nextIDs = selection.selectedSessionIDs
        if nextIDs.contains(clickedSessionID) {
            nextIDs.remove(clickedSessionID)
        } else {
            nextIDs.insert(clickedSessionID)
        }
        return SelectionUpdate(selectedSessionIDs: nextIDs, anchorSessionID: clickedSessionID)
    }

    /// クリックと修飾キー状態に対応する `ConnectionHistoryAction` を生成します。
    ///
    /// 責務: Shift 範囲選択成立時は `.batchSelectionReplaced`、それ以外は `.batchSelectionToggled` を返します。
    /// - Parameters:
    ///   - clickedSessionID: クリックされた接続セッション ID。
    ///   - visibleSessionIDs: 現在一覧に表示されている接続セッション ID 列。
    ///   - selection: 現在の複数選択状態。
    ///   - isCommandPressed: Command キーが押下されているか。
    ///   - isShiftPressed: Shift キーが押下されているか。
    /// - Returns: Application へ送出する履歴アクション。
    func action(
        forClickOn clickedSessionID: ConnectionSessionID,
        visibleSessionIDs: [ConnectionSessionID],
        selection: ConnectionHistoryBatchSelectionState,
        isCommandPressed: Bool,
        isShiftPressed: Bool
    ) -> ConnectionHistoryAction {
        if let range = resolvedRange(
            clickedSessionID: clickedSessionID,
            visibleSessionIDs: visibleSessionIDs,
            anchorSessionID: selection.anchorSessionID,
            isShiftPressed: isShiftPressed
        ) {
            let nextIDs = isCommandPressed
                ? selection.selectedSessionIDs.union(range.rangeIDs)
                : range.rangeIDs
            return .batchSelectionReplaced(nextIDs, anchor: range.anchor)
        }
        return .batchSelectionToggled(clickedSessionID)
    }
}
#endif
