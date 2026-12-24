/// `CanonicalMetricKey` に紐づく5系統カテゴリ・標準名称キー・期待単位契約を保持するメタデータです。
nonisolated public struct CanonicalMetricDescriptor: Sendable, Equatable, Hashable {
    /// 一意な共通指標キーです。
    public let key: CanonicalMetricKey
    /// 所属する5系統カテゴリです。
    public let category: OBDPIDCategory
    /// カタログ標準の表示名ローカライズキーです。
    public let defaultNameKey: String
    /// 検証済み定義で期待される正規単位文字列です。
    public let expectedUnit: String
    /// 表記互換として許容される代替単位集合です。
    public let allowedAlternativeUnits: Set<String>

    /// 共通指標メタデータを生成します。
    ///
    /// 責務: 共通指標キーに対する所属系統・標準名称キー・期待単位契約を不変値へ固定します。
    /// - Parameters:
    ///   - key: 共通指標キー。
    ///   - category: 所属する5系統カテゴリ。
    ///   - defaultNameKey: 標準表示名キー（省略時は `"canonical_metric.<rawValue>.name"`）。
    ///   - expectedUnit: 期待単位文字列。
    ///   - allowedAlternativeUnits: 許容する代替単位文字列の集合。
    public init(
        key: CanonicalMetricKey,
        category: OBDPIDCategory,
        defaultNameKey: String? = nil,
        expectedUnit: String,
        allowedAlternativeUnits: Set<String> = []
    ) {
        self.key = key
        self.category = category
        self.defaultNameKey = defaultNameKey ?? "canonical_metric.\(key.rawValue).name"
        self.expectedUnit = expectedUnit
        self.allowedAlternativeUnits = allowedAlternativeUnits
    }

    /// 指定された単位文字列が期待単位契約を満たすかを判定します。
    ///
    /// 責務: `expectedUnit` または `allowedAlternativeUnits` に一致する場合のみ `true` を返します。
    /// - Parameter unit: 検証対象の単位文字列。
    /// - Returns: 単位契約に適合する場合は `true`。
    public func acceptsUnit(_ unit: String) -> Bool {
        unit == expectedUnit || allowedAlternativeUnits.contains(unit)
    }
}
