import Foundation
import Observation

/// セッションRawログ解析の状態遷移を保持します。
@MainActor @Observable
final class SessionLogAnalysisModel {
    /// 画面へ公開する解析状態です。
    private(set) var state: SessionLogAnalysisState
    /// 保存済みログを時系列表示へ変換するユースケースです。
    private let decodeTimeline: DecodeSessionLogTimelineUseCase
    /// 解析前にRawログをオンデマンドで利用可能にするユースケースです。
    private let prepareRawLog: PrepareConnectionSessionRawLogUseCase?
    /// CloudKit から Raw ログを復元した直後に呼び出す通知クロージャです。
    @ObservationIgnored private let rawLogRestored: @MainActor () -> Void
    /// 現在実行中の逐次解析処理です。
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// ユーザー確認後にiCloudから取得するセッションです。
    @ObservationIgnored private var pendingDownloadSession: ConnectionSession?
    /// 再試行および読み込み対象として保持しているセッションです。
    @ObservationIgnored private var currentSession: ConnectionSession?
    /// 再試行時にCloudKitからのダウンロード進捗経路をやり直す必要があるかを示します。
    @ObservationIgnored private var needsDownloadOnRetry = false
    /// CloudKit 復元通知を発火済みのセッションIDです（同一セッションのデコード再試行での二重通知を防ぎます）。
    @ObservationIgnored private var notifiedRestoreSessionID: ConnectionSessionID?
    /// 現在の解析対象を所有するAppleアカウント識別子です。
    @ObservationIgnored private var accountIdentifier: String?
    /// アカウント切替ごとに更新し、古い世代の非同期結果を破棄するための世代番号です。
    @ObservationIgnored private var accountGeneration: UInt = 0
    /// 読込開始・中断ごとに更新し、同一アカウント内の古い非同期タスク結果を破棄するための世代番号です。
    @ObservationIgnored private var loadGeneration: UInt = 0

    /// 初期状態と時系列変換ユースケースを注入して生成します。
    ///
    /// 責務: セッション解析状態と読取専用変換ワークフローを固定します。
    /// - Parameters:
    ///   - state: 初期表示状態。
    ///   - decodeTimeline: 保存済みRawログを変換するユースケース。
    ///   - prepareRawLog: 必要時にCloudKitからRawログを復元するユースケース。
    ///   - rawLogRestored: CloudKit から Raw ログを復元した直後に呼ばれる通知クロージャ。
    init(
        state: SessionLogAnalysisState,
        decodeTimeline: DecodeSessionLogTimelineUseCase,
        prepareRawLog: PrepareConnectionSessionRawLogUseCase? = nil,
        rawLogRestored: @escaping @MainActor () -> Void = {}
    ) {
        self.state = state
        self.decodeTimeline = decodeTimeline
        self.prepareRawLog = prepareRawLog
        self.rawLogRestored = rawLogRestored
    }

    /// 実行中の解析処理を破棄します。
    deinit {
        loadTask?.cancel()
    }

    /// 画面操作を解析状態遷移へ適用します。
    ///
    /// 責務: 1件の解析操作を対応する読込・再試行・ID照合付き終了状態へ変換します。
    /// - Parameter action: 適用する型付き解析操作。
    func send(_ action: SessionLogAnalysisAction) {
        switch action {
        case let .accountIdentifierChanged(identifier): activateAccount(identifier)
        case let .sessionSelected(session): select(session: session)
        case .downloadConfirmed: confirmDownload()
        case .downloadCancelled: if state.phase == .awaitingDownloadConfirmation { dismiss() }
        case .retryRequested: retry()
        case let .sessionHidden(sessionID): if state.sessionID == sessionID { dismiss() }
        case .dismissed: dismiss()
        }
    }

    /// 実行中の読込処理（置き換わったものを含む）が終わるまで待機します。テスト用です。
    ///
    /// 責務: 実行中の `loadTask` の完了を順に待ち、同一タスクのまま変化がなければ待機を終えます。
    func waitUntilIdle() async {
        while let task = loadTask {
            await task.value
            if loadTask == task {
                return
            }
        }
    }

    /// 認証アカウント変更時に進行中の解析を中止して状態を初期化します。
    ///
    /// 責務: アカウント識別子の変化時のみタスク破棄・世代更新・全解析状態の初期化を行います。
    /// - Parameter identifier: 新しいAppleアカウント識別子（空文字はサインアウト相当として扱います）。
    private func activateAccount(_ identifier: String?) {
        let normalized = identifier?.isEmpty == true ? nil : identifier
        guard normalized != accountIdentifier else { return }
        accountIdentifier = normalized
        loadTask?.cancel()
        loadTask = nil
        pendingDownloadSession = nil
        currentSession = nil
        needsDownloadOnRetry = false
        notifiedRestoreSessionID = nil
        loadGeneration &+= 1
        accountGeneration &+= 1
        state = SessionLogAnalysisState()
    }

    /// 指定セッションを直接解析またはiCloud取得確認へ振り分けます。
    ///
    /// 責務: 1件の解析対象をローカル読込またはRaw取得確認状態へ変換します。
    /// - Parameter session: 解析する保存済みセッション概要。
    private func select(session: ConnectionSession) {
        guard accountIdentifier != nil else { return }
        guard state.sessionID != session.id || state.phase == .failed else { return }
        notifiedRestoreSessionID = nil
        if session.rawLogSummary.localState == .removed {
            loadTask?.cancel()
            loadTask = nil
            loadGeneration &+= 1
            currentSession = nil
            needsDownloadOnRetry = false
            pendingDownloadSession = session
            state = SessionLogAnalysisState.awaitingDownloadConfirmation(for: session)
        } else {
            pendingDownloadSession = nil
            beginLoading(session: session, downloadsRaw: false)
        }
    }

    /// ユーザーが確認したセッションのiCloud取得と解析を開始します。
    ///
    /// 責務: 保留中のRaw取得確認を進捗付き解析処理へ変換します。
    private func confirmDownload() {
        guard accountIdentifier != nil else { return }
        guard let session = pendingDownloadSession,
              state.downloadPrompt?.sessionID == session.id else { return }
        pendingDownloadSession = nil
        beginLoading(session: session, downloadsRaw: true)
    }

    /// 失敗中の現在セッションを前回の取得要否に応じて再読込します。
    ///
    /// 責務: 失敗状態かつ保持セッションが存在する場合のみ読込を最初からやり直します。
    private func retry() {
        guard accountIdentifier != nil,
              state.phase == .failed,
              let session = currentSession else { return }
        beginLoading(session: session, downloadsRaw: needsDownloadOnRetry)
    }

    /// 指定セッションの逐次解析を開始します。
    ///
    /// 責務: 1件のセッションIDを二重世代管理付きのキャンセル可能な解析処理へ変換します。
    /// - Parameters:
    ///   - session: 解析する保存済みセッション概要。
    ///   - downloadsRaw: 解析前にiCloud取得進捗を表示する場合は `true`。
    private func beginLoading(session: ConnectionSession, downloadsRaw: Bool) {
        guard accountIdentifier != nil else { return }
        let sessionID = session.id
        currentSession = session
        needsDownloadOnRetry = downloadsRaw
        loadTask?.cancel()
        loadGeneration &+= 1
        let expectedAccountGeneration = accountGeneration
        let expectedLoadGeneration = loadGeneration
        state.resetForLoading(sessionID: sessionID, downloadsRaw: downloadsRaw)
        loadTask = Task { [weak self] in
            await self?.runLoading(
                session: session,
                downloadsRaw: downloadsRaw,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedLoadGeneration: expectedLoadGeneration
            )
        }
    }

    /// Raw取得・時系列デコード・可視化生成を世代検証付きで順次実行します。
    ///
    /// 責務: 単一セッションの読込パイプラインを実行し、終了時のタスク解放と途中失敗の明示を行います。
    /// - Parameters:
    ///   - session: 解析する保存済みセッション概要。
    ///   - downloadsRaw: 開始時にiCloud取得を伴う場合 `true`。
    ///   - expectedAccountGeneration: 開始時点のアカウント世代番号。
    ///   - expectedLoadGeneration: 開始時点の読込世代番号。
    private func runLoading(
        session: ConnectionSession,
        downloadsRaw: Bool,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async {
        defer {
            if loadGeneration == expectedLoadGeneration {
                loadTask = nil
            }
        }
        let sessionID = session.id
        await Task.yield()
        guard isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else { return }
        do {
            try await prepareRawLogIfNeeded(
                session: session,
                downloadsRaw: downloadsRaw,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedLoadGeneration: expectedLoadGeneration
            )
            guard isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else { return }
            try await decodeSessionTimeline(
                sessionID: sessionID,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedLoadGeneration: expectedLoadGeneration
            )
            guard isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else { return }
            await applyVisualization(
                sessionID: sessionID,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedLoadGeneration: expectedLoadGeneration
            )
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else { return }
            state.markFailed(
                emptyKey: "analysis.timeline.error.storage",
                partialKey: "analysis.timeline.error.partial"
            )
        }
    }

    /// 必要時にCloudKitからRawログを復元し、読込段階へ移行します。
    ///
    /// 責務: Raw取得進捗を反映し、復元完了時に再試行要否を解除して履歴側へ復元通知を発火します。
    /// - Parameters:
    ///   - session: 復元対象のセッション概要。
    ///   - downloadsRaw: 開始時にiCloud取得を伴う場合 `true`。
    ///   - expectedAccountGeneration: 開始時点のアカウント世代番号。
    ///   - expectedLoadGeneration: 開始時点の読込世代番号。
    private func prepareRawLogIfNeeded(
        session: ConnectionSession,
        downloadsRaw: Bool,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async throws {
        let sessionID = session.id
        try await prepareRawLog?.execute(
            session: session,
            downloadProgress: { [weak self] progress in
                self?.updateDownloadProgress(
                    progress,
                    sessionID: sessionID,
                    accountGeneration: expectedAccountGeneration,
                    loadGeneration: expectedLoadGeneration
                )
            }
        )
        guard isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else { return }
        needsDownloadOnRetry = false
        if (downloadsRaw || session.rawLogSummary.localState == .removed),
           notifiedRestoreSessionID != sessionID {
            notifiedRestoreSessionID = sessionID
            rawLogRestored()
        }
        state.markReadyForDecoding()
    }

    /// 保存済みRawログを時系列サンプルへ逐次変換します。
    ///
    /// 責務: 件数通知とバッチ結果の反映に現在セッション・二重世代検証を付与してデコードを実行します。
    /// - Parameters:
    ///   - sessionID: デコード対象のセッションID。
    ///   - expectedAccountGeneration: 開始時点のアカウント世代番号。
    ///   - expectedLoadGeneration: 開始時点の読込世代番号。
    private func decodeSessionTimeline(
        sessionID: ConnectionSessionID,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async throws {
        try await decodeTimeline.execute(
            sessionID: sessionID,
            prepared: { [weak self] count in
                self?.applyPreparedSampleCount(
                    count,
                    sessionID: sessionID,
                    accountGeneration: expectedAccountGeneration,
                    loadGeneration: expectedLoadGeneration
                )
            },
            batchDecoded: { [weak self] batch in
                self?.appendDecodedBatch(
                    batch,
                    sessionID: sessionID,
                    accountGeneration: expectedAccountGeneration,
                    loadGeneration: expectedLoadGeneration
                )
            }
        )
    }

    /// デコード済み時系列から可視化スナップショットを生成して状態へ反映します。
    ///
    /// 責務: バックグラウンドでの集計完了後、世代とセッションIDが一致する場合のみ表示結果を確定します。
    /// - Parameters:
    ///   - sessionID: 反映対象のセッションID。
    ///   - expectedAccountGeneration: 開始時点のアカウント世代番号。
    ///   - expectedLoadGeneration: 開始時点の読込世代番号。
    private func applyVisualization(
        sessionID: ConnectionSessionID,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async {
        let timeline = state.timeline
        let visualization = await buildVisualization(from: timeline)
        guard let visualization,
              isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else { return }
        state.apply(visualization: visualization)
    }

    /// 時系列データから可視化スナップショットをメインスレッド外で構築します。
    ///
    /// 責務: キャンセル伝播付きでバックグラウンド集計を実行します。
    /// - Parameter timeline: 集計元の時系列サンプル一覧。
    /// - Returns: 生成された可視化スナップショット。キャンセル時は `nil`。
    private func buildVisualization(
        from timeline: [SessionLogAnalysisState.TimelineSample]
    ) async -> SessionLogVisualizationSnapshot? {
        let visualizationTask = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return Optional<SessionLogVisualizationSnapshot>.none }
            let snapshot = SessionLogVisualizationBuilder.build(from: timeline)
            return Task.isCancelled ? nil : snapshot
        }
        return await withTaskCancellationHandler {
            await visualizationTask.value
        } onCancel: {
            visualizationTask.cancel()
        }
    }

    /// ダウンロード進捗率を現在セッション・世代が一致する場合のみ更新します。
    ///
    /// 責務: 古いセッションや古い読込タスクからの進捗コールバックを破棄します。
    private func updateDownloadProgress(
        _ progress: Double,
        sessionID: ConnectionSessionID,
        accountGeneration: UInt,
        loadGeneration: UInt
    ) {
        guard isCurrentSession(sessionID, accountGeneration: accountGeneration, loadGeneration: loadGeneration),
              state.phase == .downloading else { return }
        state.downloadProgress = min(max(progress, 0), 1)
    }

    /// デコード対象の総サンプル件数を現在セッション・世代が一致する場合のみ更新します。
    ///
    /// 責務: 古いセッションや古い読込タスクからの件数通知を破棄します。
    private func applyPreparedSampleCount(
        _ count: Int,
        sessionID: ConnectionSessionID,
        accountGeneration: UInt,
        loadGeneration: UInt
    ) {
        guard isCurrentSession(sessionID, accountGeneration: accountGeneration, loadGeneration: loadGeneration) else { return }
        state.totalSampleCount = count
    }

    /// デコード済みサンプルのバッチを現在セッション・世代が一致する場合のみ追記します。
    ///
    /// 責務: 古いセッションや古い読込タスクからのバッチ結果を破棄します。
    private func appendDecodedBatch(
        _ batch: [SessionLogAnalysisState.TimelineSample],
        sessionID: ConnectionSessionID,
        accountGeneration: UInt,
        loadGeneration: UInt
    ) {
        guard isCurrentSession(sessionID, accountGeneration: accountGeneration, loadGeneration: loadGeneration) else { return }
        state.timeline.append(contentsOf: batch)
        state.decodedSampleCount += batch.lazy.filter { $0.value != nil }.count
    }

    /// 現在の両世代番号と表示セッションIDが処理開始時と一致し、未キャンセルであるかを返します。
    ///
    /// 責務: 非同期結果の採用可否を判定します。
    private func isCurrentSession(
        _ sessionID: ConnectionSessionID,
        accountGeneration expectedAccountGeneration: UInt,
        loadGeneration expectedLoadGeneration: UInt
    ) -> Bool {
        !Task.isCancelled
            && accountGeneration == expectedAccountGeneration
            && loadGeneration == expectedLoadGeneration
            && state.sessionID == sessionID
    }

    /// 現在の解析を中止して表示状態を初期化します。
    ///
    /// 責務: 表示終了操作を解析キャンセルと空の解析状態へ変換します。
    private func dismiss() {
        loadTask?.cancel()
        loadTask = nil
        loadGeneration &+= 1
        pendingDownloadSession = nil
        currentSession = nil
        needsDownloadOnRetry = false
        notifiedRestoreSessionID = nil
        state = .init()
    }
}
