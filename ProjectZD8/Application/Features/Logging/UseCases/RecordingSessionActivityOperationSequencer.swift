import Foundation

/// 常時表示の境界への操作を受け付けた順に1件ずつ実行し、記録セッションの世代で古い操作を捨てます。
///
/// - セッションごとに世代を進めます。開始・更新は受け付けた世代が実行時点でまだ続いている時だけ実行します
///   (終わったセッションの開始・更新が、次のセッションの表示を上書きしないため)。
/// - 終了は世代に関係なく、実行時点で表示が出ている時だけ実行します。開始の最中にセッションが終わっても、
///   終了は開始の完了後に実行されるため、表示は直ちに閉じられます。
/// - 開始・更新には、受け付けた時刻から `RecordingSessionActivityStalePolicy` で求めた有効期限を付けます。
/// - 前回のプロセスが残した表示の片付けも同じ列に並べます(片付けの直後の開始が片付けに閉じられないため)。
/// - 操作の失敗は診断へ1件ずつ残し、呼び出し元へは伝えません。後続の操作は失敗に関係なく実行します。
@MainActor
final class RecordingSessionActivityOperationSequencer {
    /// 記録セッションの世代です。
    typealias Generation = Int

    /// 常時表示の境界です。
    private let activity: any SessionActivityPort
    /// 失敗を残す診断記録です。
    private let diagnostics: any RecordingSessionActivityDiagnosticsPort
    /// 現在時刻を返す処理です。開始・更新を受け付けた時刻として有効期限の基準にします。
    private let now: @MainActor () -> Date
    /// 最後に始めたセッションの世代です。
    private var latestGeneration: Generation = 0
    /// 続いているセッションの世代です。セッションが無ければ `nil` です。
    private var liveGeneration: Generation?
    /// 直前に受け付けた操作です。次の操作はこれの完了を待ってから始めます。
    private var operationTail: Task<Void, Never>?
    /// 末尾の操作を識別する連番です。完了時に自身が末尾のままなら `operationTail` を解放します。
    private var nextTailID: UInt64 = 0
    /// 現在末尾にある操作の識別子です。実行中・待機中の操作が無ければ `nil` です。
    private var currentTailID: UInt64?

    /// 境界・診断記録・時刻を固定して生成します。
    ///
    /// 責務: 操作の実行先と失敗の記録先と、有効期限の基準にする時刻を保持します。
    /// - Parameters:
    ///   - activity: 常時表示の境界。
    ///   - diagnostics: 失敗を残す診断記録。
    ///   - now: 現在時刻を返す処理。
    init(
        activity: any SessionActivityPort,
        diagnostics: any RecordingSessionActivityDiagnosticsPort,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.activity = activity
        self.diagnostics = diagnostics
        self.now = now
    }

    /// 続いているセッションの世代です。セッションが無ければ `nil` です。
    var currentGeneration: Generation? { liveGeneration }

    /// 新しいセッションの世代を始めます。
    ///
    /// 責務: 世代を1つ進めて続いている世代にし、以前の世代の開始・更新を以後実行させないようにします。
    /// - Returns: 始めた世代。
    @discardableResult
    func beginSession() -> Generation {
        latestGeneration += 1
        liveGeneration = latestGeneration
        return latestGeneration
    }

    /// 続いているセッションを終わらせます。
    ///
    /// 責務: 続いている世代を外し、まだ実行していない開始・更新を以後実行させないようにします。
    func endSession() {
        liveGeneration = nil
    }

    /// 指定の世代がまだ続いているかどうかを返します。
    ///
    /// 責務: 世代の一致で、操作を実行してよいセッションかを判定します。
    /// - Parameter generation: 判定する世代。
    /// - Returns: 続いているセッションの世代なら `true`。
    func isLive(_ generation: Generation) -> Bool {
        liveGeneration == generation
    }

    /// 表示の開始を受け付けます。
    ///
    /// 責務: 受け付けた時刻から有効期限を決め、先行操作が無ければ `Task` ホップなしで同期開始を試みます。
    /// 同期開始できない場合は列へ積み、実行時点で世代が続いていて表示が出ていなければ開始します。
    /// - Parameters:
    ///   - content: 最初に出す表示内容。
    ///   - generation: 受け付けたセッションの世代。
    ///   - didStart: 開始できた後の処理。
    ///   - didFail: 開始に失敗した後の処理。既定は何もしません。
    ///   - didSkip: 実行条件を満たさず開始を見送った時の処理。既定は何もしません。
    func enqueueStart(
        _ content: RecordingSessionActivityContent,
        generation: Generation,
        didStart: @escaping @MainActor () -> Void,
        didFail: @escaping @MainActor (RecordingSessionActivityStartFailureKind) -> Void = { _ in },
        didSkip: @escaping @MainActor () -> Void = {}
    ) {
        let staleDate = RecordingSessionActivityStalePolicy.staleDate(updatedAt: now())
        if operationTail == nil {
            guard isLive(generation), !activity.isPresenting else {
                didSkip()
                return
            }
            do {
                if try activity.startImmediatelyIfNoUnfinished(content, staleDate: staleDate) {
                    didStart()
                    return
                }
            } catch {
                diagnostics.operationFailed(.start, error: error)
                didFail(RecordingSessionActivityStartFailureKind(error: error))
                return
            }
        }
        enqueue(.start, onError: { error in
            didFail(RecordingSessionActivityStartFailureKind(error: error))
        }) { [weak self] activity in
            guard let self, isLive(generation), !activity.isPresenting else {
                didSkip()
                return
            }
            try await activity.start(content, staleDate: staleDate)
            didStart()
        }
    }

    /// 表示内容の更新を受け付けます。
    ///
    /// 責務: 受け付けた時刻から有効期限を決め、実行時点で世代が続いている時だけ更新します。
    /// - Parameters:
    ///   - content: 新しい表示内容。
    ///   - generation: 受け付けたセッションの世代。
    func enqueueUpdate(_ content: RecordingSessionActivityContent, generation: Generation) {
        let staleDate = RecordingSessionActivityStalePolicy.staleDate(updatedAt: now())
        enqueue(.update) { [weak self] activity in
            guard let self, isLive(generation) else { return }
            try await activity.update(content, staleDate: staleDate)
        }
    }

    /// 前回のプロセスが残した表示の片付けを受け付けます。
    ///
    /// 責務: 先に受け付けた操作の完了後に、このプロセスが追跡していない未終了の表示を閉じます。片付けは失敗を返さないため、
    /// 診断の種類を増やしません。
    func enqueueOrphanCleanup() {
        append { activity in
            await activity.endOrphanedPresentations()
        }
    }

    /// 最終内容での終了を受け付けます。
    ///
    /// 責務: 先に受け付けた開始の完了後、追跡中の表示が出ていれば最終内容で閉じて `didEnd` を呼び、
    /// 出ていなくてもシステム上に未終了の残留表示があれば不要な `.notPresenting` を起こさず掃討します。
    /// - Parameters:
    ///   - finalContent: 終了時に出す最終内容。
    ///   - dismissAt: 終了表示を自動で消す時刻。
    ///   - didEnd: 閉じられた後の処理。
    func enqueueEnd(
        _ finalContent: RecordingSessionActivityContent,
        dismissAt: Date,
        didEnd: @escaping @MainActor () -> Void
    ) {
        enqueue(.end) { activity in
            if activity.isPresenting {
                try await activity.end(finalContent, dismissAt: dismissAt)
                didEnd()
            } else if activity.hasUnfinishedPresentations {
                await activity.endOrphanedPresentations()
            }
        }
    }

    /// 受け付けた操作がすべて終わるまで待ちます。
    ///
    /// 責務: 呼び出し時点までに受け付けた操作の完了を待てるようにします。
    func waitForPendingOperations() async {
        await operationTail?.value
    }

    /// 失敗しうる操作を、先に受け付けた操作の完了後に実行するよう受け付けます。
    ///
    /// 責務: 操作を1列に並べ、失敗を診断へ残して呼び出し元へ波及させません。
    /// - Parameters:
    ///   - operation: 診断に残す操作の種類。
    ///   - onError: 失敗時に呼ぶ追加処理。省略時は何もしません。
    ///   - body: 実行する操作。
    private func enqueue(
        _ operation: RecordingSessionActivityOperation,
        onError: (@MainActor (any Error) -> Void)? = nil,
        _ body: @escaping @MainActor (any SessionActivityPort) async throws -> Void
    ) {
        let diagnostics = diagnostics
        append { activity in
            do {
                try await body(activity)
            } catch {
                diagnostics.operationFailed(operation, error: error)
                onError?(error)
            }
        }
    }

    /// 操作を列の末尾へ足します。
    ///
    /// 責務: 直前に受け付けた操作の完了を待ってから実行するタスクを作り、列の末尾にします。完了時に後続が無ければ末尾を解放します。
    /// - Parameter body: 実行する操作。失敗は返しません。
    private func append(_ body: @escaping @MainActor (any SessionActivityPort) async -> Void) {
        let previous = operationTail
        let activity = activity
        nextTailID &+= 1
        let tailID = nextTailID
        currentTailID = tailID
        operationTail = Task { @MainActor [weak self] in
            await previous?.value
            await body(activity)
            if let self, self.currentTailID == tailID {
                self.operationTail = nil
                self.currentTailID = nil
            }
        }
    }
}
