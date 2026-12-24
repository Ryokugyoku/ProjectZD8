import Foundation
import ZD8Domain

/// 終了確定セッションの実測取得負荷要約をバックグラウンド算出・保存する `ConnectionSessionLoadSummaryFlow` を組み立てます。
@MainActor
enum ConnectionSessionLoadSummaryComposition {
    /// 共有ストレージと定義保存先・履歴モデルを結び付けた負荷要約フローを生成します。
    ///
    /// 責務: iOS / macOS 共通で終了後負荷要約の取得・計算・ローカル保存・履歴更新通知を組み立てます。
    /// - Parameters:
    ///   - storage: セッション・マニフェスト・バッチ証拠の保存先一式。
    ///   - definitionRepository: PID定義の参照先。
    ///   - history: ローカル保存完了時に部分反映を受け取る履歴モデル。
    /// - Returns: 組み立て済みの `ConnectionSessionLoadSummaryFlow`。
    static func makeFlow(
        storage: ConnectionSessionStorageDependencies,
        definitionRepository: any OBDPIDDefinitionRepository,
        history: ConnectionHistoryModel
    ) -> ConnectionSessionLoadSummaryFlow {
        ConnectionSessionLoadSummaryFlow(
            sessionRepository: storage.sessions,
            acquisitionRepository: storage.acquisition,
            batchRepository: storage.acquisition,
            definitionRepository: definitionRepository,
            onSummaryComputed: { [weak history] updated in
                history?.send(.sessionAcquisitionLoadSummaryUpdated(updated))
            }
        )
    }
}
