import Foundation
import ZD8Domain

/// `AnalysisWorkspaceModel` の一括ダウンロード確認アラート・実行・進捗・キャンセル制御を実装します。
extension AnalysisWorkspaceModel {
    /// 一括ダウンロード関連アクションを振り分けます。
    ///
    /// 責務: 見積り取得・確認アラート開閉・実行確定・中断・エラー消去を処理します。
    func handleBatchDownloadAction(_ action: AnalysisWorkspaceAction) {
        switch action {
        case .batchDownloadRequested:
            requestBatchDownloadConfirmation()
        case .batchDownloadConfirmationDismissed:
            state.batchDownloadConfirmation = nil
        case .batchDownloadConfirmed:
            startConfirmedBatchDownload()
        case .batchDownloadCancelled:
            cancelBatchDownload()
        case .batchDownloadErrorDismissed:
            state.batchDownloadFailureKey = nil
        default:
            break
        }
    }

    /// 確認アラート用に未ダウンロード対象件数・推定容量を見積もります。
    ///
    /// 責務: 対象が 1 件以上ある場合のみ確認アラート状態を設定し、0 件なら最新残見積りだけを更新します。
    private func requestBatchDownloadConfirmation() {
        guard let accountID = accountIdentifier,
              let vehicleID = state.selectedVehicleID,
              let batchDownload,
              !state.batchDownloadPhase.isRunning else {
            return
        }
        batchDownloadEstimateTask?.cancel()
        state.batchDownloadPhase = .estimating
        state.batchDownloadFailureKey = nil
        let expectedAccountGen = accountGeneration
        let taskID = UUID()
        let task = Task { [weak self] in
            defer { self?.activeTasks[taskID] = nil }
            await self?.runBatchEstimate(
                vehicleID: vehicleID,
                accountIdentifier: accountID,
                batchDownload: batchDownload,
                expectedAccountGen: expectedAccountGen
            )
        }
        activeTasks[taskID] = task
        batchDownloadEstimateTask = task
    }

    /// 見積りユースケースを実行し、確認アラート状態へ反映します。
    ///
    /// 責務: 見積り成功時は対象件数・容量をアラートへ格納し、失敗時はエラーキーを設定します。
    private func runBatchEstimate(
        vehicleID: VehicleID,
        accountIdentifier: String,
        batchDownload: BatchDownloadConnectionSessionRawLogsUseCase,
        expectedAccountGen: UInt
    ) async {
        defer {
            if accountGeneration == expectedAccountGen {
                batchDownloadEstimateTask = nil
                if case .estimating = state.batchDownloadPhase {
                    state.batchDownloadPhase = .idle
                }
            }
        }
        do {
            let estimate = try await batchDownload.estimatePendingDownloads(
                for: vehicleID,
                accountIdentifier: accountIdentifier
            )
            guard !Task.isCancelled, accountGeneration == expectedAccountGen else { return }
            state.pendingDownloadEstimate = estimate
            if !estimate.isEmpty {
                state.batchDownloadConfirmation = AnalysisBatchDownloadConfirmation(
                    vehicleID: vehicleID,
                    estimate: estimate
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard accountGeneration == expectedAccountGen else { return }
            state.batchDownloadFailureKey = "analysis.batch_download.error.estimate"
        }
    }

    /// 確認アラート承認後、1 セッション排他の一括ダウンロードを開始します。
    ///
    /// 責務: アラートを閉じて進捗監視付き一括ダウンロードタスクを起動します。
    private func startConfirmedBatchDownload() {
        guard let accountID = accountIdentifier,
              let batchDownload,
              !state.batchDownloadPhase.isRunning else {
            return
        }
        let targetVehicleID = state.batchDownloadConfirmation?.vehicleID ?? state.selectedVehicleID
        guard let targetVehicleID else { return }
        state.batchDownloadConfirmation = nil
        state.batchDownloadFailureKey = nil
        state.batchDownloadPhase = .downloading(
            BatchRawDownloadProgress(
                totalCount: max(1, state.pendingDownloadEstimate?.totalCount ?? 1),
                completedCount: 0,
                failedCount: 0,
                currentSessionID: nil,
                currentSessionFraction: 0,
                overallFraction: 0
            )
        )
        let expectedAccountGen = accountGeneration
        let taskID = UUID()
        let task = Task { [weak self] in
            defer { self?.activeTasks[taskID] = nil }
            await self?.runBatchDownload(
                vehicleID: targetVehicleID,
                accountIdentifier: accountID,
                batchDownload: batchDownload,
                expectedAccountGen: expectedAccountGen
            )
        }
        activeTasks[taskID] = task
        batchDownloadTask = task
    }

    /// 一括ダウンロードを実行し、進捗・残見積り・部分失敗・完了後再集計を反映します。
    ///
    /// 責務: `CancellationError` は失敗エラーにせず安全中断し、1 件以上復元時は解析結果を再集計します。
    private func runBatchDownload(
        vehicleID: VehicleID,
        accountIdentifier: String,
        batchDownload: BatchDownloadConnectionSessionRawLogsUseCase,
        expectedAccountGen: UInt
    ) async {
        defer {
            if accountGeneration == expectedAccountGen { batchDownloadTask = nil }
        }
        do {
            let result = try await batchDownload.execute(
                for: vehicleID,
                accountIdentifier: accountIdentifier,
                progress: { [weak self] in self?.applyBatchProgress($0, expectedAccountGen: expectedAccountGen) },
                remainingEstimateDidUpdate: { [weak self] in self?.applyRemainingEstimate($0, expectedAccountGen: expectedAccountGen) }
            )
            if Task.isCancelled {
                handleBatchDownloadCancellation(vehicleID: vehicleID, expectedAccountGen: expectedAccountGen)
                return
            }
            guard accountGeneration == expectedAccountGen else { return }
            applyBatchDownloadResult(result, vehicleID: vehicleID)
        } catch is CancellationError {
            handleBatchDownloadCancellation(vehicleID: vehicleID, expectedAccountGen: expectedAccountGen)
        } catch {
            handleBatchDownloadFailure(expectedAccountGen: expectedAccountGen)
        }
    }

    /// 進捗コールバックを現在世代の画面状態へ反映します。
    ///
    /// 責務: 古いアカウント世代からの進捗更新を破棄します。
    private func applyBatchProgress(_ progress: BatchRawDownloadProgress, expectedAccountGen: UInt) {
        guard accountGeneration == expectedAccountGen else { return }
        state.batchDownloadPhase = .downloading(progress)
    }

    /// 残見積り再集計コールバックを現在世代の画面状態へ反映します。
    ///
    /// 責務: 古いアカウント世代からの残件数更新を破棄します。
    private func applyRemainingEstimate(_ estimate: BatchRawDownloadEstimate, expectedAccountGen: UInt) {
        guard accountGeneration == expectedAccountGen else { return }
        state.pendingDownloadEstimate = estimate
    }

    /// キャンセル中断時の後処理を行い、必要なら解析を再集計します。
    ///
    /// 責務: `CancellationError` を失敗表示へ流さず待機状態へ戻します。
    private func handleBatchDownloadCancellation(vehicleID: VehicleID, expectedAccountGen: UInt) {
        guard accountGeneration == expectedAccountGen else { return }
        state.batchDownloadPhase = .idle
        clearCaches(for: vehicleID)
        if state.selectedVehicleID == vehicleID, state.phase != .idle {
            beginLoading(vehicleID: vehicleID, isRefresh: state.phase == .loaded)
        }
    }

    /// 一括ダウンロード致命的エラー時の画面状態を更新します。
    ///
    /// 責務: 現行世代でのみ失敗段階とローカルエラーバナーを設定します。
    private func handleBatchDownloadFailure(expectedAccountGen: UInt) {
        guard accountGeneration == expectedAccountGen else { return }
        state.batchDownloadPhase = .failed
        state.batchDownloadFailureKey = "analysis.batch_download.error.failed"
    }

    /// 一括ダウンロード完了結果を状態へ反映し、必要なら解析を再集計します。
    ///
    /// 責務: 部分失敗時の件数バナー表示と、復元成功分に対するキャッシュ無効化・再集計を行います。
    private func applyBatchDownloadResult(_ result: BatchRawDownloadResult, vehicleID: VehicleID) {
        state.pendingDownloadEstimate = result.remainingEstimate
        if result.failedCount > 0 {
            state.batchDownloadPhase = .completedWithPartialFailure(
                restoredCount: result.restoredCount,
                failedCount: result.failedCount
            )
            state.batchDownloadFailureKey = "analysis.batch_download.error.partial"
        } else {
            state.batchDownloadPhase = .completed(
                restoredCount: result.restoredCount,
                skippedCount: result.skippedCount
            )
        }
        clearCaches(for: vehicleID)
        if state.selectedVehicleID == vehicleID, state.phase != .idle {
            beginLoading(vehicleID: vehicleID, isRefresh: state.phase == .loaded)
        }
    }

    /// 実行中の一括ダウンロードまたは見積りを即時キャンセルします。
    ///
    /// 責務: ユーザーの中断要求を `batchDownloadTask` へ即座に伝播します。
    private func cancelBatchDownload() {
        batchDownloadEstimateTask?.cancel()
        batchDownloadTask?.cancel()
        state.batchDownloadConfirmation = nil
        if case .estimating = state.batchDownloadPhase {
            state.batchDownloadPhase = .idle
        }
    }
}
