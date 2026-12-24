#if os(iOS)
import Foundation

/// 解析機能の算出根拠プレゼンテーションをデザインシステム汎用インスペクタ項目へ変換するアダプタです。
enum IOSAnalysisInspectorAdapter {
    /// `AnalysisCalculationInspectorPresentation` を汎用 `DesignCalculationInspectorItem` へ変換します。
    ///
    /// 責務: 画面ごとの一意 ID を付与しつつ、PID・気象項目・抽出条件・算出式・しきい値・限界事項を写像します。
    /// - Parameters:
    ///   - presentation: Application 層が構築した算出根拠表示モデル。
    ///   - id: シート提示時の `Identifiable` 用一意文字列。
    /// - Returns: `DesignCalculationInspectorSheet` へ渡せるプリミティブ項目。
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
