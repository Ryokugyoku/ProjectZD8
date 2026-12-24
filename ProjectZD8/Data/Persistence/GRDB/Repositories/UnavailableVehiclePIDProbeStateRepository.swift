import ZD8Domain

/// プローブ状態DBの準備失敗を読取・保存時まで保持します。
struct UnavailableVehiclePIDProbeStateRepository: VehiclePIDProbeStateRepository {
    /// プローブ状態DBを利用できないことを表す内部エラーです。
    private struct UnavailableError: Error {}

    /// 利用不能なプローブ状態リポジトリを生成します。
    ///
    /// 責務: 起動時のDB準備失敗を表すリポジトリ境界を生成します。
    init() {}

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: プローブ状態読込の利用不能を明示的な失敗として通知します。
    /// - Parameter vehicleID: 使用しない車両識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func probeState(for vehicleID: VehicleID) throws -> VehiclePIDProbeState? {
        throw UnavailableError()
    }

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: プローブ確定結果読込の利用不能を明示的な失敗として通知します。
    /// - Parameter vehicleID: 使用しない車両識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `UnavailableError`。
    func probeOutcomes(for vehicleID: VehicleID) throws -> [VehiclePIDProbeOutcome] {
        throw UnavailableError()
    }

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: プローブ結果保存の利用不能を明示的な失敗として通知します。
    /// - Parameters:
    ///   - state: 保存できないプローブ状態。
    ///   - outcomes: 保存できない確定結果一覧。
    /// - Throws: 常に `UnavailableError`。
    func saveProbeResult(state: VehiclePIDProbeState, outcomes: [VehiclePIDProbeOutcome]) throws {
        throw UnavailableError()
    }

    /// 常に利用不能エラーを送出します。
    ///
    /// 責務: プローブ状態削除の利用不能を明示的な失敗として通知します。
    /// - Parameter vehicleID: 使用しない車両識別子。
    /// - Throws: 常に `UnavailableError`。
    func deleteProbeState(for vehicleID: VehicleID) throws {
        throw UnavailableError()
    }
}
