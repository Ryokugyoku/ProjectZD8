/// 製品DBを使う保存先の種類です。DB準備の失敗を診断へ残す時に、どの保存先を利用不能へ差し替えたかを表します。
nonisolated enum ProductDatabaseStorageKind: String, Equatable, Sendable, CaseIterable {
    /// 接続セッション・Rawログ・取得証跡・区間・欠損の保存先一式です。
    case connectionSessions
    /// PID変換定義の保存先です。
    case obdPIDDefinitions
    /// 車両別対応PIDの保存先です。
    case vehiclePIDCapabilities
    /// 車両別共通指標手動採用元の保存先です。
    case vehiclePIDMetricPreferences
    /// 車両別拡張PIDプローブ状態と確定結果の保存先です。
    case vehiclePIDProbeStates
    /// Public DB 共通PIDマスタ同期状態・ネガティブキャッシュの保存先です。
    case publicPIDMasterSyncStates
    /// 整備記録の保存先です。
    case maintenanceRecords
    /// 接続セッションの位置サンプルと位置記録事象の保存先です。
    case connectionSessionLocations
    /// 走行ルートの同期記録の保存先です。
    case connectionSessionLocationTrackSync
    /// 交通規制データ(版・規制・升目の索引)の保存先です。
    case roadRegulations
    /// 登録車両プロフィールの保存先です。
    case vehicles
    /// 走行環境スナップショットおよび地点サンプルの保存先です。
    case drivingEnvironmentSnapshots
    /// 全体解析ハブおよび単一セッション解析の端末ローカル永続キャッシュ保存先です。
    case analysisSessionCaches
}
