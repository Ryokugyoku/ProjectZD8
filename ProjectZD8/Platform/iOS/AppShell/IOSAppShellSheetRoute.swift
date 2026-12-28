#if os(iOS)
import Foundation
import ZD8Domain

/// iOS AppShell ルート上の単一 `.sheet(item:)` で提示するシート種別を識別します。
///
/// 優先順位解決・`.fullScreenCover` との排他・対話的閉鎖および一時退避後の `onDismiss` 発火判定を純粋ロジックとして集約します。
enum IOSAppShellSheetRoute: Identifiable, Equatable, Sendable {
    /// 対話的スワイプ閉じ操作時にモデルへ通知すべき閉鎖対象です。
    enum InteractiveDismissTarget: Equatable, Sendable {
        /// 車両不明ログの紐付けシートを閉じます。
        case vehicleUnknownAssignment
        /// 設定シートを閉じます。
        case settings
        /// 車両別 PID 設定シートを閉じます。
        case pidSettings
    }

    /// プライマリーアダプター設定後（設定シート閉鎖後）の自動記録開始方法選択シートです。
    case automaticRecordingChoice
    /// 車両を特定できなかった走行ログの紐付けシートです。
    case vehicleUnknownAssignment
    /// アプリ全体およびアダプター設定シートです。
    case settings
    /// 対象車両の PID 設定シートです。
    case pidSettings(VehicleID)

    /// SwiftUI `.sheet(item:)` が表示ルートを一意に識別するための安定識別子です。
    var id: String {
        switch self {
        case .automaticRecordingChoice:
            "automaticRecordingChoice"
        case .vehicleUnknownAssignment:
            "vehicleUnknownAssignment"
        case .settings:
            "settings"
        case let .pidSettings(vehicleID):
            "pidSettings-\(vehicleID.rawValue.uuidString)"
        }
    }

    /// 各モデル状態から現在表示すべき単一のルートシートを解決します。
    ///
    /// 責務: 削除フロー中に設定シートが表示されていた場合は他シートやフラグ変化より最優先で `.settings` を維持し、
    /// 車両登録・編集 `.fullScreenCover` 表示中は `nil` を返して競合を遮断し、
    /// それ以外は設定シート表示中の自動記録選択抑止を踏まえて優先順位（自動記録選択〔設定非表示時〕 ＞ 車両不明紐付け ＞ 設定 ＞ PID 設定）で 1 件を選択します。
    /// - Parameters:
    ///   - isVehicleEditorPresented: 車両登録・編集フルスクリーンモーダルが表示中かどうか。
    ///   - isAutomaticRecordingChoicePresented: プライマリーアダプター設定後の自動記録開始方法選択シートを表示すべきかどうか。
    ///   - isVehicleUnknownAssignmentPresented: 車両不明ログ紐付けシートが表示中かどうか。
    ///   - isSettingsPresented: 設定シートが表示中かどうか。
    ///   - pidSettingsVehicleID: 車両管理状態が保持する PID 設定対象車両 ID。
    ///   - vehicles: 現在の登録済み車両一覧。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    ///   - wasSettingsPresented: 直前に表示していたルートシートが `.settings` であったかどうか。
    /// - Returns: 表示すべきルートシート。表示対象がないか競合抑止時は `nil`。
    static func resolve(
        isVehicleEditorPresented: Bool,
        isAutomaticRecordingChoicePresented: Bool,
        isVehicleUnknownAssignmentPresented: Bool,
        isSettingsPresented: Bool,
        pidSettingsVehicleID: VehicleID?,
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase,
        wasSettingsPresented: Bool = false
    ) -> IOSAppShellSheetRoute? {
        if !AccountDeletionNavigationPolicy.allowsSettingsDismiss(for: accountDeletionPhase),
           isSettingsPresented || wasSettingsPresented {
            return .settings
        }
        guard !isVehicleEditorPresented else { return nil }
        if isAutomaticRecordingChoicePresented, !isSettingsPresented {
            return .automaticRecordingChoice
        }
        if isVehicleUnknownAssignmentPresented {
            return .vehicleUnknownAssignment
        }
        if isSettingsPresented {
            return .settings
        }
        return resolvePIDSettingsRoute(
            pidSettingsVehicleID: pidSettingsVehicleID,
            vehicles: vehicles,
            accountDeletionPhase: accountDeletionPhase,
            isSettingsPresented: isSettingsPresented,
            isVehicleEditorPresented: isVehicleEditorPresented,
            isVehicleUnknownAssignmentPresented: isVehicleUnknownAssignmentPresented,
            isAutomaticRecordingChoicePresented: isAutomaticRecordingChoicePresented
        )
    }

    /// 車両別 PID 設定シートを提示できる場合に限り `.pidSettings` ルートを解決します。
    ///
    /// 責務: `IOSPIDSettingsSheetPresentationPolicy` の条件を満たす場合のみ対象車両の PID 設定シートを返します。
    /// - Parameters:
    ///   - pidSettingsVehicleID: 車両管理状態が保持する PID 設定対象車両 ID。
    ///   - vehicles: 現在の登録済み車両一覧。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    ///   - isSettingsPresented: 設定シートが表示中かどうか。
    ///   - isVehicleEditorPresented: 車両登録・編集フルスクリーンモーダルが表示中かどうか。
    ///   - isVehicleUnknownAssignmentPresented: 車両不明ログ紐付けシートが表示中かどうか。
    ///   - isAutomaticRecordingChoicePresented: 自動記録開始方法選択シートを表示すべきかどうか。
    /// - Returns: PID 設定シートを表示可能な場合は `.pidSettings`、それ以外は `nil`。
    private static func resolvePIDSettingsRoute(
        pidSettingsVehicleID: VehicleID?,
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase,
        isSettingsPresented: Bool,
        isVehicleEditorPresented: Bool,
        isVehicleUnknownAssignmentPresented: Bool,
        isAutomaticRecordingChoicePresented: Bool
    ) -> IOSAppShellSheetRoute? {
        guard let pidSettingsVehicleID else { return nil }
        let canPresentPIDSettings = IOSPIDSettingsSheetPresentationPolicy.isSheetPresented(
            pidSettingsVehicleID: pidSettingsVehicleID,
            vehicles: vehicles,
            accountDeletionPhase: accountDeletionPhase,
            isSettingsPresented: isSettingsPresented,
            isVehicleEditorPresented: isVehicleEditorPresented,
            isVehicleUnknownAssignmentPresented: isVehicleUnknownAssignmentPresented,
            isAutomaticRecordingChoicePresented: isAutomaticRecordingChoicePresented
        )
        return canPresentPIDSettings ? .pidSettings(pidSettingsVehicleID) : nil
    }

    /// `.sheet(item:)` の `Binding.set` でルートが閉じられた際に発行すべき閉鎖対象を返します。
    ///
    /// 責務: 選択必須シート、車両登録退避中の紐付けシート、およびアカウント削除進行中の設定シートに対する閉鎖通知をフィルタします。
    /// - Parameters:
    ///   - route: 閉じ操作時点で表示されていたルート。
    ///   - registrationFlowPhase: 車両不明ログ紐付け画面の車両登録遷移フェーズ。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    /// - Returns: 閉鎖アクションを送出すべき対象。書き込みを無視する場合は `nil`。
    static func interactiveDismissTarget(
        for route: IOSAppShellSheetRoute,
        registrationFlowPhase: VehicleUnknownSessionAssignmentState.VehicleRegistrationFlowPhase,
        accountDeletionPhase: AccountDeletionPhase = .idle
    ) -> InteractiveDismissTarget? {
        switch route {
        case .automaticRecordingChoice:
            return nil
        case .vehicleUnknownAssignment:
            guard IOSVehicleUnknownAssignmentSheetTransition.shouldDismissAssignmentInteractively(
                isPresented: false,
                registrationFlowPhase: registrationFlowPhase
            ) else {
                return nil
            }
            return .vehicleUnknownAssignment
        case .settings:
            guard AccountDeletionNavigationPolicy.allowsSettingsDismiss(for: accountDeletionPhase) else {
                return nil
            }
            return .settings
        case .pidSettings:
            return .pidSettings
        }
    }

    /// シート `onDismiss` 時に車両不明ログ紐付けから車両登録への一時退避遷移を発火すべきかを返します。
    ///
    /// 責務: 直前に表示していたルートが `.vehicleUnknownAssignment` かつ登録退避フェーズのときだけ `true` を返し、
    /// 他シート閉鎖時の誤発火を防止します。
    /// - Parameters:
    ///   - dismissedRoute: 閉鎖直前に表示されていたルート。
    ///   - registrationFlowPhase: 車両不明ログ紐付け画面の車両登録遷移フェーズ。
    /// - Returns: 車両登録モーダル起動遷移を実行すべき場合は `true`。
    static func shouldHandleAssignmentSheetDismiss(
        dismissedRoute: IOSAppShellSheetRoute?,
        registrationFlowPhase: VehicleUnknownSessionAssignmentState.VehicleRegistrationFlowPhase
    ) -> Bool {
        guard dismissedRoute == .vehicleUnknownAssignment else { return false }
        return IOSVehicleUnknownAssignmentSheetTransition.onAssignmentSheetDismiss(
            registrationFlowPhase: registrationFlowPhase
        )
    }
}
#endif
