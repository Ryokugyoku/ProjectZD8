import ZD8Domain

/// Public DB 同期状態DBの準備失敗を読取・保存時まで保持します。
struct UnavailablePublicPIDMasterSyncStateRepository: PublicPIDMasterSyncStateRepository {
    /// 同期状態DBを利用できないことを表す内部エラーです。
    private struct UnavailableError: Error {}

    /// 利用不能なPublic DB同期状態リポジトリを生成します。
    ///
    /// 責務: 起動時のDB準備失敗を表すリポジトリ境界を生成します。
    init() {}

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: 同期状態読込の利用不能を明示的な失敗として通知します。
    /// - Parameter vehicleModelCode: 使用しない車両型式コード。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func syncState(for vehicleModelCode: String) throws -> PublicPIDMasterSyncState? {
        throw UnavailableError()
    }

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: 同期状態保存の利用不能を明示的な失敗として通知します。
    /// - Parameter state: 保存できない同期状態。
    /// - Throws: 常に `UnavailableError`。
    func upsertSyncState(_ state: PublicPIDMasterSyncState) throws {
        throw UnavailableError()
    }
}
