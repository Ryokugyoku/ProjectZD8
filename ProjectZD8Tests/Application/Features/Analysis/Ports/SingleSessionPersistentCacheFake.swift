import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 単一セッション永続キャッシュテスト用のスレッドセーフな `AnalysisSessionCachePort` Fake です。
nonisolated final class SingleSessionPersistentCacheFake: AnalysisSessionCachePort, @unchecked Sendable {
    /// Fake 内部で保持する単一セッションキャッシュの 1 エントリです。
    struct StoredEntry: Equatable, Sendable {
        var payloadData: Data
        var accountIdentifier: String
        var schemaVersion: Int
        var cacheKeyDigest: String
    }

    private let lock = NSLock()
    private var entryMap: [ConnectionSessionID: StoredEntry] = [:]
    private var recordedLoadCalls: [(ConnectionSessionID, String, Int, String)] = []
    private var recordedSaveCalls: [(ConnectionSessionID, String, Int, String)] = []
    private var loadFailure: Error?
    private var saveFailure: Error?
    private var holdSave = false
    private var holdLoad = false
    private var finishedSave = false
    private var saveContinuations: [CheckedContinuation<Void, Never>] = []
    private var loadContinuations: [CheckedContinuation<Data?, Never>] = []

    var entries: [ConnectionSessionID: StoredEntry] {
        get { lock.withLock { entryMap } }
        set { lock.withLock { entryMap = newValue } }
    }
    var loadCalls: [(ConnectionSessionID, String, Int, String)] { lock.withLock { recordedLoadCalls } }
    var saveCalls: [(ConnectionSessionID, String, Int, String)] { lock.withLock { recordedSaveCalls } }
    var loadError: Error? {
        get { lock.withLock { loadFailure } }
        set { lock.withLock { loadFailure = newValue } }
    }
    var saveError: Error? {
        get { lock.withLock { saveFailure } }
        set { lock.withLock { saveFailure = newValue } }
    }
    var holdsSave: Bool {
        get { lock.withLock { holdSave } }
        set { lock.withLock { holdSave = newValue } }
    }
    var holdsLoad: Bool {
        get { lock.withLock { holdLoad } }
        set { lock.withLock { holdLoad = newValue } }
    }
    var didFinishSave: Bool { lock.withLock { finishedSave } }
    var isWaitingSave: Bool { lock.withLock { !saveContinuations.isEmpty } }
    var isWaitingLoad: Bool { lock.withLock { !loadContinuations.isEmpty } }

    /// 既存エントリのキー情報を維持したままペイロードバイト列のみを差し替えます。
    ///
    /// 責務: ダイジェスト一致後の破損 JSON 復号フォールバック検証用データを構築します。
    func corruptPayload(for sessionID: ConnectionSessionID, data: Data) {
        lock.withLock {
            entryMap[sessionID]?.payloadData = data
        }
    }

    func resumeSave() {
        let pending = lock.withLock {
            let items = saveContinuations
            saveContinuations.removeAll()
            return items
        }
        pending.forEach { $0.resume() }
    }

    func resumeLoad(with data: Data?) {
        let pending = lock.withLock {
            let items = loadContinuations
            loadContinuations.removeAll()
            return items
        }
        pending.forEach { $0.resume(returning: data) }
    }

    func loadWorkspaceSessions(
        for sessionIDs: [ConnectionSessionID], accountIdentifier: String, schemaVersion: Int
    ) async throws -> [ConnectionSessionID: AnalysisWorkspaceCachePayload] { [:] }

    func upsertWorkspaceSessions(
        _ sessions: [AnalysisWorkspaceCachePayload], accountIdentifier: String, schemaVersion: Int
    ) async throws {}

    func loadSingleSessionAnalysis(
        sessionID: ConnectionSessionID, accountIdentifier: String, schemaVersion: Int, expectedCacheKeyDigest: String
    ) async throws -> Data? {
        let (error, shouldHold, cached) = lock.withLock { () -> (Error?, Bool, Data?) in
            recordedLoadCalls.append((sessionID, accountIdentifier, schemaVersion, expectedCacheKeyDigest))
            guard let entry = entryMap[sessionID], entry.accountIdentifier == accountIdentifier else {
                return (loadFailure, holdLoad, nil)
            }
            guard entry.schemaVersion == schemaVersion, entry.cacheKeyDigest == expectedCacheKeyDigest else {
                entryMap.removeValue(forKey: sessionID)
                return (loadFailure, holdLoad, nil)
            }
            return (loadFailure, holdLoad, entry.payloadData)
        }
        if let error { throw error }
        if shouldHold {
            return await withCheckedContinuation { cont in
                lock.withLock { loadContinuations.append(cont) }
            }
        }
        return cached
    }

    func saveSingleSessionAnalysis(
        _ payloadData: Data, sessionID: ConnectionSessionID, accountIdentifier: String, schemaVersion: Int, cacheKeyDigest: String
    ) async throws {
        let shouldHold = lock.withLock { holdSave }
        if shouldHold {
            await withCheckedContinuation { cont in
                lock.withLock { saveContinuations.append(cont) }
            }
        }
        try lock.withLock {
            if let saveFailure { throw saveFailure }
            recordedSaveCalls.append((sessionID, accountIdentifier, schemaVersion, cacheKeyDigest))
            entryMap[sessionID] = StoredEntry(
                payloadData: payloadData,
                accountIdentifier: accountIdentifier,
                schemaVersion: schemaVersion,
                cacheKeyDigest: cacheKeyDigest
            )
            finishedSave = true
        }
    }

    func deleteCaches(for sessionIDs: [ConnectionSessionID], accountIdentifier: String) async throws {}
    func deleteAllCaches(for accountIdentifier: String) async throws {}
}
