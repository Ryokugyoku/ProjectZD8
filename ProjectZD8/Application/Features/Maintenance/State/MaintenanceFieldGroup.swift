import Foundation
import ZD8Domain

/// 区分ごとにまとめた入力項目の定義です。
nonisolated struct MaintenanceFieldGroup: Equatable, Sendable {
    /// 区分です。
    let kind: MaintenanceFieldGroupKind
    /// 区分に属する入力項目です。
    let fields: [MaintenanceFieldDefinition]
}
