#if os(macOS)
import SwiftUI
import ZD8Domain

/// 車種専用 PID を標準 PID から区別して並べる区画です。
struct MacOSLiveTelemetryPanelVehicleSpecificSection: View {
    /// 表示する車種専用 PID サンプルです。
    let samples: [OBDPIDSample]
    /// 見出しの横に示す車両型式です。ない時はバッジを出しません。
    let modelCode: String?
    /// PID 説明を表示中の PID です。表示していなければ `nil` です。
    let helpSampleID: OBDPIDSample.ID?
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelpRequested: (OBDPIDSample) -> Void
    /// PID 説明を閉じたことを通知するクロージャです。
    let onHelpDismissed: (OBDPIDSample) -> Void

    /// 見出し、型式バッジ、小型カードの格子を描画します。
    ///
    /// 責務: 車種専用 PID サンプルをグループ化セクションコンテナへ配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
                MacOSLiveTelemetryPanelSectionHeader(
                    titleKey: "telemetry.section.brz",
                    symbol: "car.side.fill"
                )
                Spacer()
                if let modelCode {
                    VehicleModelBadge(modelCode: modelCode)
                }
            }
            LazyVGrid(columns: columns, spacing: DesignSpacingTokens.md) {
                ForEach(samples) { sample in
                    MacOSLiveTelemetryPanelSampleCard(
                        sample: sample,
                        isVehicleSpecific: true,
                        isShowingHelp: helpSampleID == sample.id,
                        onHelpRequested: { onHelpRequested(sample) },
                        onHelpDismissed: { onHelpDismissed(sample) }
                    )
                }
            }
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 小型カードをウインドウ幅に合わせて並べる列です。
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 220), spacing: DesignSpacingTokens.md)]
    }
}
#endif
