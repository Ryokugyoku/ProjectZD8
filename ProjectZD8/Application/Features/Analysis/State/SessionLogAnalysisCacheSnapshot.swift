import Foundation
import ZD8Domain

/// 単一セッション解析の端末ローカル永続キャッシュへ保存・復元するスナップショット DTO です。
nonisolated struct SessionLogAnalysisCacheSnapshot: Codable, Equatable, Sendable {
    /// デコード済みの PID 時系列サンプル一覧です（`RouteAnalysisModel` 連携を含め完全保持します）。
    let timeline: [SessionLogAnalysisState.TimelineSample]
    /// 数式変換を完了したサンプル件数です。
    let decodedSampleCount: Int
    /// 読込済み Raw ログの総件数です（不明時は `nil`）。
    let totalSampleCount: Int?
    /// 折れ線・走行サマリー・部品観察・相関グラフの表示スナップショットです。
    let visualization: SessionLogVisualizationSnapshot
    /// 決定論的な 5 系統観察結果です（未構築時は `nil`）。
    let observation: SessionTelemetryObservation?
    /// 適用した PID 定義リビジョン・採用ソースの算出根拠インスペクター表示です。
    let appliedInspectorPresentation: AnalysisCalculationInspectorPresentation?

    /// 単一セッション解析の永続キャッシュ用スナップショットを生成します。
    ///
    /// 責務: 画面表示・`RouteAnalysisModel`・AI サマリー生成に必要な全解析結果を不変値として保持します。
    init(
        timeline: [SessionLogAnalysisState.TimelineSample],
        decodedSampleCount: Int,
        totalSampleCount: Int?,
        visualization: SessionLogVisualizationSnapshot,
        observation: SessionTelemetryObservation?,
        appliedInspectorPresentation: AnalysisCalculationInspectorPresentation?
    ) {
        self.timeline = timeline
        self.decodedSampleCount = decodedSampleCount
        self.totalSampleCount = totalSampleCount
        self.visualization = visualization
        self.observation = observation
        self.appliedInspectorPresentation = appliedInspectorPresentation
    }
}
