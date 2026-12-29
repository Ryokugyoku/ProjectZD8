#if os(macOS)
import SwiftUI
import ZD8Domain

/// 選択車両の絞り込み可能な終了済みセッション一覧画面です。
struct MacOSConnectionHistoryVehicleSessionsView: View {
    /// 表示する車両グループ識別子です。
    let groupID: ConnectionHistoryVehicleGroupID
    /// LogHistory が提供する現在の履歴状態です。
    let state: ConnectionHistoryState
    /// 履歴の型付き操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void
    /// 車両別アーカイブへ戻る操作です。
    let back: () -> Void
    /// 指定車両の全体解析ハブを開く操作です。
    let onOpenAnalysisHub: (VehicleID) -> Void

    /// 容量解放の表示条件です。手動アップロードの表示条件は `state.isManualUploadAvailable` に従います。
    private let actionPolicy = ConnectionHistorySessionActionPolicy()

    /// 固定ヘッダー、選択モード時の常設一括操作バー、その下でスクロールするバナー・絞り込み・一覧を描画します。
    ///
    /// 責務: 1 台分の履歴へ複合絞り込み・並び替え・複数選択一括操作を適用したデスクトップ一覧を配置します。
    var body: some View {
        let group = state.vehicleGroups.first(where: { $0.id == groupID })
        let sessions = state.filteredSessions(for: groupID)
        let visibleSessionIDs = sessions.map(\.id)
        VStack(alignment: .leading, spacing: 0) {
            MacOSConnectionHistoryVehicleSessionsHeader(
                group: group,
                back: back,
                onOpenAnalysisHub: onOpenAnalysisHub
            )
            .padding([.horizontal, .top], DesignSpacingTokens.xl)
            .padding(.bottom, DesignSpacingTokens.lg)

            if state.batchSelection.isSelectionMode || state.isBatchOperationRunning {
                MacOSConnectionHistoryVehicleSessionsBatchActionBar(
                    groupID: groupID,
                    visibleSessionIDs: visibleSessionIDs,
                    state: state,
                    send: send
                )
                .padding(.horizontal, DesignSpacingTokens.xl)
                .padding(.bottom, DesignSpacingTokens.md)
            }

            scrollContent(sessions, visibleSessionIDs: visibleSessionIDs)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DesignColorTokens.backgroundGrouped)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            selectionToolbar(hasAnySessions: !sessions.isEmpty)
        }
        .onChange(of: visibleSessionIDs) { _, ids in
            if state.batchSelection.isSelectionMode {
                send(.batchSelectionReconciled(Set(ids)))
            }
        }
        .onChange(of: groupID) { _, _ in
            if state.batchSelection.isSelectionMode, !state.isBatchOperationRunning {
                send(.batchSelectionExited)
            }
        }
        .onDisappear {
            if state.batchSelection.isSelectionMode && !state.isBatchOperationRunning {
                send(.batchSelectionExited)
            }
        }
    }

    /// ツールバーの「選択／完了」トグルボタンです。
    ///
    /// 責務: 複数選択モードの開始・終了を切り替えるプライマリアクションをツールバーに配置します。
    /// - Parameter hasAnySessions: この車両に選択対象の終了済みセッションが 1 件以上存在するか。
    @ToolbarContentBuilder
    private func selectionToolbar(hasAnySessions: Bool) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button(state.batchSelection.isSelectionMode ? "history.batch.done" : "history.batch.select") {
                send(state.batchSelection.isSelectionMode ? .batchSelectionExited : .batchSelectionEntered)
            }
            .tint(DesignColorTokens.accentCyan)
            .disabled(state.isBatchOperationRunning || (!state.batchSelection.isSelectionMode && !hasAnySessions))
            .accessibilityIdentifier("macos-history-sessions-select-toggle")
        }
    }

    /// 固定ヘッダーの下でスクロールする結果バナー・エラーバナー・絞り込み・セッション一覧を描画します。
    ///
    /// 責務: 非破壊バナー群、短時間フィルタ含む絞り込みパネル、複数選択対応一覧を最大幅制約付き領域へ配置します。
    /// - Parameters:
    ///   - sessions: 表示する絞り込み済みセッション。
    ///   - visibleSessionIDs: 表示順のセッション ID 列。
    /// - Returns: スクロール可能な一覧本体。
    private func scrollContent(
        _ sessions: [ConnectionSession],
        visibleSessionIDs: [ConnectionSessionID]
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                if let banner = state.batchOperation.resultBanner {
                    MacOSConnectionHistoryVehicleSessionsBatchResultBanner(banner: banner, send: send)
                }
                MacOSConnectionHistoryErrorBannerList(
                    banners: ConnectionHistoryErrorBanner.banners(in: state),
                    send: send
                )
                MacOSConnectionHistoryVehicleSessionsFilterPanel(
                    state: state,
                    hiddenShortCount: state.hiddenShortSessionCount(for: groupID),
                    send: send
                )
                sessionsListContent(sessions, visibleSessionIDs: visibleSessionIDs)
            }
            .padding([.horizontal, .bottom], DesignSpacingTokens.xl)
            .frame(maxWidth: MacOSConnectionHistoryMetrics.detailMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    /// 絞り込み結果が空の場合のメッセージまたはセッション一覧列を描画します。
    ///
    /// 責務: セッション有無に応じた一覧または空状態を描画します。
    @ViewBuilder
    private func sessionsListContent(
        _ sessions: [ConnectionSession],
        visibleSessionIDs: [ConnectionSessionID]
    ) -> some View {
        if sessions.isEmpty {
            MacOSConnectionHistoryVehicleSessionsNoResults()
        } else {
            LazyVStack(spacing: DesignSpacingTokens.sm) {
                ForEach(sessions) { session in
                    MacOSConnectionHistoryVehicleSessionsListItem(
                        session: session,
                        canUpload: state.isManualUploadAvailable(for: session),
                        canReleaseRawCache: actionPolicy.canReleaseRawCache(session),
                        uploadingSessionID: state.uploadingSessionID,
                        uploadProgress: state.uploadProgress,
                        isSelectionMode: state.batchSelection.isSelectionMode,
                        isSelected: state.batchSelection.isSelected(session.id),
                        isBatchOperationRunning: state.isBatchOperationRunning,
                        visibleSessionIDs: visibleSessionIDs,
                        batchSelection: state.batchSelection,
                        send: send
                    )
                }
            }
        }
    }
}
#endif
