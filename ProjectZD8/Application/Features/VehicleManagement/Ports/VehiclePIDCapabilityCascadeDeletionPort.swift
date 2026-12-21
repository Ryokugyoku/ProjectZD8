import ZD8Domain
/// 車両削除時に該当車両へ紐づく車両別PID設定をカスケード削除する境界です。
protocol VehiclePIDCapabilityCascadeDeletionPort: Sendable {
    /// 指定車両の対応PIDおよび収集選択をすべて削除します。
    ///
    /// 責務: 車両削除の一環として対象車両のPID設定をローカルDBから消去します。
    /// - Parameter vehicleID: 削除対象車両の安定識別子。
    /// - Throws: 永続化削除に失敗した場合のエラー。
    func deleteCapabilities(for vehicleID: VehicleID) throws
}
