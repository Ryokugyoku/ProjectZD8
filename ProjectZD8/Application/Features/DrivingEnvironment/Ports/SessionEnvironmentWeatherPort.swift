import Foundation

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
}
