import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceModel` のテストで使う、保存先の代替です。
///
/// 責務: 保存した記録と回数を記録し、指定された時は保存を失敗させます。
nonisolated final class MaintenanceModelRepositoryFake: MaintenanceRecordRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [MaintenanceRecord]
    private var failing = false
    private var saves: [MaintenanceRecord] = []

    /// 初期の端末内記録を保持します。
    init(records: [MaintenanceRecord] = []) {
        self.records = records
    }

    /// `save` を失敗させるかを切り替えます。
    func setSaveFailing(_ value: Bool) {
        lock.withLock { failing = value }
    }

    /// `save` で渡された記録を順に返します。
    var savedRecords: [MaintenanceRecord] { lock.withLock { saves } }

    /// 現在保持している記録を返します。
    var storedRecords: [MaintenanceRecord] { lock.withLock { records } }

    func records(for _: String) async throws -> [MaintenanceRecord] { storedRecords }

    func save(_ record: MaintenanceRecord, for _: String) async throws {
        try lock.withLock {
            if failing { throw CocoaError(.fileWriteUnknown) }
            saves.append(record)
            records.removeAll { $0.id == record.id }
            records.append(record)
        }
    }

    func replaceAll(_ newRecords: [MaintenanceRecord], for _: String) async throws {
        lock.withLock { records = newRecords }
    }
}

/// `MaintenanceModel` のテストで使う、遠隔保存先の代替です。
@MainActor
final class MaintenanceModelRemoteFake: MaintenanceRemoteStore {
    /// 現在保持する遠隔記録です。
    var storedRecords: [MaintenanceRecord] = []
    /// 現在の変更タグです。
    var changeTag: String?

    func fetchCatalog(for _: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        MaintenanceRemoteCatalogSnapshot(records: storedRecords, changeTag: changeTag)
    }

    func saveCatalog(_ records: [MaintenanceRecord], expectedChangeTag _: String?, for _: String) async throws {
        storedRecords = records
        changeTag = UUID().uuidString
    }
}

/// `MaintenanceModel` のテストで使う、写真取り込みの代替です。
struct MaintenanceModelPhotoImporterFake: MaintenancePhotoImportPort {
    func importPhoto(at _: URL) async throws -> Data { Data([1, 2, 3]) }
}

/// `MaintenanceModel` と代替の保存先をまとめたテスト用の入れ物です。
@MainActor
struct MaintenanceModelHarness {
    typealias F = MaintenanceTestFixtures

    /// テスト中の固定時刻です。
    static let now = F.date(2025, 6, 1)
    /// テストで使うアカウント識別子です。
    static let account = "account"

    let model: MaintenanceModel
    let repository: MaintenanceModelRepositoryFake
    let remote: MaintenanceModelRemoteFake

    /// 小さなカタログと代替の保存先でモデルを作ります。アカウントは有効にしません。
    ///
    /// 責務: `MaintenanceModel` の生成方法を1か所にまとめます。
    static func makeUnloaded(records: [MaintenanceRecord] = [], calendar: Calendar = F.calendar) -> MaintenanceModelHarness {
        let repository = MaintenanceModelRepositoryFake(records: records)
        let remote = MaintenanceModelRemoteFake()
        let fixedNow = now
        let model = MaintenanceModel(
            state: MaintenanceState(),
            repository: repository,
            synchronize: SynchronizeMaintenanceRecordsUseCase(localRepository: repository, remoteStore: remote, photoStore: MaintenancePhotoRemoteStoreFake()),
            photoImporter: MaintenanceModelPhotoImporterFake(),
            catalog: F.catalog(),
            now: { fixedNow },
            calendar: calendar
        )
        return MaintenanceModelHarness(model: model, repository: repository, remote: remote)
    }

    /// 車両1台・アカウント有効で、初回の読み込みと同期が終わったモデルを返します。
    ///
    /// 責務: 保存済みの記録を持つ状態から各 Action のテストを始められるようにします。
    static func makeLoaded(records: [MaintenanceRecord] = [], calendar: Calendar = F.calendar) async throws -> MaintenanceModelHarness {
        let harness = makeUnloaded(records: records, calendar: calendar)
        harness.model.send(.accountIdentifierChanged(account))
        try await waitUntil("初回の同期") { harness.model.state.lastSynchronizedAt != nil && harness.model.state.phase == .idle }
        harness.model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "VIN-A", name: "A")]))
        return harness
    }
}

/// 条件が成り立つまで最大約3秒、短い間隔で待ちます。成り立たなければテストを失敗させます。
///
/// 責務: 非同期の完了待ちに必ず上限を付けます。
@MainActor
func waitUntil(
    _ description: String,
    file: StaticString = #filePath,
    line: UInt = #line,
    condition: @MainActor () -> Bool
) async throws {
    for _ in 0..<300 {
        if condition() { return }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    if !condition() { XCTFail("待機がタイムアウトしました: \(description)", file: file, line: line) }
}
