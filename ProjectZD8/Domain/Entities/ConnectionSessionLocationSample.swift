/// 接続セッションに保存された1点の位置です。
nonisolated public struct ConnectionSessionLocationSample: Equatable, Sendable {
    /// セッション内の連番(昇順)。
    public let sequence: Int64
    /// 観測された位置。
    public let fix: LocationFix

    /// 各項目を指定して `ConnectionSessionLocationSample` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        sequence: Int64,
        fix: LocationFix
    ) {
        self.sequence = sequence
        self.fix = fix
    }
}
