/// Public PID マスタの同期状態永続化に失敗した事実を診断記録へ残す境界です。
///
/// 同期状態書込み失敗時も車両登録・接続を妨げない非ブロッキング方針は維持し、サイレント握りつぶしを防ぐための記録だけを担います。
@MainActor
protocol PublicPIDMasterSyncDiagnosticsPort: AnyObject {
    /// 型式別の同期状態永続化に失敗したことを記録します。
    ///
    /// 責務: 対象型式コードと発生エラーを診断記録へ渡します。
    /// - Parameters:
    ///   - vehicleModelCode: 同期対象の正規化済み車両型式コード。
    ///   - error: 永続化時に発生したエラー。
    func syncStatePersistenceFailed(vehicleModelCode: String, error: any Error)
}
