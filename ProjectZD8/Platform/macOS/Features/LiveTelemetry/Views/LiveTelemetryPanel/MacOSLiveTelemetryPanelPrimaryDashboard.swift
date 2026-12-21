#if os(macOS)
import SwiftUI
import ZD8Domain

/// 優先 6 PID を含む主要テレメトリ KPI カードを adaptive 2〜3 列グリッドで並べる区画です。
struct MacOSLiveTelemetryPanelPrimaryDashboard: View {
    /// 表示する主要 PID サンプル（最大 6 件）です。
    let samples: [OBDPIDSample]
    /// 応答中の PID 数です。接続中で 1 件以上ある時だけ値を持ちます。
    let respondingPIDCount: Int?
    /// PID 説明を表示中の PID です。表示していなければ `nil` です。
    let helpSampleID: OBDPIDSample.ID?
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelpRequested: (OBDPIDSample) -> Void
    /// PID 説明を閉じたことを通知するクロージャです。
    let onHelpDismissed: (OBDPIDSample) -> Void

    /// 見出し、応答中の PID 数ピル、主要値 KPI カードグリッドを描画します。
    ///
    /// 責務: 主要 PID サンプルを見出し付きの adaptive グリッドへ配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
                MacOSLiveTelemetryPanelSectionHeader(
                    titleKey: "telemetry.section.now",
                    symbol: "speedometer"
                )
                Spacer(minLength: DesignSpacingTokens.sm)
                if let respondingPIDCount {
                    respondingCountPill(respondingPIDCount)
                }
            }
            LazyVGrid(columns: columns, spacing: DesignSpacingTokens.lg) {
                ForEach(samples) { sample in
                    MacOSLiveTelemetryPanelPrimaryCard(
                        sample: sample,
                        isShowingHelp: helpSampleID == sample.id,
                        onHelpRequested: { onHelpRequested(sample) },
                        onHelpDismissed: { onHelpDismissed(sample) }
                    )
                }
            }
        }
    }

    /// 主要値カードをウインドウ幅に合わせて 2〜3 列へ並べる列定義です。
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 240), spacing: DesignSpacingTokens.lg)]
    }

    /// 応答中の PID 数をピル形式で表示します。
    ///
    /// 責務: 1件の PID 数を等幅数字とラベルのカプセルピルへ変換します。
    /// - Parameter count: 応答中の PID 数。
    /// - Returns: 見出しの右に置くピル表示。
    private func respondingCountPill(_ count: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: "sensor.tag.radiowaves.forward.fill")
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text(count, format: .number)
                .designNumericFont(DesignTypographyTokens.footnote.weight(.bold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("telemetry.status.responding_count")
                .font(DesignTypographyTokens.footnote.weight(.medium))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(
            DesignColorTokens.backgroundElevated,
            in: Capsule(style: DesignRadiusTokens.cornerStyle)
        )
        .overlay {
            Capsule(style: DesignRadiusTokens.cornerStyle)
                .strokeBorder(DesignColorTokens.separator, lineWidth: 1)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
#endif
