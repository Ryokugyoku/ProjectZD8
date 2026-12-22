import Foundation
import ZD8Domain

/// `AnalysisRoadRegulationSummaryAdapter` の生成・補助変換を補うアダプターです。
@MainActor
final class AnalysisRoadRegulationSummaryAdapter: AnalysisRoadRegulationSummaryPort {
    /// セッションごとの交通規制評価キャッシュキーです。
    private struct CacheKey: Hashable {
        let sessionID: ConnectionSessionID
        let endedAt: Date?
        let rawRecordCount: Int64
        let rawLocalState: ConnectionSessionLocalRawState
        let vehicleUpdatedAt: Date?
        let recordedDistanceKilometers: Double?
        let datasetVersionKey: [DatasetVersionStamp]
    }

    /// 有効データセット 1 件のバージョン・更新日時識別子です。
    private struct DatasetVersionStamp: Hashable {
        let id: RoadRegulationDatasetID
        let dataMonth: RoadRegulationDataMonth
        let publicationStamp: String
        let activatedAt: Date
    }

    private let evaluate: @MainActor (ConnectionSessionID) async throws -> SessionRoadRegulationEvaluationOutcome
    private let listActiveDatasets: @MainActor () throws -> [RoadRegulationDataset]
    private var sessionCache: [CacheKey: AnalysisRoadRegulationSessionSummary] = [:]
    private var lastDatasetVersionKey: [DatasetVersionStamp] = []

    /// 評価処理と有効データセット取得処理を注入して生成します。
    ///
    /// 責務: `RoadRegulation` のユースケース境界をクロージャで受け取り、キャッシュ付きの横断集計アダプターを構成します。
    init(
        evaluate: @escaping @MainActor (ConnectionSessionID) async throws -> SessionRoadRegulationEvaluationOutcome,
        listActiveDatasets: @escaping @MainActor () throws -> [RoadRegulationDataset]
    ) {
        self.evaluate = evaluate
        self.listActiveDatasets = listActiveDatasets
    }

    /// 指定セッション群の交通規制順守サマリーをセッション単位キャッシュ付きで集計します。
    ///
    /// 責務: データセット版更新時のキャッシュ自動無効化、`.removed` セッションの除外、
    /// および 1 セッションごとの `Task.yield()`・キャンセル確認を行います。
    func summarize(sessions: [ConnectionSession]) async throws -> AnalysisRoadRegulationSummary {
        try Task.checkCancellation()
        let activeDatasets = try listActiveDatasets()
        let datasetKey = Self.makeDatasetVersionKey(from: activeDatasets)
        if datasetKey != lastDatasetVersionKey {
            sessionCache.removeAll()
            lastDatasetVersionKey = datasetKey
        }

        let hasActiveDatasets = !activeDatasets.isEmpty
        var summariesByID: [ConnectionSessionID: AnalysisRoadRegulationSessionSummary] = [:]

        for session in sessions {
            try Task.checkCancellation()
            summariesByID[session.id] = try await summarizeSingleSession(
                session,
                hasActiveDatasets: hasActiveDatasets,
                datasetKey: datasetKey
            )
            await Task.yield()
        }

        return AnalysisRoadRegulationSummary.aggregate(
            sessionIDs: sessions.map(\.id),
            hasActiveDatasets: hasActiveDatasets,
            sessionSummariesByID: summariesByID
        )
    }

    /// 1 セッション分の交通規制サマリーをキャッシュ参照または新規評価で解決します。
    ///
    /// 責務: `.removed` セッションを除外し、指紋とデータセット識別子が一致すればキャッシュを再利用します。
    private func summarizeSingleSession(
        _ session: ConnectionSession,
        hasActiveDatasets: Bool,
        datasetKey: [DatasetVersionStamp]
    ) async throws -> AnalysisRoadRegulationSessionSummary {
        if session.rawLogSummary.localState == .removed {
            return AnalysisRoadRegulationSessionSummary(sessionID: session.id, outcome: .excludedRemoved)
        }
        guard hasActiveDatasets else {
            return AnalysisRoadRegulationSessionSummary(sessionID: session.id, outcome: .noRegulationData)
        }
        guard session.endedAt != nil, session.rawLogSummary.localState == .available else {
            return AnalysisRoadRegulationSessionSummary(sessionID: session.id, outcome: .noTrack)
        }
        let key = CacheKey(
            sessionID: session.id,
            endedAt: session.endedAt,
            rawRecordCount: session.rawLogSummary.recordCount,
            rawLocalState: session.rawLogSummary.localState,
            vehicleUpdatedAt: session.vehicleUpdatedAt,
            recordedDistanceKilometers: session.recordedDistanceKilometers,
            datasetVersionKey: datasetKey
        )
        if let cached = sessionCache[key] {
            return cached
        }
        let outcome = try await evaluate(session.id)
        let summary = Self.mapOutcome(outcome, sessionID: session.id)
        sessionCache[key] = summary
        return summary
    }

    /// 有効データセット配列から決定論的なバージョン識別子配列を生成します。
    ///
    /// 責務: データセットの追加・更新・削除でキャッシュキーが確実に変化するようソート済みスタンプ列を作ります。
    private static func makeDatasetVersionKey(from datasets: [RoadRegulationDataset]) -> [DatasetVersionStamp] {
        datasets
            .sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
            .map {
                DatasetVersionStamp(
                    id: $0.id,
                    dataMonth: $0.dataMonth,
                    publicationStamp: $0.publicationStamp,
                    activatedAt: $0.activatedAt
                )
            }
    }

    /// `SessionRoadRegulationEvaluationOutcome` を `Analysis` 用軽量サマリー DTO へ変換します。
    ///
    /// 責務: 最高速度・一時停止・一方通行・徐行の各判定件数を抽出し、`RoadRegulation` 具象型を遮断します。
    private static func mapOutcome(
        _ outcome: SessionRoadRegulationEvaluationOutcome,
        sessionID: ConnectionSessionID
    ) -> AnalysisRoadRegulationSessionSummary {
        switch outcome {
        case .noTrack:
            return AnalysisRoadRegulationSessionSummary(sessionID: sessionID, outcome: .noTrack)
        case .noRegulationData:
            return AnalysisRoadRegulationSessionSummary(sessionID: sessionID, outcome: .noRegulationData)
        case let .evaluated(report):
            return mapEvaluatedReport(report, sessionID: sessionID)
        }
    }

    /// 照合済みレポートから各規制区分の件数を集計します。
    ///
    /// 責務: 最高速度・一時停止・一方通行・徐行の判定結果を合算して DTO へまとめます。
    private static func mapEvaluatedReport(
        _ report: SessionRoadRegulationReport,
        sessionID: ConnectionSessionID
    ) -> AnalysisRoadRegulationSessionSummary {
        let speedCounts = countSpeedLimits(report.speedLimit)
        let stopCounts = countStops(report.stops)
        let oneWayCounts = countOneWay(report.oneWay)
        return AnalysisRoadRegulationSessionSummary(
            sessionID: sessionID,
            outcome: .evaluated,
            speedLimitTotal: report.speedLimit.count,
            speedLimitCompliant: speedCounts.compliant,
            speedLimitExceeded: speedCounts.exceeded,
            stopTotal: report.stops.count,
            stopCompliant: stopCounts.compliant,
            stopNotStopped: stopCounts.notStopped,
            oneWayTotal: report.oneWay.count,
            oneWayCompliant: oneWayCounts.compliant,
            oneWayPossibleIssue: oneWayCounts.possibleIssue,
            slowDownTotal: report.slowDown.count
        )
    }

    /// 最高速度判定の適合・超過件数を数えます。
    ///
    /// 責務: 最高速度判定配列から制限内・超過件数を集計します。
    private static func countSpeedLimits(_ items: [SpeedLimitJudgement]) -> (compliant: Int, exceeded: Int) {
        var compliant = 0
        var exceeded = 0
        for item in items {
            switch item.verdict {
            case .withinLimit: compliant += 1
            case .exceeded: exceeded += 1
            case .unregulated, .undeterminable: break
            }
        }
        return (compliant, exceeded)
    }

    /// 一時停止判定の停止・未停止件数を数えます。
    ///
    /// 責務: 一時停止判定配列から停止・未停止件数を集計します。
    private static func countStops(_ items: [StopJudgement]) -> (compliant: Int, notStopped: Int) {
        var compliant = 0
        var notStopped = 0
        for item in items {
            switch item.verdict {
            case .stopped: compliant += 1
            case .notStopped: notStopped += 1
            case .undeterminable: break
            }
        }
        return (compliant, notStopped)
    }

    /// 一方通行判定の順行・逆走可能性件数を数えます。
    ///
    /// 責務: 一方通行判定配列から順行・逆走可能性件数を集計します。
    private static func countOneWay(_ items: [OneWayJudgement]) -> (compliant: Int, possibleIssue: Int) {
        var compliant = 0
        var possibleIssue = 0
        for item in items {
            switch item.verdict {
            case .followedDirection: compliant += 1
            case .possibleWrongWay: possibleIssue += 1
            case .undeterminable: break
            }
        }
        return (compliant, possibleIssue)
    }
}
