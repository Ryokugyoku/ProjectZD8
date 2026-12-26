import ZD8Domain

/// ライブ探索スナップショットDBの準備失敗を読取・更新時まで保持します。
struct UnavailablePIDDiscoverySnapshotRepository: PIDDiscoverySnapshotRepository {
    /// 探索スナップショットDBを利用できないことを表す内部エラーです。
    private struct UnavailableError: Error {}

    /// 利用不能な探索スナップショットリポジトリを生成します。
    ///
    /// 責務: 起動時のDB準備失敗を表すリポジトリ境界を生成します。
    init() {}

    /// 探索スナップショットDBを利用できないため失敗します。
    ///
    /// 責務: 探索スナップショット読込の利用不能を永続読込エラーとして通知します。
    /// - Parameters:
    ///   - accountIdentifier: 照会できないアカウント識別子。
    ///   - vehicleID: 照会できない車両識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に探索スナップショットDB利用不能エラー。
    func candidates(
        for accountIdentifier: String,
        vehicleID: VehicleID
    ) throws -> [PIDDiscoveryCandidate] {
        throw UnavailableError()
    }

    /// 探索スナップショットDBを利用できないため失敗します。
    ///
    /// 責務: 探索スナップショット保存の利用不能を永続書込エラーとして通知します。
    /// - Parameters:
    ///   - candidates: 保存できない探索候補一覧。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - vehicleID: 対象車両識別子。
    /// - Throws: 常に探索スナップショットDB利用不能エラー。
    func saveSnapshot(
        _ candidates: [PIDDiscoveryCandidate],
        for accountIdentifier: String,
        vehicleID: VehicleID
    ) throws {
        throw UnavailableError()
    }

    /// 探索スナップショットDBを利用できないため失敗します。
    ///
    /// 責務: 探索スナップショット置換の利用不能を永続書込エラーとして通知します。
    /// - Parameters:
    ///   - candidates: 置換できない探索候補一覧。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - vehicleID: 対象車両識別子。
    /// - Throws: 常に探索スナップショットDB利用不能エラー。
    func replaceSnapshot(
        _ candidates: [PIDDiscoveryCandidate],
        for accountIdentifier: String,
        vehicleID: VehicleID
    ) throws {
        throw UnavailableError()
    }

    /// 探索スナップショットDBを利用できないため失敗します。
    ///
    /// 責務: 車両別探索スナップショット削除の利用不能を永続削除エラーとして通知します。
    /// - Parameters:
    ///   - vehicleID: 削除できない車両識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Throws: 常に探索スナップショットDB利用不能エラー。
    func deleteAll(forVehicleID vehicleID: VehicleID, accountIdentifier: String) throws {
        throw UnavailableError()
    }

    /// 探索スナップショットDBを利用できないため失敗します。
    ///
    /// 責務: アカウント別探索スナップショット全消去の利用不能を永続削除エラーとして通知します。
    /// - Parameter accountIdentifier: 消去できないアカウント識別子。
    /// - Throws: 常に探索スナップショットDB利用不能エラー。
    func deleteAll(for accountIdentifier: String) throws {
        throw UnavailableError()
    }
}
