#if os(macOS)
import Foundation
import ZD8Domain

/// macOS Garage の 2 ペイン一覧詳細における検索と選択車両解決を担う純粋ロジックです。
enum MacOSGarageSelectionState {
    /// 検索文字列に応じて左サイドバーへ表示する車両一覧を絞り込みます。
    ///
    /// 責務: 共通検索ロジックへ委譲して一覧候補を算出します。
    /// - Parameters:
    ///   - vehicles: 登録済み全車両配列。
    ///   - query: 検索フィールドの入力文字列。
    /// - Returns: 絞り込み後の車両配列。
    static func filteredVehicles(in vehicles: [VehicleProfile], query: String) -> [VehicleProfile] {
        GaragePresentationContent.filteredVehicles(vehicles, query: query)
    }

    /// 詳細ペインへ表示する車両を現在の選択 ID と絞り込み済み一覧から決定します。
    ///
    /// 責務: 選択 ID が絞り込み後の一覧に存在する場合はそれを維持し、存在しない場合は先頭車両へフォールバックします。
    /// - Parameters:
    ///   - filteredVehicles: 検索適用後の表示候補一覧。
    ///   - selectedID: ユーザーが最後に選択していた車両 ID。
    /// - Returns: 詳細ペインに表示すべき車両。候補が空の場合は `nil`。
    static func resolvedSelectedVehicle(
        in filteredVehicles: [VehicleProfile],
        selectedID: VehicleID?
    ) -> VehicleProfile? {
        if let selectedID, let matched = filteredVehicles.first(where: { $0.id == selectedID }) {
            return matched
        }
        return filteredVehicles.first
    }

    /// 一覧の増減や検索後に選択状態 ID を最新候補へ同期するための次 ID を返します。
    ///
    /// 責務: 無効になった車両 ID を残さず、現在表示中の車両 ID へ正規化します。
    /// - Parameters:
    ///   - filteredVehicles: 検索適用後の表示候補一覧。
    ///   - selectedID: 現在の選択 ID。
    /// - Returns: 正規化された選択車両 ID。
    static func synchronizedSelectionID(
        in filteredVehicles: [VehicleProfile],
        selectedID: VehicleID?
    ) -> VehicleID? {
        resolvedSelectedVehicle(in: filteredVehicles, selectedID: selectedID)?.id
    }
}
#endif
