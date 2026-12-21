import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `RoadRegulationDatasetRepositorySpy` へ `purge` 単位の停止ゲートと実行イベントログを差し込む検証用プロキシです。
nonisolated final class RoadRegulationSettingsPhase6RepositoryProxy: RoadRegulationDatasetRepository, @unchecked Sendable {
    /// 発生したイベント種別です。
    nonisolated enum Event: Equatable, Sendable {
        case beginImport(JapanesePrefectureCode)
        case discard
        case purgeStarted(Int)
        case purgeFinished(Int)
        case retire(JapanesePrefectureCode)
    }

    /// 委譲先の Spy です。
    let base: RoadRegulationDatasetRepositorySpy
    /// ロックです。
    private let lock = NSLock()
    /// `purge` 呼び出し回数（1始まり）ごとに使用するゲートです。
    private var purgeGates: [Int: RoadRegulationTestGate] = [:]
    /// `purge` の累計呼び出し回数です。
    private var storedPurgeCallCount = 0
    /// イベント履歴です。
    private var storedEvents: [Event] = []

    /// 委譲先の Spy を指定して生成します。
    ///
    /// 責務: 既存の `RoadRegulationDatasetRepositorySpy` の動作を保ったまま `purge` 待機と順序観測を追加します。
    init(base: RoadRegulationDatasetRepositorySpy) {
        self.base = base
    }

    /// 指定回目（1始まり）の `purgeInactiveDatasets()` で待機するゲートを設定します。
    ///
    /// 責務: 複数回の掃除処理を個別に停止・再開できるようにします。
    func setPurgeGate(_ gate: RoadRegulationTestGate, forCall callNumber: Int) {
        lock.withLock { purgeGates[callNumber] = gate }
    }

    /// 記録されたイベント一覧を返します。
    var events: [Event] { lock.withLock { storedEvents } }

    /// 有効な版を返します。
    ///
    /// 責務: 委譲先の `activeDatasets()` を呼びます。
    func activeDatasets() throws -> [RoadRegulationDataset] {
        try base.activeDatasets()
    }

    /// 取り込み開始を記録して委譲します。
    ///
    /// 責務: 開始イベントを記録して `beginImport` を委譲します。
    func beginImport(_ draft: RoadRegulationDatasetDraft) throws -> RoadRegulationDatasetID {
        lock.withLock { storedEvents.append(.beginImport(draft.prefecture)) }
        return try base.beginImport(draft)
    }

    /// 規制の追加を委譲します。
    ///
    /// 責務: `appendRegulations` を委譲します。
    func appendRegulations(_ batch: [RoadRegulationIndexedDraft], to datasetID: RoadRegulationDatasetID) throws -> Int {
        try base.appendRegulations(batch, to: datasetID)
    }

    /// 版の有効化を委譲します。
    ///
    /// 責務: `activate` を委譲します。
    func activate(
        _ datasetID: RoadRegulationDatasetID,
        summary: RoadRegulationImportSummary,
        activatedAt: Date
    ) throws -> RoadRegulationDataset {
        try base.activate(datasetID, summary: summary, activatedAt: activatedAt)
    }

    /// 版の破棄を記録して委譲します。
    ///
    /// 責務: 破棄イベントを記録して `discard` を委譲します。
    func discard(_ datasetID: RoadRegulationDatasetID) throws {
        lock.withLock { storedEvents.append(.discard) }
        try base.discard(datasetID)
    }

    /// 県の退役を記録して委譲します。
    ///
    /// 責務: 退役イベントを記録して `retireActiveDataset` を委譲します。
    func retireActiveDataset(for prefecture: JapanesePrefectureCode) throws -> Bool {
        lock.withLock { storedEvents.append(.retire(prefecture)) }
        return try base.retireActiveDataset(for: prefecture)
    }

    /// 掃除開始・ゲート待機・実行・完了を順に記録します。
    ///
    /// 責務: 呼び出し番号に対応するゲートが開くまで同期停止し、直列化検証を可能にします。
    func purgeInactiveDatasets() throws {
        let (callNumber, gate) = lock.withLock { () -> (Int, RoadRegulationTestGate?) in
            storedPurgeCallCount += 1
            storedEvents.append(.purgeStarted(storedPurgeCallCount))
            return (storedPurgeCallCount, purgeGates[storedPurgeCallCount])
        }
        try gate?.waitSync()
        try base.purgeInactiveDatasets()
        lock.withLock { storedEvents.append(.purgeFinished(callNumber)) }
    }
}
