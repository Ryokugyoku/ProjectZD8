#if os(iOS)
import Foundation
import ZD8Domain

/// iOS ガレージ車両カードの操作メニュー項目構成とアクセシビリティ識別子を提供する純粋型です。
enum IOSGarageVehicleCardPresentation {
    /// 車両カード右上メニューで選択可能な操作種別です。
    enum ActionKind: String, CaseIterable, Equatable, Sendable {
        /// 全体解析ハブを開きます。
        case openAnalysisHub
        /// 車種・接続先に応じた PID 収集設定を開きます。
        case pidSettings
        /// 車両プロフィール編集画面を開きます。
        case edit
        /// 車両削除の確認フローを開始します。
        case delete
    }

    /// 車両操作メニュー内の 1 項目を表す表示モデルです。
    struct MenuItem: Equatable, Identifiable, Sendable {
        /// 操作種別かつ識別子です。
        let id: ActionKind
        /// ローカライズ済み操作名称のキーです。
        let titleKey: String
        /// 項目に添える SF Symbol 名です。
        let systemImage: String
        /// 破壊的操作（システムレッド強調・別グループ配置）かどうかです。
        let isDestructive: Bool
        /// UI テスト・アクセシビリティ用の識別子です。
        let accessibilityIdentifier: String
    }

    /// メニュー内で視覚的に区切られる操作グループです。
    struct MenuSection: Equatable, Identifiable, Sendable {
        /// セクション識別子（`"primary"` / `"destructive"`）です。
        let id: String
        /// セクション内に並べるメニュー項目一覧です。
        let items: [MenuItem]
    }

    /// 右上操作メニューボタンのアクセシビリティラベル用ローカライズキーです。
    static let menuAccessibilityLabelKey = "garage.vehicle_actions.menu.label"

    /// 右上操作メニューボタンのアクセシビリティ識別子を返します。
    ///
    /// 責務: 車両 ID ごとに一意かつ安定したメニュー識別子文字列を生成します。
    /// - Parameter vehicleID: 対象車両の識別子。
    /// - Returns: `ios-garage-actions-menu-<UUID>` 形式の識別子。
    static func menuAccessibilityIdentifier(for vehicleID: VehicleID) -> String {
        "ios-garage-actions-menu-\(vehicleID.rawValue.uuidString)"
    }

    /// 車両カード全体のアクセシビリティ識別子を返します。
    ///
    /// 責務: 既存 UI テスト契約と一致する車両カード識別子を生成します。
    /// - Parameter vehicleID: 対象車両の識別子。
    /// - Returns: `ios-garage-vehicle-<UUID>` 形式の識別子。
    static func cardAccessibilityIdentifier(for vehicleID: VehicleID) -> String {
        "ios-garage-vehicle-\(vehicleID.rawValue.uuidString)"
    }

    /// 車両型式コードバッジのアクセシビリティ識別子を返します。
    ///
    /// 責務: 車両ごとの型式バッジ識別子を一貫した形式で生成します。
    /// - Parameter vehicleID: 対象車両の識別子。
    /// - Returns: `ios-garage-model-code-<UUID>` 形式の識別子。
    static func modelCodeAccessibilityIdentifier(for vehicleID: VehicleID) -> String {
        "ios-garage-model-code-\(vehicleID.rawValue.uuidString)"
    }

    /// 指定車両に対する操作メニューのセクション一覧を返します。
    ///
    /// 責務: 通常操作グループ（解析・PID設定・編集）と破壊的操作グループ（削除）を分離して返却します。
    /// - Parameter vehicleID: 対象車両の識別子。
    /// - Returns: 通常セクションと破壊的操作セクションの 2 要素配列。
    static func menuSections(for vehicleID: VehicleID) -> [MenuSection] {
        let uuid = vehicleID.rawValue.uuidString
        let primaryItems = [
            MenuItem(
                id: .openAnalysisHub,
                titleKey: "analysis.hub.entry.button",
                systemImage: "chart.xyaxis.line",
                isDestructive: false,
                accessibilityIdentifier: "ios-garage-analysis-hub-\(uuid)"
            ),
            MenuItem(
                id: .pidSettings,
                titleKey: "garage.pid_settings.open",
                systemImage: "waveform.path.ecg",
                isDestructive: false,
                accessibilityIdentifier: "ios-garage-pid-settings-\(uuid)"
            ),
            MenuItem(
                id: .edit,
                titleKey: "garage.edit",
                systemImage: "slider.horizontal.3",
                isDestructive: false,
                accessibilityIdentifier: "ios-garage-edit-\(uuid)"
            ),
        ]
        let destructiveItems = [
            MenuItem(
                id: .delete,
                titleKey: "garage.delete.action",
                systemImage: "trash",
                isDestructive: true,
                accessibilityIdentifier: "ios-garage-delete-\(uuid)"
            ),
        ]
        return [
            MenuSection(id: "primary", items: primaryItems),
            MenuSection(id: "destructive", items: destructiveItems),
        ]
    }
}
#endif
