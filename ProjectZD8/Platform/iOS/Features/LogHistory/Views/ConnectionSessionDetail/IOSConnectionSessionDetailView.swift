#if os(iOS)
import SwiftUI
import ZD8Domain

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
    /// セッション詳細の走行KPIの表示状態です。
    var drivingKPIState: ConnectionSessionDrivingKPIState = ConnectionSessionDrivingKPIState()
    /// 走行KPIの操作をApplicationへ通知します。
    var sendDrivingKPI: (ConnectionSessionDrivingKPIAction) -> Void = { _ in }
    /// セッション詳細の取得負荷要約の表示状態です。
    var acquisitionLoadState: ConnectionSessionAcquisitionLoadState = ConnectionSessionAcquisitionLoadState()
    /// 取得負荷要約の操作をApplicationへ通知します。
    var sendAcquisitionLoad: (ConnectionSessionAcquisitionLoadAction) -> Void = { _ in }
    /// 指定車両の PID 設定シートを開くコールバックです。
    var openVehiclePIDSettings: ((VehicleID) -> Void)? = nil
    /// 実験的 PID（検証用）を表示するかどうかです。
    var showsExperimentalPIDs: Bool = false
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// PID時系列解析画面を表示しているかを示す一時的なナビゲーション状態です。
    @State private var isAnalysisPresented = false
    /// 大きく表示している走行ルートの地図の内容です。表示していない時は `nil` です。
    ///
    /// 画面全体の表示中に下の画面の表示が外れて状態が変わっても、開いた時の内容を描き続けるために保持します。
    @State private var expandedRouteContent: DrivingRouteMapContent?
    /// 詳細画面の判定・整形・文言キーの選択です。
    private var formatter: ConnectionSessionDetailTextFormatter {
        ConnectionSessionDetailTextFormatter(locale: locale)
    }
    /// 経過時間と走行距離を整形します。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 走行KPIの再読込トリガーを組み立てます。
    private var drivingKPITaskTrigger: DrivingKPITaskTrigger {
        DrivingKPITaskTrigger(
            sessionID: session.id,
            localState: session.rawLogSummary.localState,
            hasEnded: session.endedAt != nil,
            hasDrivingKPI: session.drivingKPI != nil
        )
    }

    /// 取得負荷要約の再読込トリガーを組み立てます。
    private var acquisitionLoadTaskID: AcquisitionLoadTaskID {
        AcquisitionLoadTaskID(
            sessionID: session.id,
            localState: session.rawLogSummary.localState,
            isEnded: session.endedAt != nil,
            hasLoadSummary: session.acquisitionLoadSummary != nil,
            recordCount: session.rawLogSummary.recordCount
        )
    }

    /// 遅延推定モデルが算出した取得負荷要約を現在のセッションへ反映した表示用セッションを返します。
    private var resolvedSessionForAcquisitionLoad: ConnectionSession {
        guard acquisitionLoadState.sessionID == session.id,
              case let .loaded(summary) = acquisitionLoadState.phase else {
            return session
        }
        var resolved = session
        resolved.acquisitionLoadSummary = summary
        return resolved
    }

    /// Rawログの来歴・セッション指標・解析導線・削除操作を `.insetGrouped` で提供します。
    ///
    /// 責務: 1件の接続セッションをiPhoneとCloudKitの保管状態へ分けて描画し、解析画面戻り時に再読込します。
    var body: some View {
        detailList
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
            .task(id: drivingKPITaskTrigger) { sendDrivingKPI(.sessionShown(session)) }
            .task(id: acquisitionLoadTaskID) { sendAcquisitionLoad(.sessionShown(session)) }
            .onDisappear {
                sendDrivingRoute(.sessionHidden(session.id))
                sendDrivingKPI(.sessionHidden(session.id))
                sendAcquisitionLoad(.sessionHidden(session.id))
            }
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
                Text(formatter.downloadConfirmationMessage(byteCount: prompt.byteCount))
            }
            .accessibilityIdentifier("ios-connection-session-detail")
    }

    /// 詳細画面の `.insetGrouped` セクション群です。
    private var detailList: some View {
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
            drivingKPISection
            acquisitionLoadSection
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
    }

    /// 走行KPI（最高回転数・最高速度・最高油温・最高水温）またはローカル未保持時の案内セクションです。
    @ViewBuilder
    private var drivingKPISection: some View {
        if drivingKPIState.sessionID == session.id {
            switch drivingKPIState.phase {
            case let .loaded(kpi):
                let items = ConnectionSessionDrivingKPIItem.items(from: kpi, locale: locale)
                if !items.isEmpty {
                    Section(LocalizedStringKey(ConnectionSessionDetailTextFormatter.drivingKPISectionTitleKey)) {
                        IOSConnectionSessionDetailKPICard(items: items)
                    }
                }
            case .unavailableLocalRaw:
                Section(LocalizedStringKey(ConnectionSessionDetailTextFormatter.drivingKPISectionTitleKey)) {
                    Text(verbatim: formatter.drivingKPIUnavailableNoteText())
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("ios-history-kpi-unavailable-note")
                }
            case .idle, .waitingForAccount, .loading, .failed:
                EmptyView()
            }
        }
    }

    /// 取得負荷と実測更新レートの振り返りセクションです。未計測時は非表示にします。
    @ViewBuilder
    private var acquisitionLoadSection: some View {
        if let presentation = ConnectionSessionDetailLoadPresentation.make(
            from: resolvedSessionForAcquisitionLoad,
            locale: locale
        ) {
            Section(LocalizedStringKey(presentation.sectionTitleKey)) {
                IOSConnectionSessionDetailLoadCard(
                    presentation: presentation,
                    onReviewPIDSettings: openVehiclePIDSettings
                )
            }
        }
    }

    /// 実在する LogHistory 指標のセクションです。
    private var metricsSection: some View {
        let elapsedText = measurementFormatter.durationText(measurementFormatter.sessionDuration(session))
        let distanceText = session.recordedDistanceKilometers.map { measurementFormatter.distanceText($0) } ?? "-"
        return Section("history.detail.metrics.title") {
            IOSConnectionSessionDetailRawMetrics(
                elapsedText: elapsedText,
                distanceText: distanceText,
                recordCountText: measurementFormatter.recordCountText(session.rawLogSummary.recordCount),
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
            sendRoadRegulationReview: sendRoadRegulationReview,
            showsExperimentalPIDs: showsExperimentalPIDs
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

    /// 走行KPI表示の再トリガー条件（M-8準拠）を表す等価キーです。
    private struct DrivingKPITaskTrigger: Equatable {
        /// セッションIDです。
        let sessionID: ConnectionSessionID
        /// ローカルRawログの保管状態です。
        let localState: ConnectionSessionLocalRawState
        /// セッションが終了確定済みかどうかです。
        let hasEnded: Bool
        /// 走行KPIが集計済みかどうかです。
        let hasDrivingKPI: Bool
    }

    /// 取得負荷要約の `.task(id:)` 再評価トリガー（M-6 準拠）を表す等価キーです。
    private struct AcquisitionLoadTaskID: Equatable {
        /// セッションIDです。
        let sessionID: ConnectionSessionID
        /// 端末内のRawログ保持状態です（`.removed` → `.available` 復元検知用）。
        let localState: ConnectionSessionLocalRawState
        /// セッションが終了確定済みかどうかです。
        let isEnded: Bool
        /// セッションに取得負荷要約が保存済みかどうかです。
        let hasLoadSummary: Bool
        /// ローカルRawログの記録件数です（復元境界での件数変化検知用）。
        let recordCount: Int64
    }
}
#endif
