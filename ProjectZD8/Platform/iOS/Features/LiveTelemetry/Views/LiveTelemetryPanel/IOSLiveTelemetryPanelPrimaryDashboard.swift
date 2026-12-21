#if os(iOS)
import SwiftUI
import ZD8Domain

/// 主要 KPI サンプル（最大 6 件）を 2 列のカードグリッドで並べる区画です。
struct IOSLiveTelemetryPanelPrimaryDashboard: View {
    /// 表示する主要 PID サンプルです。
    let samples: [OBDPIDSample]
    /// 応答中の PID 数です。接続中で 1 件以上ある時だけ値を持ちます。
    let respondingPIDCount: Int?
    /// 各サンプルの強調種別を返す判定クロージャです。
    let emphasisForSample: (OBDPIDSample) -> LiveTelemetrySampleEmphasis
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelp: (OBDPIDSample) -> Void

    /// 見出し、応答中の PID 数、主要 KPI カードの 2 列グリッドを描画します。
    ///
    /// 責務: 主要 PID サンプルを見出し付きの 2 列カードグリッドへ配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSLiveTelemetryPanelMetrics.sectionContentSpacing) {
            HStack(alignment: .firstTextBaseline) {
                IOSLiveTelemetryPanelSectionHeader(titleKey: "telemetry.section.now", symbol: "speedometer")
                Spacer(minLength: DesignSpacingTokens.sm)
                if let respondingPIDCount {
                    respondingCount(respondingPIDCount)
                }
            }
            LazyVGrid(columns: columns, spacing: DesignSpacingTokens.md) {
                ForEach(samples) { sample in
                    IOSLiveTelemetryPanelPrimaryCard(
                        sample: sample,
                        emphasis: emphasisForSample(sample)
                    ) {
                        onHelp(sample)
                    }
                }
            }
        }
    }

    /// 主要値カードを並べる 2 列定義です。
    private var columns: [GridItem] {
        [
            GridItem(.flexible(), spacing: DesignSpacingTokens.md),
            GridItem(.flexible(), spacing: DesignSpacingTokens.md),
        ]
    }

    /// 応答中の PID 数を小さく示します。
    ///
    /// 責務: 1件の PID 数を等幅数字と補助説明の短い表示へ変換します。
    /// - Parameter count: 応答中の PID 数。
    /// - Returns: 見出し右側に配置する件数表示。
    private func respondingCount(_ count: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: "sensor.tag.radiowaves.forward.fill")
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text(count, format: .number)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.bold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("telemetry.status.responding_count")
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .font(DesignTypographyTokens.caption.weight(.semibold))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
#endif
