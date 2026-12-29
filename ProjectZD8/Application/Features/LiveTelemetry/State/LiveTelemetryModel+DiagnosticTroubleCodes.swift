import Foundation
import ZD8Domain

/// `LiveTelemetryModel` の故障コード（DTC）単発読取・キャンセル・サインアウト消去制御を切り出します。
extension LiveTelemetryModel {
    /// 故障コード関連の型付き操作を処理します。
    ///
    /// 責務: 単発読取の開始要求・キャンセル・シート閉鎖時の中断要求を対応する処理へ振り分けます。
    /// - Parameter action: 通知された `LiveTelemetryAction`。
    func handleDiagnosticTroubleCodesAction(_ action: LiveTelemetryAction) {
        switch action {
        case .diagnosticTroubleCodesScanRequested:
            requestDiagnosticTroubleCodesScan()
        case .diagnosticTroubleCodesScanCancelled, .diagnosticTroubleCodesSheetDismissed:
            cancelDiagnosticTroubleCodesScan()
        default:
            break
        }
    }

    /// 新しい接続開始時に前回までの故障コード読取状態と進行中タスクを初期化します。
    ///
    /// 責務: 古い接続セッションの読取タスクを中断して世代を更新し、状態を `.idle` へ戻します。
    func resetDiagnosticTroubleCodesOnConnectionStart() {
        dtcScanTask?.cancel()
        dtcScanTask = nil
        dtcScanGeneration &+= 1
        state.dtcScan = .idle
    }

    /// 取得停止前に進行中の故障コード読取タスクを中断・切り離し、完了待機用ハンドルを返します。
    ///
    /// 責務: 停止・サインアウト時に旧タスクからの遅延状態反映を世代更新で遮断し、停止完了前の待機対象を返します。
    /// - Parameter reason: 停止の理由。
    /// - Returns: 中断した進行中読取タスク。実行中でなければ `nil`。
    func prepareDiagnosticScanStop(reason: ConnectionSessionEndReason) -> Task<Void, Never>? {
        let activeTask = dtcScanTask
        guard reason == .accountSignedOut || activeTask != nil else {
            return nil
        }
        activeTask?.cancel()
        dtcScanTask = nil
        dtcScanGeneration &+= 1
        if reason != .accountSignedOut, case let .scanning(previousSnapshot) = state.dtcScan {
            state.dtcScan = previousSnapshot.map { .loaded($0) } ?? .idle
        }
        return activeTask
    }

    /// 非アクティブ状態での停止時に、サインアウト向けの「停止→消去」順序で DTC 状態を後始末します。
    ///
    /// 責務: ライブ非稼働中に単発読取タスクだけが走っていた場合でも、タスク完了を待ってから `.idle` へ消去します。
    /// - Parameter isAccountSignOut: アカウントサインアウトによる停止かどうか。
    func handleInactiveStopDiagnosticCleanup(isAccountSignOut: Bool) {
        guard isAccountSignOut else { return }
        let activeTask = dtcScanTask
        activeTask?.cancel()
        dtcScanTask = nil
        dtcScanGeneration &+= 1
        guard let activeTask else {
            state.dtcScan = .idle
            return
        }
        let clearGeneration = dtcScanGeneration
        Task { [weak self] in
            _ = await activeTask.value
            guard let self, self.dtcScanGeneration == clearGeneration else { return }
            self.state.dtcScan = .idle
        }
    }

    /// 故障コード（Service 03 / 07 / 0A）とフリーズフレーム（Service 02）の単発読取を開始します。
    ///
    /// 責務: ユースケース・接続状態を確認したうえで前回スナップショットを保持しつつ `.scanning` へ遷移し、
    /// 先行タスクをキャンセルして最新世代の読取タスクを起動します。
    private func requestDiagnosticTroubleCodesScan() {
        let previousSnapshot = state.dtcScan.snapshot
        guard let useCase = readDiagnosticTroubleCodes,
              let endpoint = state.endpoint,
              state.isConnectionActive,
              !state.isDisconnecting else {
            state.dtcScan = .failed(
                failureKey: "telemetry.dtc.error.unavailable",
                previousSnapshot: previousSnapshot
            )
            return
        }
        dtcScanTask?.cancel()
        dtcScanGeneration &+= 1
        let targetGeneration = dtcScanGeneration
        state.dtcScan = .scanning(previousSnapshot: previousSnapshot)
        dtcScanTask = Task { [weak self] in
            await self?.executeDiagnosticTroubleCodesScan(
                useCase: useCase,
                using: endpoint,
                generation: targetGeneration,
                previousSnapshot: previousSnapshot
            )
        }
    }

    /// 実行中の故障コード読取タスクをキャンセルし、読取中だった場合は直前の状態へ戻します。
    ///
    /// 責務: シート閉鎖やキャンセル操作時に即時タスク中断と世代更新を行い、後着結果の上書きを防止します。
    private func cancelDiagnosticTroubleCodesScan() {
        let wasScanning = state.dtcScan.isScanning || dtcScanTask != nil
        let previousSnapshot = state.dtcScan.snapshot
        dtcScanTask?.cancel()
        dtcScanTask = nil
        dtcScanGeneration &+= 1
        if wasScanning {
            state.dtcScan = previousSnapshot.map { .loaded($0) } ?? .idle
        }
    }

    /// 単発読取ユースケースを実行し、世代一致時のみ結果を `state.dtcScan` へ反映します。
    ///
    /// 責務: 正常完了・キャンセル・エラー分類を `DiagnosticTroubleCodeScanState` へ安全に反映します。
    private func executeDiagnosticTroubleCodesScan(
        useCase: ReadDiagnosticTroubleCodesUseCase,
        using endpoint: OBDConnectionEndpoint,
        generation: UInt,
        previousSnapshot: DiagnosticTroubleCodeSnapshot?
    ) async {
        do {
            let snapshot = try await useCase.execute(using: endpoint)
            guard dtcScanGeneration == generation, !Task.isCancelled else { return }
            dtcScanTask = nil
            state.dtcScan = .loaded(snapshot)
        } catch is CancellationError {
            guard dtcScanGeneration == generation else { return }
            dtcScanTask = nil
            state.dtcScan = previousSnapshot.map { .loaded($0) } ?? .idle
        } catch DiagnosticTroubleCodeReadError.cancelled {
            guard dtcScanGeneration == generation else { return }
            dtcScanTask = nil
            state.dtcScan = previousSnapshot.map { .loaded($0) } ?? .idle
        } catch {
            guard dtcScanGeneration == generation, !Task.isCancelled else { return }
            dtcScanTask = nil
            state.dtcScan = .failed(
                failureKey: DiagnosticTroubleCodePresentation.failureKey(for: error),
                previousSnapshot: previousSnapshot
            )
        }
    }
}
