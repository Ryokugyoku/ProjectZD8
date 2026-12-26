import Foundation
import ZD8Domain

/// 終了済み接続セッションの未デコードRawログから取得負荷要約を遅延推定して永続化します。
///
/// 対象はローカルにRawログを保持している終了済みかつ `acquisitionLoadSummary == nil` のセッションに限定し、
/// 既に実測負荷要約を持つ場合やローカルRaw不在（`.removed` / `.empty`）時は再計算・CloudKitダウンロードを行いません。
/// 既に実測要約が先勝ち保存されていた場合は推定値で上書きせず、DB上の最新セッションを再読込して返します。
struct ComputeConnectionSessionAcquisitionLoadSummaryUseCase {
    /// 接続セッションの更新保存先です。
    private let sessionRepository: any ConnectionSessionRepository
    /// 未デコードRawログの取得先です。
    private let rawLogRepository: any ConnectionSessionRawLogRepository
    /// OBD PID定義の取得先です。
    private let definitionRepository: any OBDPIDDefinitionRepository
    /// 登録車両から型式コードを引当てるための車両リポジトリです（未注入時は `nil`）。
    private let vehicleRepository: (any VehicleRepository)?
    /// 実効ポーリング階層判定ポリシーです。
    private let pollingPolicy: OBDPIDPollingPolicy
    /// 誤報防止4条件ガード付きの負荷要約評価ポリシーです。
    private let summaryPolicy: AcquisitionLoadSummaryPolicy
    /// 登録車両・VINから車両型式コードを解決するポリシーです。
    private let matchingPolicy: VehicleConnectionMatchingPolicy
    /// 1ページあたりに読み込む最大Rawログ件数です。
    private let batchSize: Int

    /// 永続化境界と評価ポリシーを注入して生成します。
    ///
    /// 責務: Rawログからの取得負荷推定・先勝ち保存に必要なリポジトリとページング設定を固定します。
    /// - Parameters:
    ///   - sessionRepository: 推定済み負荷要約をローカル保存するセッションリポジトリ。
    ///   - rawLogRepository: セッションRawログをページング読取するリポジトリ。
    ///   - definitionRepository: PID定義一覧を取得するリポジトリ。
    ///   - vehicleRepository: 車両型式コードの引当てに用いる車両リポジトリ（任意）。
    ///   - pollingPolicy: 高頻度PID判定ポリシー。
    ///   - summaryPolicy: 取得負荷要約評価ポリシー。
    ///   - matchingPolicy: 車両型式コード解決ポリシー。
    ///   - batchSize: 1回のページ読取で取得する最大件数（最小1）。
    init(
        sessionRepository: any ConnectionSessionRepository,
        rawLogRepository: any ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        vehicleRepository: (any VehicleRepository)? = nil,
        pollingPolicy: OBDPIDPollingPolicy = .init(),
        summaryPolicy: AcquisitionLoadSummaryPolicy = .init(),
        matchingPolicy: VehicleConnectionMatchingPolicy = .init(),
        batchSize: Int = 256
    ) {
        self.sessionRepository = sessionRepository
        self.rawLogRepository = rawLogRepository
        self.definitionRepository = definitionRepository
        self.vehicleRepository = vehicleRepository
        self.pollingPolicy = pollingPolicy
        self.summaryPolicy = summaryPolicy
        self.matchingPolicy = matchingPolicy
        self.batchSize = max(1, batchSize)
    }

    /// 指定セッションの取得負荷要約をRawログから推定し、永続化済みの最新セッションを返します。
    ///
    /// 責務: 既集計またはローカルRaw不在のセッションはダウンロードせずそのまま返し、
    /// 対象セッションのみRawログをページング走査して推定結果を先勝ち保存します。
    /// - Parameter session: 推定対象の接続セッション。
    /// - Returns: 推定結果または既存実測結果を反映した最新セッション、あるいは対象外時の入力セッション。
    /// - Throws: `CancellationError`、またはPID定義・Rawログ・セッション保存のリポジトリエラー。
    func execute(for session: ConnectionSession) async throws -> ConnectionSession {
        if session.acquisitionLoadSummary != nil {
            return session
        }
        guard session.endedAt != nil,
              session.rawLogSummary.localState == .available,
              session.rawLogSummary.recordCount > 0 else {
            return session
        }
        try Task.checkCancellation()

        let definitions = try definitionRepository.definitions()
        try Task.checkCancellation()
        let vehicleModelCode = await resolveVehicleModelCode(for: session)
        try Task.checkCancellation()

        let accumulator = try await accumulateRawLogs(for: session.id)
        try Task.checkCancellation()

        guard let summary = try await finalizeOffMainActor(
            accumulator: accumulator,
            definitions: definitions,
            vehicleModelCode: vehicleModelCode
        ) else {
            return try latestPersistedSession(matching: session)
        }
        try Task.checkCancellation()

        if let updated = try sessionRepository.saveAcquisitionLoadSummary(
            summary,
            for: session.id,
            accountIdentifier: session.accountIdentifier
        ) {
            return updated
        }
        return try latestPersistedSession(matching: session)
    }

    /// 対象セッションの車両情報から適用すべき型式コードを解決します。
    ///
    /// 責務: 登録車両の明示型式コードを最優先で取得し、未取得・不在時はセッション側型式とVIN/識別子で補完します。
    /// - Parameter session: 型式コードを解決する接続セッション。
    /// - Returns: 正規化済みの車両型式コード。特定できない場合は `nil`。
    private func resolveVehicleModelCode(for session: ConnectionSession) async -> String? {
        var matchedVehicle: VehicleProfile?
        if let vehicleID = session.vehicle?.id, let vehicleRepository {
            let vehicles = try? await vehicleRepository.loadVehicles(for: session.accountIdentifier)
            matchedVehicle = vehicles?.first { $0.id == vehicleID && $0.deletedAt == nil }
        }
        return matchingPolicy.vehicleModelCode(vehicle: matchedVehicle)
            ?? matchingPolicy.normalizedModelCode(session.distanceSourceModelCode)
            ?? matchingPolicy.vehicleModelCode(identifiers: [
                session.observedVIN,
                session.vehicle?.displayIdentifier
            ])
    }

    /// 対象セッションの全Rawログをページング読取しながらオフメインスレッドで積算します。
    ///
    /// 責務: ページ境界ごとにキャンセルを確認し、Rawログ積算をメインスレッド外へ逃がして処理します。
    /// - Parameter sessionID: 推定対象の接続セッションID。
    /// - Returns: 全ページ走査後の蓄積状態。
    /// - Throws: `CancellationError` または Rawログ読取エラー。
    private func accumulateRawLogs(
        for sessionID: ConnectionSessionID
    ) async throws -> ConnectionSessionRawLogLoadSummaryEstimator.Accumulator {
        var accumulator = ConnectionSessionRawLogLoadSummaryEstimator.Accumulator()
        var lastSequence: Int64?
        while true {
            try Task.checkCancellation()
            let entries = try rawLogRepository.entries(
                for: sessionID,
                after: lastSequence,
                limit: batchSize
            )
            guard !entries.isEmpty else { break }
            accumulator = try await appendOffMainActor(entries, into: accumulator)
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

    /// 1ページ分のRawログをメインアクター外で推定アキュムレータへ積算します。
    ///
    /// 責務: 積算処理を `Task.detached` で実行し、親タスクのキャンセルを伝播します。
    /// - Parameters:
    ///   - entries: 1ページ分のRawログ配列。
    ///   - accumulator: 更新前の蓄積状態。
    /// - Returns: 更新後の蓄積状態。
    /// - Throws: 実行前または実行中にキャンセルされた場合の `CancellationError`。
    private func appendOffMainActor(
        _ entries: [ConnectionSessionRawLogEntry],
        into accumulator: ConnectionSessionRawLogLoadSummaryEstimator.Accumulator
    ) async throws -> ConnectionSessionRawLogLoadSummaryEstimator.Accumulator {
        let task = Task.detached(priority: .utility) { () throws -> ConnectionSessionRawLogLoadSummaryEstimator.Accumulator in
            try Task.checkCancellation()
            var next = accumulator
            next.append(entries)
            try Task.checkCancellation()
            return next
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 蓄積済みのRawログ統計から取得負荷要約の確定計算をメインアクター外で実行します。
    ///
    /// 責務: PID定義解決と誤報防止評価を `Task.detached` で実行し、親タスクのキャンセルを伝播します。
    /// - Parameters:
    ///   - accumulator: 全ページ積算済みの蓄積状態。
    ///   - definitions: 登録済みPID定義一覧。
    ///   - vehicleModelCode: 解決済みの車両型式コード。
    /// - Returns: 推定された取得負荷要約。推定不能時は `nil`。
    /// - Throws: 実行前または実行中にキャンセルされた場合の `CancellationError`。
    private func finalizeOffMainActor(
        accumulator: ConnectionSessionRawLogLoadSummaryEstimator.Accumulator,
        definitions: [OBDPIDDefinition],
        vehicleModelCode: String?
    ) async throws -> ConnectionSessionAcquisitionLoadSummary? {
        let pollingPolicy = pollingPolicy
        let summaryPolicy = summaryPolicy
        let task = Task.detached(priority: .utility) { () throws -> ConnectionSessionAcquisitionLoadSummary? in
            try Task.checkCancellation()
            let summary: ConnectionSessionAcquisitionLoadSummary? = accumulator.finalize(
                definitions: definitions,
                vehicleModelCode: vehicleModelCode,
                pollingPolicy: pollingPolicy,
                summaryPolicy: summaryPolicy
            )
            try Task.checkCancellation()
            return summary
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 先勝ち競合等で保存を見送った場合に DB 上の最新セッションを再読込して返します。
    ///
    /// 責務: 既に実測値が保存済みであった場合に最新セッションを取り戻し、不在時は入力セッションへフォールバックします。
    /// - Parameter session: 対象の接続セッション。
    /// - Returns: 永続化済みの最新セッション、または入力セッション。
    /// - Throws: セッション一覧の読取に失敗した場合のエラー。
    private func latestPersistedSession(matching session: ConnectionSession) throws -> ConnectionSession {
        try sessionRepository.sessions(for: session.accountIdentifier)
            .first(where: { $0.id == session.id }) ?? session
    }
}
