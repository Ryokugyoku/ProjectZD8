import Foundation

/// ライブ探索で収集した直近の変化統計および選択サンプリング対象スナップショットを永続化する契約です。
@MainActor
public protocol PIDDiscoverySnapshotRepository: Sendable {
    /// 指定アカウント・車両の保存済み探索スナップショット一覧を取得します。
    ///
    /// 責務: 前回探索時の変化統計・最新生応答バイト列・選択状態を復元します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象の車両識別子。
    /// - Returns: 保存済みの探索候補一覧。
    /// - Throws: 永続読込に失敗した場合のエラー。
    func candidates(
        for accountIdentifier: String,
        vehicleID: VehicleID
    ) throws -> [PIDDiscoveryCandidate]

    /// 指定アカウント・車両の探索スナップショットを登録または更新（upsert）します。
    ///
    /// 責務: 探索停止時またはサンプリング選択変更時に候補群を主キー単位で保存します。
    /// - Parameters:
    ///   - candidates: 保存する探索候補一覧。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象の車両識別子。
    /// - Throws: スキーマ制約または永続書込に失敗した場合のエラー。
    func saveSnapshot(
        _ candidates: [PIDDiscoveryCandidate],
        for accountIdentifier: String,
        vehicleID: VehicleID
    ) throws

    /// 指定アカウント・車両の探索スナップショット全体を新しい候補一覧で原子的に置き換えます。
    ///
    /// 責務: 探索結果リセットや全件再収集時に古いスナップショットを破棄して最新状態へ差し替えます。
    /// - Parameters:
    ///   - candidates: 新しい探索候補一覧。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象の車両識別子。
    /// - Throws: スキーマ制約または永続書込に失敗した場合のエラー。
    func replaceSnapshot(
        _ candidates: [PIDDiscoveryCandidate],
        for accountIdentifier: String,
        vehicleID: VehicleID
    ) throws

    /// 指定車両に紐づく探索スナップショットをすべて削除します。
    ///
    /// 責務: 車両削除カスケード時に当該車両の探索履歴を物理消去します。
    /// - Parameters:
    ///   - vehicleID: 削除対象の車両識別子。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteAll(forVehicleID vehicleID: VehicleID, accountIdentifier: String) throws

    /// 指定アカウントに属する探索スナップショットをすべて物理消去します。
    ///
    /// 責務: アカウント削除・遠隔失効時に端末内の全探索スナップショットを消去します。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteAll(for accountIdentifier: String) throws
}
