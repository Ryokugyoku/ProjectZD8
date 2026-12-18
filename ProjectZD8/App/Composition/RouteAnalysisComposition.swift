/// 解析画面の走行ルート(色分けとグラフ連動)のモデルを、iOS と macOS で共有して組み立てます。
///
/// 軌跡の取得と復元は段階2の `ConnectionSessionLocationTrackSyncComposition.makeLoadUseCase(database:)` に任せ、
/// LogHistory の判定を Analysis のポートへ写す `RouteAnalysisTrackAdapter` を通してモデルへ渡します。
@MainActor
enum RouteAnalysisComposition {
    /// 解析画面の走行ルートのモデルを生成します。
    ///
    /// 責務: 軌跡の取得のユースケースを読み込みの closure としてアダプターへ結び付け、そのアダプターと環境ポートをモデルへ注入します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - environmentPort: 走行環境データを読み込むポート。省略時は `nil`。
    /// - Returns: `idle` から始まる解析の走行ルートのモデル。アカウントは `accountIdentifierChanged` で受け取ります。
    static func makeModel(
        database: ApplicationDatabaseConnection,
        environmentPort: (any SessionEnvironmentWeatherPort)? = nil
    ) -> RouteAnalysisModel {
        let loadTrack = ConnectionSessionLocationTrackSyncComposition.makeLoadUseCase(database: database)
        let trackPort = RouteAnalysisTrackAdapter(
            load: { sessionID, accountIdentifier in
                try await loadTrack.execute(sessionID: sessionID, accountIdentifier: accountIdentifier)
            }
        )
        return RouteAnalysisModel(trackPort: trackPort, environmentPort: environmentPort)
    }
}
