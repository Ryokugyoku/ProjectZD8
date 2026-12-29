#if os(macOS)
import SwiftUI
import ZD8Domain

/// 日付範囲、終了理由、短時間除外、並び順を同時指定できる絞り込みパネルです。
struct MacOSConnectionHistoryVehicleSessionsFilterPanel: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 絞り込み条件と既定日付の算出元になる履歴状態です。
    let state: ConnectionHistoryState
    /// 短時間フィルタによって現在非表示となっているセッション件数です。
    var hiddenShortCount: Int = 0
    /// 絞り込み操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// 見出し、解除操作、個別操作、短時間セッション除外を描画します。
    ///
    /// 責務: 現在の絞り込み状態を見出しと幅に応じた操作列、および短時間非表示トグルへ配置します。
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
            shortSessionFilterRow
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 短時間・短距離セッションの非表示トグルと非表示件数表示です。
    ///
    /// 責務: 短時間ログ非表示トグルの切替操作と、有効時の非表示件数バッジを提供します。
    private var shortSessionFilterRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Toggle(
                "history.filter.hide_short",
                isOn: Binding(
                    get: { state.hidesShortSessions },
                    set: { send(.shortSessionsFilterChanged($0)) }
                )
            )
            .toggleStyle(.switch)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-history-filter-hide-short")

            if state.hidesShortSessions, hiddenShortCount > 0 {
                Text(verbatim: hiddenShortCountText)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, DesignSpacingTokens.xs)
                    .background(
                        DesignColorTokens.accentCyan.opacity(0.12),
                        in: Capsule(style: DesignRadiusTokens.cornerStyle)
                    )
                    .accessibilityIdentifier("macos-history-filter-hide-short-count")
            }
            Spacer(minLength: 0)
        }
    }

    /// 短時間フィルタの非表示件数テキストを環境ロケールに従って整形します。
    ///
    /// 責務: `history.filter.hide_short.hidden_count` へ非表示件数を埋め込んだ表示文字列を返します。
    private var hiddenShortCountText: String {
        let format = ConnectionHistoryLocalizationBundle.localizedString(
            "history.filter.hide_short.hidden_count",
            locale: locale
        )
        return String(format: format, locale: locale, Int64(max(0, hiddenShortCount)))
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
