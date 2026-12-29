#if os(macOS)
import SwiftUI

/// macOS の解析画面右 Inspector 内に配置する「交通規制との照合」セクションです。
///
/// 出典と注意書きは Inspector 下部の `MacOSSessionLogAnalysisRoadRegulationAttribution` が担うため、
/// ここでは見出し・状態・まとめ・フィルター・規制種別ごとの一覧のみを描画します。
struct MacOSSessionLogAnalysisRoadRegulationSection: View {
    /// 交通規制の照合の表示状態です。
    let state: SessionRoadRegulationReviewState
    /// 交通規制の照合の型付き操作を送出します（切替・再試行）。
    let send: (SessionRoadRegulationReviewAction) -> Void
    /// 行を選んだことを画面ルートへ伝えます（選択・色分けの切替・ルートモード切替は画面ルートが送出します）。
    let onSelectRow: (SessionRoadRegulationReviewRow) -> Void

    /// 交通規制照合セクションを描画します。
    ///
    /// 責務: 照合結果がある時は通過県案内／進捗・注記・まとめ・フィルター・種類別一覧を、未完了時は段階別ステータスと案内カードを描きます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.road_regulation.title")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("analysis.road_regulation.subtitle")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if state.status == .loaded {
                if state.shouldShowBatchImportCard {
                    batchCard
                }
                results
            } else {
                MacOSSessionLogAnalysisRoadRegulationStatus(status: state.status) {
                    send(.retryRequested)
                }
                if state.shouldShowBatchImportCard {
                    batchCard
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-road-regulation-section")
    }

    /// 通過都道府県の取得・更新案内または一括取り込み進捗カードです。
    private var batchCard: some View {
        MacOSSessionLogAnalysisRoadRegulationBatchCard(
            availability: state.prefectureAvailability,
            batchImport: state.batchImport,
            canStartBatchImport: state.canStartBatchImport,
            onStartImport: { send(.batchImportRequested) },
            onRetry: { send(.batchRetryRequested) },
            onCancel: { send(.batchCancelRequested) },
            onDismiss: { send(.batchResultDismissed) }
        )
    }

    /// 照合の結果（注記・まとめ・切替・種類ごとの一覧）です。
    @ViewBuilder
    private var results: some View {
        MacOSSessionLogAnalysisRoadRegulationNotices(notices: state.notices)
        MacOSSessionLogAnalysisRoadRegulationSummary(summaries: state.summaries)
        MacOSSessionLogAnalysisRoadRegulationFilter(selection: state.filter) {
            send(.filterChanged($0))
        }
        ForEach(state.sections) { section in
            MacOSSessionLogAnalysisRoadRegulationKindList(
                section: section,
                selectedRowID: state.selectedRowID,
                onSelectRow: onSelectRow
            )
        }
    }
}
#endif
