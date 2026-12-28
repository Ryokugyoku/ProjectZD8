import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ProjectZD8AccountDataEraser` の複数経路車両ID統合・削除順序・拡張PIDローカル4表消去・端末ローカル設定5項目消去を検証します。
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
        let sessions = OrderedSessionErasureFake()
        sessions.storedVehicleIDs = [vehicle1, vehicle2]
        sessions.orderSpy = events
        let capabilities = OrderedPIDCapabilityErasureFake()
        capabilities.orderSpy = events
        let maintenance = OrderedMaintenanceRepositoryFake()
        maintenance.orderSpy = events
        try await maintenance.save(
            MaintenanceRecord(id: MaintenanceRecordID(), vehicleID: vehicle2, title: "m1", updatedAt: Date(timeIntervalSince1970: 10)),
            for: "account"
        )
        try await maintenance.save(
            MaintenanceRecord(id: MaintenanceRecordID(), vehicleID: vehicle3, title: "m2", updatedAt: Date(timeIntervalSince1970: 20)),
            for: "account"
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

    /// `eraseAllData` と `eraseDeviceLocalPreferences` が端末ローカル設定5項目と既定アダプターをすべて消去することを検証します。
    ///
    /// 責務: 自動記録・初回選択済み・ルート記録・エンジン停止時間・OBDポーリングプリセット・既定アダプターが保存先から完全に削除され初期値へ戻ることを確認します。
    func testEraseLocalPreferencesAndEraseAllDataClearAllFiveLocalPreferences() async throws {
        let suiteName = "ProjectZD8AccountDataEraserCompletenessTests.prefs.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let autoStore = UserDefaultsAutomaticRecordingPreferenceStore(defaults: defaults)
        let promptStore = UserDefaultsAutomaticRecordingChoicePromptCompletionStore(defaults: defaults)
        let routeStore = UserDefaultsRouteRecordingPreferenceStore(defaults: defaults)
        let delayStore = UserDefaultsVehicleOffDetectionDelayStore(defaults: defaults)
        let pollingPresetStore = UserDefaultsOBDPollingPresetStore(defaults: defaults)
        let adapterStore = UserDefaultsDefaultAdapterPreferenceStore(defaults: defaults)
        let settings = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: defaults, ubiquitousStore: ErasureCompletenessUbiquitousStoreFake(), notificationCenter: NotificationCenter()
        )
        let sessions = OrderedSessionErasureFake()
        let eraser = makeEraser(
            defaults: defaults, settings: settings, sessions: sessions,
            capabilities: OrderedPIDCapabilityErasureFake(), maintenance: OrderedMaintenanceRepositoryFake()
        )
        func seedPreferences() {
            autoStore.save(true)
            promptStore.markCompleted()
            routeStore.save(true)
            delayStore.save(.seconds180)
            pollingPresetStore.save(.comprehensive)
            adapterStore.save(DefaultAdapterPreference(adapterID: "usb:1", transportMode: .usb, displayName: "OBD", systemIdentifier: "/dev/cu.usb"))
            settings.save(AccountSettings(language: .english, appearance: .dark), for: "account")
        }
        seedPreferences()
        eraser.eraseDeviceLocalPreferences()
        XCTAssertFalse(autoStore.load())
        XCTAssertFalse(promptStore.isCompleted())
        XCTAssertFalse(routeStore.load())
        XCTAssertEqual(delayStore.load(), .seconds30)
        XCTAssertEqual(pollingPresetStore.load(), .balanced)
        XCTAssertNil(defaults.object(forKey: "deviceConnection.obdPollingPreset"))
        XCTAssertNil(adapterStore.load())
        XCTAssertNotNil(settings.load(for: "account"))
        XCTAssertTrue(sessions.deletedAccountIdentifiers.isEmpty)
        seedPreferences()
        try await eraser.eraseAllData(for: "account")
        XCTAssertFalse(autoStore.load())
        XCTAssertFalse(promptStore.isCompleted())
        XCTAssertFalse(routeStore.load())
        XCTAssertEqual(delayStore.load(), .seconds30)
        XCTAssertEqual(pollingPresetStore.load(), .balanced)
        XCTAssertNil(defaults.object(forKey: "deviceConnection.obdPollingPreset"))
        XCTAssertNil(adapterStore.load())
        XCTAssertNil(settings.load(for: "account"))
        XCTAssertEqual(sessions.deletedAccountIdentifiers, ["account"])
        let pollingPresetSpy = OBDPollingPresetPreferencePortFake(initial: .fast)
        let spyEraser = makeEraser(
            defaults: defaults, sessions: OrderedSessionErasureFake(),
            capabilities: OrderedPIDCapabilityErasureFake(), maintenance: OrderedMaintenanceRepositoryFake(),
            pollingPresetStore: pollingPresetSpy
        )
        spyEraser.eraseDeviceLocalPreferences()
        XCTAssertEqual(pollingPresetSpy.removeCount, 1)
        pollingPresetSpy.save(.comprehensive)
        try await spyEraser.eraseAllData(for: "account", knownVehicleIDs: [])
        XCTAssertEqual(pollingPresetSpy.removeCount, 2)
        XCTAssertEqual(pollingPresetSpy.load(), .balanced)
    }

    /// 既存の削除順序を保ったまま新規ローカル4表が対象アカウントのみ完全消去されることを検証します。
    ///
    /// 責務: 既存3段階削除の後に独自PID（`vehicleID == nil` 含む）・探索スナップショット・アウトボックス・信頼性キャッシュが消去されることを確認します。
    func testEraseAllDataDeletesAllFourExtendedPIDTablesAfterExistingDeletionOrder() async throws {
        let suiteName = "ProjectZD8AccountDataEraserCompletenessTests.pid4.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let events = ErasureOrderSpy()
        events.isRecording = false
        var configuration = Configuration()
        let trackedTables = [
            "custom_obd_pid_definitions", "pid_discovery_snapshots",
            "community_pid_submission_outbox", "pid_reliability_cache"
        ]
        configuration.prepareDatabase { database in
            database.trace { traceEvent in
                guard case let .statement(statement) = traceEvent else { return }
                for table in trackedTables where statement.sql.hasPrefix("DELETE FROM \"\(table)\"") {
                    events.record("delete_\(table)")
                }
            }
        }
        let queue = try DatabaseQueue(configuration: configuration)
        let customRepo = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let snapshotRepo = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: queue)
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let (vehicleID, otherVehicleID) = (VehicleID(), VehicleID())
        try seedExtendedPIDTables(account: "account", vehicleID: vehicleID, customRepo: customRepo, snapshotRepo: snapshotRepo, cacheRepo: cacheRepo)
        try seedExtendedPIDTables(account: "other-account", vehicleID: otherVehicleID, customRepo: customRepo, snapshotRepo: snapshotRepo, cacheRepo: cacheRepo)
        let sessions = OrderedSessionErasureFake()
        let capabilities = OrderedPIDCapabilityErasureFake()
        let maintenance = OrderedMaintenanceRepositoryFake()
        sessions.orderSpy = events
        capabilities.orderSpy = events
        maintenance.orderSpy = events
        let eraser = makeEraser(
            defaults: defaults, sessions: sessions, capabilities: capabilities, maintenance: maintenance,
            customOBDPIDDefinitionRepository: customRepo, pidDiscoverySnapshotRepository: snapshotRepo, communityPIDCacheRepository: cacheRepo
        )
        events.isRecording = true

        try await eraser.eraseAllData(for: "account", knownVehicleIDs: [])

        XCTAssertEqual(events.events, [
            "delete_capabilities", "delete_sessions", "replace_maintenance",
            "delete_custom_obd_pid_definitions", "delete_pid_discovery_snapshots",
            "delete_community_pid_submission_outbox", "delete_pid_reliability_cache"
        ])
        let checkNow = Date(timeIntervalSince1970: 50)
        XCTAssertTrue(try customRepo.activeDefinitions(for: "account").isEmpty)
        XCTAssertTrue(try snapshotRepo.candidates(for: "account", vehicleID: vehicleID).isEmpty)
        XCTAssertTrue(try cacheRepo.outboxEntries(for: "account", kind: nil, since: nil).isEmpty)
        XCTAssertNil(try cacheRepo.cachedSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: "account", referenceNow: checkNow))
        XCTAssertNil(try cacheRepo.cachedReliabilityReports(forDefinitionKey: "key-account", accountIdentifier: "account", referenceNow: checkNow))
        XCTAssertEqual(try customRepo.activeDefinitions(for: "other-account").count, 2)
        XCTAssertEqual(try snapshotRepo.candidates(for: "other-account", vehicleID: otherVehicleID).count, 1)
        XCTAssertEqual(try cacheRepo.outboxEntries(for: "other-account", kind: nil, since: nil).count, 1)
        XCTAssertEqual(
            try cacheRepo.cachedSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: "other-account", referenceNow: checkNow)?.count,
            1
        )
    }

    /// 拡張PIDローカルリポジトリが利用不能エラーを返した場合に握りつぶさず伝播することを検証します。
    ///
    /// 責務: `UnavailableCommunityPIDCacheRepository` 等の削除失敗がアカウント消去結果へ確実に伝播することを確認します。
    func testEraseAllDataPropagatesUnavailableExtendedPIDRepositoryError() async throws {
        let suiteName = "ProjectZD8AccountDataEraserCompletenessTests.unavail.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let eraser = makeEraser(
            defaults: defaults,
            sessions: OrderedSessionErasureFake(),
            capabilities: OrderedPIDCapabilityErasureFake(),
            maintenance: OrderedMaintenanceRepositoryFake(),
            customOBDPIDDefinitionRepository: UnavailableCustomOBDPIDDefinitionRepository(),
            pidDiscoverySnapshotRepository: UnavailablePIDDiscoverySnapshotRepository(),
            communityPIDCacheRepository: UnavailableCommunityPIDCacheRepository()
        )

        do {
            try await eraser.eraseAllData(for: "account", knownVehicleIDs: [])
            XCTFail("拡張PIDリポジトリの利用不能エラーが送出されませんでした。")
        } catch {
            XCTAssertNotNil(error)
        }
    }

    /// テスト用 `ProjectZD8AccountDataEraser` を生成します。
    ///
    /// 責務: 共通の `UserDefaults` スイートと差し替え可能な各 Fake から消去器を組み立てます。
    private func makeEraser(
        defaults: UserDefaults,
        settings: UbiquitousKeyValueStoreAccountSettingsStore? = nil,
        sessions: OrderedSessionErasureFake,
        capabilities: OrderedPIDCapabilityErasureFake,
        maintenance: OrderedMaintenanceRepositoryFake,
        pollingPresetStore: (any OBDPollingPresetPreferencePort)? = nil,
        customOBDPIDDefinitionRepository: (any CustomOBDPIDDefinitionRepository)? = nil,
        pidDiscoverySnapshotRepository: (any PIDDiscoverySnapshotRepository)? = nil,
        communityPIDCacheRepository: (any PIDReliabilityCacheRepository)? = nil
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
            vehicleOffDelayStore: UserDefaultsVehicleOffDetectionDelayStore(defaults: defaults),
            pollingPresetStore: pollingPresetStore ?? UserDefaultsOBDPollingPresetStore(defaults: defaults),
            customOBDPIDDefinitionRepository: customOBDPIDDefinitionRepository,
            pidDiscoverySnapshotRepository: pidDiscoverySnapshotRepository,
            communityPIDCacheRepository: communityPIDCacheRepository
        )
    }

    /// 拡張PIDローカル4表へ対象アカウントの検証用データを投入します。
    ///
    /// 責務: 車両紐付きおよび共通独自PID・探索スナップショット・アウトボックス・信頼性キャッシュを1式作成します。
    private func seedExtendedPIDTables(
        account: String,
        vehicleID: VehicleID,
        customRepo: GRDBCustomOBDPIDDefinitionRepository,
        snapshotRepo: GRDBPIDDiscoverySnapshotRepository,
        cacheRepo: GRDBCommunityPIDCacheRepository
    ) throws {
        let baseDate = Date(timeIntervalSince1970: 100)
        let localDef = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x22, pid: 0x1200, header: 0x7B0, vehicleModelCode: "ZD8",
            requiredByteCount: 1, formula: "A", unit: "%", minimumValue: 0, maximumValue: 100
        )
        try customRepo.upsert(CustomOBDPIDDefinition(
            accountIdentifier: account, vehicleID: vehicleID,
            definition: localDef, displayName: "Vehicle PID \(account)", updatedAt: baseDate
        ))
        try customRepo.upsert(CustomOBDPIDDefinition(
            accountIdentifier: account, vehicleID: nil,
            definition: localDef, displayName: "Shared PID \(account)", updatedAt: baseDate
        ))
        try snapshotRepo.saveSnapshot([
            PIDDiscoveryCandidate(
                service: 0x22, pid: 0x1200, header: 0x7B0, distinctValueCount: 3,
                changeCount: 2, sampleCount: 4, latestHexPayload: [0x12], lastObservedAt: baseDate
            )
        ], for: account, vehicleID: vehicleID)
        let submissionDef = OBDPIDDefinition(
            service: 0x22, pid: 0x1200, header: 0x7B0, vehicleModelCode: "ZD8",
            nameKey: "obd.pid.custom.local", requiredByteCount: 1, formula: "A",
            unit: "%", minimumValue: 0, maximumValue: 100, verificationStatus: .experimental,
            masterSource: .cloudkitPublic, sourceURI: "https://example.com/pid", revision: 1, originKind: .communityApproved
        )
        let submission = CommunityPIDSubmission(
            submissionDigest: "digest-\(account)", reporterFingerprint: "fp-\(account)",
            definition: submissionDef, displayName: "Sub \(account)",
            licenseAttestedAt: baseDate, submittedAt: baseDate
        )
        try cacheRepo.saveCachedSubmissions(
            [submission], forVehicleModelCode: "ZD8", accountIdentifier: account,
            fetchedAt: Date(timeIntervalSince1970: 10), expiresAt: Date(timeIntervalSince1970: 1_000)
        )
        try cacheRepo.enqueueOutboxEntry(CommunityPIDOutboxEntry(
            accountIdentifier: account, customPIDID: nil, kind: .report,
            submissionDigest: "key-\(account)", recordName: "prep-\(UUID().uuidString.lowercased())",
            payloadData: Data([0x01]), createdAt: baseDate, updatedAt: baseDate
        ))
    }
}

/// 削除処理の実行順序をスレッドセーフに同期記録するスパイです。
private final class ErasureOrderSpy: @unchecked Sendable {
    private let lock = NSLock()
    private var storedEvents: [String] = []
    private var recordingEnabled = true
    var isRecording: Bool {
        get { lock.withLock { recordingEnabled } }
        set { lock.withLock { recordingEnabled = newValue } }
    }
    var events: [String] { lock.withLock { storedEvents } }

    /// 実行イベントを1件記録します。
    ///
    /// 責務: スレッドセーフに削除ステップの順序ログへ追記します。
    func record(_ event: String) {
        lock.withLock {
            guard recordingEnabled else { return }
            storedEvents.append(event)
        }
    }
}

/// 順序記録付き整備記録リポジトリ Fake です。
private actor OrderedMaintenanceRepositoryFake: MaintenanceRecordRepository {
    private var storedRecords: [MaintenanceRecord] = []
    nonisolated(unsafe) var orderSpy: ErasureOrderSpy?

    func records(for _: String) async throws -> [MaintenanceRecord] { storedRecords }
    func save(_ record: MaintenanceRecord, for _: String) async throws { storedRecords.append(record) }
    func replaceAll(_ records: [MaintenanceRecord], for _: String) async throws {
        orderSpy?.record("replace_maintenance")
        if records.isEmpty { storedRecords = [] }
    }
}

/// 順序記録付き接続セッション消去 Fake です。
private final class OrderedSessionErasureFake: AccountConnectionSessionErasureRepository {
    private(set) var deletedAccountIdentifiers: [String] = []
    var storedVehicleIDs: [VehicleID] = []
    var orderSpy: ErasureOrderSpy?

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
    var orderSpy: ErasureOrderSpy?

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
