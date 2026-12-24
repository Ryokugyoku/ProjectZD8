#if os(iOS)
import SwiftUI
import ZD8Domain

/// 1 分類に含まれる現在値を小型カードで並べる詳細画面です。PID 説明のシートもこの画面が持ちます。
struct IOSLiveTelemetryPanelCategoryDetail: View {
    /// 表示する PID 分類です。
    let category: OBDPIDCategory
    /// 分類に含まれる PID サンプル（取得順）です。
    let samples: [OBDPIDSample]
    /// 実験的（`.experimental`）PID の暫定生値と HEX バイト列を表示するかどうかです。
    let showsExperimentalPIDs: Bool
    /// 説明シートへ表示する現在の PID です。
    @State private var helpSample: OBDPIDSample?

    /// 分類詳細画面を生成します。
    ///
    /// 責務: 対象分類・サンプル一覧・実験 PID 表示設定を保持します。
    init(
        category: OBDPIDCategory,
        samples: [OBDPIDSample],
        showsExperimentalPIDs: Bool = false
    ) {
        self.category = category
        self.samples = samples
        self.showsExperimentalPIDs = showsExperimentalPIDs
    }

    /// 分類内の全サンプルを縦に並べ、説明シートを接続します。
    ///
    /// 責務: 1件の PID 分類の全現在値を、`DesignColorTokens.backgroundGrouped` 背景とカード一覧で描画します。
    var body: some View {
        ScrollView {
            LazyVStack(spacing: IOSLiveTelemetryPanelMetrics.cardSpacing) {
                ForEach(samples) { sample in
                    IOSLiveTelemetryPanelCompactCard(
                        sample: sample,
                        isVehicleSpecific: LiveTelemetrySampleGroups.isVehicleSpecific(sample),
                        emphasis: LiveTelemetrySampleEmphasis.evaluate(sample),
                        showsExperimentalPIDs: showsExperimentalPIDs
                    ) {
                        helpSample = sample
                    }
                }
            }
            .padding(IOSLiveTelemetryPanelMetrics.detailPadding)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle(LocalizedStringKey(category.nameKey))
        .sheet(item: $helpSample) { sample in
            IOSLiveTelemetryPanelHelpSheet(content: LiveTelemetryPIDHelpContent(sample: sample)) {
                helpSample = nil
            }
        }
    }
}
#endif
