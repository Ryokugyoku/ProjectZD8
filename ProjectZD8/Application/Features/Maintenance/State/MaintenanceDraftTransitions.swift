import Foundation

/// 整備入力の開始、明細の変更、写真の削除、締結証跡に関する状態遷移です。
enum MaintenanceDraftTransitions {
    /// 入力を変える操作を状態へ反映します。
    ///
    /// 責務: 入力の開始と明細・写真・締結の変更を状態更新へ変換します。
    /// - Parameters:
    ///   - action: 通知された操作。
    ///   - state: 更新する状態。
    ///   - now: 新規入力の実施日時と締結の完了日時。
    /// - Returns: この操作群で処理した場合は true。
    static func apply(_ action: MaintenanceAction, to state: inout MaintenanceState, now: Date) -> Bool {
        switch action {
        case let .createRequested(request): beginCreation(request, in: &state, now: now)
        case let .editRequested(id): beginEditing(id: id, in: &state)
        case let .draftChanged(draft): state.draft = draft
        case let .photoRemoved(id): state.draft?.photos.removeAll { $0.id == id }
        default: return applyWorkItem(action, to: &state) || applyFastener(action, to: &state, now: now)
        }
        return true
    }

    /// 編集入力を破棄して一覧へ戻ります。
    ///
    /// 責務: 現在の未保存入力と確認待ちを破棄し、整備一覧を再表示します。
    /// - Parameter state: 更新する状態。
    static func finishEditing(in state: inout MaintenanceState) {
        state.draft = nil
        state.draftIssues = []
        state.pendingConfirmation = nil
        state.phase = .idle
        state.failureKey = nil
    }

    /// 明細の追加・変更・削除を状態へ反映します。
    ///
    /// 責務: 現在の入力の明細列を1件ずつ更新します。
    private static func applyWorkItem(_ action: MaintenanceAction, to state: inout MaintenanceState) -> Bool {
        switch action {
        case let .workItemAdded(partID, workType): addWorkItem(partID: partID, workType: workType, to: &state)
        case let .workItemChanged(item):
            guard let index = state.draft?.workItems.firstIndex(where: { $0.id == item.id }) else { break }
            state.draft?.workItems[index] = item
        case let .workItemRemoved(id): state.draft?.workItems.removeAll { $0.id == id }
        default: return false
        }
        return true
    }

    /// 締結グループと個別締結の操作を状態へ反映します。
    ///
    /// 責務: 分解・締結証跡を変える操作を1件ずつ入力へ反映します。
    private static func applyFastener(_ action: MaintenanceAction, to state: inout MaintenanceState, now: Date) -> Bool {
        switch action {
        case .fastenerGroupAdded: state.draft?.fastenerGroups.append(MaintenanceFastenerGroup(name: ""))
        case let .fastenerAdded(groupID): addFastener(to: groupID, in: &state)
        case let .fastenerConfirmed(groupID, evidenceID):
            state.draft?.confirmFastener(groupID: groupID, evidenceID: evidenceID, at: now)
        case let .latestPhotoLinked(groupID, evidenceID):
            state.draft?.linkLatestPhoto(groupID: groupID, evidenceID: evidenceID)
        case let .fastenerGroupRemoved(id): state.draft?.fastenerGroups.removeAll { $0.id == id }
        default: return false
        }
        return true
    }

    /// 選択車両へ新規整備入力を作成します。
    ///
    /// 責務: 入口の種類を、現在車両へ関連付けた編集入力へ変換します。車両がなければ失敗を示します。
    private static func beginCreation(_ request: MaintenanceEntryRequest, in state: inout MaintenanceState, now: Date) {
        guard let vehicleID = state.selectedVehicleID else {
            state.failureKey = "maintenance.error.vehicle_required"
            return
        }
        state.draft = MaintenanceDraftFactory.makeDraft(
            request: request,
            vehicleID: vehicleID,
            records: state.records,
            catalog: state.catalog,
            odometerReading: state.odometerReadings[vehicleID],
            now: now
        )
        enterEditing(&state)
    }

    /// 保存済み整備記録を編集入力へ変換します。
    ///
    /// 責務: 指定IDの1件を見つけて編集段階へ移行します。
    private static func beginEditing(id: MaintenanceRecordID, in state: inout MaintenanceState) {
        guard let record = state.records.first(where: { $0.id == id }) else { return }
        state.draft = MaintenanceEditorDraft(record: record)
        enterEditing(&state)
    }

    /// 編集段階へ移り、前回の問題と失敗を消します。
    private static func enterEditing(_ state: inout MaintenanceState) {
        state.phase = .editing
        state.failureKey = nil
        state.draftIssues = []
        state.pendingConfirmation = nil
    }

    /// 現在の入力へ明細を1件追加します。
    ///
    /// 責務: 部品と作業の型から「前回と同じ」を反映した明細を作り、入力の末尾へ加えます。
    private static func addWorkItem(
        partID: MaintenanceCatalogPartID?,
        workType: MaintenanceWorkType,
        to state: inout MaintenanceState
    ) {
        guard let draft = state.draft else { return }
        state.draft?.workItems.append(MaintenanceDraftFactory.makeWorkItem(
            partID: partID,
            workType: workType,
            vehicleID: draft.vehicleID,
            records: state.records,
            catalog: state.catalog
        ))
    }

    /// 指定締結グループへ個別位置を追加します。
    ///
    /// 責務: 1件の締結グループへ追跡可能な個別締結証跡を追加します。
    private static func addFastener(to groupID: UUID, in state: inout MaintenanceState) {
        guard let index = state.draft?.fastenerGroups.firstIndex(where: { $0.id == groupID }) else { return }
        state.draft?.fastenerGroups[index].installations.append(FastenerInstallationEvidence(position: ""))
    }
}
