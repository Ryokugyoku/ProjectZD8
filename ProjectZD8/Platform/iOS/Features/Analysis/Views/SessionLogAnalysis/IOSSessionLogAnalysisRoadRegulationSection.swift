#if os(iOS)
import SwiftUI

/// iPhone の解析画面の「ルート」の表示で、走行ルートと交通規制データの照合の結果をカードとして描画します。
struct IOSSessionLogAnalysisRoadRegulationSection: View {
    /// 交通規制の照合の表示状態です。
    let state: SessionRoadRegulationReviewState
    /// 一覧の表示の切替の選択を送出します。
    let onFilterChanged: (SessionRoadRegulationReviewFilter) -> Void
    /// 一覧の行の選択を送出します。
    let onRowSelected: (SessionRoadRegulationReviewRow) -> Void
    /// 照合の再試行の要求を送出します。
    let onRetry: () -> Void
    /// 通過未取得・要更新都道府県の一括取得／更新の要求を送出します。
    let onBatchImport: () -> Void
    /// 失敗停止中の残余都道府県の一括取得再試行を送出します。
    let onBatchRetry: () -> Void
    /// 進行中の一括取得の中止要求を送出します。
    let onBatchCancel: () -> Void
    /// 一括取得結果・失敗表示を閉じる要求を送出します。
    let onBatchDismiss: () -> Void

    /// 照合の段階に応じた中身と、最後に出典と注意書きを持つカードを描画します。
    ///
    /// 責務: 結果が出ていれば通過県案内／進捗・注記・まとめ・切替・種類ごとの一覧を、出ていなければ段階の表示と案内カードを置き、出典と注意書きを常に最後に置きます。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSRoadRegulationReviewMetrics.sectionSpacing) {
            Text("analysis.road_regulation.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("analysis.road_regulation.subtitle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if state.status == .loaded {
                if state.shouldShowBatchImportCard {
                    batchCard
                }
                loaded
            } else {
                IOSSessionLogAnalysisRoadRegulationStatus(status: state.status, onRetry: onRetry)
                if state.shouldShowBatchImportCard {
                    batchCard
                }
            }
            Divider()
            IOSSessionLogAnalysisRoadRegulationAttribution(
                attribution: state.attribution,
                showsSource: state.status == .loaded
            )
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-analysis-road-regulation-section")
    }

    /// 通過都道府県の取得・更新案内または一括取り込み進捗カードです。
    private var batchCard: some View {
        IOSSessionLogAnalysisRoadRegulationBatchCard(
            availability: state.prefectureAvailability,
            batchImport: state.batchImport,
            canStartBatchImport: state.canStartBatchImport,
            onStartImport: onBatchImport,
            onRetry: onBatchRetry,
            onCancel: onBatchCancel,
            onDismiss: onBatchDismiss
        )
    }

    /// 照合の結果が出た時の中身です。
    private var loaded: some View {
        VStack(alignment: .leading, spacing: IOSRoadRegulationReviewMetrics.sectionSpacing) {
            IOSSessionLogAnalysisRoadRegulationNotices(notices: state.notices)
            IOSSessionLogAnalysisRoadRegulationSummary(summaries: state.summaries)
            IOSSessionLogAnalysisRoadRegulationFilter(filter: state.filter, onSelect: onFilterChanged)
            ForEach(state.sections) { section in
                IOSSessionLogAnalysisRoadRegulationKindList(
                    section: section,
                    selectedRowID: state.selectedRowID,
                    onSelect: onRowSelected
                )
            }
        }
    }
}
#endif
