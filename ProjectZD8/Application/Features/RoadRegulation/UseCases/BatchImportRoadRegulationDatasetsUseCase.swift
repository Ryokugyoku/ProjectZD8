import Foundation
import ZD8Domain

/// 複数都道府県の交通規制データを直列に順次取り込み、全体進捗と結果を通知するユースケースです。
///
/// - 対象県は重複を除いて県コード昇順に並べ、1県ずつ `ImportRoadRegulationDatasetUseCase` で取り込みます。
/// - 一覧(`RoadRegulationCatalog`)が未取得の時は先頭で1回だけ取得し、`.catalogResolved` で通知した上で全県で共有します。
/// - 途中で1県が失敗しても、先行して有効化された版は保持したまま、失敗情報と残余県を含む結果を返して停止します。
/// - 消費側が流れを取り消した時は現在実行中の取り込みを取り消し、`waitUntilFinished` 完了を待ってから終了します。
nonisolated struct BatchImportRoadRegulationDatasetsUseCase: Sendable {
    /// 1県ずつ取り込むユースケース。
    private let importer: ImportRoadRegulationDatasetUseCase
    /// 一覧を取得するユースケース。
    private let catalogFetcher: FetchRoadRegulationCatalogUseCase
    /// 失敗の分類器。
    private let classifier = RoadRegulationImportErrorClassifier()

    /// 一括取り込みの事象の流れが知らせる出来事です。
    nonisolated enum Event: Equatable, Sendable {
        /// 先頭で配布の一覧を取得している。
        case fetchingCatalog
        /// 配布の一覧を取得した(呼び出し側の状態反映用)。
        case catalogResolved(RoadRegulationCatalog)
        /// 指定した県の取り込みを始めた。
        case prefectureStarted(JapanesePrefectureCode, completedCount: Int, totalCount: Int)
        /// 取り込み中の県の段階または進み具合が変わった。
        case prefectureProgress(JapanesePrefectureCode, RoadRegulationImportPhase)
        /// 1県の取り込みが完了し、版を有効にした。
        case prefectureCompleted(RoadRegulationDataset, completedCount: Int, totalCount: Int)
        /// 一括取り込みが終了した(全件完了・途中失敗・0件即完了)。
        case finished(Result)
    }

    /// 一括取り込みの部分失敗または一覧取得失敗の詳細です。
    nonisolated struct Failure: Equatable, Sendable {
        /// 失敗した県。先頭の一覧取得で失敗した時は `nil`。
        let prefecture: JapanesePrefectureCode?
        /// 分類済みの失敗理由。
        let error: RoadRegulationImportError
    }

    /// 一括取り込みの最終結果です。
    nonisolated struct Result: Equatable, Sendable {
        /// 今回の実行で有効化まで完了した版(完了順)。
        let completedDatasets: [RoadRegulationDataset]
        /// 失敗の詳細。全件成功または0件時は `nil`。
        let failure: Failure?
        /// 未完了のまま残った県コード(失敗した県自身と後続県、昇順)。
        let remainingPrefectures: [JapanesePrefectureCode]
        /// 取得済みまたは引き継いだ配布の一覧。
        let resolvedCatalog: RoadRegulationCatalog?

        /// すべて成功(または0件で完了)したかどうか。
        var isSucceeded: Bool {
            failure == nil && remainingPrefectures.isEmpty
        }
    }

    /// 一括取り込みの事象の流れと、裏のタスクの完了待機をまとめた値です。
    nonisolated struct Stream: Sendable {
        /// 進捗・完了・結果の事象の流れ。
        let events: AsyncThrowingStream<Event, any Error>
        /// 裏で動く一括取り込みタスクが(内側の後始末を含めて)完全に終わるまで待つ処理。
        let waitUntilFinished: @Sendable () async -> Void
    }

    /// 1県の取り込み結果の内部表現です。
    private enum SingleOutcome {
        /// 版の有効化まで完了した。
        case completed(RoadRegulationDataset)
        /// 分類済みの失敗で終わった。
        case failed(RoadRegulationImportError)
    }

    /// 単県取り込みと一覧取得のユースケースを受け取ります。
    ///
    /// 責務: 直列一括取り込みに必要な単県取り込み・一覧取得ユースケースを保持します。
    /// - Parameters:
    ///   - importer: 1県の取り込みユースケース。
    ///   - catalogFetcher: 配布一覧の取得ユースケース。
    init(
        importer: ImportRoadRegulationDatasetUseCase,
        catalogFetcher: FetchRoadRegulationCatalogUseCase
    ) {
        self.importer = importer
        self.catalogFetcher = catalogFetcher
    }

    /// 複数県の一括取り込みを始め、事象の流れと完了待機の組を返します。
    ///
    /// 責務: 対象県を正規化して裏の Task を起動し、取り消しの伝播と完全終了待機をつなぎます。
    /// - Parameters:
    ///   - prefectures: 取り込む対象県(重複・順不同可)。
    ///   - catalog: 確認済みの一覧。`nil` なら先頭で1回だけ取得します。
    /// - Returns: 一括取り込みの事象の流れと完了待機クロージャ。
    func start(
        for prefectures: [JapanesePrefectureCode],
        catalog: RoadRegulationCatalog?
    ) -> Stream {
        let targets = Self.normalizedTargets(from: prefectures)
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Event.self, throwing: (any Error).self)
        let task = Task {
            await run(targets: targets, catalog: catalog, continuation: continuation)
        }
        continuation.onTermination = { _ in task.cancel() }
        return Stream(
            events: stream,
            waitUntilFinished: { await task.value }
        )
    }

    /// 対象県から重複を除いて県コード昇順に並べます。
    ///
    /// 責務: 直列処理の順序を決定論的に固定します。
    /// - Parameter prefectures: 元の対象県配列。
    /// - Returns: 重複除去・昇順ソート済みの県コード配列。
    static func normalizedTargets(from prefectures: [JapanesePrefectureCode]) -> [JapanesePrefectureCode] {
        Array(Set(prefectures)).sorted()
    }

    /// メインスレッドの外で一括取り込みの手順を最後まで実行します。
    ///
    /// 責務: 空配列の即完了、先頭の一覧取得、各県の直列取り込み、途中失敗時の残余返却、取り消し時の中断を行います。
    /// - Parameters:
    ///   - targets: 正規化済みの対象県一覧。
    ///   - catalog: 確認済みの一覧。
    ///   - continuation: 事象の送り先。
    @concurrent
    private func run(
        targets: [JapanesePrefectureCode],
        catalog: RoadRegulationCatalog?,
        continuation: AsyncThrowingStream<Event, any Error>.Continuation
    ) async {
        guard !targets.isEmpty else {
            let emptyResult = Result(completedDatasets: [], failure: nil, remainingPrefectures: [], resolvedCatalog: catalog)
            finish(with: emptyResult, continuation: continuation)
            return
        }
        do {
            let resolvedCatalog = try await resolveCatalogIfNeeded(catalog: catalog, continuation: continuation)
            let result = try await executeSequentialImports(targets: targets, catalog: resolvedCatalog, continuation: continuation)
            finish(with: result, continuation: continuation)
        } catch is CancellationError {
            continuation.finish(throwing: CancellationError())
        } catch let error as RoadRegulationImportError {
            let failure = Failure(prefecture: nil, error: error)
            let result = Result(completedDatasets: [], failure: failure, remainingPrefectures: targets, resolvedCatalog: catalog)
            finish(with: result, continuation: continuation)
        } catch {
            let mapped = classifier.importError(for: error, fallback: .catalogUnavailable) ?? .catalogUnavailable
            let result = Result(
                completedDatasets: [],
                failure: Failure(prefecture: nil, error: mapped),
                remainingPrefectures: targets,
                resolvedCatalog: catalog
            )
            finish(with: result, continuation: continuation)
        }
    }

    /// 一覧が未取得であれば先頭で1回だけ取得し、取得結果を通知します。
    ///
    /// 責務: 渡された一覧があればそのまま返し、無ければ取得して `.catalogResolved` を流します。
    /// - Parameters:
    ///   - catalog: 呼び出し元から渡された一覧。
    ///   - continuation: 事象の送り先。
    /// - Returns: 全県で共有する配布の一覧。
    private func resolveCatalogIfNeeded(
        catalog: RoadRegulationCatalog?,
        continuation: AsyncThrowingStream<Event, any Error>.Continuation
    ) async throws -> RoadRegulationCatalog {
        if let catalog {
            return catalog
        }
        try Task.checkCancellation()
        continuation.yield(.fetchingCatalog)
        let fetched = try await catalogFetcher.execute()
        try Task.checkCancellation()
        continuation.yield(.catalogResolved(fetched))
        return fetched
    }

    /// 正規化済み対象県を先頭から1県ずつ直列に取り込みます。
    ///
    /// 責務: 完了県を蓄積しながら各県を実行し、途中失敗時は先行完了県を保った結果を返します。
    /// - Parameters:
    ///   - targets: 対象県配列。
    ///   - catalog: 全県で共有する配布の一覧。
    ///   - continuation: 事象の送り先。
    /// - Returns: 全県完了または途中失敗の一括結果。
    private func executeSequentialImports(
        targets: [JapanesePrefectureCode],
        catalog: RoadRegulationCatalog,
        continuation: AsyncThrowingStream<Event, any Error>.Continuation
    ) async throws -> Result {
        var completedDatasets: [RoadRegulationDataset] = []
        for (index, prefecture) in targets.enumerated() {
            try Task.checkCancellation()
            continuation.yield(.prefectureStarted(prefecture, completedCount: completedDatasets.count, totalCount: targets.count))
            let outcome = try await importSinglePrefecture(prefecture, catalog: catalog, continuation: continuation)
            switch outcome {
            case let .completed(dataset):
                completedDatasets.append(dataset)
                continuation.yield(.prefectureCompleted(dataset, completedCount: completedDatasets.count, totalCount: targets.count))
            case let .failed(error):
                return Result(
                    completedDatasets: completedDatasets,
                    failure: Failure(prefecture: prefecture, error: error),
                    remainingPrefectures: Array(targets[index...]),
                    resolvedCatalog: catalog
                )
            }
        }
        return Result(completedDatasets: completedDatasets, failure: nil, remainingPrefectures: [], resolvedCatalog: catalog)
    }

    /// 1県の取り込みを実行し、必ず裏タスクの完了(`waitUntilFinished`)を待ってから結果を返します。
    ///
    /// 責務: 単県ストリームの進捗を中継し、取り消し時は `CancellationError`、失敗時は分類済みエラーを返します。
    /// - Parameters:
    ///   - prefecture: 取り込む県。
    ///   - catalog: 共有する配布の一覧。
    ///   - continuation: 事象の送り先。
    /// - Returns: 単県の完了または分類済み失敗。
    private func importSinglePrefecture(
        _ prefecture: JapanesePrefectureCode,
        catalog: RoadRegulationCatalog,
        continuation: AsyncThrowingStream<Event, any Error>.Continuation
    ) async throws -> SingleOutcome {
        let execution = importer.start(for: prefecture, catalog: catalog)
        var completedDataset: RoadRegulationDataset?
        var importError: RoadRegulationImportError?
        var wasCancelled = false
        do {
            for try await event in execution.events {
                switch event {
                case let .progress(phase):
                    continuation.yield(.prefectureProgress(prefecture, phase))
                case let .completed(dataset):
                    completedDataset = dataset
                }
            }
        } catch {
            if error is CancellationError || Task.isCancelled {
                wasCancelled = true
            } else {
                importError = classifier.importError(for: error, fallback: .storageUnavailable) ?? .storageUnavailable
            }
        }
        await execution.waitUntilFinished()
        if wasCancelled || Task.isCancelled {
            throw CancellationError()
        }
        if let dataset = completedDataset {
            return .completed(dataset)
        }
        return .failed(importError ?? .storageUnavailable)
    }

    /// 一括結果を流してストリームを正常終了します。
    ///
    /// 責務: 最終結果イベントの送出とストリーム終端を1か所にまとめます。
    /// - Parameters:
    ///   - result: 一括取り込みの最終結果。
    ///   - continuation: 事象の送り先。
    private func finish(
        with result: Result,
        continuation: AsyncThrowingStream<Event, any Error>.Continuation
    ) {
        continuation.yield(.finished(result))
        continuation.finish()
    }
}
