#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 向けに選択セッションの走行ルート・実在 LogHistory 指標・学習準備状態を描画します。
struct MacOSConnectionSessionDetailView: View {
    /// 表示対象の接続セッションです。
    let session: ConnectionSession
    /// 互換用のウインドウ表示寸法です。
    let metrics: MacOSAppShellMetrics
    /// LogHistory の型付き操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void
    /// 現在表示中の PID 時系列解析状態です。
    let analysisState: SessionLogAnalysisState
    /// PID 時系列解析操作を Application へ通知します。
    let sendAnalysis: (SessionLogAnalysisAction) -> Void
    /// 走行ルート（地図）の表示状態です。
    let drivingRouteState: DrivingRouteDetailState
    /// 走行ルートの操作を Application へ通知します。
    let sendDrivingRoute: (DrivingRouteDetailAction) -> Void
    /// 走行KPIの表示状態です。
    var drivingKPIState = ConnectionSessionDrivingKPIState()
    /// 走行KPIの操作を Application へ通知します。
    var sendDrivingKPI: (ConnectionSessionDrivingKPIAction) -> Void = { _ in }
    /// 取得負荷要約の表示状態です。
    var acquisitionLoadState = ConnectionSessionAcquisitionLoadState()
    /// 取得負荷要約の操作を Application へ通知します。
    var sendAcquisitionLoad: (ConnectionSessionAcquisitionLoadAction) -> Void = { _ in }
    /// PID 解析画面の走行ルート（色分けとグラフ連動）の表示状態です。
    let routeAnalysisState: RouteAnalysisState
    /// 解析画面の走行ルートの操作を Application へ通知します。
    let sendRouteAnalysis: (RouteAnalysisAction) -> Void
    /// PID 解析画面の交通規制の照合の表示状態です。
    let roadRegulationReviewState: SessionRoadRegulationReviewState
    /// 解析画面の交通規制の照合の操作を Application へ通知します。
    let sendRoadRegulationReview: (SessionRoadRegulationReviewAction) -> Void
    /// 表示対象を全端末から削除している途中かを示します。
    let isDeleting: Bool
    /// 実験的 PID（検証用）を表示するかどうかです。
    var showsExperimentalPIDs: Bool = false
    /// 戻るボタンを表示するかを示します（2 ペイン埋め込み時は `false`、ドリルダウン時は `true`）。
    var showsBackButton = false
    /// 指定車両の PID 設定シートを開くコールバックです。
    var openVehiclePIDSettings: ((VehicleID) -> Void)? = nil
    /// 車両セッション一覧へ戻る一時的な画面遷移操作です。
    let back: () -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// PID 時系列解析画面を表示しているかを示す一時的なナビゲーション状態です。
    @State private var isAnalysisPresented = false
    /// 走行ルートの地図を大きく表示しているかを示す一時的な表示状態です。
    @State private var isRouteMapPresented = false
    /// 詳細画面の判定・整形・文言キーの選択です。
    private var formatter: ConnectionSessionDetailTextFormatter {
        ConnectionSessionDetailTextFormatter(locale: locale)
    }
    /// 車両名整形です。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }
    /// 件数・時間・距離の整形器です。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 車両別学習データの来歴・保管状態・走行ルート・解析導線を提供します。
    ///
    /// 責務: 1 件の接続セッションを固定上部バーとスクロール可能な実在指標カード群で描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MacOSConnectionSessionDetailActions(
                showsBackButton: showsBackButton,
                vehicleTitle: textFormatter.vehicleName(session),
                startedAt: session.startedAt,
                onBack: back,
                onOpenAnalysis: openAnalysis
            )
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
            ScrollView {
                detailContent
                    .padding(DesignSpacingTokens.xl)
                    .frame(maxWidth: MacOSConnectionHistoryMetrics.detailMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DesignColorTokens.backgroundGrouped)
        .navigationBarBackButtonHidden(showsBackButton)
        .navigationDestination(isPresented: $isAnalysisPresented) { analysisDestination }
        .onChange(of: isAnalysisPresented) { wasPresented, isPresented in
            guard wasPresented, !isPresented else { return }
            send(.localDataChanged)
        }
        .sheet(isPresented: routeMapSheetBinding) { routeMapSheet }
        .task(id: session.id) { sendDrivingRoute(.sessionShown(session)) }
        .task(id: drivingKPITaskID) { sendDrivingKPI(.sessionShown(session)) }
        .task(id: acquisitionLoadTaskID) { sendAcquisitionLoad(.sessionShown(session)) }
        .onDisappear {
            sendDrivingRoute(.sessionHidden(session.id))
            sendDrivingKPI(.sessionHidden(session.id))
            sendAcquisitionLoad(.sessionHidden(session.id))
        }
        .alert(
            "analysis.download.confirm.title",
            isPresented: downloadPromptBinding,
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-connection-session-detail")
    }

    /// 固定した操作バーの下でスクロールするセッション詳細カード群です。
    private var detailContent: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
            MacOSConnectionSessionDetailHero(
                session: session,
                acquisitionDeviceText: formatter.acquisitionDeviceText(session),
                statusKey: formatter.sessionStatusKey(session)
            )
            MacOSConnectionSessionDetailStopReviewCard(
                needsStopReview: session.needsStopReview,
                isUserAccepted: session.stopReviewDecision == .userInitiated,
                messageKey: formatter.stopReviewMessageKey(session),
                onReview: { send(.stopReviewRequested(session.id)) }
            )
            MacOSConnectionSessionDetailRouteCard(
                phase: drivingRouteState.phase,
                onExpand: { isRouteMapPresented = true },
                onRetry: { sendDrivingRoute(.retryRequested) }
            )
            drivingKPISection
            acquisitionLoadSection
            storageMetricsGrid
            MacOSConnectionSessionDetailTrainingCard(
                isTrainingReady: formatter.isTrainingReady(session),
                hasVehicle: session.vehicle != nil
            )
            MacOSConnectionSessionDetailLineageCard()
            if session.endedAt != nil {
                MacOSConnectionSessionDetailDangerCard(
                    canDelete: true,
                    isDeleting: isDeleting,
                    onDelete: { send(.sessionDeletionRequested(session.id)) }
                )
            }
        }
    }

    /// 実在する LogHistory 指標（Raw サンプル・容量・保管状態・判定）の 4 カラムグリッドです。
    private var storageMetricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 180), spacing: DesignSpacingTokens.md)],
            spacing: DesignSpacingTokens.md
        ) {
            rawDataCard
            localStorageCard
            cloudStorageCard
            dispositionCard
        }
    }

    /// PID 時系列解析の遷移先画面です。
    private var analysisDestination: some View {
        MacOSSessionLogAnalysisView(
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

    /// 地図拡大シートの中身です。
    @ViewBuilder
    private var routeMapSheet: some View {
        if let content = loadedRouteContent {
            MacOSConnectionSessionDetailRouteMapSheet(content: content) {
                isRouteMapPresented = false
            }
        }
    }

    /// ダウンロード確認アラートの表示状態 Binding です。
    private var downloadPromptBinding: Binding<Bool> {
        Binding(
            get: { !isAnalysisPresented && analysisState.downloadPrompt?.sessionID == session.id },
            set: { if !$0 { sendAnalysis(.downloadCancelled) } }
        )
    }

    /// 地図に描ける走行ルートの内容です。描ける段階でなければ `nil` です。
    private var loadedRouteContent: DrivingRouteMapContent? {
        guard case .loaded(let content) = drivingRouteState.phase else { return nil }
        return content
    }

    /// 地図を大きく表示するシートの表示状態です。
    private var routeMapSheetBinding: Binding<Bool> {
        Binding(
            get: { isRouteMapPresented && loadedRouteContent != nil },
            set: { isRouteMapPresented = $0 }
        )
    }

    /// 未デコード Raw ログの件数と容量を表示します。
    private var rawDataCard: some View {
        MacOSConnectionSessionDetailStatusCard(
            titleKey: "history.training.raw.title",
            value: measurementFormatter.recordCountText(session.rawLogSummary.recordCount),
            caption: formatter.byteCountText(session.rawLogSummary.byteCount),
            systemImage: "cylinder.split.1x2.fill",
            color: DesignColorTokens.accentCyan
        )
    }

    /// 端末内ローカル Raw 保管状態を表示します。
    private var localStorageCard: some View {
        let badge = ConnectionHistoryRawStatusBadge(localState: session.rawLogSummary.localState)
        return MacOSConnectionSessionDetailStatusCard(
            titleKey: "history.detail.local_storage.title",
            value: formatter.storageBadgeTitle(badge),
            caption: formatter.byteCountText(session.rawLogSummary.byteCount),
            systemImage: badge.systemImage,
            color: badge.tone.designColor
        )
    }

    /// iCloud 保管および Mac 取込受領証の状態を表示します。
    private var cloudStorageCard: some View {
        let badge = ConnectionHistoryRawStatusBadge(cloudState: session.rawLogSummary.cloudState)
        return MacOSConnectionSessionDetailStatusCard(
            titleKey: "history.raw.storage.cloud",
            value: formatter.storageBadgeTitle(badge),
            caption: formatter.macImportStatusText(isImported: session.rawLogSummary.isDurablyImportedByMac),
            systemImage: badge.systemImage,
            color: badge.tone.designColor
        )
    }

    /// セッションの判定と観測された終了理由を表示します。
    private var dispositionCard: some View {
        let isCompleted = session.status == .completed
        return MacOSConnectionSessionDetailStatusCard(
            titleKey: "history.detail.disposition.title",
            value: formatter.dispositionText(session),
            caption: formatter.observedEndReasonText(session),
            systemImage: isCompleted ? "checkmark.shield.fill" : "shield.lefthalf.filled",
            color: isCompleted ? DesignColorTokens.connectedGreen : DesignColorTokens.warningPeakOrange
        )
    }

    /// 走行KPIセクションです。セッション一致かつ有効状態のみ表示し、未取得や失敗時は他カードを妨げず非表示にします。
    @ViewBuilder
    private var drivingKPISection: some View {
        if drivingKPIState.sessionID == session.id {
            drivingKPISectionContent(for: drivingKPIState.phase)
        }
    }

    /// 取得負荷と実測更新レートの振り返りセクションです。未計測時は非表示にします。
    @ViewBuilder
    private var acquisitionLoadSection: some View {
        if let presentation = ConnectionSessionDetailLoadPresentation.make(
            from: resolvedSessionForAcquisitionLoad,
            locale: locale
        ) {
            MacOSConnectionSessionDetailLoadCard(
                presentation: presentation,
                onReviewPIDSettings: openVehiclePIDSettings
            )
        }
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

    /// 走行KPIの読み込み段階に応じた表示中身を構築します。
    ///
    /// 責務: 集計済みKPIがあればグリッドを、ローカルRaw未保持時のみ1行注記を出し分け、それ以外は非表示にします。
    /// - Parameter phase: 対象セッションに一致する走行KPI表示段階。
    /// - Returns: 段階に応じた走行KPIビューまたは `EmptyView`。
    @ViewBuilder
    private func drivingKPISectionContent(for phase: ConnectionSessionDrivingKPIState.Phase) -> some View {
        switch phase {
        case .loaded(let kpi):
            let items = ConnectionSessionDrivingKPIItem.items(from: kpi, locale: locale)
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                    Text(LocalizedStringKey(ConnectionSessionDetailTextFormatter.drivingKPISectionTitleKey))
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    MacOSConnectionSessionDetailKPIGrid(items: items)
                }
            }
        case .unavailableLocalRaw:
            Text(verbatim: formatter.drivingKPIUnavailableNoteText())
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("macos-history-kpi-unavailable-note")
        case .idle, .waitingForAccount, .loading, .failed:
            EmptyView()
        }
    }

    /// M-8 に基づき、Raw復元や終了確定・KPI保存の変化で `.sessionShown` を再発火させるためのタスク識別子です。
    private var drivingKPITaskID: DrivingKPITaskID {
        DrivingKPITaskID(
            sessionID: session.id,
            localState: session.rawLogSummary.localState,
            isEnded: session.endedAt != nil,
            hasDrivingKPI: session.drivingKPI != nil
        )
    }

    /// M-6 に基づき、Raw復元（件数変化含む）や終了確定・負荷要約保存の変化で `.sessionShown` を再発火させるためのタスク識別子です。
    private var acquisitionLoadTaskID: AcquisitionLoadTaskID {
        AcquisitionLoadTaskID(
            sessionID: session.id,
            localState: session.rawLogSummary.localState,
            recordCount: session.rawLogSummary.recordCount,
            isEnded: session.endedAt != nil,
            hasLoadSummary: session.acquisitionLoadSummary != nil
        )
    }

    /// 解析の対象を選び、ローカルに Raw ログが残っていれば解析画面を開きます。
    ///
    /// 責務: 解析の選択を送出し、ローカルの Raw ログが除去済みでない時だけ解析画面への遷移状態を立てます。
    private func openAnalysis() {
        sendAnalysis(.sessionSelected(session))
        if session.rawLogSummary.localState != .removed {
            isAnalysisPresented = true
        }
    }
}

/// 走行KPIの `.task(id:)` 再評価トリガーを構成する同値比較用キーです。
private struct DrivingKPITaskID: Equatable {
    /// 表示対象のセッションIDです。
    let sessionID: ConnectionSessionID
    /// 端末内のRawログ保持状態です（iCloud復元後の再トリガー検知用）。
    let localState: ConnectionSessionLocalRawState
    /// セッションが終了確定済みかどうかです。
    let isEnded: Bool
    /// セッションに走行KPIが保存済みかどうかです。
    let hasDrivingKPI: Bool
}

/// 取得負荷要約の `.task(id:)` 再評価トリガーを構成する同値比較用キーです。
private struct AcquisitionLoadTaskID: Equatable {
    /// 表示対象のセッションIDです。
    let sessionID: ConnectionSessionID
    /// 端末内のRawログ保持状態です（iCloud復元後の再トリガー検知用）。
    let localState: ConnectionSessionLocalRawState
    /// 端末内Rawログのレコード件数です（`.removed` から `.available` への復元境界検知用）。
    let recordCount: Int64
    /// セッションが終了確定済みかどうかです。
    let isEnded: Bool
    /// セッションに取得負荷要約が保存済みかどうかです。
    let hasLoadSummary: Bool
}
#endif
