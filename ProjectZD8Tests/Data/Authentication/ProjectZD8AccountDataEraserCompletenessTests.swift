import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ProjectZD8AccountDataEraser` の複数経路車両ID統合・削除順序・端末ローカル設定4項目消去を検証します。
@MainActor
final class ProjectZD8AccountDataEraserCompletenessTests: XCTestCase {
    /// 車両キャッシュが空でも接続セッションと整備記録の車両IDを統合し、セッション・整備記録より先にPID設定を削除することを検証します。
    ///
    /// 責務: `vehicle_pid_capabilities` 削除が `deleteSessions` と `maintenance.replaceAll` より前に重複排除済みIDで呼ばれることを確認します。
    func testEraseAllDataMergesSessionAndMaintenanceVehicleIDsBeforeDeletingRecords() async throws {
        let suiteName = "ProjectZD8AccountDataEraserCompletenessTests.order.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let vehicle1 = VehicleID()
        let vehicle2 = VehicleID()
        let vehicle3 = VehicleID()
        let events = ErasureOrderSpy()
        let sessions = OrderedSessionErasureFake(storedVehicleIDs: [vehicle1, vehicle2], orderSpy: events)
        let capabilities = OrderedPIDCapabilityErasureFake(orderSpy: events)
        let maintenance = OrderedMaintenanceRepositoryFake(
            records: [
                MaintenanceRecord(id: MaintenanceRecordID(), vehicleID: vehicle2, title: "m1", updatedAt: Date(timeIntervalSince1970: 10)),
                MaintenanceRecord(id: MaintenanceRecordID(), vehicleID: vehicle3, title: "m2", updatedAt: Date(timeIntervalSince1970: 20))
            ],
            orderSpy: events
        )
        let eraser = makeEraser(
            defaults: defaults,
            sessions: sessions,
            capabilities: capabilities,
            maintenance: maintenance
        )

        try await eraser.eraseAllData(for: "account", knownVehicleIDs: [])

        XCTAssertEqual(capabilities.deletedVehicleIDs, [vehicle1, vehicle2, vehicle3])
        XCTAssertEqual(events.events, ["delete_capabilities", "delete_sessions", "replace_maintenance"])
    }

    /// `eraseAllData` と `eraseDeviceLocalPreferences` が端末ローカル設定4項目と既定アダプターをすべて消去することを検証します。
    ///
    /// 責務: 自動記録・初回選択済み・ルート記録・エンジン停止時間・既定アダプターが保存先から完全に削除され初期値へ戻ることを確認します。
    func testEraseLocalPreferencesAndEraseAllDataClearAllFourLocalPreferences() async throws {
        let suiteName = "ProjectZD8AccountDataEraserCompletenessTests.prefs.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let autoStore = UserDefaultsAutomaticRecordingPreferenceStore(defaults: defaults)
        let promptStore = UserDefaultsAutomaticRecordingChoicePromptCompletionStore(defaults: defaults)
        let routeStore = UserDefaultsRouteRecordingPreferenceStore(defaults: defaults)
        let delayStore = UserDefaultsVehicleOffDetectionDelayStore(defaults: defaults)
        let adapterStore = UserDefaultsDefaultAdapterPreferenceStore(defaults: defaults)
        let settings = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: defaults,
            ubiquitousStore: ErasureCompletenessUbiquitousStoreFake(),
            notificationCenter: NotificationCenter()
        )
        let sessions = OrderedSessionErasureFake()
        let eraser = makeEraser(
            defaults: defaults,
            settings: settings,
            sessions: sessions,
            capabilities: OrderedPIDCapabilityErasureFake(),
            maintenance: OrderedMaintenanceRepositoryFake()
        )

        func seedPreferences() {
            autoStore.save(true)
            promptStore.markCompleted()
            routeStore.save(true)
            delayStore.save(.seconds180)
            adapterStore.save(
                DefaultAdapterPreference(
                    adapterID: "usb:1",
                    transportMode: .usb,
                    displayName: "OBD",
                    systemIdentifier: "/dev/cu.usb"
                )
            )
            settings.save(AccountSettings(language: .english, appearance: .dark), for: "account")
        }

        seedPreferences()
        eraser.eraseDeviceLocalPreferences()

        XCTAssertFalse(autoStore.load())
        XCTAssertFalse(promptStore.isCompleted())
        XCTAssertFalse(routeStore.load())
        XCTAssertEqual(delayStore.load(), .seconds30)
        XCTAssertNil(adapterStore.load())
        XCTAssertNotNil(settings.load(for: "account"))
        XCTAssertTrue(sessions.deletedAccountIdentifiers.isEmpty)

        seedPreferences()
        try await eraser.eraseAllData(for: "account")

        XCTAssertFalse(autoStore.load())
        XCTAssertFalse(promptStore.isCompleted())
        XCTAssertFalse(routeStore.load())
        XCTAssertEqual(delayStore.load(), .seconds30)
        XCTAssertNil(adapterStore.load())
        XCTAssertNil(settings.load(for: "account"))
        XCTAssertEqual(sessions.deletedAccountIdentifiers, ["account"])
    }

    /// テスト用 `ProjectZD8AccountDataEraser` を生成します。
    ///
    /// 責務: 共通の `UserDefaults` スイートと差し替え可能な各 Fake から消去器を組み立てます。
    private func makeEraser(
        defaults: UserDefaults,
        settings: UbiquitousKeyValueStoreAccountSettingsStore? = nil,
        sessions: OrderedSessionErasureFake,
        capabilities: OrderedPIDCapabilityErasureFake,
        maintenance: OrderedMaintenanceRepositoryFake
    ) -> ProjectZD8AccountDataEraser {
        let resolvedSettings = settings ?? UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: defaults,
            ubiquitousStore: ErasureCompletenessUbiquitousStoreFake(),
            notificationCenter: NotificationCenter()
        )
        return ProjectZD8AccountDataEraser(
            accountSettingsStore: resolvedSettings,
            defaultAdapterStore: UserDefaultsDefaultAdapterPreferenceStore(defaults: defaults),
            connectionSessionStorage: sessions,
            vehicleDataEraser: EmptyVehicleDataErasureFake(),
            vehiclePIDCapabilityEraser: capabilities,
            maintenanceRecordRepository: maintenance,
            automaticRecordingStore: UserDefaultsAutomaticRecordingPreferenceStore(defaults: defaults),
            automaticRecordingPromptStore: UserDefaultsAutomaticRecordingChoicePromptCompletionStore(defaults: defaults),
            routeRecordingStore: UserDefaultsRouteRecordingPreferenceStore(defaults: defaults),
            vehicleOffDelayStore: UserDefaultsVehicleOffDetectionDelayStore(defaults: defaults)
        )
    }
}

/// 削除処理の実行順序をスレッドセーフに同期記録するスパイです。
private final class ErasureOrderSpy: @unchecked Sendable {
    private let lock = NSLock()
    private var storedEvents: [String] = []
    var events: [String] { lock.withLock { storedEvents } }

    func record(_ event: String) {
        lock.withLock { storedEvents.append(event) }
    }
}

/// 順序記録付き整備記録リポジトリ Fake です。
private actor OrderedMaintenanceRepositoryFake: MaintenanceRecordRepository {
    private var storedRecords: [MaintenanceRecord]
    private let orderSpy: ErasureOrderSpy?

    init(records: [MaintenanceRecord] = [], orderSpy: ErasureOrderSpy? = nil) {
        self.storedRecords = records
        self.orderSpy = orderSpy
    }

    func records(for _: String) async throws -> [MaintenanceRecord] { storedRecords }
    func save(_: MaintenanceRecord, for _: String) async throws {}
    func replaceAll(_ records: [MaintenanceRecord], for _: String) async throws {
        orderSpy?.record("replace_maintenance")
        if records.isEmpty { storedRecords = [] }
    }
}

/// 順序記録付き接続セッション消去 Fake です。
private final class OrderedSessionErasureFake: AccountConnectionSessionErasureRepository {
    private(set) var deletedAccountIdentifiers: [String] = []
    private let storedVehicleIDs: [VehicleID]
    private let orderSpy: ErasureOrderSpy?

    init(storedVehicleIDs: [VehicleID] = [], orderSpy: ErasureOrderSpy? = nil) {
        self.storedVehicleIDs = storedVehicleIDs
        self.orderSpy = orderSpy
    }

    func vehicleIDs(for _: String) throws -> [VehicleID] { storedVehicleIDs }
    func deleteSessions(for accountIdentifier: String) throws {
        orderSpy?.record("delete_sessions")
        deletedAccountIdentifiers.append(accountIdentifier)
    }
}

/// 空キャッシュを模擬する車両消去 Fake です。
@MainActor
private final class EmptyVehicleDataErasureFake: AccountVehicleDataErasurePort {
    func deleteAllVehicleData(for _: String) async throws {}
    func localVehicleIDs(for _: String) async throws -> [VehicleID] { [] }
    func removeLocalVehicleCache(for _: String) async throws {}
}

/// 順序記録付き車両別 PID 設定消去 Fake です。
private final class OrderedPIDCapabilityErasureFake: AccountVehiclePIDCapabilityErasureRepository {
    private(set) var deletedVehicleIDs: [VehicleID] = []
    private let orderSpy: ErasureOrderSpy?

    init(orderSpy: ErasureOrderSpy? = nil) {
        self.orderSpy = orderSpy
    }

    func deleteCapabilities(for vehicleIDs: [VehicleID]) throws {
        orderSpy?.record("delete_capabilities")
        deletedVehicleIDs = vehicleIDs
    }
}

/// iCloud KVS をメモリ上で模擬する Fake です。
private final class ErasureCompletenessUbiquitousStoreFake: UbiquitousKeyValueStorePort {
    private var values: [String: Data] = [:]
    func data(forKey key: String) -> Data? { values[key] }
    func setData(_ data: Data, forKey key: String) { values[key] = data }
    func removeObject(forKey key: String) { values[key] = nil }
    func synchronize() -> Bool { true }
}
