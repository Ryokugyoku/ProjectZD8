#if os(macOS)
import Foundation

/// `AnalysisCalculationInspectorPresentation` を汎用デザイン部品 `DesignCalculationInspectorItem` へ変換するアダプターです。
enum MacOSAnalysisInspectorAdapter {
    /// Application 層の算出根拠表示モデルを DesignSystem 用のプリミティブ項目へ変換します。
    ///
    /// 責務: 画面 ID を識別子として付与し、PID・気象・抽出条件・算出式・参考しきい値・限界事項を写像します。
    /// - Parameters:
    ///   - presentation: Application 層が構築した算出根拠表示データ。
    ///   - id: 呼び出し元カードを一意に識別する ID。
    /// - Returns: ポップオーバー表示へそのまま渡せる `DesignCalculationInspectorItem`。
    static func makeItem(
        from presentation: AnalysisCalculationInspectorPresentation,
        id: String
    ) -> DesignCalculationInspectorItem {
        let pids = presentation.pidItems.map { pid in
            DesignCalculationInspectorItem.PIDEntry(
                id: pid.id,
                hexCode: pid.hexCode,
                labelKey: pid.labelKey,
                revisionText: pid.revisionText,
                sourceKey: pid.masterSourceKey
            )
        }
        let thresholds = presentation.referenceThresholds.map { threshold in
            DesignCalculationInspectorItem.ThresholdEntry(
                id: threshold.id,
                label: threshold.label,
                valueText: threshold.valueText
            )
        }
        return DesignCalculationInspectorItem(
            id: id,
            titleKey: presentation.titleKey,
            pidItems: pids,
            weatherMetricKeys: presentation.weatherMetricKeys,
            extractionConditions: presentation.extractionConditions,
            formulaExpression: presentation.formulaExpression,
            referenceThresholds: thresholds,
            sampleCountText: presentation.sampleCountText,
            limitations: presentation.limitations
        )
    }
}
#endif
