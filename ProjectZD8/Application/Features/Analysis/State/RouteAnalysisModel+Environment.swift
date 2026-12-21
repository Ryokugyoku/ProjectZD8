import Foundation
import ZD8Domain

/// 走行環境データの読み込み状態と世代を保持する内部ランタイム状態です。
nonisolated struct RouteAnalysisEnvironmentRuntime: Sendable {
    /// 取得済みの結果です（読込前・リセット直後は `nil`）。
    var result: SessionEnvironmentWeatherResult?
    /// 実行中の環境読込または手動取得タスクです。
    var task: Task<Void, Never>?
    /// 古い非同期結果を破棄するための世代番号です。
    var generation = 0
    /// 手動取得（`fetchAndSaveIfMissing`）が実行中かどうかです。
    var isFetching = false

    /// 実行中タスクを取り消して状態を初期化します。
    ///
    /// 責務: 進行中タスクをキャンセルし、世代番号を進めて過去の取得結果を破棄します。
    mutating func reset() {
        task?.cancel()
        task = nil
        generation += 1
        result = nil
        isFetching = false
    }
}

/// `RouteAnalysisModel` における走行環境データの閲覧読込・再試行・OBD 外気温合成を担当します。
extension RouteAnalysisModel {
    /// 現在表示中セッションに対応する OBD 時系列サンプルを返します。
    var currentSessionSamples: [SessionLogAnalysisState.TimelineSample]? {
        guard let session, receivedTimeline?.sessionID == session.id else { return nil }
        return receivedTimeline?.samples
    }

    /// 進行中の環境データ読み込みタスクを取り消します。
    ///
    /// 責務: `deinit` や破棄時に残存タスクを安全に停止します。
    func cancelEnvironmentWork() {
        environmentRuntime.task?.cancel()
    }

    /// 環境データ読み込み状態と結果をリセットします。
    ///
    /// 責務: セッション切替・アカウント変更・終了時に実行中タスクを停止して世代を更新します。
    func resetEnvironmentWork() {
        environmentRuntime.reset()
    }

    /// 閲覧時専用の環境データ読み込みを開始します（WeatherKit 通信なし）。
    ///
    /// 責務: 環境ポートが注入されアカウントとセッションが揃っている場合に保存済みデータのみを読み込みます。
    func beginEnvironmentLoad() {
        guard environmentPort != nil, let session, let accountIdentifier else {
            return
        }
        environmentRuntime.task?.cancel()
        environmentRuntime.generation += 1
        environmentRuntime.isFetching = false
        let generation = environmentRuntime.generation
        applyEnvironmentSummary(RouteAnalysisEnvironmentSummary.loading(obdSamples: currentSessionSamples))
        environmentRuntime.task = Task { [weak self] in
            await self?.performEnvironmentLoad(sessionID: session.id, accountIdentifier: accountIdentifier, generation: generation)
        }
    }

    /// 手動再取得リクエストに応じて未取得時のみ環境データを 1 回取得します。
    ///
    /// 責務: 既に `.available` の場合や二重実行中は通信せず、軌跡ロード中なら完了を待ってから取得を試みます。
    func retryEnvironment() {
        guard environmentPort != nil, let session, let accountIdentifier else {
            return
        }
        if case .available = environmentRuntime.result {
            return
        }
        guard !environmentRuntime.isFetching else {
            return
        }
        environmentRuntime.task?.cancel()
        environmentRuntime.generation += 1
        environmentRuntime.isFetching = true
        let generation = environmentRuntime.generation
        let pendingLoadTask = loadTask
        applyEnvironmentSummary(RouteAnalysisEnvironmentSummary.loading(obdSamples: currentSessionSamples))
        environmentRuntime.task = Task { [weak self] in
            await self?.performEnvironmentFetch(
                sessionID: session.id,
                accountIdentifier: accountIdentifier,
                generation: generation,
                pendingLoadTask: pendingLoadTask
            )
        }
    }

    /// 現在保持中の環境結果と OBD 時系列サンプルからサマリーを再計算して反映します。
    ///
    /// 責務: 時系列の到着前後を問わず OBD-II 外気温（0x46）を最新化して状態へ反映します。
    func refreshEnvironmentSummary() {
        guard environmentPort != nil, session != nil, accountIdentifier != nil else {
            return
        }
        if let result = environmentRuntime.result {
            applyEnvironmentSummary(RouteAnalysisEnvironmentSummary.build(result: result, obdSamples: currentSessionSamples))
        } else if environmentRuntime.task != nil {
            applyEnvironmentSummary(RouteAnalysisEnvironmentSummary.loading(obdSamples: currentSessionSamples))
        }
    }

    /// 保存済み環境データの読み込みを実行し、世代一致時のみ結果を反映します。
    ///
    /// 責務: `environmentPort.loadSaved` を呼び出し、キャンセルおよび古い世代の結果を破棄します。
    /// - Parameters:
    ///   - sessionID: 対象セッション ID。
    ///   - accountIdentifier: 対象アカウント識別子。
    ///   - generation: この読み込みの世代番号。
    private func performEnvironmentLoad(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        generation: Int
    ) async {
        defer {
            if environmentRuntime.generation == generation {
                environmentRuntime.task = nil
            }
        }
        guard let environmentPort else { return }
        let result = await environmentPort.loadSaved(sessionID: sessionID, accountIdentifier: accountIdentifier)
        guard !Task.isCancelled, environmentRuntime.generation == generation else {
            return
        }
        applyEnvironmentResult(result)
    }

    /// 手動取得を実行し、世代一致時のみ結果を反映します。
    ///
    /// 責務: ルート読み込み進行中であれば完了待機した上で `fetchAndSaveIfMissing` を 1 回呼び出します。
    /// - Parameters:
    ///   - sessionID: 対象セッション ID。
    ///   - accountIdentifier: 対象アカウント識別子。
    ///   - generation: この取得の世代番号。
    ///   - pendingLoadTask: 進行中であれば先に完了を待つルート読込タスク。
    private func performEnvironmentFetch(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        generation: Int,
        pendingLoadTask: Task<Void, Never>?
    ) async {
        defer {
            if environmentRuntime.generation == generation {
                environmentRuntime.task = nil
                environmentRuntime.isFetching = false
            }
        }
        if let pendingLoadTask {
            await pendingLoadTask.value
        }
        guard !Task.isCancelled, environmentRuntime.generation == generation, let environmentPort else {
            return
        }
        let result = await environmentPort.fetchAndSaveIfMissing(sessionID: sessionID, accountIdentifier: accountIdentifier)
        guard !Task.isCancelled, environmentRuntime.generation == generation else {
            return
        }
        applyEnvironmentResult(result)
    }

    /// 確定した環境取得結果を保持し、サマリーおよび必要時の地図レイヤー再構築を発火します。
    ///
    /// 責務: 結果格納・サマリー更新・ルート読込済み時の地図再構築を原子的に繋ぎます。
    /// - Parameter result: 確定した取得結果。
    private func applyEnvironmentResult(_ result: SessionEnvironmentWeatherResult) {
        environmentRuntime.result = result
        refreshEnvironmentSummary()
        if loaded != nil {
            scheduleRebuild()
        }
    }
}
