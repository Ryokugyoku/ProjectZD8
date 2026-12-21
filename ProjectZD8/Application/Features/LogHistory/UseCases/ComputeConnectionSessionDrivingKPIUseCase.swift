import Foundation
import ZD8Domain

/// 終了済み接続セッションの未デコードRawログから走行KPI 4指標を集計して永続化します。
///
/// 対象はローカルにRawログを保持している終了済みセッションに限定し、
/// 既に `drivingKPI` を持つ場合やローカルRaw不在（`.removed` / `.empty`）時は再計算・CloudKitダウンロードを行いません。
struct ComputeConnectionSessionDrivingKPIUseCase {
    /// 接続セッションの更新保存先です。
    private let sessionRepository: any ConnectionSessionRepository
    /// 未デコードRawログの取得先です。
    private let rawLogRepository: any ConnectionSessionRawLogRepository
    /// OBD PID定義の取得先です。
    private let definitionRepository: any OBDPIDDefinitionRepository
    /// 4指標を抽出するDomainポリシーです。
    private let extractor: ConnectionSessionDrivingKPIExtractor
    /// 1ページあたりに読み込む最大Rawログ件数です。
    private let batchSize: Int
    /// 算出確定日時に用いる現在時刻生成処理です。
    private let now: @Sendable () -> Date

    /// 永続化境界と抽出ポリシーを注入して生成します。
    ///
    /// 責務: 走行KPIの集計・保存に必要なリポジトリとページング設定を固定します。
    /// - Parameters:
    ///   - sessionRepository: 更新済み走行KPIを保存するセッションリポジトリ。
    ///   - rawLogRepository: 指定PIDに一致するRawログをページング読取するリポジトリ。
    ///   - definitionRepository: PID変換定義を取得するリポジトリ。
    ///   - extractor: 4指標の最大値を抽出するDomainポリシー。
    ///   - batchSize: 1回のページ読取で取得する最大件数（最小1）。
    ///   - now: 集計確定日時を返す処理。
    init(
        sessionRepository: any ConnectionSessionRepository,
        rawLogRepository: any ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        extractor: ConnectionSessionDrivingKPIExtractor = .init(),
        batchSize: Int = 256,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.sessionRepository = sessionRepository
        self.rawLogRepository = rawLogRepository
        self.definitionRepository = definitionRepository
        self.extractor = extractor
        self.batchSize = max(1, batchSize)
        self.now = now
    }

    /// 指定セッションの走行KPIを算出し、永続化済みの最新セッションを返します。
    ///
    /// 責務: 既にKPIを保持するセッションやローカルRawを持たないセッションは変更せず返し、
    /// 集計可能なセッションだけ対象4 PIDをページング走査して走行KPIを原子的に保存します。
    /// - Parameter session: 集計対象の接続セッション。
    /// - Returns: 集計結果を反映した最新セッション、または集計不要・スキップ時は入力セッション相当。
    /// - Throws: `CancellationError`、またはPID定義・Rawログ・セッション保存のリポジトリエラー。
    func execute(for session: ConnectionSession) async throws -> ConnectionSession {
        if session.drivingKPI != nil {
            return session
        }
        guard session.endedAt != nil,
              session.rawLogSummary.localState == .available,
              session.rawLogSummary.recordCount > 0 else {
            return session
        }
        try Task.checkCancellation()

        let lookup = ConnectionSessionDrivingKPIExtractor.definitionLookup(
            from: try definitionRepository.definitions()
        )
        let accumulator = try await accumulateKPI(for: session.id, definitions: lookup)
        try Task.checkCancellation()

        let kpi = accumulator.finalize(computedAt: now())
        if let updated = try sessionRepository.saveDrivingKPI(
            kpi,
            for: session.id,
            accountIdentifier: session.accountIdentifier
        ) {
            return updated
        }
        return try sessionRepository.sessions(for: session.accountIdentifier)
            .first(where: { $0.id == session.id }) ?? session
    }

    /// 対象セッションの4 PID Rawログをページング読取しながら段階集計します。
    ///
    /// 責務: ページ境界ごとにキャンセルを確認し、数式評価をメインスレッド外へ逃がして最大値を蓄積します。
    /// - Parameters:
    ///   - sessionID: 集計対象の接続セッションID。
    ///   - definitions: 対象4 PIDに絞り込んだPID定義辞書。
    /// - Returns: 全ページ走査後の蓄積結果。
    /// - Throws: `CancellationError` または Rawログ読取エラー。
    private func accumulateKPI(
        for sessionID: ConnectionSessionID,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) async throws -> ConnectionSessionDrivingKPIExtractor.Accumulator {
        var accumulator = extractor.makeAccumulator()
        var lastSequence: Int64?
        while true {
            try Task.checkCancellation()
            let entries = try rawLogRepository.entries(
                for: sessionID,
                matching: ConnectionSessionDrivingKPIExtractor.targetRequests,
                after: lastSequence,
                limit: batchSize
            )
            guard !entries.isEmpty else { break }
            accumulator = try await ingestOffMainActor(
                entries,
                definitions: definitions,
                into: accumulator
            )
            try Task.checkCancellation()
            guard entries.count == batchSize,
                  let nextSequence = entries.last?.sequence,
                  nextSequence != lastSequence else {
                break
            }
            lastSequence = nextSequence
            await Task.yield()
        }
        return accumulator
    }

    /// 1ページ分のRawログをメインアクター外でデコードし蓄積状態へ反映します。
    ///
    /// 責務: 数式評価のCPU処理を `Task.detached` で実行し、親タスクのキャンセルを伝播します。
    /// - Parameters:
    ///   - entries: 1ページ分のRawログ配列。
    ///   - definitions: 対象4 PIDの定義辞書。
    ///   - accumulator: 更新前の蓄積状態。
    /// - Returns: 更新後の蓄積状態。
    /// - Throws: 実行前または実行中にキャンセルされた場合の `CancellationError`。
    private func ingestOffMainActor(
        _ entries: [ConnectionSessionRawLogEntry],
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        into accumulator: ConnectionSessionDrivingKPIExtractor.Accumulator
    ) async throws -> ConnectionSessionDrivingKPIExtractor.Accumulator {
        let extractor = extractor
        let task = Task.detached(priority: .utility) { () throws -> ConnectionSessionDrivingKPIExtractor.Accumulator in
            try Task.checkCancellation()
            var next = accumulator
            extractor.ingest(entries, definitions: definitions, into: &next)
            try Task.checkCancellation()
            return next
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
