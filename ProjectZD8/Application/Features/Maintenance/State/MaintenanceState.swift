import Foundation
import ZD8Domain

/// 整備画面が描画する同期済み一覧と編集状態です。
nonisolated struct MaintenanceState: Equatable, Sendable {
    /// 整備機能の現在段階です。
    nonisolated enum Phase: Equatable, Sendable {
        /// 操作待ちです。
        case idle
        /// ローカルとCloudKitを同期しています。
        case syncing
        /// 新規または既存記録を編集中です。
        case editing
        /// 編集内容を保存しています。
        case saving
        /// 読込、保存、同期のいずれかに失敗しました。
        case failed
    }

    /// 「最近の作業」として並べる最大件数です。
    static let recentShortcutLimit = 4

    /// 現在のワークフロー段階です。
    var phase: Phase = .idle
    /// バックグラウンドまたは手動による同期処理が実行中かどうかです。
    var isSyncing = false
    /// 整備対象として選べる登録車両です。
    var vehicles: [VehicleProfile] = []
    /// 一覧表示中の登録車両IDです。
    var selectedVehicleID: VehicleID?
    /// 詳細ペイン等で選択中の整備記録IDです。
    var selectedRecordID: MaintenanceRecordID?
    /// 削除墓石を除く整備記録です。
    var records: [MaintenanceRecord] = []
    /// 部品と作業の型の定義です。
    var catalog: MaintenanceCatalog = MaintenanceStandardCatalog.catalog
    /// 車両ごとの最新の走行距離です。Appが車両管理から送ります。
    var odometerReadings: [VehicleID: Double] = [:]
    /// 領域IDで絞り込む選択です。nil なら絞り込みません。
    var areaFilter: String?
    /// 表示中の未保存編集入力です。
    var draft: MaintenanceEditorDraft?
    /// 現在の編集セッションを一意に識別し、記録切替や再描画時のローカル UI 状態リセットに使います。
    var editingSessionID: UUID?
    /// 写真の追加・削除をエディタ側へ確実に差分通知するための世代番号です。
    var photoRevision: UInt = 0
    /// 直近の保存で見つかった入力の問題です。
    var draftIssues: [MaintenanceDraftIssue] = []
    /// ユーザーの確認を待っている操作です。
    var pendingConfirmation: MaintenancePendingConfirmation?
    /// 選択車両のメンテナンス状況です。`MaintenanceModel` が記録・走行距離・選択車両の変化で計算し直します。
    var dueStatuses: [MaintenanceDueStatus] = []
    /// 部品別履歴を表示している部品です。
    var historyPartID: MaintenanceCatalogPartID?
    /// 一覧・同期処理の失敗を説明するローカライズキーです。
    var failureKey: String?
    /// エディタ内の写真取込・保存・削除失敗を説明するローカライズキーです。
    var editorFailureKey: String?
    /// CloudKitとの同期を最後に完了した日時です。
    var lastSynchronizedAt: Date?

    /// 新規の自動・手動同期を開始できる状態かを返します。
    ///
    /// 責務: 編集中・保存中・確認待ち・同期中の割り込みによる編集破壊や二重実行を防ぎます。
    var canStartRefresh: Bool {
        draft == nil && phase != .saving && pendingConfirmation == nil && !isSyncing
    }

    /// 同期完了・失敗の反映が現在の編集・保存状態を破壊しないかを返します。
    ///
    /// 責務: 編集中または保存中に非同期の同期結果が到着しても画面状態とエラー表示を上書きしないようにします。
    var canApplySyncOutcome: Bool {
        draft == nil && phase != .saving
    }

    /// 選択車両と領域に一致する表示用記録です。
    var visibleRecords: [MaintenanceRecord] {
        records.filter { record in
            (selectedVehicleID == nil || record.vehicleID == selectedVehicleID)
                && matchesAreaFilter(record)
        }
    }

    /// 選択車両の未修理の傷の印です。
    var unrepairedDamageMarkers: [MaintenanceDamageMarker] {
        guard let vehicleID = selectedVehicleID else { return [] }
        return MaintenanceDamageOverview.unrepaired(records: records, vehicleID: vehicleID)
    }

    /// 領域の絞り込みに一致するかを返します。損傷の記録は絞り込みなしか `body` の時に一致します。
    private func matchesAreaFilter(_ record: MaintenanceRecord) -> Bool {
        guard let areaFilter else { return true }
        if record.isDamageReport { return areaFilter == "body" }
        return record.workItems.contains { $0.partID?.areaID == areaFilter }
    }

    /// 選択車両で最近行った作業の入口です。
    var recentShortcuts: [MaintenanceEntryShortcut] {
        guard let vehicleID = selectedVehicleID else { return [] }
        return MaintenanceEntryShortcuts.recent(
            records: records,
            vehicleID: vehicleID,
            catalog: catalog,
            limit: Self.recentShortcutLimit
        )
    }

    /// 履歴を表示中の部品について、選択車両の作業履歴です。
    var partHistory: [MaintenancePartHistoryEntry] {
        guard let vehicleID = selectedVehicleID, let partID = historyPartID else { return [] }
        return MaintenancePartHistory.entries(records: records, vehicleID: vehicleID, partID: partID)
    }
}

/// 部品IDから領域IDを取り出します。
nonisolated private extension MaintenanceCatalogPartID {
    /// `<領域>.<部位>.<部品>` の先頭の領域IDです。
    var areaID: String? {
        rawValue.split(separator: ".").first.map(String.init)
    }
}
