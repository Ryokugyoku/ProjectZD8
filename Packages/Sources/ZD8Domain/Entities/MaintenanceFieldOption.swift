import Foundation

/// 選択式の入力項目が持つ選択肢1つです。
nonisolated public struct MaintenanceFieldOption: Equatable, Sendable {
    /// 値として保存する選択肢IDです。
    public let id: String
    /// 表示名のローカライズキーです。
    public let localizationKey: String

    /// 各項目を指定して `MaintenanceFieldOption` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        id: String,
        localizationKey: String
    ) {
        self.id = id
        self.localizationKey = localizationKey
    }
}
