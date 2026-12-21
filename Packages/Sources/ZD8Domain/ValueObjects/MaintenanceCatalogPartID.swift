import Foundation

/// カタログ上の部品を `<領域>.<部位>.<部品>` 形式で識別するIDです。
nonisolated public struct MaintenanceCatalogPartID: Hashable, Codable, Sendable {
    /// 永続化と同期に使用する文字列です。
    public let rawValue: String

    /// 文字列から部品IDを生成します。
    ///
    /// 責務: 1件の部品ID文字列を専用の型へ包みます。
    /// - Parameter rawValue: `engine.lubrication.engine_oil` のような部品ID。
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// 1つの文字列として復号します。
    ///
    /// 責務: JSON上の文字列1件を部品IDへ復元します。
    /// - Parameter decoder: 復号元。
    /// - Throws: 文字列として読めない場合の復号エラー。
    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    /// 1つの文字列として符号化します。
    ///
    /// 責務: 部品IDをJSON上の文字列1件へ書き出します。
    /// - Parameter encoder: 符号化先。
    /// - Throws: 符号化に失敗した場合のエラー。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
