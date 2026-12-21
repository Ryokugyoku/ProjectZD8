import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 読込・保存の完了をテストから制御できる整備記録リポジトリ Fake です。
final class ControllableMaintenanceRepository: MaintenanceRecordRepository, @unchecked Sendable {
    private let lock = NSLock()
    var recordsByAccount: [String: [MaintenanceRecord]] {
        get { lock.withLock { storedRecords } }
        set { lock.withLock { storedRecords = newValue } }
    }
    var heldReadAccounts: Set<String> {
        get { lock.withLock { storedHeldReadAccounts } }
        set { lock.withLock { storedHeldReadAccounts = newValue } }
    }
    var holdsSave: Bool {
        get { lock.withLock { storedHoldsSave } }
        set { lock.withLock { storedHoldsSave = newValue } }
    }

    private var storedRecords: [String: [MaintenanceRecord]] = [:]
    private var storedHeldReadAccounts: Set<String> = []
    private var storedHoldsSave = false
    private var loadCountByAccount: [String: Int] = [:]
    private var readContinuations: [String: CheckedContinuation<[MaintenanceRecord], Error>] = [:]
    private var saveContinuation: CheckedContinuation<Void, Error>?

    var isWaitingSave: Bool { lock.withLock { saveContinuation != nil } }

    func isWaitingRead(for account: String) -> Bool {
        lock.withLock { readContinuations[account] != nil }
    }

    func loadCalls(for account: String) -> Int {
        lock.withLock { loadCountByAccount[account, default: 0] }
    }

    func resumeRead(for account: String, with result: Result<[MaintenanceRecord], Error>) {
        let continuation = lock.withLock { readContinuations.removeValue(forKey: account) }
        continuation?.resume(with: result)
    }

    func resumeSave(with result: Result<Void, Error>) {
        let continuation: CheckedContinuation<Void, Error>? = lock.withLock {
            storedHoldsSave = false
            let current = saveContinuation
            saveContinuation = nil
            return current
        }
        continuation?.resume(with: result)
    }

    func records(for accountIdentifier: String) async throws -> [MaintenanceRecord] {
        let shouldHold = lock.withLock { () -> Bool in
            loadCountByAccount[accountIdentifier, default: 0] += 1
            return storedHeldReadAccounts.contains(accountIdentifier)
        }
        if shouldHold {
            return try await withCheckedThrowingContinuation { continuation in
                lock.withLock { readContinuations[accountIdentifier] = continuation }
            }
        }
        return lock.withLock { storedRecords[accountIdentifier] ?? [] }
    }

    func save(_ record: MaintenanceRecord, for accountIdentifier: String) async throws {
        let shouldHold = lock.withLock { storedHoldsSave }
        if shouldHold {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock { saveContinuation = continuation }
            }
            return
        }
        lock.withLock {
            var current = storedRecords[accountIdentifier] ?? []
            current.removeAll { $0.id == record.id }
            current.append(record)
            storedRecords[accountIdentifier] = current
        }
    }

    func replaceAll(_ records: [MaintenanceRecord], for accountIdentifier: String) async throws {
        lock.withLock { storedRecords[accountIdentifier] = records }
    }
}

/// 遠隔整備ストアの取得を保留・再開できる Fake です。
@MainActor
final class ControllableMaintenanceRemoteStore: MaintenanceRemoteStore {
    var recordsByAccount: [String: [MaintenanceRecord]] = [:]
    var changeTagsByAccount: [String: String] = [:]
    var heldFetchAccounts: Set<String> = []
    var fetchError: Error?
    private(set) var fetchCountsByAccount: [String: Int] = [:]
    private var fetchContinuations: [String: CheckedContinuation<MaintenanceRemoteCatalogSnapshot, Error>] = [:]

    func fetchCount(for account: String) -> Int {
        fetchCountsByAccount[account, default: 0]
    }

    func isWaitingFetch(for account: String) -> Bool {
        fetchContinuations[account] != nil
    }

    func resumeFetch(for account: String, with result: Result<[MaintenanceRecord], Error>) {
        let mapped = result.map { MaintenanceRemoteCatalogSnapshot(records: $0, changeTag: changeTagsByAccount[account]) }
        fetchContinuations.removeValue(forKey: account)?.resume(with: mapped)
    }

    func fetchCatalog(for accountIdentifier: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        fetchCountsByAccount[accountIdentifier, default: 0] += 1
        if heldFetchAccounts.contains(accountIdentifier) {
            return try await withCheckedThrowingContinuation { continuation in
                fetchContinuations[accountIdentifier] = continuation
            }
        }
        if let fetchError { throw fetchError }
        return MaintenanceRemoteCatalogSnapshot(
            records: recordsByAccount[accountIdentifier] ?? [],
            changeTag: changeTagsByAccount[accountIdentifier]
        )
    }

    func saveCatalog(_ records: [MaintenanceRecord], expectedChangeTag _: String?, for accountIdentifier: String) async throws {
        recordsByAccount[accountIdentifier] = records
        changeTagsByAccount[accountIdentifier] = UUID().uuidString
    }
}

/// 整備写真の非同期取込を URL 指定または FIFO で制御できる Fake です。
@MainActor
final class ControllableMaintenancePhotoImporter: MaintenancePhotoImportPort {
    var holds = false
    private var continuations: [(url: URL, continuation: CheckedContinuation<Data, Error>)] = []
    var pendingCount: Int { continuations.count }

    /// 最古の保留中リクエストを再開します。
    ///
    /// 責務: 先頭に積まれた写真取込待機をテスト指定の結果で完了させます。
    func resumeOldest(with result: Result<Data, Error>) {
        guard !continuations.isEmpty else { return }
        continuations.removeFirst().continuation.resume(with: result)
    }

    /// 指定 URL に一致する保留中リクエストを再開します。
    ///
    /// 責務: 後続取込を先に完了させ、キャンセル済み先行取込の遅延完了を再現できるようにします。
    func resume(at url: URL, with result: Result<Data, Error>) {
        guard let index = continuations.firstIndex(where: { $0.url == url }) else { return }
        continuations.remove(at: index).continuation.resume(with: result)
    }

    func importPhoto(at url: URL) async throws -> Data {
        if holds {
            return try await withCheckedThrowingContinuation { continuation in
                continuations.append((url, continuation))
            }
        }
        return Data([0x01, 0x02])
    }
}
