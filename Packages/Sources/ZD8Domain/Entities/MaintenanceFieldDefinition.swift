import Foundation

/// カタログが定義する入力項目1つです。
nonisolated public struct MaintenanceFieldDefinition: Equatable, Sendable {
    /// 項目IDです。
    public let id: MaintenanceFieldID
    /// 表示名のローカライズキーです。
    public let localizationKey: String
    /// 入力形式です。
    public let kind: MaintenanceFieldKind
    /// 必須項目かを示します。
    public let isRequired: Bool

    /// 各項目を指定して `MaintenanceFieldDefinition` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        id: MaintenanceFieldID,
        localizationKey: String,
        kind: MaintenanceFieldKind,
        isRequired: Bool
    ) {
        self.id = id
        self.localizationKey = localizationKey
        self.kind = kind
        self.isRequired = isRequired
    }
}
