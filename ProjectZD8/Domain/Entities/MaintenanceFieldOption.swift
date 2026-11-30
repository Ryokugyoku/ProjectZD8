import Foundation

/// 選択式の入力項目が持つ選択肢1つです。
nonisolated struct MaintenanceFieldOption: Equatable, Sendable {
    /// 値として保存する選択肢IDです。
    let id: String
    /// 表示名のローカライズキーです。
    let localizationKey: String
}
