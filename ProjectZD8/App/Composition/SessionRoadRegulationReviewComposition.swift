import Foundation
import ZD8Domain

/// 解析画面の交通規制の照合のモデルを、iOS と macOS で共有して組み立てます。
///
/// 判定は `RoadRegulationAssembly.makeEvaluation` のユースケース、利用日は版の一覧のユースケースに任せ、
/// それらを `RoadRegulationSessionReviewAdapter` で Analysis のポートへ写してモデルへ渡します。
@MainActor
enum SessionRoadRegulationReviewComposition {
    /// 解析画面の交通規制の照合のモデルを生成します。
    ///
    /// 責務: 位置の保存先・判定のユースケース・版の一覧のユースケースを作り、一括取得ポートおよび確認済み一覧参照と共に
    /// アダプターへ結び付けてモデルへ注入します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - rawLogs: 接続セッションの Raw ログの保存先(車速を読む)。
    ///   - repositoryFactory: 保存先の準備と、失敗時の診断・差し替えを行う部品。`nil` なら統合ログへ診断を残す既定の部品。
    ///   - batchImportPort: 解析画面からの一括取得要求を中継するポート。
    ///   - confirmedCatalog: メモリ上の確認済み配布一覧を返すクロージャ。
    /// - Returns: `idle` から始まる照合のモデル。アカウントは `accountIdentifierChanged`、段階は `readinessChanged` で受け取ります。
    static func makeModel(
        database: ApplicationDatabaseConnection,
        rawLogs: any ConnectionSessionRawLogRepository,
        repositoryFactory: ProductDatabaseRepositoryFactory? = nil,
        batchImportPort: (any SessionRoadRegulationBatchImportPort)? = nil,
        confirmedCatalog: @escaping @MainActor () -> RoadRegulationCatalog? = { nil }
    ) -> SessionRoadRegulationReviewModel {
        let factory = repositoryFactory ?? .init()
        let locations = factory.makeConnectionSessionLocationRepository(database: database)
        let evaluation = RoadRegulationAssembly.makeEvaluation(
            database: database,
            locations: locations,
            rawLogs: rawLogs,
            repositoryFactory: factory
        )
        let list = ListRoadRegulationDatasetsUseCase(datasets: factory.makeRoadRegulationDatasetRepository(database: database))
        let reviewPort = RoadRegulationSessionReviewAdapter(
            evaluate: { sessionID in try await evaluation.execute(sessionID: sessionID) },
            evaluateWithPrefectures: { sessionID in try await evaluation.executeWithPrefectures(sessionID: sessionID) },
            listDatasets: { try list.execute() },
            confirmedCatalog: confirmedCatalog,
            sourceURL: sourceURL()
        )
        return SessionRoadRegulationReviewModel(reviewPort: reviewPort, batchImportPort: batchImportPort)
    }

    /// 交通規制の設定モデルと解析照合モデルを生成し、データ変更通知と一括取得ポートで接続します。
    ///
    /// 責務: データセット更新時の再照合通知と、解析画面からの一括取得ポート・確認済み一覧参照を相互に接続します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - rawLogs: 接続セッションの Raw ログの保存先。
    ///   - datasetsDidChange: 有効な版が更新・削除された時の追加通知。
    /// - Returns: 接続済みの設定モデルと解析照合モデルの組。
    static func makeConnectedModels(
        database: ApplicationDatabaseConnection,
        rawLogs: any ConnectionSessionRawLogRepository,
        datasetsDidChange: @escaping @MainActor () -> Void = {}
    ) -> (settings: RoadRegulationSettingsModel, review: SessionRoadRegulationReviewModel) {
        weak var weakReview: SessionRoadRegulationReviewModel?
        let settings = RoadRegulationAssembly.makeSettingsModel(
            database: database,
            datasetsDidChange: {
                weakReview?.send(.regulationDatasetsChanged)
                datasetsDidChange()
            }
        )
        let review = makeModel(
            database: database,
            rawLogs: rawLogs,
            batchImportPort: RoadRegulationBatchImportAdapter(settingsModel: settings),
            confirmedCatalog: { [weak settings] in settings?.state.catalogStatus.catalog }
        )
        weakReview = review
        return (settings, review)
    }

    /// 交通規制データの配布ページの URL を返します。
    ///
    /// 責務: 出典の表示と同じ `RoadRegulationAttribution.sourceURLString` を URL にします(定数のため解釈は失敗しない)。
    /// - Returns: 配布ページの URL。
    private static func sourceURL() -> URL {
        guard let url = URL(string: RoadRegulationAttribution.sourceURLString) else {
            preconditionFailure("RoadRegulationAttribution.sourceURLString must be a valid URL")
        }
        return url
    }
}
