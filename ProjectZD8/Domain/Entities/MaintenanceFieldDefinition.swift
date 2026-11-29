import Foundation

/// カタログが定義する入力項目1つです。
nonisolated struct MaintenanceFieldDefinition: Equatable, Sendable {
    /// 項目IDです。
    let id: MaintenanceFieldID
    /// 表示名のローカライズキーです。
    let localizationKey: String
    /// 入力形式です。
    let kind: MaintenanceFieldKind
    /// 必須項目かを示します。
    let isRequired: Bool
}
