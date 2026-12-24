import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionLoadSummaryFlowTests` で使用するセッション保存先フェイクです。
final class LoadSummaryFlowSessionRepositoryFake: ConnectionSessionRepository {
    private var storage: [ConnectionSessionID: ConnectionSession] = [:]
    private(set) var saveLoadSummaryCallCount = 0

    /// セッションを保存します。
    ///
    /// 責務: メモリ内ストレージへセッションを登録・更新します。
    func save(_ session: ConnectionSession) throws {
        storage[session.id] = session
    }

    /// 指定アカウントのセッション一覧を返します。
    ///
    /// 責務: 所有アカウントが一致するセッションを返します。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        storage.values.filter { $0.accountIdentifier == accountIdentifier }
    }

    /// 終了済み未集計セッションの負荷要約を保存します。
    ///
    /// 責務: 所有者・終了済み・未集計の条件を満たす場合のみ負荷要約を反映し、呼出回数を記録します。
    func saveAcquisitionLoadSummary(
        _ summary: ConnectionSessionAcquisitionLoadSummary,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession? {
        saveLoadSummaryCallCount += 1
        guard var target = storage[sessionID],
              target.accountIdentifier == accountIdentifier,
              target.endedAt != nil,
              target.acquisitionLoadSummary == nil else {
            return nil
        }
        target.acquisitionLoadSummary = summary
        storage[sessionID] = target
        return target
    }
}

/// `ConnectionSessionLoadSummaryFlowTests` で使用する取得マニフェスト読取フェイクです。
final class LoadSummaryFlowAcquisitionRepositoryFake: ConnectionSessionAcquisitionRepository, @unchecked Sendable {
    var manifests: [ConnectionSessionID: ConnectionSessionAcquisitionManifest] = [:]
    private let gate: LoadSummaryFlowGate?

    /// ゲート付きまたは同期読取のフェイクを生成します。
    ///
    /// 責務: キャンセル試験用のブロッキングゲートを任意で接続します。
    init(gate: LoadSummaryFlowGate? = nil) {
        self.gate = gate
    }

    func saveStartOnce(manifest: ConnectionSessionAcquisitionManifest, startedAt: Date, for sessionID: ConnectionSessionID) throws {}
    func appendEnd(at endedAt: Date, reason: ConnectionSessionEndReason, for sessionID: ConnectionSessionID) throws {}
    func boundaryEvidence(for sessionID: ConnectionSessionID) throws -> [AcquisitionRawBoundaryEvidence] { [] }

    /// 指定セッションのマニフェストを返します。
    ///
    /// 責務: ゲート待機後に登録済みマニフェストを返し、不在時は `.notFound` を投げます。
    func manifest(for sessionID: ConnectionSessionID) throws -> ConnectionSessionAcquisitionManifest {
        gate?.waitBlocking(for: sessionID)
        guard let manifest = manifests[sessionID] else {
            throw ConnectionSessionAcquisitionRepositoryError.notFound
        }
        return manifest
    }
}

/// `ConnectionSessionLoadSummaryFlowTests` で使用する取得バッチ読取フェイクです。
final class LoadSummaryFlowBatchRepositoryFake: ConnectionSessionAcquisitionBatchRepository, @unchecked Sendable {
    var batchesBySession: [ConnectionSessionID: [AcquisitionBatchEvidence]] = [:]

    func beginBatch(_ evidence: AcquisitionBatchEvidence, for sessionID: ConnectionSessionID) throws {}
    func markRequestDispatchBegun(requestOrdinal: Int, in batchIdentity: AcquisitionBatchIdentity, for sessionID: ConnectionSessionID) throws {}
    func saveRespondedRequest(
        observation: OBDRawResponseObservation,
        valueOutcome: PIDRequestValueOutcome,
        elapsedNanoseconds: UInt64,
        reasonCode: String?,
        requestOrdinal: Int,
        in batchIdentity: AcquisitionBatchIdentity,
        for sessionID: ConnectionSessionID
    ) throws -> PIDRequestEvidence {
        fatalError("unused")
    }
    func saveNonRespondedRequest(
        outcome: PIDRequestTransportOutcome,
        elapsedNanoseconds: UInt64?,
        reasonCode: String?,
        requestOrdinal: Int,
        in batchIdentity: AcquisitionBatchIdentity,
        for sessionID: ConnectionSessionID
    ) throws -> PIDRequestEvidence {
        fatalError("unused")
    }
    func finishBatch(_ evidence: AcquisitionBatchEvidence, for sessionID: ConnectionSessionID) throws {}

    /// 指定セッションのバッチ一覧を返します。
    ///
    /// 責務: 事前登録されたバッチ配列（未登録時は空配列）を返します。
    func batches(for sessionID: ConnectionSessionID) throws -> [AcquisitionBatchEvidence] {
        batchesBySession[sessionID] ?? []
    }
}

/// バックグラウンド読取の到達・解放を制御するテスト同期ゲートです。
final class LoadSummaryFlowGate: @unchecked Sendable {
    private let lock = NSLock()
    private var parked: Set<ConnectionSessionID> = []
    private var semaphores: [ConnectionSessionID: DispatchSemaphore] = [:]

    /// 対象セッションの読取スレッドを解放まで待機させます。
    ///
    /// 責務: セッション単位のセマフォを登録し、外部から `release` されるまでブロックします。
    func waitBlocking(for id: ConnectionSessionID) {
        let semaphore = DispatchSemaphore(value: 0)
        lock.lock()
        parked.insert(id)
        semaphores[id] = semaphore
        lock.unlock()
        semaphore.wait()
    }

    /// 対象セッションがゲートへ到達するまで待ちます。
    ///
    /// 責務: バックグラウンド処理が読取点に到達したことを確認します。
    @MainActor
    func waitUntilParked(_ id: ConnectionSessionID) async {
        await LocationRecordingBoundedWaiter.waitUntil("manifest読取待機") {
            lock.lock()
            let isParked = parked.contains(id)
            lock.unlock()
            return isParked
        }
    }

    /// 対象セッションの待機を解放します。
    ///
    /// 責務: 待機中のセマフォへシグナルを送ります。
    func release(_ id: ConnectionSessionID) {
        lock.lock()
        let sem = semaphores.removeValue(forKey: id)
        lock.unlock()
        sem?.signal()
    }

    /// 全セッションの待機を解放します。
    ///
    /// 責務: テスト終了時に残存する全セマフォを確実に解放します。
    func releaseAll() {
        lock.lock()
        let sems = Array(semaphores.values)
        semaphores.removeAll()
        lock.unlock()
        sems.forEach { $0.signal() }
    }
}
