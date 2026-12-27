import ZD8Domain
/// 車両不明ログを登録済みの車両へ紐付ける画面の状態です。
nonisolated struct VehicleUnknownSessionAssignmentState: Equatable, Sendable {
    /// 車両不明ログ紐付け画面から車両登録モーダルへの一時退避と復帰の段階です。
    enum VehicleRegistrationFlowPhase: Equatable, Sendable {
        /// 通常の紐付け画面状態(車両登録への退避中ではない)です。
        case idle
        /// 車両登録モーダルを開くため、選択状態を保持したまま紐付けシートを一時的に閉じています。
        case suspendingSheetForRegistration
        /// 車両登録モーダルを表示しており、完了またはキャンセルでの復帰を待っています。
        case awaitingRegistrationCompletion
    }

    /// 画面を表示中かどうかです。
    var isPresented = false
    /// 紐付けの候補にする車両不明ログです(新しい順)。
    var sessions: [ConnectionSession] = []
    /// 選んだログのIDです。
    var selectedSessionIDs: Set<ConnectionSessionID> = []
    /// 選んだ車両のIDです。
    var selectedVehicleID: VehicleID?
    /// 直近の紐付けが失敗した時の文言キーです。成功・選択の変更で `nil` へ戻ります。
    var failureKey: String?
    /// 車両登録モーダルへの一時退避・復帰の進行状態です。
    var registrationFlowPhase: VehicleRegistrationFlowPhase = .idle

    /// 紐付けを実行できるかどうかを返します。
    ///
    /// 責務: ログを1件以上選び、選んだ車両が候補の車両に含まれることを判定します。
    /// - Parameter vehicles: 候補の登録済み車両。
    /// - Returns: 実行できるなら `true`。
    func canAssign(among vehicles: [VehicleProfile]) -> Bool {
        guard !selectedSessionIDs.isEmpty, let selectedVehicleID else { return false }
        return vehicles.contains { $0.id == selectedVehicleID }
    }

    /// 指定したログが選ばれているかどうかを返します。
    ///
    /// 責務: 選択集合に含まれるかを判定します。
    /// - Parameter id: ログのID。
    /// - Returns: 選ばれていれば `true`。
    func isSelected(_ id: ConnectionSessionID) -> Bool {
        selectedSessionIDs.contains(id)
    }

    /// 候補の車両が無い時に表示する案内のローカライズキーです。
    ///
    /// 責務: 候補が空なら車両登録の案内キーを、あれば `nil` を返します。
    /// - Parameter vehicles: 候補の登録済み車両。
    /// - Returns: 案内キー、または `nil`。
    func noVehicleMessageKey(among vehicles: [VehicleProfile]) -> String? {
        vehicles.isEmpty ? "vehicle_unknown.assignment.no_vehicles" : nil
    }

    /// 候補の車両が無い時に表示する車両登録ボタンのローカライズキーです。
    ///
    /// 責務: 候補が空なら新規車両登録ボタンのキーを、あれば `nil` を返します。
    /// - Parameter vehicles: 候補の登録済み車両。
    /// - Returns: ボタン文言のローカライズキー、または `nil`。
    func registerVehicleButtonTitleKey(among vehicles: [VehicleProfile]) -> String? {
        vehicles.isEmpty ? "vehicle_unknown.assignment.register_vehicle" : nil
    }
}
