/// `OBDPIDDefinition` に対する3段フォールバックで5系統カテゴリを解決するポリシーです。
nonisolated public struct OBDPIDCategoryResolver: Sendable {
    /// ポリシーを生成します。
    ///
    /// 責務: ステートレスなPIDカテゴリ解決ポリシーを生成します。
    public init() {}

    /// 1件のPID定義を3段フォールバック規則で5系統へ分類します。
    ///
    /// 責務: ①カタログ一致 → ②定義の明示カテゴリ → ③要求識別子の既定系統（`.electrical` 最終フォールバック）の順で分類します。
    /// - Parameter definition: 分類対象のPID定義。
    /// - Returns: 解決された5系統カテゴリ。
    public func resolve(for definition: OBDPIDDefinition) -> OBDPIDCategory {
        Self.resolve(for: definition)
    }

    /// 1件のPID定義を3段フォールバック規則で5系統へ分類します。
    ///
    /// 責務: ①カタログ一致 → ②定義の明示カテゴリ → ③要求識別子の既定系統の順で分類します。
    /// - Parameter definition: 分類対象のPID定義。
    /// - Returns: 解決された5系統カテゴリ。
    public static func resolve(for definition: OBDPIDDefinition) -> OBDPIDCategory {
        resolve(
            canonicalMetricKey: definition.canonicalMetricKey,
            explicitCategory: definition.category,
            request: definition.request
        )
    }

    /// 共通指標キー・明示カテゴリ・要求識別子から3段フォールバックで5系統を解決します。
    ///
    /// 責務: 定義全体を持たない文脈でも共通の3段分類規則を適用します。
    /// - Parameters:
    ///   - canonicalMetricKey: 共通指標キー文字列。
    ///   - explicitCategory: 定義に付与された明示カテゴリ。
    ///   - request: OBD要求識別子。
    /// - Returns: 解決された5系統カテゴリ。
    public static func resolve(
        canonicalMetricKey: String?,
        explicitCategory: OBDPIDCategory?,
        request: OBDPIDRequest
    ) -> OBDPIDCategory {
        if let catalogCategory = CanonicalMetricCatalog.descriptor(for: canonicalMetricKey)?.category {
            return catalogCategory
        }
        if let explicitCategory {
            return explicitCategory
        }
        return OBDPIDCategory.category(for: request)
    }
}
