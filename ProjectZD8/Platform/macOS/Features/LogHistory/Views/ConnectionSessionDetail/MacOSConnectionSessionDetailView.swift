#if os(macOS)
import SwiftUI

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
    /// 戻るボタンを表示するかを示します（2 ペイン埋め込み時は `false`、ドリルダウン時は `true`）。
    var showsBackButton = false
    /// 車両セッション一覧へ戻る一時的な画面遷移操作です。
    let back: () -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// PID 時系列解析画面を表示しているかを示す一時的なナビゲーション状態です。
    @State private var isAnalysisPresented = false
    /// 走行ルートの地図を大きく表示しているかを示す一時的な表示状態です。
    @State private var isRouteMapPresented = false
    /// 詳細画面の判定・整形・文言キーの選択です。
    private let formatter = ConnectionSessionDetailTextFormatter()
    /// 車両名整形です。
    private let textFormatter = ConnectionHistorySessionTextFormatter()

    /// 車両別学習データの来歴・保管状態・走行ルート・解析導線を提供します。
    ///
    /// 責務: 1 件の接続セッションを固定上部バーとスクロール可能な実在指標カード群で描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MacOSConnectionSessionDetailActions(
                showsBackButton: showsBackButton,
                vehicleTitle: textFormatter.vehicleName(session),
                startedAt: session.startedAt,
                canDelete: session.endedAt != nil,
                isDeleting: isDeleting,
                onBack: back,
                onOpenAnalysis: openAnalysis,
                onDelete: { send(.sessionDeletionRequested(session.id)) }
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
        .navigationTitle("history.detail.title")
        .navigationBarBackButtonHidden(showsBackButton)
        .navigationDestination(isPresented: $isAnalysisPresented) { analysisDestination }
        .onChange(of: isAnalysisPresented) { wasPresented, isPresented in
            guard wasPresented, !isPresented else { return }
            send(.localDataChanged)
        }
        .sheet(isPresented: routeMapSheetBinding) { routeMapSheet }
        .task(id: session.id) { sendDrivingRoute(.sessionShown(session)) }
        .onDisappear { sendDrivingRoute(.sessionHidden(session.id)) }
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
            Text(downloadConfirmationMessage(prompt))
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
            storageMetricsGrid
            MacOSConnectionSessionDetailTrainingCard(
                isTrainingReady: formatter.isTrainingReady(session),
                hasVehicle: session.vehicle != nil
            )
            MacOSConnectionSessionDetailLineageCard()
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
            metrics: metrics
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
            get: { analysisState.downloadPrompt?.sessionID == session.id },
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
            value: session.rawLogSummary.recordCount.formatted(),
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
            value: String(localized: String.LocalizationValue(badge.titleKey), locale: locale),
            caption: formatter.byteCountText(session.rawLogSummary.byteCount),
            systemImage: badge.systemImage,
            color: badge.tone.designColor
        )
    }

    /// iCloud 保管および Mac 取込受領証の状態を表示します。
    private var cloudStorageCard: some View {
        let badge = ConnectionHistoryRawStatusBadge(cloudState: session.rawLogSummary.cloudState)
        let macStatusKey = session.rawLogSummary.isDurablyImportedByMac
            ? "history.raw.mac.verified"
            : "history.raw.mac.pending"
        return MacOSConnectionSessionDetailStatusCard(
            titleKey: "history.raw.storage.cloud",
            value: String(localized: String.LocalizationValue(badge.titleKey), locale: locale),
            caption: String(localized: String.LocalizationValue(macStatusKey), locale: locale),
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

    /// 解析の対象を選び、ローカルに Raw ログが残っていれば解析画面を開きます。
    ///
    /// 責務: 解析の選択を送出し、ローカルの Raw ログが除去済みでない時だけ解析画面への遷移状態を立てます。
    private func openAnalysis() {
        sendAnalysis(.sessionSelected(session))
        if session.rawLogSummary.localState != .removed {
            isAnalysisPresented = true
        }
    }

    /// iCloud 取得確認用に予定容量を含む本文を返します。
    ///
    /// 責務: 1 件の Raw 取得確認情報をローカライズ済み容量付き本文へ変換します。
    /// - Parameter prompt: 取得対象 ID と予定バイト数を保持する確認情報。
    /// - Returns: 現在 Locale 向けの容量を含む確認本文。
    private func downloadConfirmationMessage(_ prompt: SessionLogAnalysisState.DownloadPrompt) -> String {
        String(
            format: String(localized: "analysis.download.confirm.message", locale: locale),
            locale: locale,
            formatter.byteCountText(prompt.byteCount)
        )
    }
}
#endif
