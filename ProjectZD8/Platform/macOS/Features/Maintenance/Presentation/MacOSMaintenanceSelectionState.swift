#if os(macOS)
import Foundation
import ZD8Domain

/// macOS Maintenance の 3 カラム一覧詳細における検索と選択記録解決を担う純粋ロジックです。
enum MacOSMaintenanceSelectionState {
    /// 表示中の車両・領域フィルタ済み記録に対して検索文字列を適用します。
    ///
    /// 責務: `state.visibleRecords` へ共通検索フィルタを適用し、左リスト表示候補を返します。
    /// - Parameters:
    ///   - state: 現在の整備状態。
    ///   - query: 検索フィールドの入力文字列。
    /// - Returns: 絞り込み後の整備記録一覧。
    static func filteredRecords(in state: MaintenanceState, query: String) -> [MaintenanceRecord] {
        MaintenancePresentationContent.filteredRecords(state.visibleRecords, query: query)
    }

    /// 詳細ペインへ表示する整備記録を現在の選択 ID と絞り込み済み一覧から決定します。
    ///
    /// 責務: 選択 ID が絞り込み後一覧に存在する場合はそれを維持し、存在しない場合は先頭記録へフォールバックします。
    /// - Parameters:
    ///   - filteredRecords: 検索・領域フィルタ適用後の候補一覧。
    ///   - selectedID: ユーザーが選択していた記録 ID。
    /// - Returns: 詳細ペインに表示すべき記録。候補が空の場合は `nil`。
    static func resolvedSelectedRecord(
        in filteredRecords: [MaintenanceRecord],
        selectedID: MaintenanceRecordID?
    ) -> MaintenanceRecord? {
        if let selectedID, let matched = filteredRecords.first(where: { $0.id == selectedID }) {
            return matched
        }
        return filteredRecords.first
    }

    /// 一覧変化・フィルタ変更時に選択状態 ID を最新候補へ同期するための次 ID を返します。
    ///
    /// 責務: 無効になった記録 ID を残さず、現在表示中の記録 ID へ正規化します。
    /// - Parameters:
    ///   - filteredRecords: 検索・領域フィルタ適用後の候補一覧。
    ///   - selectedID: 現在の選択 ID。
    /// - Returns: 正規化された選択記録 ID。
    static func synchronizedSelectionID(
        in filteredRecords: [MaintenanceRecord],
        selectedID: MaintenanceRecordID?
    ) -> MaintenanceRecordID? {
        resolvedSelectedRecord(in: filteredRecords, selectedID: selectedID)?.id
    }
}
#endif
