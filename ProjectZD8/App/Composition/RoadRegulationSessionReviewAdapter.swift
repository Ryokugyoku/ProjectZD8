import Foundation
import ZD8Domain

/// 解析の交通規制の照合(`SessionRoadRegulationReviewPort`)を、RoadRegulation の判定と版の一覧で実装します。
///
/// Analysis が RoadRegulation の具象型に依存しないよう、App 層に置きます。
/// - 位置が無い・規制データが無いは、そのまま照合結果の同名の値へ写します。
/// - 判定できた時だけ版の一覧を読み、判定に使った版(県と基準月が一致するもの)の取得日時の最大を利用日にします。
/// - 判定と版の一覧のエラー(`CancellationError` を含む)は握りつぶさず、そのまま投げます。
@MainActor final class RoadRegulationSessionReviewAdapter: SessionRoadRegulationReviewPort {
    /// 1回の走行を判定する処理です(`EvaluateSessionRoadRegulationsUseCase` を包んだもの)。
    private let evaluate: @MainActor (ConnectionSessionID) async throws -> SessionRoadRegulationEvaluationOutcome
    /// 1回の走行を判定し、同じ位置サンプルから検出した通過都道府県と有効な版も返す処理です。
    private let evaluateWithPrefectures: (@MainActor (ConnectionSessionID) async throws -> EvaluateSessionRoadRegulationsUseCase.EvaluationWithPrefectures)?
    /// 有効な版の一覧を読む処理です(`ListRoadRegulationDatasetsUseCase` を包んだもの)。
    private let listDatasets: @MainActor () throws -> [RoadRegulationDataset]
    /// メモリ上の確認済みカタログを返す処理です(通信は行いません)。
    private let confirmedCatalog: @MainActor () -> RoadRegulationCatalog?
    /// 判定の報告を照合結果へ写す部品です。
    private let mapper: RoadRegulationSessionReviewMapper
    /// 配布ページです。
    private let sourceURL: URL

    /// 判定・版の一覧の処理と写しの部品・配布ページを固定して生成します。
    ///
    /// 責務: 判定と版の一覧の closure、通過県付き評価・確認済みカタログ参照、写しの部品、配布ページの URL を保持します。
    /// - Parameters:
    ///   - evaluate: 1回の走行を判定する処理。
    ///   - evaluateWithPrefectures: 通過都道府県・有効な版を併せて返す判定処理(未指定時は `review(sessionID:)` にフォールバック)。
    ///   - listDatasets: 有効な版の一覧を読む処理。
    ///   - confirmedCatalog: メモリ上の確認済み配布一覧を返す処理(未確認時は `nil`)。
    ///   - mapper: 判定の報告を照合結果へ写す部品。
    ///   - sourceURL: 配布ページ(組み立てで `RoadRegulationAttribution.sourceURLString` から作る)。
    init(
        evaluate: @escaping @MainActor (ConnectionSessionID) async throws -> SessionRoadRegulationEvaluationOutcome,
        evaluateWithPrefectures: (@MainActor (ConnectionSessionID) async throws -> EvaluateSessionRoadRegulationsUseCase.EvaluationWithPrefectures)? = nil,
        listDatasets: @escaping @MainActor () throws -> [RoadRegulationDataset],
        confirmedCatalog: @escaping @MainActor () -> RoadRegulationCatalog? = { nil },
        mapper: RoadRegulationSessionReviewMapper = .init(),
        sourceURL: URL
    ) {
        self.evaluate = evaluate
        self.evaluateWithPrefectures = evaluateWithPrefectures
        self.listDatasets = listDatasets
        self.confirmedCatalog = confirmedCatalog
        self.mapper = mapper
        self.sourceURL = sourceURL
    }

    /// 1回の走行を交通規制と照合します。
    ///
    /// 責務: 判定し、位置・規制データが無い時はそのまま返し、判定できた時は利用日を求めて照合結果へ写します。
    /// - Parameter sessionID: 照合するセッションの ID。
    /// - Returns: 照合結果。
    /// - Throws: 判定または版の一覧のエラー(`CancellationError` を含む)をそのまま投げます。
    func review(sessionID: ConnectionSessionID) async throws -> SessionRoadRegulationReviewResult {
        switch try await evaluate(sessionID) {
        case .noTrack:
            return .noTrack
        case .noRegulationData:
            return .noRegulationData
        case .evaluated(let report):
            let usedOn = try usedOn(for: report.coverage.datasets)
            return .reviewed(mapper.review(from: report, usedOn: usedOn, sourceURL: sourceURL))
        }
    }

    /// 1回の走行を交通規制と照合し、同じ位置サンプルから検出した通過都道府県の未取得・要更新状況も返します。
    ///
    /// 責務: 位置サンプルを再読込せず通過都道府県と手元の有効版・確認済みカタログを照合し、結果と案内対象県を返します。
    /// - Parameter sessionID: 照合するセッションの ID。
    /// - Returns: 照合結果と通過都道府県可用性の組。
    /// - Throws: 判定または版の一覧のエラー(`CancellationError` を含む)をそのまま投げます。
    func reviewWithPrefectures(sessionID: ConnectionSessionID) async throws -> SessionRoadRegulationReviewResult.WithPrefectures {
        guard let evaluateWithPrefectures else {
            return SessionRoadRegulationReviewResult.WithPrefectures(result: try await review(sessionID: sessionID))
        }
        let evaluation = try await evaluateWithPrefectures(sessionID)
        switch evaluation.outcome {
        case .noTrack:
            return SessionRoadRegulationReviewResult.WithPrefectures(result: .noTrack, prefectureAvailability: .empty)
        case .noRegulationData:
            let availability = makeAvailability(detected: evaluation.detectedPrefectures, datasets: evaluation.activeDatasets)
            return SessionRoadRegulationReviewResult.WithPrefectures(
                result: .noRegulationData,
                prefectureAvailability: availability
            )
        case .evaluated(let report):
            let usedOn = Self.latestUsedOn(for: report.coverage.datasets, in: evaluation.activeDatasets)
            let reviewResult = mapper.review(from: report, usedOn: usedOn, sourceURL: sourceURL)
            let availability = makeAvailability(detected: evaluation.detectedPrefectures, datasets: evaluation.activeDatasets)
            return SessionRoadRegulationReviewResult.WithPrefectures(
                result: .reviewed(reviewResult),
                prefectureAvailability: availability
            )
        }
    }

    /// 通過県集合と有効な版・確認済みカタログから、未取得県と要更新県を算出します。
    ///
    /// 責務: ネットワーク通信を発生させず、確認済みカタログが存在する時だけ要更新県を分類します。
    /// - Parameters:
    ///   - detected: 走行軌跡から検出された通過都道府県集合。
    ///   - datasets: 端末内の有効な版一覧。
    /// - Returns: 解析画面へ渡す通過都道府県可用性。
    private func makeAvailability(
        detected: Set<JapanesePrefectureCode>,
        datasets: [RoadRegulationDataset]
    ) -> SessionRoadRegulationPrefectureAvailability {
        guard !detected.isEmpty else { return .empty }
        let classification = RoadRegulationBatchImportState.classifyPrefectures(
            detected: detected,
            datasets: datasets,
            catalog: confirmedCatalog()
        )
        return SessionRoadRegulationPrefectureAvailability(
            missingPrefectureCodes: classification.missing,
            outdatedPrefectureCodes: classification.outdated
        )
    }

    /// 判定に使った版の取得日時の最大を求めます。
    ///
    /// 責務: 有効な版の一覧を読み、県と基準月が判定に使った版のどれかと一致する版の取得日時の最大を返します。
    /// - Parameter references: 判定に使った版。
    /// - Returns: 一致する版の取得日時の最大。一致が無ければ nil。
    /// - Throws: 版の一覧のエラーをそのまま投げます。
    private func usedOn(for references: [RoadRegulationDatasetReference]) throws -> Date? {
        Self.latestUsedOn(for: references, in: try listDatasets())
    }

    /// 指定された有効版一覧から、判定に使った版と一致する版の取得日時の最大を求めます。
    ///
    /// 責務: 県と基準月が判定に使った版のどれかと一致する版の取得日時の最大を返します。
    /// - Parameters:
    ///   - references: 判定に使った版。
    ///   - datasets: 有効な版の一覧。
    /// - Returns: 一致する版の取得日時の最大。一致が無ければ `nil`。
    private static func latestUsedOn(
        for references: [RoadRegulationDatasetReference],
        in datasets: [RoadRegulationDataset]
    ) -> Date? {
        datasets
            .filter { dataset in references.contains { Self.matches(dataset, $0) } }
            .map(\.downloadedAt)
            .max()
    }

    /// 版が判定に使った版と同じかを判定します。
    ///
    /// 責務: 県と基準月の両方が一致する時だけ true を返します。
    /// - Parameters:
    ///   - dataset: 版の一覧の1件。
    ///   - reference: 判定に使った版。
    /// - Returns: 一致すれば true。
    private static func matches(_ dataset: RoadRegulationDataset, _ reference: RoadRegulationDatasetReference) -> Bool {
        dataset.prefecture == reference.prefecture && dataset.dataMonth == reference.dataMonth
    }
}
