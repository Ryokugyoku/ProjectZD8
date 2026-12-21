#if os(macOS)
import Foundation
import ZD8Domain

/// macOS サイドバー下部の車両セレクターが表示すべき状態とメニュー項目を解決する純粋モデルです。
struct MacOSSidebarVehicleSelectorState: Equatable {
    /// 車両セレクターの表示フェーズです。
    enum Phase: Equatable {
        /// 登録車両があり、メニューから選択・切替できる状態です。
        case selectable
        /// 初回車両一覧を読み込み中で操作を受け付けない状態です。
        case loading
        /// 車両が 0 台で、クリックによりガレージへ遷移できる状態です。
        case empty
        /// 車両一覧の読み込みに失敗し、再操作できる状態です。
        case unavailable
        /// アカウント削除中または状態未確定のため非活性表示にする状態です。
        case disabledEmpty
    }

    /// 環境のロケール切替に追従できる車両表示タイトルです。
    enum DisplayTitle: Equatable {
        /// 車両名または識別子から整形した確定文字列です。
        case verbatim(String)
        /// 名称と識別子がともに未設定のときに使うローカライズキーと年式補足です。
        case localizedKey(String, yearSuffix: String?)
    }

    /// 車両切替メニューに表示する 1 台分の項目です。
    struct MenuItem: Equatable, Identifiable {
        /// 車両の一意識別子です。
        let id: VehicleID
        /// 1 行表示およびツールチップ用の表示タイトルです。
        let title: DisplayTitle
        /// 現在サイドバーで選択中かどうかを示します。
        let isSelected: Bool
        /// 現在この車両でアクティブな OBD 接続セッションがあるかを示します。
        let isConnected: Bool
    }

    /// 現在の表示フェーズです。
    let phase: Phase
    /// 現在サイドバーで選択中の車両項目です。
    let selectedVehicle: MenuItem?
    /// 車両切替メニューへ並べる全車両項目です。
    let menuItems: [MenuItem]

    /// 車両管理・接続セッション・アカウント削除状態からサイドバー車両セレクターの表示状態を構築します。
    ///
    /// 責務: 選択中の車両解決、表示フェーズ判定、メニュー項目の組み立てを一貫した規則でまとめます。
    /// - Parameters:
    ///   - vehicles: 現在のアカウントに属する登録車両一覧。
    ///   - selectedVehicleID: AppShell が現在保持している選択車両 ID。
    ///   - activeConnectionVehicleID: `activeSession?.vehicle?.id` から取得した接続中車両 ID。
    ///   - vehiclePhase: 車両管理ワークフローの現在段階。
    ///   - hasLoadedVehicles: 初回車両一覧の読込完了フラグ。
    ///   - failureKey: 車両一覧読込失敗時のエラーキー。
    ///   - accountDeletionPhase: アカウント削除の現在段階。
    /// - Returns: 解決済みの `MacOSSidebarVehicleSelectorState`。
    static func resolve(
        vehicles: [VehicleProfile],
        selectedVehicleID: VehicleID?,
        activeConnectionVehicleID: VehicleID?,
        vehiclePhase: VehicleManagementState.Phase,
        hasLoadedVehicles: Bool,
        failureKey: String?,
        accountDeletionPhase: AccountDeletionPhase
    ) -> MacOSSidebarVehicleSelectorState {
        let phase = resolvePhase(
            vehicles: vehicles,
            vehiclePhase: vehiclePhase,
            hasLoadedVehicles: hasLoadedVehicles,
            failureKey: failureKey,
            accountDeletionPhase: accountDeletionPhase
        )
        guard phase == .selectable else {
            return MacOSSidebarVehicleSelectorState(phase: phase, selectedVehicle: nil, menuItems: [])
        }
        let resolvedID = resolveSelectedVehicleID(
            currentSelectedVehicleID: selectedVehicleID,
            vehicles: vehicles,
            activeConnectionVehicleID: activeConnectionVehicleID,
            accountDeletionPhase: accountDeletionPhase
        )
        let items = vehicles.map { vehicle in
            MenuItem(
                id: vehicle.id,
                title: displayTitle(for: vehicle),
                isSelected: vehicle.id == resolvedID,
                isConnected: activeConnectionVehicleID == vehicle.id
            )
        }
        let selectedItem = items.first(where: \.isSelected)
        return MacOSSidebarVehicleSelectorState(
            phase: .selectable,
            selectedVehicle: selectedItem,
            menuItems: items
        )
    }

    /// 車両一覧・読込段階・アカウント削除段階からセレクターの表示フェーズを判定します。
    ///
    /// 責務: アカウント削除中ガード、再同期中のチラつき防止、空・読込中・失敗の 5 状態を判定します。
    /// - Parameters:
    ///   - vehicles: 登録車両一覧。
    ///   - vehiclePhase: 車両管理ワークフロー段階。
    ///   - hasLoadedVehicles: 読込完了フラグ。
    ///   - failureKey: 失敗時のローカライズキー。
    ///   - accountDeletionPhase: アカウント削除段階。
    /// - Returns: 判定された表示フェーズ。
    static func resolvePhase(
        vehicles: [VehicleProfile],
        vehiclePhase: VehicleManagementState.Phase,
        hasLoadedVehicles: Bool,
        failureKey: String?,
        accountDeletionPhase: AccountDeletionPhase
    ) -> Phase {
        guard accountDeletionPhase == .idle else {
            return .disabledEmpty
        }
        if !vehicles.isEmpty {
            return .selectable
        }
        if vehiclePhase == .loading {
            return .loading
        }
        if failureKey != nil {
            return .unavailable
        }
        return hasLoadedVehicles ? .empty : .disabledEmpty
    }

    /// AppShell が保持すべき選択車両 ID を優先順位に従って解決します。
    ///
    /// 責務: 既存選択の維持、OBD 接続追従、接続中→既定→先頭のフォールバック、空・削除時のクリアを行います。
    /// - Parameters:
    ///   - currentSelectedVehicleID: 現在の AppShell 選択車両 ID。
    ///   - vehicles: 登録車両一覧。
    ///   - activeConnectionVehicleID: `activeSession?.vehicle?.id` から取得した接続中車両 ID。
    ///   - accountDeletionPhase: アカウント削除段階。
    ///   - preferActiveConnection: 新しい接続車両の確定時など、接続中車両を既存選択より優先する場合は `true`。
    /// - Returns: 正規化された選択車両 ID。対象なしまたはアカウント削除中は `nil`。
    static func resolveSelectedVehicleID(
        currentSelectedVehicleID: VehicleID?,
        vehicles: [VehicleProfile],
        activeConnectionVehicleID: VehicleID?,
        accountDeletionPhase: AccountDeletionPhase,
        preferActiveConnection: Bool = false
    ) -> VehicleID? {
        guard accountDeletionPhase == .idle, !vehicles.isEmpty else {
            return nil
        }
        let validIDs = Set(vehicles.map(\.id))
        if preferActiveConnection,
           let activeConnectionVehicleID,
           validIDs.contains(activeConnectionVehicleID) {
            return activeConnectionVehicleID
        }
        if let currentSelectedVehicleID,
           validIDs.contains(currentSelectedVehicleID) {
            return currentSelectedVehicleID
        }
        if let activeConnectionVehicleID,
           validIDs.contains(activeConnectionVehicleID) {
            return activeConnectionVehicleID
        }
        return vehicles.first(where: \.isDefault)?.id ?? vehicles.first?.id
    }

    /// 車両プロフィールから 1 行表示・ツールチップ用の表示タイトルを生成します。
    ///
    /// 責務: 車両名→識別子→未設定キーの順にフォールバックし、年式重複を避けてグループ区切りなしで連結します。
    /// - Parameter vehicle: 表示対象の車両プロフィール。
    /// - Returns: 環境ロケールに追従する表示タイトル。
    static func displayTitle(for vehicle: VehicleProfile) -> DisplayTitle {
        let trimmedName = vehicle.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedIdentifier = vehicle.displayIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseText = !trimmedName.isEmpty ? trimmedName : trimmedIdentifier
        let yearText = vehicle.modelYear.map { String($0) }

        guard !baseText.isEmpty else {
            return .localizedKey("garage.unnamed_vehicle", yearSuffix: yearText)
        }
        if let yearText, !baseText.hasSuffix(yearText) {
            return .verbatim("\(baseText) \(yearText)")
        }
        return .verbatim(baseText)
    }

    /// Maintenance へ `vehicleSelected` を送出してよい状態かを判定します。
    ///
    /// 責務: 編集中シート・保存中・未保存破棄確認アラート表示中の割り込み送出を抑制します。
    /// - Parameters:
    ///   - draftIsActive: `MaintenanceState.draft != nil` かどうか。
    ///   - isSaving: `MaintenanceState.phase == .saving` かどうか。
    ///   - hasPendingConfirmation: `MaintenanceState.pendingConfirmation != nil` かどうか。
    /// - Returns: 選択同期アクションを送出してよい場合は `true`。
    static func canSyncMaintenanceSelection(
        draftIsActive: Bool,
        isSaving: Bool,
        hasPendingConfirmation: Bool
    ) -> Bool {
        !draftIsActive && !isSaving && !hasPendingConfirmation
    }

    /// Maintenance 側の車両選択変化を AppShell 側へ逆同期すべきかを判定します。
    ///
    /// 責務: 車両一覧変更に伴う Maintenance の `vehicles.first` 自動フォールバックを無視し、有効車両間の明示切替だけを採択します。
    /// - Parameters:
    ///   - oldValue: 変更前の Maintenance 選択車両 ID。
    ///   - newValue: 変更後の Maintenance 選択車両 ID。
    ///   - currentAppShellSelection: 現在の AppShell 選択車両 ID。
    ///   - vehicles: 現在の登録車両一覧。
    ///   - accountDeletionPhase: アカウント削除段階。
    /// - Returns: AppShell 側の選択 ID を `newValue` へ更新すべき場合は `true`。
    static func shouldAdoptMaintenanceSelection(
        oldValue: VehicleID?,
        newValue: VehicleID?,
        currentAppShellSelection: VehicleID?,
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase
    ) -> Bool {
        guard accountDeletionPhase == .idle else {
            return false
        }
        guard let oldValue, let newValue, oldValue != newValue else {
            return false
        }
        guard newValue != currentAppShellSelection else {
            return false
        }
        let validIDs = Set(vehicles.map(\.id))
        return validIDs.contains(oldValue) && validIDs.contains(newValue)
    }
}
#endif
