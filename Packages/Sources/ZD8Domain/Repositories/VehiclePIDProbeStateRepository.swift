/// 車両別の拡張PID初回プローブ状態および確定結果（対応・非対応・NO DATA）を永続化する能力です。
@MainActor
public protocol VehiclePIDProbeStateRepository: Sendable {
    /// 指定車両の最新プローブ状態を取得します。
    ///
    /// 責務: 再プローブ要否判定に使用する車両単位のプローブ履歴を返します。
    /// - Parameter vehicleID: 照会対象の車両識別子。
    /// - Returns: 保存済みプローブ状態。未プローブ時は `nil`。
    /// - Throws: 永続読込に失敗した場合のエラー。
    func probeState(for vehicleID: VehicleID) throws -> VehiclePIDProbeState?

    /// 指定車両のPID候補ごとの確定プローブ結果一覧を取得します。
    ///
    /// 責務: 既知の対応・NRC非対応・NO DATA確定結果をすべて返します。
    /// - Parameter vehicleID: 照会対象の車両識別子。
    /// - Returns: 確定済みプローブ結果の一覧。
    /// - Throws: 永続読込に失敗した場合のエラー。
    func probeOutcomes(for vehicleID: VehicleID) throws -> [VehiclePIDProbeOutcome]

    /// 車両のプローブ状態と確定結果群を単一トランザクションで保存・更新します。
    ///
    /// 責務: プローブ完了時の状態スナップショットと個別確定結果を整合して永続化します。
    /// - Parameters:
    ///   - state: 保存する車両プローブ状態。
    ///   - outcomes: 追加または更新する確定プローブ結果一覧。
    /// - Throws: 永続書込に失敗した場合のエラー。
    func saveProbeResult(state: VehiclePIDProbeState, outcomes: [VehiclePIDProbeOutcome]) throws

    /// 指定車両に紐づくプローブ状態と確定結果をすべて削除します。
    ///
    /// 責務: 車両削除またはアカウント削除時に残留プローブ状態を一括消去します。
    /// - Parameter vehicleID: 削除対象の車両識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteProbeState(for vehicleID: VehicleID) throws
}
