import Foundation
import ZD8Domain

/// セッション詳細画面の取得負荷要約をRawログから遅延推定・保存するモデル一式を組み立てます。
@MainActor
enum ConnectionSessionAcquisitionLoadComposition {
    /// 共有ストレージと定義・車両保存先から遅延負荷推定ユースケースを生成します。
    ///
    /// 責務: iOS / macOS 共通でRawログベースの取得負荷推定と先勝ち保存を行うユースケースを構築します。
    /// - Parameters:
    ///   - storage: セッションとRawログの保存先一式。
    ///   - definitionRepository: PID定義の参照先。
    ///   - vehicleRepository: 車両型式コード引当て用の車両リポジトリ（任意）。
    /// - Returns: 組み立て済みの `ComputeConnectionSessionAcquisitionLoadSummaryUseCase`。
    static func makeUseCase(
        storage: ConnectionSessionStorageDependencies,
        definitionRepository: any OBDPIDDefinitionRepository,
        vehicleRepository: (any VehicleRepository)? = nil
    ) -> ComputeConnectionSessionAcquisitionLoadSummaryUseCase {
        ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage.sessions,
            rawLogRepository: storage.sessions,
            definitionRepository: definitionRepository,
            vehicleRepository: vehicleRepository
        )
    }

    /// 共有ストレージと履歴モデルを結び付けた詳細画面向け遅延負荷推定モデルを生成します。
    ///
    /// 責務: 詳細画面表示時の遅延推定実行と完了後の履歴一覧非破壊反映を組み立て、`ApplicationRootAssembly` の肥大化を防ぎます。
    /// - Parameters:
    ///   - storage: セッションとRawログの保存先一式。
    ///   - definitionRepository: PID定義の参照先。
    ///   - vehicleRepository: 車両型式コード引当て用の車両リポジトリ（任意）。
    ///   - history: ローカル保存完了時に部分反映を受け取る履歴モデル。
    /// - Returns: 組み立て済みの `ConnectionSessionAcquisitionLoadModel`。
    static func makeModel(
        storage: ConnectionSessionStorageDependencies,
        definitionRepository: any OBDPIDDefinitionRepository,
        vehicleRepository: (any VehicleRepository)? = nil,
        history: ConnectionHistoryModel
    ) -> ConnectionSessionAcquisitionLoadModel {
        let useCase = makeUseCase(
            storage: storage,
            definitionRepository: definitionRepository,
            vehicleRepository: vehicleRepository
        )
        return ConnectionSessionAcquisitionLoadModel(
            computeSummary: { session in
                try await useCase.execute(for: session)
            },
            onSummaryComputed: { [weak history] updated in
                history?.send(.sessionAcquisitionLoadSummaryUpdated(updated))
            }
        )
    }

    /// テストや未初期化ルートモデル向けに利用不能境界ベースのフォールバックモデルを生成します。
    ///
    /// 責務: `ApplicationRootModels` 既定引数等で利用不能リポジトリ構成の安全なフォールバックを提供します。
    /// - Returns: 利用不能リポジトリを注入した `ConnectionSessionAcquisitionLoadModel`。
    static func makeFallbackModel() -> ConnectionSessionAcquisitionLoadModel {
        let unavailableSessionRepo = UnavailableConnectionSessionRepository()
        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: unavailableSessionRepo,
            rawLogRepository: unavailableSessionRepo,
            definitionRepository: UnavailableOBDPIDDefinitionRepository(),
            vehicleRepository: UnavailableVehicleRepository()
        )
        return ConnectionSessionAcquisitionLoadModel(
            computeSummary: { session in
                try await useCase.execute(for: session)
            }
        )
    }
}
