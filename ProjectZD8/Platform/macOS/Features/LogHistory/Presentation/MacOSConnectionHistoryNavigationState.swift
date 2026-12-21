#if os(macOS)
import Foundation
import ZD8Domain

/// macOS接続履歴内で表示できる階層遷移先です。
enum MacOSConnectionHistoryRoute: Hashable {
    /// 指定車両のセッション一覧です。
    case vehicleSessions(ConnectionHistoryVehicleGroupID)
    /// 指定セッションの詳細です。
    case sessionDetail(ConnectionSessionID)
    /// 指定車両のコンディション・性能総括画面です。
    case vehicleCondition(VehicleID)
}

/// macOS接続履歴の 2 ペイン選択状態と一時的な階層遷移経路を管理します。
struct MacOSConnectionHistoryNavigationState: Equatable {
    /// ルート画面から現在画面までの遷移先です。
    var path: [MacOSConnectionHistoryRoute] = []
    /// 2 ペイン右側詳細に表示する選択中セッション識別子です。
    var selectedSessionID: ConnectionSessionID?

    /// 現在の遷移経路に含まれる車両コンディション・性能総括の対象車両識別子です。
    var activeVehicleConditionID: VehicleID? {
        for route in path {
            if case let .vehicleCondition(vehicleID) = route {
                return vehicleID
            }
        }
        return nil
    }

    /// 車両別アーカイブまで遷移経路を戻します。
    ///
    /// 責務: 現在の接続履歴内遷移経路をルート状態へ戻します。
    mutating func returnToVehicleArchive() {
        path.removeAll()
    }

    /// セッション詳細から直前の車両セッション一覧へ戻します。
    ///
    /// 責務: 現在の末尾がセッション詳細である場合に限り、その遷移だけを取り除きます。
    mutating func returnToVehicleSessionList() {
        guard let lastRoute = path.last,
              case .sessionDetail = lastRoute else { return }
        path.removeLast()
    }

    /// 表示中の詳細セッションが一覧から削除された場合に直前の車両セッション一覧へ戻します。
    ///
    /// 責務: 現在表示中のセッション詳細を最新の利用可能IDと照合し、削除済み詳細遷移を取り除きます。
    /// - Parameter availableSessionIDs: 最新の履歴状態に残っているセッションID集合。
    mutating func returnFromDeletedSession(availableSessionIDs: Set<ConnectionSessionID>) {
        guard let lastRoute = path.last,
              case let .sessionDetail(sessionID) = lastRoute,
              !availableSessionIDs.contains(sessionID) else { return }
        path.removeLast()
    }

    /// 2 ペインの選択中セッションを変更します。
    ///
    /// 責務: ユーザーが左一覧から選んだセッション識別子を選択状態へ反映します。
    /// - Parameter sessionID: 選択するセッション識別子。選択解除時は `nil`。
    mutating func selectSession(_ sessionID: ConnectionSessionID?) {
        selectedSessionID = sessionID
    }

    /// 一覧の更新・削除・検索絞り込みに応じて選択状態と遷移経路を整合させます。
    ///
    /// 責務: 無効になった車両一覧・セッション詳細の遷移先を取り除き、選択中セッションが無効になった場合の自動再選択またはクリアを行います。
    /// - Parameters:
    ///   - visibleSessionIDs: 検索適用後に左一覧へ並んでいるセッション識別子配列。
    ///   - availableSessionIDs: 最新の履歴状態に存在する全セッション識別子集合。
    ///   - availableGroupIDs: 最新の履歴状態に存在する車両グループ識別子集合。省略時はセッション詳細のみを復帰判定します。
    mutating func reconcile(
        visibleSessionIDs: [ConnectionSessionID],
        availableSessionIDs: Set<ConnectionSessionID>,
        availableGroupIDs: Set<ConnectionHistoryVehicleGroupID>? = nil
    ) {
        if let availableGroupIDs {
            if let invalidIndex = path.firstIndex(where: {
                !isValid($0, availableSessionIDs: availableSessionIDs, availableGroupIDs: availableGroupIDs)
            }) {
                path.removeSubrange(invalidIndex...)
            }
        } else {
            returnFromDeletedSession(availableSessionIDs: availableSessionIDs)
        }
        if let selectedSessionID, visibleSessionIDs.contains(selectedSessionID) {
            return
        }
        selectedSessionID = visibleSessionIDs.first
    }

    /// 単一遷移先が現在の履歴状態で有効かを判定します。
    ///
    /// 責務: 車両一覧ルートとセッション詳細ルートが、それぞれ有効なグループまたはセッションを指しているか確認します。
    /// - Parameters:
    ///   - route: 判定対象のルート。
    ///   - availableSessionIDs: 現在存在するセッションID集合。
    ///   - availableGroupIDs: 現在存在する車両グループID集合。
    /// - Returns: 遷移先が存在する場合は `true`。
    private func isValid(
        _ route: MacOSConnectionHistoryRoute,
        availableSessionIDs: Set<ConnectionSessionID>,
        availableGroupIDs: Set<ConnectionHistoryVehicleGroupID>
    ) -> Bool {
        switch route {
        case let .vehicleSessions(groupID):
            availableGroupIDs.contains(groupID)
        case let .sessionDetail(sessionID):
            availableSessionIDs.contains(sessionID)
        case let .vehicleCondition(vehicleID):
            availableGroupIDs.contains(.registered(vehicleID))
        }
    }

    /// 表示中一覧から右詳細ペインへ描画するセッションを解決します。
    ///
    /// 責務: 選択中識別子と一致するセッションがあれば返し、見つからない場合は先頭セッションへフォールバックします。
    /// - Parameter visibleSessions: 検索適用後に左一覧へ並んでいるセッション配列。
    /// - Returns: 詳細ペインに表示するセッション。候補が空の場合は `nil`。
    func resolvedSelectedSession(in visibleSessions: [ConnectionSession]) -> ConnectionSession? {
        if let selectedSessionID,
           let matched = visibleSessions.first(where: { $0.id == selectedSessionID }) {
            return matched
        }
        return visibleSessions.first
    }

    /// 検索クエリを適用した進行中セッション一覧を返します。
    ///
    /// 責務: 現在の進行中セッション配列を検索語で絞り込みます。
    /// - Parameters:
    ///   - state: 現在の接続履歴状態。
    ///   - query: 検索入力文字列。
    /// - Returns: 条件に一致した進行中セッション配列。
    static func filteredActiveSessions(
        in state: ConnectionHistoryState,
        query: String
    ) -> [ConnectionSession] {
        ConnectionHistorySummaryMetrics.filter(state.activeSessions, matchingQuery: query)
    }

    /// 検索クエリを適用した車両別履歴グループ一覧を返します。
    ///
    /// 責務: 車両別グループ内のセッションを検索語で絞り込み、一致0件のグループを除外します。
    /// - Parameters:
    ///   - state: 現在の接続履歴状態。
    ///   - query: 検索入力文字列。
    /// - Returns: 一致セッションを含む車両グループ配列。
    static func filteredVehicleGroups(
        in state: ConnectionHistoryState,
        query: String
    ) -> [ConnectionHistoryVehicleGroup] {
        ConnectionHistorySummaryMetrics.filterGroups(state.vehicleGroups, matchingQuery: query)
    }

    /// 検索適用後の表示順で選択候補となるセッション一覧を返します。
    ///
    /// 責務: 進行中セッションと車両別グループ配下セッションを一覧順で連結します。
    /// - Parameters:
    ///   - activeSessions: 検索適用後の進行中セッション配列。
    ///   - vehicleGroups: 検索適用後の車両グループ配列。
    /// - Returns: 左一覧に並んだ順のセッション配列。
    static func visibleSessions(
        activeSessions: [ConnectionSession],
        vehicleGroups: [ConnectionHistoryVehicleGroup]
    ) -> [ConnectionSession] {
        activeSessions + vehicleGroups.flatMap(\.sessions)
    }

    /// 車両未関連付けの終了済みセッション件数を返します。
    ///
    /// 責務: 履歴状態内の未関連付けグループからセッション件数を取得します。
    /// - Parameter state: 現在の接続履歴状態。
    /// - Returns: 車両未関連付けの終了済みセッション件数。
    static func unassignedSessionCount(in state: ConnectionHistoryState) -> Int {
        state.vehicleGroups.first(where: { $0.id == .unassigned })?.sessionCount ?? 0
    }
}
#endif
