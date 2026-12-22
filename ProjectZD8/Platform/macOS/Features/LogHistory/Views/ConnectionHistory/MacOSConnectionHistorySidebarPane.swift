#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 接続履歴 2 ペインの左一覧ペインで、検索・今月サマリー・警告バナー・車両別セッション一覧を表示します。
struct MacOSConnectionHistorySidebarPane: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// LogHistory が提供する現在の履歴状態です。
    let state: ConnectionHistoryState
    /// 検索絞り込み後の進行中セッション配列です。
    let filteredActiveSessions: [ConnectionSession]
    /// 検索絞り込み後の車両別グループ配列です。
    let filteredGroups: [ConnectionHistoryVehicleGroup]
    /// 右詳細ペインで現在選択中のセッション識別子です。
    let selectedSessionID: ConnectionSessionID?
    /// 検索クエリのバインディングです。
    @Binding var searchQuery: String
    /// 履歴操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void
    /// セッション選択時の操作です。
    let onSelectSession: (ConnectionSessionID) -> Void
    /// 指定車両の全体解析ハブを開く操作です。
    let onOpenAnalysisHub: (VehicleID) -> Void

    /// 車両名称と識別子の整形器です。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }

    /// 検索欄・サマリー・エラー/未紐付けバナー・セッション一覧を縦に並べます。
    ///
    /// 責務: 左ペインの上部操作群と、状態・検索結果に応じたセッション一覧を描画します。
    var body: some View {
        VStack(spacing: 0) {
            topControls
            hairlineDivider
            listContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 検索フィールドと今月サマリーカードをまとめる上部固定領域です。
    private var topControls: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            searchField
            MacOSConnectionHistorySummaryCard(
                summary: ConnectionHistorySummaryMetrics.currentMonth(from: state.sessions)
            )
        }
        .padding(DesignSpacingTokens.md)
    }

    /// 検索入力フィールドです。
    private var searchField: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "magnifyingglass")
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .accessibilityHidden(true)
            TextField("history.search.placeholder", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(DesignTypographyTokens.subheadline)
                .accessibilityIdentifier("macos-history-search")
            if !searchQuery.isEmpty {
                Button { searchQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("common.close"))
            }
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, 6)
        .background(DesignColorTokens.backgroundSecondary, in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
    }

    /// エラーバナー・車両未紐付け警告・セッション一覧を含むスクロール領域です。
    private var listContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                MacOSConnectionHistoryErrorBannerList(
                    banners: ConnectionHistoryErrorBanner.banners(in: state),
                    send: send
                )
                MacOSConnectionHistoryUnassignedBanner(
                    unassignedCount: MacOSConnectionHistoryNavigationState.unassignedSessionCount(in: state)
                )
                sessionListBody
            }
            .padding(DesignSpacingTokens.sm)
        }
    }

    /// 履歴状態と検索結果に応じた一覧本体です。
    @ViewBuilder
    private var sessionListBody: some View {
        if state.phase == .failed {
            MacOSConnectionHistoryFailureState { send(.refreshRequested) }
        } else if state.sessions.isEmpty {
            MacOSConnectionHistoryEmptyState()
        } else if filteredActiveSessions.isEmpty && filteredGroups.isEmpty {
            ContentUnavailableView(
                "history.search.empty",
                systemImage: "magnifyingglass",
                description: Text("history.filter.empty.body")
            )
            .padding(.vertical, DesignSpacingTokens.xl)
            .frame(maxWidth: .infinity)
        } else {
            MacOSConnectionHistoryActiveSection(
                sessions: filteredActiveSessions,
                selectedSessionID: selectedSessionID,
                onSelect: onSelectSession
            )
            ForEach(filteredGroups) { group in
                vehicleGroupSection(group)
            }
        }
    }

    /// 1 台分の車両見出し・詳細一覧導線・セッション行群を描画します。
    ///
    /// 責務: 車両ごとの見出し・要確認警告・車両別一覧への遷移リンクと配下セッション行を縦に並べます。
    private func vehicleGroupSection(_ group: ConnectionHistoryVehicleGroup) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(textFormatter.vehicleGroupName(group.vehicle))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                if group.interruptedCount > 0 {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.warningPeakOrange)
                        .accessibilityLabel(Text("history.warning.interrupted"))
                }
                Spacer(minLength: DesignSpacingTokens.xs)
                Text(group.sessionCount, format: .number)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                if case let .registered(vehicleID) = group.id {
                    Button {
                        onOpenAnalysisHub(vehicleID)
                    } label: {
                        Image(systemName: "chart.xyaxis.line")
                            .font(DesignTypographyTokens.footnote)
                            .foregroundStyle(DesignColorTokens.accentCyan)
                    }
                    .buttonStyle(.plain)
                    .help("analysis.hub.entry.button")
                    .accessibilityLabel(Text("analysis.hub.entry.button"))
                    .accessibilityIdentifier("macos-history-vehicle-analysis-\(vehicleID.rawValue.uuidString)")
                }
                NavigationLink(value: MacOSConnectionHistoryRoute.vehicleSessions(group.id)) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                .buttonStyle(.plain)
                .help("history.detail.open_vehicle_sessions")
                .accessibilityLabel(Text("history.detail.open_vehicle_sessions"))
                .accessibilityIdentifier("macos-history-vehicle-\(textFormatter.groupIdentifier(group.id))")
            }
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.top, DesignSpacingTokens.xs)

            ForEach(group.sessions) { session in
                MacOSConnectionHistorySessionRow(
                    session: session,
                    isSelected: session.id == selectedSessionID,
                    onSelect: { onSelectSession(session.id) }
                )
            }
        }
    }

    /// 1pt の水平区切り線です。
    private var hairlineDivider: some View {
        Rectangle()
            .fill(DesignColorTokens.separator)
            .frame(height: 1)
    }
}
#endif
