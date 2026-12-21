import Foundation

/// 明細の入力項目を識別するIDです。辞書のキーにするとJSONオブジェクトとして符号化されます。
nonisolated public struct MaintenanceFieldID: Hashable, Codable, CodingKeyRepresentable, Sendable {
    /// 部品名の項目です。
    public static let partName = MaintenanceFieldID(rawValue: "part_name")
    /// 製品名の項目です。
    public static let productName = MaintenanceFieldID(rawValue: "product_name")
    /// メーカーの項目です。
    public static let manufacturer = MaintenanceFieldID(rawValue: "manufacturer")
    /// 品番の項目です。
    public static let partNumber = MaintenanceFieldID(rawValue: "part_number")
    /// 粘度、規格、型式などの仕様の項目です。
    public static let specification = MaintenanceFieldID(rawValue: "specification")
    /// 数量の項目です。
    public static let quantity = MaintenanceFieldID(rawValue: "quantity")
    /// 数量の単位の項目です。
    public static let quantityUnit = MaintenanceFieldID(rawValue: "quantity_unit")
    /// 旧形式の部品の raw value を保持する項目です。
    public static let legacyComponent = MaintenanceFieldID(rawValue: "legacy_component")
    /// 旧形式の作業種別の raw value を保持する項目です。
    public static let legacyOperation = MaintenanceFieldID(rawValue: "legacy_operation")

    /// 永続化と同期に使用する文字列です。
    public let rawValue: String

    /// 文字列から項目IDを生成します。
    ///
    /// 責務: 1件の項目ID文字列を専用の型へ包みます。
    /// - Parameter rawValue: snake_case の項目ID。
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// 辞書キーの符号化に使うキーです。
    public var codingKey: any CodingKey {
        DictionaryKey(stringValue: rawValue)
    }

    /// 辞書キーから項目IDを復元します。
    ///
    /// 責務: JSONオブジェクトのキー1件を項目IDへ戻します。
    /// - Parameter codingKey: 復号中のキー。
    public init?<T: CodingKey>(codingKey: T) {
        self.init(rawValue: codingKey.stringValue)
    }

    /// 1つの文字列として復号します。
    ///
    /// 責務: JSON上の文字列1件を項目IDへ復元します。
    /// - Parameter decoder: 復号元。
    /// - Throws: 文字列として読めない場合の復号エラー。
    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    /// 1つの文字列として符号化します。
    ///
    /// 責務: 項目IDをJSON上の文字列1件へ書き出します。
    /// - Parameter encoder: 符号化先。
    /// - Throws: 符号化に失敗した場合のエラー。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// 任意の文字列を辞書キーとして扱うための `CodingKey` です。
    private struct DictionaryKey: CodingKey {
        /// キー文字列です。
        let stringValue: String
        /// 配列添字としては使いません。
        var intValue: Int? { nil }

        /// 文字列からキーを生成します。
        ///
        /// 責務: キー文字列をそのまま保持します。
        /// - Parameter stringValue: キー文字列。
        init(stringValue: String) {
            self.stringValue = stringValue
        }

        /// 整数キーは対応しません。
        ///
        /// 責務: 整数キーでの生成を常に拒否します。
        /// - Parameter intValue: 使用しない整数。
        init?(intValue _: Int) {
            return nil
        }
    }
}
