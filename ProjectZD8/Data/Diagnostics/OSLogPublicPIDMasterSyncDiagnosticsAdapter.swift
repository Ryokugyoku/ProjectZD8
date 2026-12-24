import Foundation
import OSLog

/// Public PID マスタの同期状態永続化失敗を統合ログ(`Logger`)へ出力します。
@MainActor
final class OSLogPublicPIDMasterSyncDiagnosticsAdapter: PublicPIDMasterSyncDiagnosticsPort {
    /// 出力先のロガーです。
    private let logger = Logger(subsystem: DiagnosticsLogSubsystem.identifier, category: "ProductDatabasePersistence")

    /// 診断記録アダプターを生成します。
    ///
    /// 責務: 状態を持たないログ出力アダプターを初期化します。
    init() {}

    /// 同期状態の永続化失敗を警告ログとして出力します。
    ///
    /// 責務: 型式コードとエラーのドメイン・コードを公開で、詳細エラーを非公開で出力します。
    /// - Parameters:
    ///   - vehicleModelCode: 同期対象の正規化済み車両型式コード。
    ///   - error: 永続化時に発生したエラー。
    func syncStatePersistenceFailed(vehicleModelCode: String, error: any Error) {
        let nsError = error as NSError
        logger.warning(
            """
            Failed to persist PublicPIDMasterSyncState for \(vehicleModelCode, privacy: .public): \
            domain=\(nsError.domain, privacy: .public) code=\(nsError.code, privacy: .public) \
            error=\(String(describing: error), privacy: .private)
            """
        )
    }
}
