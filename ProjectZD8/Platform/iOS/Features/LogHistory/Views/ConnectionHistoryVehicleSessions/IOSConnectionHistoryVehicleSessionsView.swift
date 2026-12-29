#if os(iOS)
import SwiftUI
import ZD8Domain

/// 選択車両の絞り込み可能な終了済みセッション一覧画面です。
struct IOSConnectionHistoryVehicleSessionsView: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 視差・アニメーション抑制設定です。
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    /// 表示する車両グループ識別子です。
    let groupID: ConnectionHistoryVehicleGroupID
    /// LogHistoryが提供する現在の履歴状態です。
    let state: ConnectionHistoryState
    /// 履歴の型付き操作をApplicationへ通知します。
    let send: (ConnectionHistoryAction) -> Void
    /// 指定車両の全体解析ハブを開くコールバックです。
    var onOpenAnalysisHub: (VehicleID) -> Void = { _ in }

    /// 車両グループ名を整形します。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }
    /// 容量解放の表示条件です。手動アップロードの表示条件は `state.isManualUploadAvailable` に従います。
    private let actionPolicy = ConnectionHistorySessionActionPolicy()

    /// 概要、エラーバナー、絞り込み、セッション一覧、一括操作バーを `.insetGrouped` で描画します。
    ///
    /// 責務: 1台分の履歴へ複合絞り込み・並び替え・複数選択一括操作を配置します。
    var body: some View {
        let group = state.vehicleGroups.first(where: { $0.id == groupID })
        let sessions = state.filteredSessions(for: groupID)
        List {
            errorBannerSection
            batchResultBannerSection
            if let group {
                Section {
                    IOSConnectionHistoryVehicleSessionsHeader(group: group)
                }
            }
            IOSConnectionHistoryVehicleSessionsFilterPanel(
                state: state,
                hiddenShortSessionCount: state.hiddenShortSessionCount(for: groupID),
                send: send
            )
            sessionsSection(sessions)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle(textFormatter.vehicleGroupName(group?.vehicle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            toolbarItems(hasSessions: !sessions.isEmpty)
        }
        .safeAreaInset(edge: .bottom) {
            bottomBatchActionBar(sessions: sessions)
        }
        .animation(accessibilityReduceMotion ? nil : .snappy, value: state.batchSelection.isSelectionMode)
        .onChange(of: sessions.map(\.id)) { _, visibleIDs in
            if state.batchSelection.isSelectionMode {
                send(.batchSelectionReconciled(Set(visibleIDs)))
            }
        }
        .onDisappear {
            if state.batchSelection.isSelectionMode && !state.isBatchOperationRunning {
                send(.batchSelectionExited)
            }
        }
    }

    /// 絞り込み済みセッション一覧セクションです。
    @ViewBuilder
    private func sessionsSection(_ sessions: [ConnectionSession]) -> some View {
        if sessions.isEmpty {
            Section {
                IOSConnectionHistoryVehicleSessionsNoResults()
            }
        } else {
            ForEach(sessions) { session in
                Section {
                    listItem(session)
                }
            }
        }
    }

    /// 一括操作ツールバー（選択モードまたは一括実行中のみ表示）です。
    @ViewBuilder
    private func bottomBatchActionBar(sessions: [ConnectionSession]) -> some View {
        if state.batchSelection.isSelectionMode || state.isBatchOperationRunning {
            IOSConnectionHistoryVehicleSessionsBatchActionBar(
                selectionState: state.batchSelection,
                operationState: state.batchOperation,
                availability: state.batchActionAvailability(for: groupID),
                visibleSessionIDs: sessions.filter { $0.status != .connected && $0.endedAt != nil }.map(\.id),
                send: send
            )
        }
    }

    /// ナビゲーションバー右上の選択モード切替および車両解析ハブボタンです。
    @ToolbarContentBuilder
    private func toolbarItems(hasSessions: Bool) -> some ToolbarContent {
        if case let .registered(vehicleID) = groupID {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    onOpenAnalysisHub(vehicleID)
                } label: {
                    Label("analysis.hub.entry.button", systemImage: "chart.xyaxis.line")
                }
                .tint(DesignColorTokens.accentCyan)
                .disabled(state.batchSelection.isSelectionMode || state.isBatchOperationRunning)
                .accessibilityIdentifier("ios-history-sessions-analysis-\(vehicleID.rawValue.uuidString)")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(state.batchSelection.isSelectionMode ? "history.batch.done" : "history.batch.select") {
                send(state.batchSelection.isSelectionMode ? .batchSelectionExited : .batchSelectionEntered)
            }
            .tint(DesignColorTokens.accentCyan)
            .disabled(state.isBatchOperationRunning || (!state.batchSelection.isSelectionMode && !hasSessions))
            .accessibilityIdentifier("ios-history-sessions-select-toggle")
        }
    }

    /// 同期・Raw削除・自動退避の非破壊エラーバナーセクションです。
    @ViewBuilder
    private var errorBannerSection: some View {
        let banners = ConnectionHistoryErrorBanner.banners(in: state)
        if !banners.isEmpty {
            Section {
                ForEach(banners) { banner in
                    IOSConnectionHistoryErrorBanner(banner: banner, send: send)
                }
            }
        }
    }

    /// 一括操作の結果・部分失敗サマリーバナーセクションです。
    @ViewBuilder
    private var batchResultBannerSection: some View {
        if let banner = state.batchOperation.resultBanner {
            Section {
                IOSConnectionHistoryVehicleSessionsBatchResultBanner(banner: banner, send: send)
            }
        }
    }

    /// 1件のセッションの一覧項目を返します。
    ///
    /// 責務: 1件のセッションへ、選択状態・履歴状態から決まる操作の表示条件と送信状態を渡します。
    /// - Parameter session: 表示する終了済みセッション。
    /// - Returns: 詳細導線または複数選択行と保管操作を含む一覧項目。
    private func listItem(_ session: ConnectionSession) -> some View {
        IOSConnectionHistoryVehicleSessionsListItem(
            session: session,
            isSelectionMode: state.batchSelection.isSelectionMode,
            isSelected: state.batchSelection.isSelected(session.id),
            isSelectionDisabled: state.isBatchOperationRunning,
            canUpload: state.isManualUploadAvailable(for: session),
            canReleaseRawCache: actionPolicy.canReleaseRawCache(session),
            uploadingSessionID: state.uploadingSessionID,
            uploadProgress: state.uploadProgress,
            send: send
        )
    }
}
#endif
