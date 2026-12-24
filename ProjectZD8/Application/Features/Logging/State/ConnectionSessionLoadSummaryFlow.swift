import Foundation
import ZD8Domain

/// セッション終了後に取得バッチ証拠とマニフェストから実測取得負荷要約を算出し、ローカル GRDB へ保存します。
///
/// CloudKit メタデータ同期対象外（ローカル専用列）として `saveAcquisitionLoadSummary` を呼び、
/// 完了後に履歴モデルへ更新済みセッションを非破壊通知します。
@MainActor
final class ConnectionSessionLoadSummaryFlow {
    /// セッション更新の永続化境界です。
    private let sessionRepository: any ConnectionSessionRepository
    /// 取得マニフェストの読取境界です。
    private let acquisitionRepository: any ConnectionSessionAcquisitionRepository
    /// 取得バッチ証拠の読取境界です。
    private let batchRepository: any ConnectionSessionAcquisitionBatchRepository
    /// ポーリング階層を解決するPID定義読取境界です。
    private let definitionRepository: any OBDPIDDefinitionRepository
    /// 誤報防止4条件ガード付きの負荷要約評価ポリシーです。
    private let policy: AcquisitionLoadSummaryPolicy
    /// 実効ポーリング階層判定ポリシーです。
    private let pollingPolicy: OBDPIDPollingPolicy
    /// 保存完了後に更新済みセッションを履歴一覧へ反映する通知先です。
    private let onSummaryComputed: @MainActor (ConnectionSession) -> Void
    /// セッションID単位で実行中の負荷要約集計タスクを保持します。
    private var tasks: [ConnectionSessionID: (token: UUID, task: Task<Void, Never>)] = [:]

    /// 永続化境界とポリシーを注入して生成します。
    ///
    /// 責務: 終了後負荷要約の非同期算出・ローカル保存・履歴更新通知に必要な依存を固定します。
    /// - Parameters:
    ///   - sessionRepository: ローカル専用の負荷要約更新保存先。
    ///   - acquisitionRepository: 取得マニフェスト読取先。
    ///   - batchRepository: 取得バッチ証拠読取先。
    ///   - definitionRepository: ポーリング階層参照用のPID定義保存先。
    ///   - policy: 負荷要約評価ポリシー。
    ///   - pollingPolicy: 高頻度PID判定ポリシー。
    ///   - onSummaryComputed: ローカル保存成功時に更新済みセッションを受け取る通知先。
    init(
        sessionRepository: any ConnectionSessionRepository,
        acquisitionRepository: any ConnectionSessionAcquisitionRepository,
        batchRepository: any ConnectionSessionAcquisitionBatchRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        policy: AcquisitionLoadSummaryPolicy = .init(),
        pollingPolicy: OBDPIDPollingPolicy = .init(),
        onSummaryComputed: @escaping @MainActor (ConnectionSession) -> Void = { _ in }
    ) {
        self.sessionRepository = sessionRepository
        self.acquisitionRepository = acquisitionRepository
        self.batchRepository = batchRepository
        self.definitionRepository = definitionRepository
        self.policy = policy
        self.pollingPolicy = pollingPolicy
        self.onSummaryComputed = onSummaryComputed
    }

    /// 進行中の負荷要約集計タスクを取り消します。
    deinit {
        tasks.values.forEach { $0.task.cancel() }
    }

    /// 終了確定セッションの負荷要約計算をバックグラウンドで開始します。
    ///
    /// 責務: 未終了・既に集計済み・別アカウントのセッションを除外し、セッションIDごとに世代管理付きで非同期算出を起動します。
    /// - Parameters:
    ///   - session: 終了確定した接続セッション。
    ///   - activeAccountIdentifier: 現在のAppleアカウント識別子。
    func schedule(for session: ConnectionSession, activeAccountIdentifier: String?) {
        guard session.endedAt != nil,
              session.acquisitionLoadSummary == nil,
              session.accountIdentifier == activeAccountIdentifier else {
            return
        }
        tasks[session.id]?.task.cancel()
        let sessionID = session.id
        let token = UUID()
        let definitions = (try? definitionRepository.definitions()) ?? []
        let task: Task<Void, Never> = Task { [weak self] in
            guard let self else { return }
            await self.run(for: session, definitions: definitions, token: token)
        }
        tasks[sessionID] = (token: token, task: task)
    }

    /// 進行中の負荷要約集計タスクをすべて取り消します。
    ///
    /// 責務: アカウント切替・サインアウト・削除ドレイン時にバックグラウンド負荷算出を即時停止します。
    func cancelAll() {
        let entries = Array(tasks.values)
        tasks.removeAll()
        entries.forEach { $0.task.cancel() }
    }

    /// 実行中の負荷要約集計タスクがすべて完了するまで待機します（テスト用）。
    ///
    /// 責務: 管理中の全タスクの終了を待ち合わせ、取り消されなかった残存項目を片付けます。
    func waitUntilIdle() async {
        while let (sessionID, entry) = tasks.first {
            await entry.task.value
            if tasks[sessionID]?.token == entry.token {
                tasks.removeValue(forKey: sessionID)
            }
        }
    }

    /// 非同期で負荷要約を算出・保存し、現在の世代なら履歴通知を行います。
    ///
    /// 責務: 計算をメインスレッド外で行った後にメインアクターでローカル専用列を更新し、完了を通知します。
    private func run(for session: ConnectionSession, definitions: [OBDPIDDefinition], token: UUID) async {
        guard let summary = await computeOffMainActor(sessionID: session.id, definitions: definitions),
              !Task.isCancelled,
              tasks[session.id]?.token == token else {
            if tasks[session.id]?.token == token {
                tasks.removeValue(forKey: session.id)
            }
            return
        }
        tasks.removeValue(forKey: session.id)
        guard let updated = try? sessionRepository.saveAcquisitionLoadSummary(
            summary,
            for: session.id,
            accountIdentifier: session.accountIdentifier
        ), updated.acquisitionLoadSummary != nil else {
            return
        }
        onSummaryComputed(updated)
    }

    /// マニフェスト・バッチ証拠の読込と負荷サマリー評価をメインアクター外で実行します。
    ///
    /// 責務: マニフェスト不在や完了バッチ0件時は `nil` を返し、誤って0表示用サマリーを作らないようにします。
    private func computeOffMainActor(
        sessionID: ConnectionSessionID,
        definitions: [OBDPIDDefinition]
    ) async -> ConnectionSessionAcquisitionLoadSummary? {
        let acquisitionRepository = acquisitionRepository
        let batchRepository = batchRepository
        let policy = policy
        let pollingPolicy = pollingPolicy
        let task = Task.detached(priority: .utility) { () -> ConnectionSessionAcquisitionLoadSummary? in
            try? Task.checkCancellation()
            guard let manifest = try? acquisitionRepository.manifest(for: sessionID),
                  let batches = try? batchRepository.batches(for: sessionID),
                  batches.contains(where: { $0.completionState == .completed }) else {
                return nil
            }
            let activeSnapshots = manifest.pidDefinitions.filter {
                ($0.isCollectionEnabled ?? true) && $0.capabilitySupport != .unsupported
            }
            let hasExtendedHeader = activeSnapshots.contains { $0.request.header != nil }
            let highFrequencyCount = Self.countHighFrequencyPIDs(
                in: activeSnapshots,
                definitions: definitions,
                pollingPolicy: pollingPolicy
            )
            return policy.evaluate(
                batches: batches,
                hasExtendedHeaderPID: hasExtendedHeader,
                activePIDCount: activeSnapshots.count,
                highFrequencyPIDCount: highFrequencyCount
            )
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// マニフェストの有効PIDスナップショット群から高頻度（`.high`）PID件数を数えます。
    ///
    /// 責務: 取得時定義リビジョン一致を優先して定義を引当て、定義不在時は標準高頻度フォールバックで判定します。
    private nonisolated static func countHighFrequencyPIDs(
        in snapshots: [AcquisitionPIDDefinitionSnapshot],
        definitions: [OBDPIDDefinition],
        pollingPolicy: OBDPIDPollingPolicy
    ) -> Int {
        var count = 0
        for snapshot in snapshots {
            let candidates = definitions.filter { $0.request == snapshot.request }
            let matched = candidates.first {
                snapshot.definitionRevision != nil && $0.revision == snapshot.definitionRevision
            } ?? candidates.first { !$0.isDeprecated } ?? candidates.first
            if let matched {
                if pollingPolicy.effectiveTier(for: matched) == .high { count += 1 }
            } else if pollingPolicy.isStandardHighPriorityRequest(snapshot.request) {
                count += 1
            }
        }
        return count
    }
}
