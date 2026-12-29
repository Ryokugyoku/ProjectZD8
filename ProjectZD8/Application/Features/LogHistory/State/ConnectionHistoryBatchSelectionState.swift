import Foundation
import ZD8Domain

/// 履歴一覧の複数選択モードにおける選択状態と起点セッションIDを保持します。
struct ConnectionHistoryBatchSelectionState: Equatable, Sendable {
    /// 複数選択モードが有効かどうかを示します。
    var isSelectionMode: Bool = false
    /// 現在選択されている接続セッションID集合です。
    var selectedSessionIDs: Set<ConnectionSessionID> = []
    /// 範囲選択（macOS Shiftクリック等）の起点となるセッションIDです。
    var anchorSessionID: ConnectionSessionID?

    /// 現在選択中のセッション件数を返します。
    var selectedCount: Int { selectedSessionIDs.count }

    /// 1件以上のセッションが選択されているかを示します。
    var hasSelection: Bool { !selectedSessionIDs.isEmpty }

    /// 空の選択状態で生成します。
    ///
    /// 責務: 選択モード無効・選択ID空の初期状態を構成します。
    /// - Parameters:
    ///   - isSelectionMode: 選択モードを有効状態で始める場合は `true`。
    ///   - selectedSessionIDs: 初期選択済みのセッションID集合。
    ///   - anchorSessionID: 初期範囲選択の起点セッションID。
    init(
        isSelectionMode: Bool = false,
        selectedSessionIDs: Set<ConnectionSessionID> = [],
        anchorSessionID: ConnectionSessionID? = nil
    ) {
        self.isSelectionMode = isSelectionMode
        self.selectedSessionIDs = selectedSessionIDs
        self.anchorSessionID = anchorSessionID
    }

    /// 複数選択モードへ移行します。
    ///
    /// 責務: 一括操作向けの複数選択UIを有効化します。
    mutating func enterSelectionMode() {
        isSelectionMode = true
    }

    /// 複数選択モードを終了し、選択状態と起点をすべて消去します。
    ///
    /// 責務: 選択モード解除時に選択済みIDや起点が裏で残留しないよう安全に初期化します。
    mutating func exitSelectionMode() {
        isSelectionMode = false
        selectedSessionIDs.removeAll()
        anchorSessionID = nil
    }

    /// 指定したセッションIDの選択状態を切り替えます。
    ///
    /// 責務: 単一セッションの選択・解除を切り替え、範囲選択の起点を更新します。
    /// - Parameter sessionID: 選択状態を切り替える接続セッションID。
    mutating func toggle(_ sessionID: ConnectionSessionID) {
        if selectedSessionIDs.contains(sessionID) {
            selectedSessionIDs.remove(sessionID)
        } else {
            selectedSessionIDs.insert(sessionID)
        }
        anchorSessionID = sessionID
    }

    /// 選択中のセッションID集合を指定した集合で置き換えます。
    ///
    /// 責務: 範囲選択や部分失敗後の絞り込みなど、外部で確定した選択集合を反映します。
    /// - Parameters:
    ///   - ids: 新たに選択状態とするセッションID集合。
    ///   - anchor: 更新後の起点セッションID。指定しない場合は `nil` にリセットします。
    mutating func replaceSelection(
        _ ids: Set<ConnectionSessionID>,
        anchor: ConnectionSessionID? = nil
    ) {
        selectedSessionIDs = ids
        anchorSessionID = anchor
    }

    /// 現在一覧に表示されているセッションIDをすべて選択します。
    ///
    /// 責務: 表示対象セッションID集合を一括選択し、対象外の起点IDを整合させます。
    /// - Parameter visibleSessionIDs: 現在一覧に表示されている選択可能なセッションID一覧。
    mutating func selectAll(visibleSessionIDs: [ConnectionSessionID]) {
        selectedSessionIDs = Set(visibleSessionIDs)
        if let anchor = anchorSessionID, !selectedSessionIDs.contains(anchor) {
            anchorSessionID = nil
        }
    }

    /// すべての選択状態と起点を解除します。
    ///
    /// 責務: 選択モードを維持したまま選択済みセッションIDと起点IDをクリアします。
    mutating func deselectAll() {
        selectedSessionIDs.removeAll()
        anchorSessionID = nil
    }

    /// 有効な表示対象セッションID集合に含まれないIDを選択状態から除外します。
    ///
    /// 責務: 削除やフィルタ変更後に一覧から消えたセッションが選択状態に残留するのを防ぎます。
    /// - Parameter validSessionIDs: 現在選択対象として有効なセッションID集合。
    mutating func reconcile(validSessionIDs: Set<ConnectionSessionID>) {
        selectedSessionIDs.formIntersection(validSessionIDs)
        if let anchor = anchorSessionID, !validSessionIDs.contains(anchor) {
            anchorSessionID = nil
        }
    }

    /// 指定したセッションIDが現在選択されているかを返します。
    ///
    /// 責務: 行描画時の選択状態判定を提供します。
    /// - Parameter sessionID: 判定対象の接続セッションID。
    /// - Returns: 選択されている場合は `true`。
    func isSelected(_ sessionID: ConnectionSessionID) -> Bool {
        selectedSessionIDs.contains(sessionID)
    }

    /// 与えられたセッション配列から現在選択されているセッションだけを順序を保って抽出します。
    ///
    /// 責務: 選択済みID集合を実体セッション一覧へ解決し、一括操作可否や実行順の入力を構成します。
    /// - Parameter sessions: 候補となる接続セッション一覧。
    /// - Returns: `selectedSessionIDs` に含まれるセッション配列。
    func selectedSessions(in sessions: [ConnectionSession]) -> [ConnectionSession] {
        sessions.filter { selectedSessionIDs.contains($0.id) }
    }
}
