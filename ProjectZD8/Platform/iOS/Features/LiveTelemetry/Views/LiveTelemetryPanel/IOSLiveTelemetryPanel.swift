#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOS ホームへ差し込むリアルタイム表示パネルです。状態バナー、再試行、主要 KPI、車種専用値、テレメトリ詳細一覧を並べます。
struct IOSLiveTelemetryPanel: View {
    /// Application が公開する PID 読取状態です。
    let state: LiveTelemetryState
    /// 未校正（`.experimental`）PID を表示に含めるかどうかです。
    let showsExperimentalPIDs: Bool
    /// PID 読取操作の通知先です。
    let send: (LiveTelemetryAction) -> Void
    /// 説明シートへ表示する現在の PID です。
    @State private var helpSample: OBDPIDSample?
    /// 故障コード（DTC）診断シートを表示しているかどうかです。
    @State private var isShowingDTCSheet = false

    /// リアルタイム表示パネルを生成します。
    ///
    /// 責務: 状態・実験 PID 表示設定・操作送信クロージャを保持します。
    /// - Parameters:
    ///   - state: Application が公開する PID 読取状態。
    ///   - showsExperimentalPIDs: `.experimental` サンプルを表示に含めるかどうか（既定は `false`）。
    ///   - send: PID 読取操作の通知先。
    init(
        state: LiveTelemetryState,
        showsExperimentalPIDs: Bool = false,
        send: @escaping (LiveTelemetryAction) -> Void
    ) {
        self.state = state
        self.showsExperimentalPIDs = showsExperimentalPIDs
        self.send = send
    }

    /// 表示する内容がある時だけパネルを描画します。
    ///
    /// 責務: 共通の表示内容に従って部品を配置し、説明シートと再試行操作を接続します。
    var body: some View {
        let content = LiveTelemetryPanelContent(
            state: state,
            showsExperimentalPIDs: showsExperimentalPIDs
        )
        if !content.isEmpty {
            VStack(alignment: .leading, spacing: IOSLiveTelemetryPanelMetrics.sectionSpacing) {
                if let banner = content.banner {
                    IOSLiveTelemetryPanelStatusBanner(banner: banner)
                }
                if content.showsRetry {
                    retryButton
                }
                if content.showsDTCButton {
                    dtcScanButton
                }
                if content.showsSamples {
                    sampleSections(content)
                }
            }
            .sheet(item: $helpSample) { sample in
                IOSLiveTelemetryPanelHelpSheet(content: LiveTelemetryPIDHelpContent(sample: sample)) {
                    helpSample = nil
                }
            }
            .sheet(isPresented: $isShowingDTCSheet) {
                IOSDiagnosticTroubleCodeSheetView(
                    scanState: state.dtcScan,
                    onRescan: { send(.diagnosticTroubleCodesScanRequested) },
                    onCancelScan: { send(.diagnosticTroubleCodesScanCancelled) },
                    onClose: { isShowingDTCSheet = false }
                )
                .onDisappear {
                    send(.diagnosticTroubleCodesSheetDismissed)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("ios-live-telemetry")
        }
    }

    /// 失敗後の再取得操作です。
    private var retryButton: some View {
        Button {
            send(.retryRequested)
        } label: {
            Label("telemetry.retry", systemImage: "arrow.clockwise")
                .font(DesignTypographyTokens.cardTitle)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .controlSize(.large)
        .accessibilityIdentifier("ios-live-telemetry-retry")
    }

    /// 故障コード（DTC）単発読取シートを開く操作ボタンです。
    private var dtcScanButton: some View {
        Button(action: openDiagnosticTroubleCodeSheet) {
            Label(
                LocalizedStringKey(DiagnosticTroubleCodePresentation.buttonTitleKey),
                systemImage: "stethoscope"
            )
            .font(DesignTypographyTokens.cardTitle)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(DesignColorTokens.accentCyan)
        .controlSize(.large)
        .accessibilityIdentifier("ios-live-telemetry-dtc-button")
    }

    /// 取得中の値を主要 KPI、車種専用値、テレメトリ詳細一覧の順に並べます。
    ///
    /// 責務: 1件の表示内容を、値の区画の部品へ振り分けます。
    /// - Parameter content: 現在のパネル表示内容。
    /// - Returns: 値の区画を縦に並べた表示。
    @ViewBuilder
    private func sampleSections(_ content: LiveTelemetryPanelContent) -> some View {
        IOSLiveTelemetryPanelPrimaryDashboard(
            samples: content.groups.primarySamples,
            respondingPIDCount: content.respondingPIDCount,
            emphasisForSample: content.emphasis(for:),
            onHelp: showHelp
        )
        if !content.groups.vehicleSpecificSamples.isEmpty {
            IOSLiveTelemetryPanelVehicleSpecificSection(
                samples: content.groups.vehicleSpecificSamples,
                modelCode: content.groups.vehicleSpecificModelCode,
                showsExperimentalPIDs: showsExperimentalPIDs,
                emphasisForSample: content.emphasis(for:),
                onHelp: showHelp
            )
        }
        IOSLiveTelemetryPanelCategoryList(
            groups: content.groups,
            showsExperimentalPIDs: showsExperimentalPIDs
        )
    }

    /// 指定した PID の説明シートを開きます。
    ///
    /// 責務: 部品から通知された1件の PID を説明シートの表示対象にします。
    /// - Parameter sample: 説明する PID サンプル。
    private func showHelp(_ sample: OBDPIDSample) {
        helpSample = sample
    }

    /// 故障コード（DTC）診断シートを開き、未取得かつ未実行であれば単発読取を開始します。
    ///
    /// 責務: 接続中の初回オープン時に即座に単発読取を開始し、再表示時は直前結果を保持したまま開きます。
    private func openDiagnosticTroubleCodeSheet() {
        if DiagnosticTroubleCodePresentation.shouldAutoStartScanOnOpen(state.dtcScan) {
            send(.diagnosticTroubleCodesScanRequested)
        }
        isShowingDTCSheet = true
    }
}
#endif
