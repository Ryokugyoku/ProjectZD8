import Foundation
import ZD8Domain

/// 解析ワークスペース（第 1 層ハブ＋第 2 層 5 詳細画面）の現在状態です。
struct AnalysisWorkspaceState: Equatable {
    /// ワークスペースデータの読込段階です。
    enum Phase: Equatable, Sendable {
        /// 車両未選択またはサインアウト状態です。
        case idle
        /// 初回データ読込・物理解析を実行中です。
        case loading
        /// スナップショット構築が完了し表示可能です。
        case loaded
        /// 初回データ読込に失敗しました。
        case failed
    }

    /// 現在の読込段階です。
    var phase: Phase = .idle
    /// 現在選択中の車両識別子です。
    var selectedVehicleID: VehicleID?
    /// 現在選択中の車両プロフィールです。
    var vehicleProfile: VehicleProfile?
    /// 選択可能な非削除車両一覧です。
    var availableVehicles: [VehicleProfile] = []
    /// ハブおよび 5 詳細画面で共有するフィルタ・補正条件です。
    var filter: AnalysisWorkspaceFilter = .default
    /// 最新の全 6 系統統合解析スナップショットです。
    var snapshot: AnalysisWorkspaceSnapshot?
    /// 既存表示を保ったまま裏で再読込・再集計中かを示します。
    var isRefreshing: Bool = false
    /// データ読込失敗時のローカルエラーキーです。
    var failureKey: String?
    /// ユーザー確認待ちの一括ダウンロード確認アラート内容です。
    var batchDownloadConfirmation: AnalysisBatchDownloadConfirmation?
    /// 一括ダウンロードの進行段階です。
    var batchDownloadPhase: AnalysisBatchDownloadPhase = .idle
    /// 最新の未ダウンロード件数・推定容量見積りです。
    var pendingDownloadEstimate: BatchRawDownloadEstimate?
    /// 一括ダウンロード失敗時のローカルエラーキーです。
    var batchDownloadFailureKey: String?
    /// 解析専用設定（オイルしきい値・ギア比）を保存中かを示します。
    var isSavingPreferences: Bool = false
    /// 解析専用設定の保存失敗時に表示するローカルエラーキーです。
    var preferencesFailureKey: String?
}
