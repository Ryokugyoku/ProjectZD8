import Foundation

/// オンデバイス生成モデル等を用いて、決定論的観察結果から安全な自然言語サマリーを生成するポートです。
nonisolated protocol SessionAnalysisNarrativePort: Sendable {
    /// 単一セッションの決定論的観察結果から AI サマリーを生成します。
    ///
    /// 責務: 個人識別情報を含まない統計・注目イベント・環境要約のみを入力として自然言語サマリーまたは非利用理由を返します。
    /// - Parameter input: 個人識別情報や生座標を遮断した単一セッション観察入力。
    /// - Returns: 生成済みサマリー、または非利用理由を表す結果。
    func generateSessionNarrative(from input: SessionAnalysisNarrativeInput) async -> SessionAnalysisNarrativeResult

    /// 車両横断コンディション総括の決定論的比較結果から AI サマリーを生成します。
    ///
    /// 責務: 個人識別情報や自由記述メモを遮断した傾向比較・整備区分・環境要約のみから自然言語総括または非利用理由を返します。
    /// - Parameter input: 個人識別情報や自由記述を除外した車両横断観察入力。
    /// - Returns: 生成済みサマリー、または非利用理由を表す結果。
    func generateVehicleNarrative(from input: VehicleConditionNarrativeInput) async -> SessionAnalysisNarrativeResult
}
