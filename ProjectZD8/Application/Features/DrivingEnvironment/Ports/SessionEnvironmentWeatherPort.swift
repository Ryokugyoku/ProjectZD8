import Foundation
import ZD8Domain

/// `Analysis` Feature が走行環境データへアクセスするための狭いポートです。
///
/// 閲覧時は `loadSaved` により既取得データの読込のみを行い、WeatherKit 通信を行いません。
nonisolated protocol SessionEnvironmentWeatherPort: Sendable {
    /// 保存済み（GRDB または CloudKit）の走行環境データを読み込みます。
    ///
    /// 責務: 閲覧時専用として外部気象 API を一切呼ばずに既取得データを復元します。
    /// CloudKit から復元できた場合は GRDB へローカル保存します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 保存済みスナップショットまたは利用不能理由。
    func loadSaved(sessionID: ConnectionSessionID, accountIdentifier: String) async -> SessionEnvironmentWeatherResult

    /// 未取得の場合に限り環境データを 1 回取得して保存します（手動取得／再試行用）。
    ///
    /// 責務: 既取得があればそれを返し、未取得であれば設定と軌跡を確認して 1 回取得・保存します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 取得または保存済みのスナップショット、あるいは利用不能理由。
    func fetchAndSaveIfMissing(sessionID: ConnectionSessionID, accountIdentifier: String) async -> SessionEnvironmentWeatherResult

    /// 指定アカウントに対して進行中の読込・取得タスクをキャンセルします。
    ///
    /// 責務: サインアウト・アカウント切替・アカウント削除ドレイン時に該当アカウントのインフライト作業を停止します。
    /// - Parameter accountIdentifier: 停止対象のアカウント識別子。
    func cancelWork(for accountIdentifier: String) async

    /// 全アカウントに対して進行中の読込・取得タスクをキャンセルします。
    ///
    /// 責務: アカウントスコープの全解除時にすべてのインフライト作業を停止します。
    func cancelAllWork() async

    /// 遠隔ストア上の既取得スナップショットおよびローカルの保留アップロードを双方向同期します（WeatherKit 非呼出）。
    ///
    /// 責務: 保留中の CloudKit アップロードを再送し、ローカル未保持かつ遠隔ストアに存在する環境データを一括復元します。
    /// - Parameter accountIdentifier: 同期対象の Apple アカウント識別子。
    /// - Returns: 新規にローカルへ保存された件数と、部分失敗時の最初の非キャンセルエラー。
    /// - Throws: `CancellationError` または同期全体を継続不能にする致命エラー。
    func synchronizeCloudSnapshots(for accountIdentifier: String) async throws -> (downloadedCount: Int, firstError: (any Error)?)
}

/// 既存の走行環境ポートテスト実装向けにクラウド双方向同期の互換デフォルトを提供します。
extension SessionEnvironmentWeatherPort {
    /// 互換実装ではクラウド同期を行わず 0 件成功を返します。
    ///
    /// 責務: 既存テストモックが新規メソッドを実装しなくても動作互換を保ちます。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: ダウンロード件数 `0`、エラー `nil`。
    func synchronizeCloudSnapshots(for accountIdentifier: String) async throws -> (downloadedCount: Int, firstError: (any Error)?) {
        (0, nil)
    }
}
