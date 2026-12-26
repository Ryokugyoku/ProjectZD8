import Foundation

/// 端末内で作成した独自OBD PID定義（下書き・投稿状態含む）を永続化する契約です。
@MainActor
public protocol CustomOBDPIDDefinitionRepository: Sendable {
    /// 指定アカウントの有効な独自PID定義一覧（削除墓石を除く）を取得します。
    ///
    /// 責務: アカウントに属する未削除の独自PIDを最終更新日時の新しい順で返します。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Returns: 未削除の独自PID定義一覧。
    /// - Throws: 永続読込に失敗した場合のリポジトリエラー。
    func activeDefinitions(for accountIdentifier: String) throws -> [CustomOBDPIDDefinition]

    /// 指定アカウント・車両に対応する有効な独自PID定義一覧を取得します。
    ///
    /// 責務: 対象車両固有の独自PIDおよびオプションで全車両共通（`vehicleID == nil`）定義を返します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象車両の識別子。
    ///   - includeShared: 全車両共通（`vehicleID == nil`）定義を含める場合は `true`。
    /// - Returns: 条件に一致する未削除の独自PID定義一覧。
    /// - Throws: 永続読込に失敗した場合のリポジトリエラー。
    func activeDefinitions(
        for accountIdentifier: String,
        vehicleID: VehicleID,
        includeShared: Bool
    ) throws -> [CustomOBDPIDDefinition]

    /// 指定IDの独自PID定義を取得します（削除墓石は除外）。
    ///
    /// 責務: アカウント所有境界を検証しつつ単一の独自PID定義を復元します。
    /// - Parameters:
    ///   - id: 取得対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Returns: 一致する独自PID定義。存在しないか削除済みの場合は `nil`。
    /// - Throws: 永続読込に失敗した場合のリポジトリエラー。
    func definition(id: UUID, for accountIdentifier: String) throws -> CustomOBDPIDDefinition?

    /// 独自PID定義を登録または更新します。
    ///
    /// 責務: 下書き・確定状態・メタデータを含めて独自PID定義を永続化します。
    /// - Parameter definition: 保存する独自PID定義。
    /// - Throws: スキーマ制約または永続書込に失敗した場合のエラー。
    func upsert(_ definition: CustomOBDPIDDefinition) throws

    /// 独自PID定義へ削除墓石を記録し、同一 `customPIDID` の未送信アウトボックスを整合キャンセルします。
    ///
    /// 責務: 単一トランザクション内で論理削除日時を設定し、未送信のコミュニティ投稿予約を除去します。
    /// - Parameters:
    ///   - id: 削除対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - deletedAt: 記録する削除日時。
    /// - Throws: 永続書込に失敗した場合のエラー。
    func markDeleted(id: UUID, for accountIdentifier: String, deletedAt: Date) throws

    /// 独自PID定義のコミュニティ投稿状態と公開レコード名を更新します。
    ///
    /// 責務: アウトボックス投入・送信完了・審査結果同期に伴う状態遷移を反映します。
    /// - Parameters:
    ///   - id: 更新対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - status: 新しいコミュニティ投稿状態。
    ///   - recordName: CloudKit Public DB レコード名（`csub-<UUID>`）。未設定時は `nil`。
    ///   - updatedAt: 更新日時。
    /// - Throws: 永続書込に失敗した場合のエラー。
    func updateCommunityStatus(
        id: UUID,
        for accountIdentifier: String,
        status: CommunitySubmissionStatus,
        recordName: String?,
        updatedAt: Date
    ) throws

    /// 指定車両に紐づく独自PID定義のみをすべて削除します（`vehicleID == nil` の共通定義は保持）。
    ///
    /// 責務: 車両削除カスケード時に当該車両専用の独自PIDのみを消去し、全車両共通定義を残置します。
    /// - Parameters:
    ///   - vehicleID: 削除対象の車両識別子。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteAll(forVehicleID vehicleID: VehicleID, accountIdentifier: String) throws

    /// 指定アカウントに属する独自PID定義（`vehicleID == nil` 含むすべて）を完全消去します。
    ///
    /// 責務: アカウント削除・遠隔失効時に端末内の全独自PIDデータを物理消去します。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteAll(for accountIdentifier: String) throws
}
