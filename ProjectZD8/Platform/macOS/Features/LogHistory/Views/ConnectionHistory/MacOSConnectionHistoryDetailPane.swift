#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 接続履歴 2 ペインの右詳細ペインです。
struct MacOSConnectionHistoryDetailPane: View {
    /// 左ペインで選択中のセッションです。未選択時は `nil`。
    let selectedSession: ConnectionSession?
    /// LogHistory が提供する現在の履歴状態です。
    let state: ConnectionHistoryState
    /// 履歴の型付き操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void
    /// 現在表示中の PID 時系列解析状態です。
    let analysisState: SessionLogAnalysisState
    /// PID 時系列解析操作を Application へ通知します。
    let sendAnalysis: (SessionLogAnalysisAction) -> Void
    /// セッション詳細の走行ルート（地図）の表示状態です。
    let drivingRouteState: DrivingRouteDetailState
    /// 走行ルートの操作を Application へ通知します。
    let sendDrivingRoute: (DrivingRouteDetailAction) -> Void
    /// セッション詳細の走行KPIの表示状態です。
    let drivingKPIState: ConnectionSessionDrivingKPIState
    /// 走行KPIの操作を Application へ通知します。
    let sendDrivingKPI: (ConnectionSessionDrivingKPIAction) -> Void
    /// セッション詳細の取得負荷要約の表示状態です。
    let acquisitionLoadState: ConnectionSessionAcquisitionLoadState
    /// 取得負荷要約の操作を Application へ通知します。
    let sendAcquisitionLoad: (ConnectionSessionAcquisitionLoadAction) -> Void
    /// PID 解析画面の走行ルート（色分けとグラフ連動）の表示状態です。
    let routeAnalysisState: RouteAnalysisState
    /// 解析画面の走行ルートの操作を Application へ通知します。
    let sendRouteAnalysis: (RouteAnalysisAction) -> Void
    /// PID 解析画面の交通規制の照合の表示状態です。
    let roadRegulationReviewState: SessionRoadRegulationReviewState
    /// 解析画面の交通規制の照合の操作を Application へ通知します。
    let sendRoadRegulationReview: (SessionRoadRegulationReviewAction) -> Void
    /// 互換用のウインドウ表示寸法です。
    let metrics: MacOSAppShellMetrics
    /// 指定車両の PID 設定シートを開くコールバックです。
    var openVehiclePIDSettings: ((VehicleID) -> Void)? = nil
    /// 実験的 PID（検証用）を表示するかどうかです。
    var showsExperimentalPIDs: Bool = false

    /// 選択中セッションの詳細、または未選択時の案内表示を描画します。
    ///
    /// 責務: 選択セッションへ `.id(session.id)` を付与して状態リセットを保証し、インライン表示として詳細を表示します。
    var body: some View {
        if let session = selectedSession {
            MacOSConnectionSessionDetailView(
                session: session,
                metrics: metrics,
                send: send,
                analysisState: analysisState,
                sendAnalysis: sendAnalysis,
                drivingRouteState: drivingRouteState,
                sendDrivingRoute: sendDrivingRoute,
                drivingKPIState: drivingKPIState,
                sendDrivingKPI: sendDrivingKPI,
                acquisitionLoadState: acquisitionLoadState,
                sendAcquisitionLoad: sendAcquisitionLoad,
                routeAnalysisState: routeAnalysisState,
                sendRouteAnalysis: sendRouteAnalysis,
                roadRegulationReviewState: roadRegulationReviewState,
                sendRoadRegulationReview: sendRoadRegulationReview,
                isDeleting: state.deletingSessionID == session.id,
                showsExperimentalPIDs: showsExperimentalPIDs,
                showsBackButton: false,
                openVehiclePIDSettings: openVehiclePIDSettings,
                back: {}
            )
            .id(session.id)
        } else {
            ContentUnavailableView(
                "history.detail.unselected.title",
                systemImage: "clock.arrow.circlepath",
                description: Text("history.detail.unselected.body")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DesignColorTokens.backgroundGrouped)
        }
    }
}
#endif
