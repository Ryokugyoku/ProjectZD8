#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS ホームへ差し込むリアルタイム表示パネルです。状態バナー、再試行、主要値、車種専用値、詳細モニタの順に並べます。
struct MacOSLiveTelemetryPanel: View {
    /// Application が公開する PID 読取状態です。
    let state: LiveTelemetryState
    /// 未校正（`.experimental`）PID を表示に含めるかどうかです。
    let showsExperimentalPIDs: Bool
    /// PID 読取操作の通知先です。
    let send: (LiveTelemetryAction) -> Void
    /// 分類一覧で選択している分類です。表示時に表示できる分類へ補正します。
    @State private var selectedCategory: OBDPIDCategory = .engine
    /// PID 説明のポップオーバーを表示している PID です。
    @State private var helpSampleID: OBDPIDSample.ID?
    /// 故障コード（DTC）診断シートを表示しているかどうかです。
    @State private var isDiagnosticSheetPresented = false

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
    /// 責務: 共通の表示内容に従って部品を配置し、分類の選択、PID 説明、再試行・DTC 診断操作を接続します。
    var body: some View {
        let content = LiveTelemetryPanelContent(
            state: state,
            showsExperimentalPIDs: showsExperimentalPIDs
        )
        Group {
            if !content.isEmpty {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xl) {
                    if let banner = content.banner {
                        MacOSLiveTelemetryPanelStatusBanner(banner: banner)
                    }
                    if content.showsRetry || content.showsDTCButton {
                        actionBar(content)
                    }
                    if content.showsSamples {
                        sampleSections(content)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("macos-live-telemetry")
            }
        }
        .sheet(isPresented: $isDiagnosticSheetPresented, onDismiss: handleDiagnosticSheetDismissed) {
            MacOSDiagnosticTroubleCodeSheetView(scanState: state.dtcScan, send: send)
        }
    }

    /// 再試行および故障コード読取の操作ボタンを横並びに配置します。
    ///
    /// 責務: 表示可能な状態に応じて再試行ボタンと DTC 読取ボタンを並置します。
    private func actionBar(_ content: LiveTelemetryPanelContent) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            if content.showsRetry {
                retryButton
            }
            if content.showsDTCButton {
                diagnosticTroubleCodeButton
            }
        }
    }

    /// 失敗後の再取得操作です。
    private var retryButton: some View {
        Button {
            send(.retryRequested)
        } label: {
            Label("telemetry.retry", systemImage: "arrow.clockwise")
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .controlSize(.large)
        .accessibilityIdentifier("macos-live-telemetry-retry")
    }

    /// 故障コード（Service 03 / 07 / 0A）診断シートを開くボタンです。
    private var diagnosticTroubleCodeButton: some View {
        Button {
            openDiagnosticSheet()
        } label: {
            Label(
                LocalizedStringKey(DiagnosticTroubleCodePresentation.buttonTitleKey),
                systemImage: "stethoscope"
            )
        }
        .buttonStyle(.bordered)
        .tint(DesignColorTokens.accentCyan)
        .controlSize(.large)
        .accessibilityIdentifier("macos-live-telemetry-dtc-button")
    }

    /// 診断シートを開き、未取得かつ未実行の場合は初回読取を自動開始します。
    ///
    /// 責務: 接続中の初回オープン時に即座に単発読取を開始し、再表示時は直前結果を保持したまま開きます。
    private func openDiagnosticSheet() {
        if DiagnosticTroubleCodePresentation.shouldAutoStartScanOnOpen(state.dtcScan) {
            send(.diagnosticTroubleCodesScanRequested)
        }
        isDiagnosticSheetPresented = true
    }

    /// 診断シートが閉じられた際に実行中の読取を安全に中断します。
    ///
    /// 責務: シート閉鎖アクションを送出してバックグラウンドの単発読取タスクをキャンセルします。
    private func handleDiagnosticSheetDismissed() {
        send(.diagnosticTroubleCodesSheetDismissed)
    }

    /// 取得中の値を主要値、車種専用値、詳細 PID モニターの順に並べます。
    ///
    /// 責務: 1件の表示内容を、値の区画の部品へ振り分けます。
    /// - Parameter content: 現在のパネル表示内容。
    /// - Returns: 値の区画を縦に並べた表示。
    @ViewBuilder
    private func sampleSections(_ content: LiveTelemetryPanelContent) -> some View {
        MacOSLiveTelemetryPanelPrimaryDashboard(
            samples: content.groups.primarySamples,
            respondingPIDCount: content.respondingPIDCount,
            helpSampleID: helpSampleID,
            onHelpRequested: showHelp,
            onHelpDismissed: dismissHelp
        )
        if !content.groups.vehicleSpecificSamples.isEmpty {
            MacOSLiveTelemetryPanelVehicleSpecificSection(
                samples: content.groups.vehicleSpecificSamples,
                modelCode: content.groups.vehicleSpecificModelCode,
                showsExperimentalPIDs: showsExperimentalPIDs,
                helpSampleID: helpSampleID,
                onHelpRequested: showHelp,
                onHelpDismissed: dismissHelp
            )
        }
        MacOSLiveTelemetryPanelCategoryWorkspace(
            groups: content.groups,
            selectedCategory: content.groups.resolvedCategory(selectedCategory),
            showsExperimentalPIDs: showsExperimentalPIDs,
            helpSampleID: helpSampleID,
            onSelectCategory: { selectedCategory = $0 },
            onHelpRequested: showHelp,
            onHelpDismissed: dismissHelp
        )
    }

    /// 指定した PID の説明ポップオーバーを開きます。
    ///
    /// 責務: 部品から通知された 1 件の PID を説明の表示対象にします。
    /// - Parameter sample: 説明する PID サンプル。
    private func showHelp(_ sample: OBDPIDSample) {
        helpSampleID = sample.id
    }

    /// 閉じたポップオーバーの PID が表示対象のままなら、表示対象を解除します。
    ///
    /// 責務: 別の PID の説明へ切り替えた直後に古いポップオーバーの閉鎖通知で新しい表示を消さないよう、対象を照合して解除します。
    /// - Parameter sample: ポップオーバーを閉じた PID サンプル。
    private func dismissHelp(_ sample: OBDPIDSample) {
        guard helpSampleID == sample.id else { return }
        helpSampleID = nil
    }
}
#endif
