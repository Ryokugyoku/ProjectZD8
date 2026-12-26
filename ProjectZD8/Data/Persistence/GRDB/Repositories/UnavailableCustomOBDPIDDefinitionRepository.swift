import Foundation
import ZD8Domain

/// 独自OBD PID定義DBの準備失敗を読取・更新時まで保持します。
struct UnavailableCustomOBDPIDDefinitionRepository: CustomOBDPIDDefinitionRepository {
    /// 独自PID定義DBを利用できないことを表す内部エラーです。
    private struct UnavailableError: Error {}

    /// 利用不能な独自PID定義リポジトリを生成します。
    ///
    /// 責務: 起動時のDB準備失敗を表すリポジトリ境界を生成します。
    init() {}

    /// 独自PID定義DBを利用できないため失敗します。
    ///
    /// 責務: アカウント別独自PID定義一覧読込の利用不能を永続読込エラーとして通知します。
    /// - Parameter accountIdentifier: 照会できないアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に独自PID定義DB利用不能エラー。
    func activeDefinitions(for accountIdentifier: String) throws -> [CustomOBDPIDDefinition] {
        throw UnavailableError()
    }

    /// 独自PID定義DBを利用できないため失敗します。
    ///
    /// 責務: 車両別独自PID定義一覧読込の利用不能を永続読込エラーとして通知します。
    /// - Parameters:
    ///   - accountIdentifier: 照会できないアカウント識別子。
    ///   - vehicleID: 照会できない車両識別子。
    ///   - includeShared: 共通定義含有指定。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に独自PID定義DB利用不能エラー。
    func activeDefinitions(
        for accountIdentifier: String,
        vehicleID: VehicleID,
        includeShared: Bool
    ) throws -> [CustomOBDPIDDefinition] {
        throw UnavailableError()
    }

    /// 独自PID定義DBを利用できないため失敗します。
    ///
    /// 責務: 単一独自PID定義読込の利用不能を永続読込エラーとして通知します。
    /// - Parameters:
    ///   - id: 照会できない独自PID UUID。
    ///   - accountIdentifier: 照会できないアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に独自PID定義DB利用不能エラー。
    func definition(id: UUID, for accountIdentifier: String) throws -> CustomOBDPIDDefinition? {
        throw UnavailableError()
    }

    /// 独自PID定義DBを利用できないため失敗します。
    ///
    /// 責務: 独自PID定義保存の利用不能を永続書込エラーとして通知します。
    /// - Parameter definition: 保存できない独自PID定義。
    /// - Throws: 常に独自PID定義DB利用不能エラー。
    func upsert(_ definition: CustomOBDPIDDefinition) throws {
        throw UnavailableError()
    }

    /// 独自PID定義DBを利用できないため失敗します。
    ///
    /// 責務: 独自PID墓石削除の利用不能を永続書込エラーとして通知します。
    /// - Parameters:
    ///   - id: 削除できない独自PID UUID。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - deletedAt: 削除日時。
    /// - Throws: 常に独自PID定義DB利用不能エラー。
    func markDeleted(id: UUID, for accountIdentifier: String, deletedAt: Date) throws {
        throw UnavailableError()
    }

    /// 独自PID定義DBを利用できないため失敗します。
    ///
    /// 責務: コミュニティ投稿状態更新の利用不能を永続書込エラーとして通知します。
    /// - Parameters:
    ///   - id: 更新できない独自PID UUID。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - status: 更新予定の状態。
    ///   - recordName: 更新予定のレコード名。
    ///   - updatedAt: 更新日時。
    /// - Throws: 常に独自PID定義DB利用不能エラー。
    func updateCommunityStatus(
        id: UUID,
        for accountIdentifier: String,
        status: CommunitySubmissionStatus,
        recordName: String?,
        updatedAt: Date
    ) throws {
        throw UnavailableError()
    }

    /// 独自PID定義DBを利用できないため失敗します。
    ///
    /// 責務: 車両別独自PID一括削除の利用不能を永続削除エラーとして通知します。
    /// - Parameters:
    ///   - vehicleID: 削除できない車両識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Throws: 常に独自PID定義DB利用不能エラー。
    func deleteAll(forVehicleID vehicleID: VehicleID, accountIdentifier: String) throws {
        throw UnavailableError()
    }

    /// 独自PID定義DBを利用できないため失敗します。
    ///
    /// 責務: アカウント別独自PID全消去の利用不能を永続削除エラーとして通知します。
    /// - Parameter accountIdentifier: 消去できないアカウント識別子。
    /// - Throws: 常に独自PID定義DB利用不能エラー。
    func deleteAll(for accountIdentifier: String) throws {
        throw UnavailableError()
    }
}
