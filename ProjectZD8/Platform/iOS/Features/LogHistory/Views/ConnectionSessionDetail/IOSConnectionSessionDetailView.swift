#if os(iOS)
import SwiftUI

/// iPhone向けに選択セッションの指標・走行ルート・Rawログ端末・CloudKit保管状態を描画します。
struct IOSConnectionSessionDetailView: View {
    /// 表示対象の接続セッションです。
    let session: ConnectionSession
    /// LogHistoryの型付き操作をApplicationへ通知します。
    let send: (ConnectionHistoryAction) -> Void
    /// 現在表示中のPID時系列解析状態です。
    let analysisState: SessionLogAnalysisState
    /// PID時系列解析操作をApplicationへ通知します。
    let sendAnalysis: (SessionLogAnalysisAction) -> Void
    /// 走行ルート(地図)の表示状態です。
    let drivingRouteState: DrivingRouteDetailState
    /// 走行ルートの操作をApplicationへ通知します。
    let sendDrivingRoute: (DrivingRouteDetailAction) -> Void
    /// PID解析画面の走行ルート(色分けとグラフ連動)の表示状態です。
    let routeAnalysisState: RouteAnalysisState
    /// 解析画面の走行ルートの操作をApplicationへ通知します。
    let sendRouteAnalysis: (RouteAnalysisAction) -> Void
    /// PID解析画面の交通規制の照合の表示状態です。
    let roadRegulationReviewState: SessionRoadRegulationReviewState
    /// 解析画面の交通規制の照合の操作をApplicationへ通知します。
    let sendRoadRegulationReview: (SessionRoadRegulationReviewAction) -> Void
    /// 表示対象をiCloudを含めて削除している途中かを示します。
    let isDeleting: Bool
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// PID時系列解析画面を表示しているかを示す一時的なナビゲーション状態です。
    @State private var isAnalysisPresented = false
    /// 大きく表示している走行ルートの地図の内容です。表示していない時は `nil` です。
    ///
    /// 画面全体の表示中に下の画面の表示が外れて状態が変わっても、開いた時の内容を描き続けるために保持します。
    @State private var expandedRouteContent: DrivingRouteMapContent?
    /// 詳細画面の判定・整形・文言キーの選択です。
    private let formatter = ConnectionSessionDetailTextFormatter()
    /// 経過時間と走行距離を整形します。
    private let measurementFormatter = ConnectionHistoryMeasurementFormatter()

    /// Rawログの来歴・セッション指標・解析導線・削除操作を `.insetGrouped` で提供します。
    ///
    /// 責務: 1件の接続セッションをiPhoneとCloudKitの保管状態へ分けて描画し、解析画面戻り時に再読込します。
    var body: some View {
        List {
            Section {
                IOSConnectionSessionDetailHero(
                    session: session,
                    acquisitionDeviceText: formatter.acquisitionDeviceText(session),
                    statusKey: formatter.sessionStatusKey(session)
                )
            }
            if session.needsStopReview || session.stopReviewDecision == .userInitiated {
                Section {
                    IOSConnectionSessionDetailStopReviewCard(
                        needsStopReview: session.needsStopReview,
                        isUserAccepted: session.stopReviewDecision == .userInitiated,
                        messageKey: formatter.stopReviewMessageKey(session),
                        onReview: { send(.stopReviewRequested(session.id)) }
                    )
                }
            }
            Section("history.route.title") {
                IOSConnectionSessionDetailRouteCard(
                    phase: drivingRouteState.phase,
                    onExpand: { expandedRouteContent = $0 },
                    onRetry: { sendDrivingRoute(.retryRequested) }
                )
            }
            metricsSection
            Section("history.raw.storage.title") {
                IOSConnectionSessionDetailStorageJourney(
                    localState: session.rawLogSummary.localState,
                    cloudState: session.rawLogSummary.cloudState
                )
            }
            Section {
                IOSConnectionSessionDetailAnalysisButton(onOpen: openAnalysis)
            }
            if session.endedAt != nil {
                Section {
                    IOSConnectionSessionDetailActions(
                        canDelete: true,
                        isDeleting: isDeleting,
                        onDelete: { send(.sessionDeletionRequested(session.id)) }
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle("history.detail.title")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $isAnalysisPresented) { analysisView }
        .onChange(of: isAnalysisPresented) { wasPresented, isPresented in
            guard wasPresented, !isPresented else { return }
            send(.localDataChanged)
        }
        .fullScreenCover(isPresented: isRouteMapExpanded) { routeMapSheet }
        .task(id: session.id) { sendDrivingRoute(.sessionShown(session)) }
        .onDisappear { sendDrivingRoute(.sessionHidden(session.id)) }
        .alert(
            "analysis.download.confirm.title",
            isPresented: downloadAlertBinding,
            presenting: analysisState.downloadPrompt
        ) { _ in
            Button("analysis.download.cancel", role: .cancel) { sendAnalysis(.downloadCancelled) }
            Button("analysis.download.confirm") {
                sendAnalysis(.downloadConfirmed)
                isAnalysisPresented = true
            }
        } message: { prompt in
            Text(downloadConfirmationMessage(prompt))
        }
        .accessibilityIdentifier("ios-connection-session-detail")
    }

    /// 実在する LogHistory 指標のセクションです。
    private var metricsSection: some View {
        let elapsedText = measurementFormatter.durationText(measurementFormatter.sessionDuration(session))
        let distanceText = session.recordedDistanceKilometers.map { measurementFormatter.distanceText($0) } ?? "-"
        return Section("history.detail.metrics.title") {
            IOSConnectionSessionDetailRawMetrics(
                elapsedText: elapsedText,
                distanceText: distanceText,
                recordCountText: session.rawLogSummary.recordCount.formatted(),
                byteCountText: formatter.byteCountText(session.rawLogSummary.byteCount),
                dispositionText: formatter.dispositionText(session),
                endReasonText: formatter.observedEndReasonText(session)
            )
        }
    }

    /// 遷移先の静的性能解析画面です。
    private var analysisView: some View {
        IOSSessionLogAnalysisView(
            session: session,
            state: analysisState,
            send: sendAnalysis,
            routeAnalysisState: routeAnalysisState,
            sendRouteAnalysis: sendRouteAnalysis,
            roadRegulationReviewState: roadRegulationReviewState,
            sendRoadRegulationReview: sendRoadRegulationReview
        )
    }

    /// 拡大ルート地図のシートです。
    @ViewBuilder
    private var routeMapSheet: some View {
        if let expandedRouteContent {
            IOSConnectionSessionDetailRouteMapSheet(
                content: expandedRouteContent,
                onClose: { self.expandedRouteContent = nil }
            )
        }
    }

    /// iCloud Raw取得確認 alert の表示束縛です。
    private var downloadAlertBinding: Binding<Bool> {
        Binding(
            get: { !isAnalysisPresented && analysisState.downloadPrompt?.sessionID == session.id },
            set: { if !$0 { sendAnalysis(.downloadCancelled) } }
        )
    }

    /// 解析の対象を選び、ローカルにRawログが残っていれば解析画面を開きます。
    ///
    /// 責務: 解析の選択を送出し、ローカルのRawログが除去済みでない時だけ解析画面への遷移状態を立てます。
    private func openAnalysis() {
        sendAnalysis(.sessionSelected(session))
        if session.rawLogSummary.localState != .removed {
            isAnalysisPresented = true
        }
    }

    /// 走行ルートの地図を画面全体に表示しているかの束縛です。
    ///
    /// 責務: 保持している地図の内容の有無を表示の可否とし、閉じられた時に内容を捨てます。
    private var isRouteMapExpanded: Binding<Bool> {
        Binding(
            get: { expandedRouteContent != nil },
            set: { if !$0 { expandedRouteContent = nil } }
        )
    }

    /// iCloud取得確認用に予定容量を含む本文を返します。
    ///
    /// 責務: 1件のRaw取得確認情報をローカライズ済み容量付き本文へ変換します。
    /// - Parameter prompt: 取得対象IDと予定バイト数を保持する確認情報。
    /// - Returns: 現在Locale向けの容量を含む確認本文。
    private func downloadConfirmationMessage(_ prompt: SessionLogAnalysisState.DownloadPrompt) -> String {
        String(
            format: String(localized: "analysis.download.confirm.message", locale: locale),
            locale: locale,
            formatter.byteCountText(prompt.byteCount)
        )
    }
}
#endif
