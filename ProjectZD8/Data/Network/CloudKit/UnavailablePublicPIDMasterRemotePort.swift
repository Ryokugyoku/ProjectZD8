import ZD8Domain

/// Public DB 共通 PID マスタの取得境界が利用不能であることを読取時まで保持します。
struct UnavailablePublicPIDMasterRemotePort: PublicPIDMasterRemotePort {
    /// Public DB 取得を利用できないことを表す内部エラーです。
    private struct UnavailableError: Error {}

    /// 利用不能な Public DB 取得ポートを生成します。
    ///
    /// 責務: Public DB を利用できない環境向けの明示失敗境界を構築します。
    init() {}

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: Public DB 差分取得の利用不能を明示的な失敗として通知します。
    /// - Parameters:
    ///   - vehicleModelCode: 使用しない車両型式コード。
    ///   - afterRevision: 使用しない改訂番号。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func fetchDefinitions(
        vehicleModelCode: String,
        afterRevision: Int
    ) async throws -> PublicPIDMasterFetchResult {
        throw UnavailableError()
    }
}
