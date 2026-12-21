#if os(macOS)
import Foundation
import ZD8Domain

/// macOS Garage 画面上部ツールバーの表示項目と有効状態を算出する純粋状態です。
struct MacOSGarageToolbarState: Equatable {
    /// ツールバー操作の種別です。
    enum Action: Equatable {
        /// 選択中車両のプロフィール編集を開始します。
        case edit(VehicleID)
        /// 選択中車両の PID 収集設定を開きます。
        case pidSettings(VehicleID)
        /// 車両一覧を同期します。
        case refresh
        /// 新規車両の手動登録を開始します。
        case manualRegistration

        /// `VehicleManagementAction` へ変換します。
        ///
        /// 責務: ツールバー操作種別を Application 層のアクションへ変換します。
        var managementAction: VehicleManagementAction {
            switch self {
            case let .edit(vehicleID):
                return .editRequested(vehicleID)
            case let .pidSettings(vehicleID):
                return .pidSettingsRequested(vehicleID)
            case .refresh:
                return .refreshRequested
            case .manualRegistration:
                return .manualRegistrationRequested
            }
        }
    }

    /// 統合ツールバーに配置する 1 ボタン分の表示仕様です。
    struct ToolbarItemContent: Equatable, Identifiable {
        /// 一意な識別子です（`accessibilityIdentifier` と一致）。
        var id: String { accessibilityIdentifier }
        /// ボタンタイトルのローカライズキーです。
        let titleKey: String
        /// ツールチップ（`.help`）に表示するローカライズキーです。
        let helpKey: String
        /// ボタンの SF Symbol 名です。
        let symbolName: String
        /// 主要強調ボタン（`.borderedProminent`）として描画するかどうかです。
        let isProminent: Bool
        /// ボタンを有効にするかどうかです。
        let isEnabled: Bool
        /// アクセシビリティ識別子です。
        let accessibilityIdentifier: String
        /// 押下時に実行する操作です。
        let action: Action
    }

    /// ツールバー自体を表示するかどうかです。
    let isVisible: Bool
    /// 選択車両に紐づく操作群（「車両を編集」「PID設定」）です。
    let selectionItems: [ToolbarItemContent]
    /// 一覧全体の操作群（「同期」「車両を追加」）です。
    let catalogItems: [ToolbarItemContent]

    /// 現在の車両管理状態と選択車両からツールバー表示仕様を算出します。
    ///
    /// 責務: 識別確認・編集中は非表示とし、選択車両有無と同期中状態に応じて 2 グループのボタン仕様を構築します。
    /// - Parameters:
    ///   - state: 現在の車両管理状態。
    ///   - selectedVehicle: 現在詳細ペインで選択中の車両プロフィール。
    init(state: VehicleManagementState, selectedVehicle: VehicleProfile?) {
        let isVisible = state.editingVehicle == nil && state.phase != .confirmingIdentification
        self.isVisible = isVisible
        guard isVisible else {
            self.selectionItems = []
            self.catalogItems = []
            return
        }
        if let selectedVehicle {
            self.selectionItems = [
                ToolbarItemContent(
                    titleKey: "garage.toolbar.edit",
                    helpKey: "garage.toolbar.edit",
                    symbolName: "slider.horizontal.3",
                    isProminent: false,
                    isEnabled: true,
                    accessibilityIdentifier: "macos-garage-toolbar-edit",
                    action: .edit(selectedVehicle.id)
                ),
                ToolbarItemContent(
                    titleKey: "garage.toolbar.pid_settings",
                    helpKey: "garage.toolbar.pid_settings",
                    symbolName: "waveform.path.ecg",
                    isProminent: false,
                    isEnabled: true,
                    accessibilityIdentifier: "macos-garage-toolbar-pid",
                    action: .pidSettings(selectedVehicle.id)
                )
            ]
        } else {
            self.selectionItems = []
        }
        self.catalogItems = [
            ToolbarItemContent(
                titleKey: "garage.refresh",
                helpKey: "garage.refresh",
                symbolName: "arrow.clockwise",
                isProminent: false,
                isEnabled: state.phase != .loading,
                accessibilityIdentifier: "macos-garage-toolbar-refresh",
                action: .refresh
            ),
            ToolbarItemContent(
                titleKey: "garage.add_vehicle",
                helpKey: "garage.add_vehicle",
                symbolName: "plus",
                isProminent: true,
                isEnabled: true,
                accessibilityIdentifier: "macos-garage-add",
                action: .manualRegistration
            )
        ]
    }
}
#endif
