import Foundation
import ZD8Domain

/// 車両コンディション・性能総括画面へ公開する状態です。
nonisolated struct VehicleConditionSummaryState: Equatable, Sendable {
    /// 総括プロファイル読込の現在段階です。
    nonisolated enum Phase: Equatable, Sendable {
        /// 車両選択前または表示終了後の初期状態です。
        case idle
        /// 初回データ読込および解析を実行中です。
        case loading
        /// 車両総括プロファイルの構築が完了した状態です。
        case loaded
        /// 対象車両不在または保存先読込失敗により表示できない状態です。
        case failed
    }

    /// 現在の読込段階です。
    var phase: Phase
    /// 現在選択されている登録車両 ID です。
    var selectedVehicleID: VehicleID?
    /// 読み込み済みの登録車両プロフィールです。
    var vehicleProfile: VehicleProfile?
    /// 適用中の走行環境条件フィルタです。
    var environmentFilter: EnvironmentConditionFilter
    /// 5 系統蓄積統計・傾向比較・環境集計・整備参考を統合した車両総括プロファイルです。
    var profile: VehiclePerformanceProfile?
    /// オンデバイス AI 車両総括サマリーの生成段階です。
    var narrativePhase: SessionAnalysisNarrativePhase
    /// 読込失敗時のエラーメッセージキーです。
    var failureKey: String?
    /// 表示済みプロファイルを維持したまま最新データへ再読込中かを示します。
    var isRefreshing: Bool

    /// 各状態項目を既定値または指定値で初期化します。
    ///
    /// 責務: 画面表示・テスト双方から安全に構築できる初期状態を固定します。
    init(
        phase: Phase = .idle,
        selectedVehicleID: VehicleID? = nil,
        vehicleProfile: VehicleProfile? = nil,
        environmentFilter: EnvironmentConditionFilter = .all,
        profile: VehiclePerformanceProfile? = nil,
        narrativePhase: SessionAnalysisNarrativePhase = .idle,
        failureKey: String? = nil,
        isRefreshing: Bool = false
    ) {
        self.phase = phase
        self.selectedVehicleID = selectedVehicleID
        self.vehicleProfile = vehicleProfile
        self.environmentFilter = environmentFilter
        self.profile = profile
        self.narrativePhase = narrativePhase
        self.failureKey = failureKey
        self.isRefreshing = isRefreshing
    }
}
