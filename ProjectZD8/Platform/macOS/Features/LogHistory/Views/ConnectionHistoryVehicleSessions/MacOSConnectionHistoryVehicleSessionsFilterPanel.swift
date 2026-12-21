#if os(macOS)
import SwiftUI
import ZD8Domain

/// 日付範囲、終了理由、並び順を同時指定できる絞り込みパネルです。
struct MacOSConnectionHistoryVehicleSessionsFilterPanel: View {
    /// 絞り込み条件と既定日付の算出元になる履歴状態です。
    let state: ConnectionHistoryState
    /// 絞り込み操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// 見出し、解除操作、個別操作を描画します。
    ///
    /// 責務: 現在の絞り込み状態を見出しと幅に応じた操作列へ配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack {
                Label("history.filter.title", systemImage: "line.3.horizontal.decrease.circle.fill")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer()
                if state.hasActiveFilters {
                    Button("history.filter.reset") { send(.filtersReset) }
                        .buttonStyle(.borderless)
                        .tint(DesignColorTokens.accentCyan)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignSpacingTokens.md) { controls }
                VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) { controls }
            }
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// パネルに並べる日付、終了理由、並び順の個別操作です。
    @ViewBuilder private var controls: some View {
        MacOSConnectionHistoryVehicleSessionsDateFilter(
            titleKey: "history.filter.from",
            date: state.filterStartDate,
            fallback: state.closedSessions.map(\.startedAt).min() ?? .distantPast
        ) { send(.filterStartDateChanged($0)) }
        MacOSConnectionHistoryVehicleSessionsDateFilter(
            titleKey: "history.filter.to",
            date: state.filterEndDate,
            fallback: state.closedSessions.map(\.startedAt).max() ?? .distantPast
        ) { send(.filterEndDateChanged($0)) }
        Picker(
            "history.filter.reason",
            selection: Binding(get: { state.endReasonFilter }, set: { send(.endReasonFilterChanged($0)) })
        ) {
            ForEach(ConnectionHistoryEndReasonFilter.allCases, id: \.self) {
                Text(LocalizedStringKey($0.historyLocalizationKey)).tag($0)
            }
        }
        .frame(minWidth: MacOSConnectionHistoryMetrics.filterPickerMinWidth)
        Picker(
            "history.sort.title",
            selection: Binding(get: { state.sortOrder }, set: { send(.sortOrderChanged($0)) })
        ) {
            ForEach(ConnectionHistorySortOrder.allCases, id: \.self) {
                Text(LocalizedStringKey($0.historyLocalizationKey)).tag($0)
            }
        }
        .frame(minWidth: MacOSConnectionHistoryMetrics.filterPickerMinWidth)
    }
}
#endif
