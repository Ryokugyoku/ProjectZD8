/// `OBDPIDDefinition` に対する3段フォールバックで5系統カテゴリを解決するポリシーです。
nonisolated public struct OBDPIDCategoryResolver: Sendable {
    /// ポリシーを生成します。
    ///
    /// 責務: ステートレスなPIDカテゴリ解決ポリシーを生成します。
    public init() {}

    /// 1件のPID定義を3段フォールバック規則でオプショナルに5系統へ分類します。
    ///
    /// 責務: ①カタログ一致 → ②定義の明示カテゴリ → ③既知標準PID表の順で解決し、未分類・非標準要求は `nil` を返します。
    /// - Parameter definition: 分類対象のPID定義。
    /// - Returns: 解決された5系統カテゴリ（未分類・非標準要求は `nil`）。
    public func resolveOptional(for definition: OBDPIDDefinition) -> OBDPIDCategory? {
        Self.resolveOptional(for: definition)
    }

    /// 1件のPID定義を3段フォールバック規則でオプショナルに5系統へ分類します。
    ///
    /// 責務: ①カタログ一致 → ②定義の明示カテゴリ → ③既知標準PID表の順で解決し、未分類・非標準要求は `nil` を返します。
    /// - Parameter definition: 分類対象のPID定義。
    /// - Returns: 解決された5系統カテゴリ（未分類・非標準要求は `nil`）。
    public static func resolveOptional(for definition: OBDPIDDefinition) -> OBDPIDCategory? {
        resolveOptional(
            canonicalMetricKey: definition.canonicalMetricKey,
            explicitCategory: definition.category,
            request: definition.request
        )
    }

    /// 共通指標キー・明示カテゴリ・要求識別子から3段フォールバックでオプショナルに5系統を解決します。
    ///
    /// 責務: 定義全体を持たない文脈でも未分類・非標準要求を `nil` として3段分類規則を適用します。
    /// - Parameters:
    ///   - canonicalMetricKey: 共通指標キー文字列。
    ///   - explicitCategory: 定義に付与された明示カテゴリ。
    ///   - request: OBD要求識別子。
    /// - Returns: 解決された5系統カテゴリ（未分類・非標準要求は `nil`）。
    public static func resolveOptional(
        canonicalMetricKey: String?,
        explicitCategory: OBDPIDCategory?,
        request: OBDPIDRequest
    ) -> OBDPIDCategory? {
        if let catalogCategory = CanonicalMetricCatalog.descriptor(for: canonicalMetricKey)?.category {
            return catalogCategory
        }
        if let explicitCategory {
            return explicitCategory
        }
        return OBDPIDCategory.knownCategory(for: request)
    }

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
        resolveOptional(for: definition) ?? .electrical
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
        resolveOptional(
            canonicalMetricKey: canonicalMetricKey,
            explicitCategory: explicitCategory,
            request: request
        ) ?? .electrical
    }
}
