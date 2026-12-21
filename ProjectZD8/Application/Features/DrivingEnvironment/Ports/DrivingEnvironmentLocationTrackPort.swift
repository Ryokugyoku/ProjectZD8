import Foundation
import ZD8Domain

/// 気象サンプリングのために走行セッションの位置観測列を読み込むポートです。
nonisolated protocol DrivingEnvironmentLocationTrackPort: Sendable {
    /// 指定セッション・アカウントの位置観測列を読み込みます。
    ///
    /// 責務: 走行軌跡から距離ベースサンプリングに必要な位置観測列を復元します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 位置観測列。軌跡が存在しない場合は空配列を返します。
    /// - Throws: 読込・復元失敗時のエラーまたは `CancellationError`。
    func loadTrack(sessionID: ConnectionSessionID, accountIdentifier: String) async throws -> [LocationFix]
}
