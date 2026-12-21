/// 位置情報の利用許可の状態です。
nonisolated public struct LocationPermission: Equatable, Sendable {
    /// 許可の段階。
    public let level: LocationAuthorizationLevel
    /// 正確な位置が許可されている場合は `true`。概略の位置のみなら `false`。
    public let isPreciseAccuracy: Bool

    /// 各項目を指定して `LocationPermission` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        level: LocationAuthorizationLevel,
        isPreciseAccuracy: Bool
    ) {
        self.level = level
        self.isPreciseAccuracy = isPreciseAccuracy
    }

    /// 位置を扱わないプラットフォーム用の許可状態です。
    public static let unsupportedPlatform = LocationPermission(level: .unsupportedPlatform, isPreciseAccuracy: false)
}
