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

    /// 固定ヘッダーとその下でスクロールするエラーバナー・絞り込み・一覧を描画します。
    ///
    /// 責務: 1 台分の履歴へ複合絞り込みと並び替えを適用したデスクトップ一覧を配置します。
    var body: some View {
        let group = state.vehicleGroups.first(where: { $0.id == groupID })
        let sessions = state.filteredSessions(for: groupID)
        VStack(alignment: .leading, spacing: 0) {
            MacOSConnectionHistoryVehicleSessionsHeader(
                group: group,
                back: back,
                onOpenAnalysisHub: onOpenAnalysisHub
            )
                .padding([.horizontal, .top], DesignSpacingTokens.xl)
                .padding(.bottom, DesignSpacingTokens.lg)
            scrollContent(sessions)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DesignColorTokens.backgroundGrouped)
        .navigationBarBackButtonHidden(true)
    }

    /// 固定ヘッダーの下でスクロールするエラーバナー・絞り込み・セッション一覧を描画します。
    ///
    /// 責務: 非破壊エラーバナー、絞り込みパネル、一覧を最大幅制約付きスクロール領域へ配置します。
    /// - Parameter sessions: 表示する絞り込み済みセッション。
    /// - Returns: スクロール可能な一覧本体。
    private func scrollContent(_ sessions: [ConnectionSession]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                MacOSConnectionHistoryErrorBannerList(
                    banners: ConnectionHistoryErrorBanner.banners(in: state),
                    send: send
                )
                MacOSConnectionHistoryVehicleSessionsFilterPanel(state: state, send: send)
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
                                send: send
                            )
                        }
                    }
                }
            }
            .padding([.horizontal, .bottom], DesignSpacingTokens.xl)
            .frame(maxWidth: MacOSConnectionHistoryMetrics.detailMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}
#endif
