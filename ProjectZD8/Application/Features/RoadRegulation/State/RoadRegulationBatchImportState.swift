import Foundation
import ZD8Domain

/// 複数都道府県の交通規制データ一括取り込みの進行状態と、状態遷移・対象県分類の規則です(SwiftUI に依存しない純粋型)。
///
/// - 対象県は重複を除いて県コード昇順で直列に取り込みます。
/// - `isActive` は取り込み進行中だけでなく中止後の実タスク・掃除完了待機中(`.cancelling`)も含めて `true` を返し、
///   単県取り込み・削除・`PurgeRoadRegulationLeftoversUseCase` との競合を防ぎます。
/// - 一部県で失敗した場合は先行完了済み県を `completedPrefectures` に保ち、失敗県自身と後続県を `remainingPrefectures` へ残します。
nonisolated struct RoadRegulationBatchImportState: Equatable, Sendable {
    /// 一括取り込みの現在の位相です。
    nonisolated enum Phase: Equatable, Sendable {
        /// 待機中。
        case idle
        /// 先頭で配布の一覧を取得中。
        case fetchingCatalog
        /// 指定した県を取り込み中(単県の段階つき)。
        case importing(prefecture: JapanesePrefectureCode, detail: RoadRegulationImportPhase)
        /// 中止要求を受け付け、裏タスクと一時ファイル掃除の完了を待機中。
        case cancelling
        /// 一覧取得または途中県で失敗し、完了済み県を保持して停止中。
        case partiallyFailed(failedPrefecture: JapanesePrefectureCode?, error: RoadRegulationImportError)
        /// 対象県の取り込みがすべて完了した直後。
        case completed(completedCount: Int)

        /// 一覧取得または県の取り込みを進行中かどうか。
        var isRunning: Bool {
            switch self {
            case .fetchingCatalog, .importing:
                return true
            case .idle, .cancelling, .partiallyFailed, .completed:
                return false
            }
        }

        /// 排他ガードが必要な実行中状態(進行中または中止・掃除待機中)かどうか。
        var isActive: Bool {
            isRunning || self == .cancelling
        }

        /// 部分失敗(または先頭一覧取得失敗)で停止中かどうか。
        var isPartiallyFailed: Bool {
            if case .partiallyFailed = self { return true }
            return false
        }
    }

    /// 検出した通過県から未取得県と要更新県を分類した結果です。
    nonisolated struct PrefectureClassification: Equatable, Sendable {
        /// 端末に有効な版が無い未取得の通過県(県コード昇順)。
        let missing: [JapanesePrefectureCode]
        /// 端末に版はあるが、確認済み一覧と公開の印が異なる要更新の通過県(県コード昇順)。
        let outdated: [JapanesePrefectureCode]

        /// 取得または更新の対象となるすべての県(重複除去・県コード昇順)。
        var allTargets: [JapanesePrefectureCode] {
            Array(Set(missing + outdated)).sorted()
        }

        /// 案内対象(未取得または要更新)が1件以上あるかどうか。
        var hasTargets: Bool {
            !missing.isEmpty || !outdated.isEmpty
        }
    }

    /// 待機中の初期状態。
    static let idle = RoadRegulationBatchImportState()

    /// 現在の位相。
    var phase: Phase = .idle
    /// 今回の一括取り込みで対象とした県(昇順)。
    var targetPrefectures: [JapanesePrefectureCode] = []
    /// 今回の一括取り込みで有効化まで完了した県。
    var completedPrefectures: [JapanesePrefectureCode] = []
    /// 残りの未完了県(失敗時は失敗県自身と後続県)。
    var remainingPrefectures: [JapanesePrefectureCode] = []

    /// 一括取り込みが進行中かどうか。
    var isRunning: Bool {
        phase.isRunning
    }

    /// 排他制御(単県操作・掃除のブロック)が必要な状態かどうか。
    var isActive: Bool {
        phase.isActive
    }

    /// 対象県の総数。
    var totalCount: Int {
        targetPrefectures.count
    }

    /// 完了済みの県数。
    var completedCount: Int {
        completedPrefectures.count
    }

    /// 現在処理中の番号(1始まり)。待機中や0件時は0。
    var currentStepNumber: Int {
        guard totalCount > 0, isRunning else { return 0 }
        return min(completedCount + 1, totalCount)
    }

    /// 現在取り込み中の県。取り込み中でなければ `nil`。
    var currentPrefecture: JapanesePrefectureCode? {
        guard case let .importing(prefecture, _) = phase else { return nil }
        return prefecture
    }

    /// 現在取り込み中の県の詳細段階。取り込み中でなければ `nil`。
    var currentImportPhase: RoadRegulationImportPhase? {
        guard case let .importing(_, detail) = phase else { return nil }
        return detail
    }

    /// 失敗した県。失敗停止中でないか、先頭一覧取得失敗の時は `nil`。
    var failedPrefecture: JapanesePrefectureCode? {
        guard case let .partiallyFailed(prefecture, _) = phase else { return nil }
        return prefecture
    }

    /// 失敗停止時のエラー。失敗停止中でなければ `nil`。
    var failureError: RoadRegulationImportError? {
        guard case let .partiallyFailed(_, error) = phase else { return nil }
        return error
    }

    /// 「残りを再試行」または「再試行」を実行できるか。
    var canRetry: Bool {
        phase.isPartiallyFailed && !remainingPrefectures.isEmpty
    }

    /// 今回のバッチで1県以上の成功をすでに保持しているか。
    var hasPartialSuccess: Bool {
        !completedPrefectures.isEmpty
    }

    /// バッチ全体の進み具合(0...1)。
    var overallProgress: Double {
        guard totalCount > 0 else {
            return if case .completed = phase { 1 } else { 0 }
        }
        switch phase {
        case .idle, .fetchingCatalog:
            return 0
        case let .importing(_, detail):
            let single = RoadRegulationImportProgressFraction().fraction(of: detail) ?? 0
            let raw = (Double(completedCount) + single) / Double(totalCount)
            return min(1, max(0, raw))
        case .cancelling, .partiallyFailed:
            return min(1, max(0, Double(completedCount) / Double(totalCount)))
        case .completed:
            return 1
        }
    }

    /// 一括取り込みを開始できる状態であれば対象県を正規化して進行中へ遷移します。
    ///
    /// 責務: すでに実行中または対象が0件の時は開始せず、開始可能な時だけ状態を初期化して正規化済み対象県を返します。
    /// - Parameters:
    ///   - prefectures: 取り込む対象県。
    ///   - needsCatalogFetch: 先頭で一覧取得が必要かどうか。
    /// - Returns: 正規化済みの対象県配列。開始しなかった時は空配列。
    mutating func begin(
        prefectures: [JapanesePrefectureCode],
        needsCatalogFetch: Bool
    ) -> [JapanesePrefectureCode] {
        guard !isActive else { return [] }
        let targets = BatchImportRoadRegulationDatasetsUseCase.normalizedTargets(from: prefectures)
        guard !targets.isEmpty else { return [] }
        targetPrefectures = targets
        completedPrefectures = []
        remainingPrefectures = targets
        phase = needsCatalogFetch ? .fetchingCatalog : .importing(prefecture: targets[0], detail: .preparing)
        return targets
    }

    /// `BatchImportRoadRegulationDatasetsUseCase` の事象を状態へ反映します。
    ///
    /// 責務: 一覧取得・県開始・単県進捗・県完了・終了結果の各事象に応じて位相と完了・残余県を更新します。
    /// - Parameter event: ユースケースから届いた事象。
    mutating func apply(_ event: BatchImportRoadRegulationDatasetsUseCase.Event) {
        switch event {
        case .fetchingCatalog:
            phase = .fetchingCatalog
        case .catalogResolved:
            break
        case let .prefectureStarted(prefecture, _, _):
            phase = .importing(prefecture: prefecture, detail: .preparing)
        case let .prefectureProgress(prefecture, detail):
            phase = .importing(prefecture: prefecture, detail: detail)
        case let .prefectureCompleted(dataset, _, _):
            if !completedPrefectures.contains(dataset.prefecture) {
                completedPrefectures.append(dataset.prefecture)
            }
            remainingPrefectures.removeAll { $0 == dataset.prefecture }
        case let .finished(result):
            applyFinished(result)
        }
    }

    /// 中止処理の開始(実タスクと掃除の完了待ち)を反映します。
    ///
    /// 責務: 進行中から `.cancelling` へ移し、掃除完了まで後続操作を排他ブロックできる状態にします。
    mutating func beginCancellation() {
        guard isRunning else { return }
        phase = .cancelling
    }

    /// 中止と一時ファイル掃除の完了を反映し、待機状態へ戻します。
    ///
    /// 責務: 取り消し・掃除の後処理完了後に状態を初期の `.idle` へ戻します。
    mutating func finishCancellation() {
        self = .idle
    }

    /// 完了通知または失敗表示を閉じて待機状態へ戻します。
    ///
    /// 責務: 実行中でない時だけ、表示中の結果・エラーを消して `.idle` にします。
    mutating func dismissResult() {
        guard !isActive else { return }
        self = .idle
    }

    /// 端末内の有効な版と確認済み一覧から、更新がある県を県コード昇順で返します。
    ///
    /// 責務: 一覧の `publicationStamp` と手元の版を比較し、設定画面の一括更新・解析画面の要更新判定に共通する対象県を求めます。
    /// - Parameters:
    ///   - datasets: 端末内の有効な版一覧。
    ///   - catalog: 確認済みの配布一覧。未確認なら `nil`(空配列を返します)。
    /// - Returns: 更新がある県コード配列(重複なし・昇順)。
    static func updatablePrefectures(
        from datasets: [RoadRegulationDataset],
        catalog: RoadRegulationCatalog?
    ) -> [JapanesePrefectureCode] {
        guard let catalog else { return [] }
        let byPrefecture = Dictionary(datasets.map { ($0.prefecture, $0) }, uniquingKeysWith: { _, last in last })
        return byPrefecture.values
            .filter { dataset in
                guard let stamp = catalog.entry(for: dataset.prefecture)?.publicationStamp else { return false }
                return stamp != dataset.publicationStamp
            }
            .map(\.prefecture)
            .sorted()
    }

    /// 通過県集合・手元の有効な版・確認済み一覧から、未取得県と要更新県を分類します。
    ///
    /// 責務: 通過県のうち端末に無い県を `missing`、確認済み一覧と公開の印が違う県を `outdated` として昇順で返します。
    /// - Parameters:
    ///   - detected: 走行軌跡から検出された通過県集合。
    ///   - datasets: 端末内の有効な版一覧。
    ///   - catalog: 確認済みの配布一覧。未確認・オフライン時は `nil`(この場合 `outdated` は空になります)。
    /// - Returns: 未取得県と要更新県の分類結果。
    static func classifyPrefectures(
        detected: Set<JapanesePrefectureCode>,
        datasets: [RoadRegulationDataset],
        catalog: RoadRegulationCatalog?
    ) -> PrefectureClassification {
        let existing = Set(datasets.map(\.prefecture))
        let updatable = Set(updatablePrefectures(from: datasets, catalog: catalog))
        let missing = detected.subtracting(existing).sorted()
        let outdated = detected.intersection(existing).intersection(updatable).sorted()
        return PrefectureClassification(missing: missing, outdated: outdated)
    }

    /// 一括終了イベントの結果を状態へ反映します。
    ///
    /// 責務: 失敗があれば残余県と失敗情報を記録し、すべて完了していれば `.completed` へ遷移させます。
    /// - Parameter result: 一括取り込みの最終結果。
    private mutating func applyFinished(_ result: BatchImportRoadRegulationDatasetsUseCase.Result) {
        if let failure = result.failure {
            remainingPrefectures = result.remainingPrefectures
            phase = .partiallyFailed(failedPrefecture: failure.prefecture, error: failure.error)
            return
        }
        remainingPrefectures = []
        phase = .completed(completedCount: completedPrefectures.count)
    }
}
