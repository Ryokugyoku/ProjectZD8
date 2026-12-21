import Foundation
import ZD8Domain

extension UnavailableConnectionSessionRepository {
    /// Rawログ読込要求を利用不能として失敗させます。
    ///
    /// 責務: 1件のRawログ照会を明示的な保存先利用不能へ変換します。
    /// - Parameter sessionID: 読み込めないセッションID。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 指定PID絞り込みRawログ読込要求を利用不能として失敗させます。
    ///
    /// 責務: 1件のPID限定Rawログ照会を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - sessionID: 読み込めないセッションID。
    ///   - requests: 抽出できないOBD Service/PID集合。
    ///   - sequence: 使用しない記録順序カーソル。
    ///   - limit: 使用しない最大取得件数。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func entries(
        for sessionID: ConnectionSessionID,
        matching requests: Set<OBDPIDRequest>,
        after sequence: Int64?,
        limit: Int
    ) throws -> [ConnectionSessionRawLogEntry] {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 車両別Rawログ読込要求を利用不能として失敗させます。
    ///
    /// 責務: 1件の車両別Rawログ照会を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - vehicleID: 読み込めない登録車両ID。
    ///   - accountIdentifier: 読み込めないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func entries(
        for vehicleID: VehicleID,
        accountIdentifier: String
    ) throws -> [VehicleConnectionSessionRawLogEntry] {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// CloudKit保存済み更新を利用不能として失敗させます。
    ///
    /// 責務: 1件のCloudKit保存結果を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - sessionID: 更新できないセッションID。
    ///   - manifestDigest: 保存できないManifest SHA-256。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// CloudKit失敗状態の更新を利用不能として失敗させます。
    ///
    /// 責務: 1件のCloudKit失敗状態を明示的な保存先利用不能へ変換します。
    /// - Parameter sessionID: 更新できないセッションID。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// Mac受領証保存を利用不能として失敗させます。
    ///
    /// 責務: 1件のMac受領証を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - receipt: 保存できないMac受領証。
    ///   - sessionID: 更新できないセッションID。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 検証済み転送の取込を利用不能として失敗させます。
    ///
    /// 責務: 1件の検証済み転送を明示的な保存先利用不能へ変換します。
    /// - Parameter transfer: 取り込めない検証済み転送Payload。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// セッション概要取込を利用不能として失敗させます。
    ///
    /// 責務: 1件のCloudKit概要取込要求を明示的な保存先利用不能へ変換します。
    /// - Parameter metadata: 取り込めないセッション概要。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func importCloudMetadata(_ metadata: ConnectionSessionCloudMetadata) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// オンデマンドRaw復元を利用不能として失敗させます。
    ///
    /// 責務: 1件の検証済みRaw復元要求を明示的な保存先利用不能へ変換します。
    /// - Parameter transfer: 復元できない転送Payload。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func restoreVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// Raw最終閲覧日時更新を利用不能として失敗させます。
    ///
    /// 責務: 1件のRaw閲覧記録要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - date: 保存できない閲覧日時。
    ///   - sessionID: 更新できないセッションID。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func markRawLogAccessed(at date: Date, sessionID: ConnectionSessionID) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// ローカルRawログ除去を利用不能として失敗させます。
    ///
    /// 責務: 1件のローカル除去要求を明示的な保存先利用不能へ変換します。
    /// - Parameter sessionID: 除去できないセッションID。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// メタデータ再公開待ちセッションの照会を利用不能として失敗させます。
    ///
    /// 責務: 再公開待ちセッションIDの取得要求を明示的な保存先利用不能へ変換します。
    /// - Parameter accountIdentifier: 取得できないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func pendingMetadataPublishSessionIDs(for accountIdentifier: String) throws -> Set<ConnectionSessionID> {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// メタデータ再公開待ちフラグの解除を利用不能として失敗させます。
    ///
    /// 責務: 再公開待ちフラグ解除要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - sessionID: 更新できないセッションID。
    ///   - expectedVehicleUpdatedAt: 使用しない期待車両更新日時。
    ///   - expectedStopReviewDecision: 使用しない期待停止確認結果。
    ///   - expectedDrivingKPIComputedAt: 使用しない期待走行KPI算出日時。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func clearMetadataPendingPublish(
        sessionID: ConnectionSessionID,
        expectedVehicleUpdatedAt: Date?,
        expectedStopReviewDecision: ConnectionSessionStopReviewDecision?,
        expectedDrivingKPIComputedAt: Date?
    ) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }
}
