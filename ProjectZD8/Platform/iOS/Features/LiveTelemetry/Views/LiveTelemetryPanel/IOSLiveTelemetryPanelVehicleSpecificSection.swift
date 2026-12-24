#if os(iOS)
import SwiftUI
import ZD8Domain

/// 車種専用 PID を標準 PID から区別してグループ化セクションで並べる区画です。
struct IOSLiveTelemetryPanelVehicleSpecificSection: View {
    /// 表示する車種専用 PID サンプルです。
    let samples: [OBDPIDSample]
    /// 見出しの横に示す車両型式です。ない時はバッジを出しません。
    let modelCode: String?
    /// 実験的（`.experimental`）PID の暫定生値と HEX バイト列を表示するかどうかです。
    let showsExperimentalPIDs: Bool
    /// 各サンプルの強調種別を返す判定クロージャです。
    let emphasisForSample: (OBDPIDSample) -> LiveTelemetrySampleEmphasis
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelp: (OBDPIDSample) -> Void

    /// 車種専用 PID 区画を生成します。
    ///
    /// 責務: 車種専用サンプル配列・型式・実験 PID 表示設定・強調判定・説明通知を保持します。
    init(
        samples: [OBDPIDSample],
        modelCode: String?,
        showsExperimentalPIDs: Bool = false,
        emphasisForSample: @escaping (OBDPIDSample) -> LiveTelemetrySampleEmphasis,
        onHelp: @escaping (OBDPIDSample) -> Void
    ) {
        self.samples = samples
        self.modelCode = modelCode
        self.showsExperimentalPIDs = showsExperimentalPIDs
        self.emphasisForSample = emphasisForSample
        self.onHelp = onHelp
    }

    /// 見出し、型式バッジ、小型カードの格子をグループ化コンテナ上に描画します。
    ///
    /// 責務: 車種専用 PID サンプルを `DesignSurfaceStyle.contentGrouped` の区画へ配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSLiveTelemetryPanelMetrics.sectionContentSpacing) {
            HStack {
                IOSLiveTelemetryPanelSectionHeader(titleKey: "telemetry.section.brz", symbol: "car.side.fill")
                Spacer()
                if let modelCode {
                    VehicleModelBadge(modelCode: modelCode)
                }
            }
            LazyVGrid(columns: columns, spacing: IOSLiveTelemetryPanelMetrics.cardSpacing) {
                ForEach(samples) { sample in
                    IOSLiveTelemetryPanelCompactCard(
                        sample: sample,
                        isVehicleSpecific: true,
                        emphasis: emphasisForSample(sample),
                        showsExperimentalPIDs: showsExperimentalPIDs
                    ) {
                        onHelp(sample)
                    }
                }
            }
        }
        .padding(IOSLiveTelemetryPanelMetrics.vehicleSectionPadding)
        .designSurface(.contentGrouped(cornerRadius: IOSLiveTelemetryPanelMetrics.vehicleSectionCornerRadius))
    }

    /// 小型カードを画面幅に合わせて並べる列です。
    private var columns: [GridItem] {
        [
            GridItem(
                .adaptive(minimum: IOSLiveTelemetryPanelMetrics.vehicleSectionCardMinWidth),
                spacing: IOSLiveTelemetryPanelMetrics.cardSpacing
            ),
        ]
    }
}
#endif
