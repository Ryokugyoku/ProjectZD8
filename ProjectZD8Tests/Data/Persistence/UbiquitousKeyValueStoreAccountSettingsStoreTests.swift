import Foundation
import XCTest
@testable import ProjectZD8

/// iCloud KVSアカウント設定保存のローカル保持とスコープ分離を検証します。
@MainActor
final class UbiquitousKeyValueStoreAccountSettingsStoreTests: XCTestCase {
    /// 保存値が新しい保存アダプターでもローカル領域から復元できることを検証します。
    ///
    /// 責務: iCloud値がない再起動相当状態でも言語と外観がローカル保持されることを確認します。
    func testSavedSettingsSurviveLocalRelaunchWithoutCloudValue() throws {
        let suiteName = "UbiquitousKeyValueStoreAccountSettingsStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let firstCloud = UbiquitousKeyValueStorePortFake()
        let firstStore = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: defaults,
            ubiquitousStore: firstCloud,
            notificationCenter: NotificationCenter()
        )
        let expected = AccountSettings(language: .english, appearance: .dark)
        firstStore.save(expected, for: "account-a")

        let relaunchedStore = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: defaults,
            ubiquitousStore: UbiquitousKeyValueStorePortFake(),
            notificationCenter: NotificationCenter()
        )

        XCTAssertEqual(relaunchedStore.load(for: "account-a"), expected)
    }

    /// 同じ端末上でも異なるAppleユーザーの設定が分離されることを検証します。
    ///
    /// 責務: 2件のユーザー識別子を互いに異なる不可逆キーへ保存します。
    func testDifferentAccountsUseIsolatedKeysWithoutRawIdentifier() throws {
        let suiteName = "UbiquitousKeyValueStoreAccountSettingsStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let cloud = UbiquitousKeyValueStorePortFake()
        let store = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: defaults,
            ubiquitousStore: cloud,
            notificationCenter: NotificationCenter()
        )
        let first = AccountSettings(language: .english, appearance: .dark)
        let second = AccountSettings(language: .spanish, appearance: .light)

        store.save(first, for: "private-apple-user-a")
        store.save(second, for: "private-apple-user-b")

        XCTAssertEqual(store.load(for: "private-apple-user-a"), first)
        XCTAssertEqual(store.load(for: "private-apple-user-b"), second)
        XCTAssertEqual(cloud.savedData.count, 2)
        XCTAssertFalse(cloud.savedData.keys.contains { $0.contains("private-apple-user") })
    }

    /// iCloud外部変更通知が監視対象アカウントだけへ反映されることを検証します。
    ///
    /// 責務: 変更キーが一致する1件の同期設定を購読コールバックとローカル保持へ渡します。
    func testExternalChangeUpdatesObservedAccount() throws {
        let suiteName = "UbiquitousKeyValueStoreAccountSettingsStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let cloud = UbiquitousKeyValueStorePortFake()
        let notificationCenter = NotificationCenter()
        let store = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: defaults,
            ubiquitousStore: cloud,
            notificationCenter: notificationCenter
        )
        store.save(AccountSettings(), for: "account-a")
        let key = try XCTUnwrap(cloud.savedData.keys.first)
        var received: AccountSettings?
        store.startObserving(for: "account-a") { received = $0 }
        let external = AccountSettings(language: .spanish, appearance: .dark)
        cloud.savedData[key] = try JSONEncoder().encode(external)

        notificationCenter.post(
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloud,
            userInfo: [NSUbiquitousKeyValueStoreChangedKeysKey: [key]]
        )

        XCTAssertEqual(received, external)
        XCTAssertEqual(store.load(for: "account-a"), external)
        store.stopObserving()
    }

    /// アカウント削除がローカル設定とiCloud共有設定の両方を除去することを検証します。
    ///
    /// 責務: 1件のアカウント設定削除が両保存先に残存値を残さないことを確認します。
    func testRemoveDeletesLocalAndSynchronizedSettings() throws {
        let suiteName = "UbiquitousKeyValueStoreAccountSettingsStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let cloud = UbiquitousKeyValueStorePortFake()
        let store = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: defaults,
            ubiquitousStore: cloud,
            notificationCenter: NotificationCenter()
        )
        store.save(AccountSettings(language: .english, appearance: .dark), for: "delete-account")

        store.remove(for: "delete-account")

        XCTAssertNil(store.load(for: "delete-account"))
        XCTAssertTrue(cloud.savedData.isEmpty)
    }

    /// オフライン時のローカル変更が次回読み込み時にiCloudへ書き戻されることを検証します。
    ///
    /// 責務: `remote == nil && local != nil` の状態から `load(for:)` がローカル設定を返して同期保存することを確認します。
    func testLoadWritesBackOfflineLocalSettingsToEmptyCloud() throws {
        let clock = ManualDateClock(Date(timeIntervalSince1970: 1_000))
        let offline = try makeStore(clock: clock)
        let expected = AccountSettings(language: .english, appearance: .dark, automaticSessionUploadEnabled: true)
        offline.store.save(expected, for: "account-offline")

        let reconnectedCloud = UbiquitousKeyValueStorePortFake()
        let reconnected = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: offline.defaults,
            ubiquitousStore: reconnectedCloud,
            notificationCenter: NotificationCenter(),
            now: { clock.now() }
        )

        XCTAssertEqual(reconnected.load(for: "account-offline"), expected)
        XCTAssertEqual(reconnectedCloud.synchronizationCount, 2)
        let otherDevice = try makeStore(cloud: reconnectedCloud)
        XCTAssertEqual(otherDevice.store.load(for: "account-offline"), expected)
    }

    /// より新しいオフラインローカル変更が古いiCloud値を上書きして書き戻されることを検証します。
    ///
    /// 責務: `local.updatedAt > remote.updatedAt` の場合にローカル値が採用されiCloudへ反映されることを確認します。
    func testLoadKeepsNewerLocalChangeAndWritesBackOverStaleCloud() throws {
        let sharedCloud = UbiquitousKeyValueStorePortFake()
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let deviceB = try makeStore(cloud: sharedCloud, clock: ManualDateClock(t1))
        let staleRemote = AccountSettings(language: .spanish, appearance: .dark, automaticSessionUploadEnabled: false)
        deviceB.store.save(staleRemote, for: "account-sync")

        let offlineA = try makeStore(clock: ManualDateClock(t2))
        let newerLocal = AccountSettings(language: .english, appearance: .light, automaticSessionUploadEnabled: true)
        offlineA.store.save(newerLocal, for: "account-sync")

        let onlineA = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: offlineA.defaults,
            ubiquitousStore: sharedCloud,
            notificationCenter: NotificationCenter()
        )
        let syncCountBeforeLoad = sharedCloud.synchronizationCount

        XCTAssertEqual(onlineA.load(for: "account-sync"), newerLocal)
        XCTAssertEqual(sharedCloud.synchronizationCount, syncCountBeforeLoad + 2)
        XCTAssertEqual(deviceB.store.load(for: "account-sync"), newerLocal)
    }

    /// 2端末で異なる項目を同時変更した場合に `load` と `save` の両経路で双方が生き残ることを検証します。
    ///
    /// 責務: 項目単位LWWマージにより `language`・`appearance`・`automaticSessionUploadEnabled` が独立統合されることを確認します。
    func testLoadAndSaveMergeConcurrentDistinctFieldChangesAcrossDevices() throws {
        let sharedCloud = UbiquitousKeyValueStorePortFake()
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let t3 = Date(timeIntervalSince1970: 3_000)
        let t4 = Date(timeIntervalSince1970: 4_000)
        let clockA = ManualDateClock(t1)
        let clockB = ManualDateClock(t1)
        let deviceA = try makeStore(cloud: sharedCloud, clock: clockA)
        let deviceB = try makeStore(cloud: sharedCloud, clock: clockB)
        deviceA.store.save(AccountSettings(), for: "account-merge")
        _ = deviceB.store.load(for: "account-merge")

        let offlineCloudA = UbiquitousKeyValueStorePortFake()
        let offlineA = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: deviceA.defaults,
            ubiquitousStore: offlineCloudA,
            notificationCenter: NotificationCenter(),
            now: { clockA.now() }
        )
        clockA.set(t2)
        offlineA.save(AccountSettings(language: .english, appearance: .system, automaticSessionUploadEnabled: false), for: "account-merge")

        clockB.set(t3)
        deviceB.store.save(AccountSettings(language: .japanese, appearance: .dark, automaticSessionUploadEnabled: true), for: "account-merge")

        let mergedOnLoad = AccountSettings(language: .english, appearance: .dark, automaticSessionUploadEnabled: true)
        XCTAssertEqual(deviceA.store.load(for: "account-merge"), mergedOnLoad)
        XCTAssertEqual(deviceB.store.load(for: "account-merge"), mergedOnLoad)

        clockB.set(t4)
        deviceB.store.save(AccountSettings(language: .english, appearance: .light, automaticSessionUploadEnabled: true), for: "account-merge")
        clockA.set(t4.addingTimeInterval(10))
        deviceA.store.save(AccountSettings(language: .spanish, appearance: .dark, automaticSessionUploadEnabled: true), for: "account-merge")

        let mergedOnSave = AccountSettings(language: .spanish, appearance: .light, automaticSessionUploadEnabled: true)
        XCTAssertEqual(deviceA.store.load(for: "account-merge"), mergedOnSave)
        XCTAssertEqual(deviceB.store.load(for: "account-merge"), mergedOnSave)
    }

    /// 外部変更通知経由でも別項目のローカル更新が保護され項目単位で統合されることを検証します。
    ///
    /// 責務: `receiveExternalChange` がローカルの新しい項目を残しつつリモートの新しい項目を反映して書き戻すことを確認します。
    func testExternalChangeMergesDistinctFieldsAndPreservesLocalNewerField() throws {
        let sharedCloud = UbiquitousKeyValueStorePortFake()
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let t3 = Date(timeIntervalSince1970: 3_000)
        let center = NotificationCenter()
        let deviceA = try makeStore(cloud: sharedCloud, notificationCenter: center, clock: ManualDateClock(t2))
        let localSettings = AccountSettings(language: .english, appearance: .system, automaticSessionUploadEnabled: false)
        deviceA.store.save(localSettings, for: "account-ext")
        let key = try XCTUnwrap(sharedCloud.savedData.keys.first)
        var received: AccountSettings?
        deviceA.store.startObserving(for: "account-ext") { received = $0 }

        let staleLanguageRemote = try makeStore(clock: ManualDateClock(t1))
        staleLanguageRemote.store.save(AccountSettings(), for: "account-ext")
        let deviceBClock = ManualDateClock(t3)
        let deviceB = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: staleLanguageRemote.defaults,
            ubiquitousStore: UbiquitousKeyValueStorePortFake(),
            notificationCenter: NotificationCenter(),
            now: { deviceBClock.now() }
        )
        let remoteSettings = AccountSettings(language: .japanese, appearance: .dark, automaticSessionUploadEnabled: true)
        deviceB.save(remoteSettings, for: "account-ext")
        sharedCloud.savedData[key] = staleLanguageRemote.defaults.data(forKey: key)

        let userInfo = [NSUbiquitousKeyValueStoreChangedKeysKey: [key]]
        center.post(name: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: sharedCloud, userInfo: userInfo)

        let expected = AccountSettings(language: .english, appearance: .dark, automaticSessionUploadEnabled: true)
        XCTAssertEqual(received, expected)
        XCTAssertEqual(deviceA.store.load(for: "account-ext"), expected)
        let observerVerifier = try makeStore(cloud: sharedCloud)
        XCTAssertEqual(observerVerifier.store.load(for: "account-ext"), expected)
        deviceA.store.stopObserving()
    }

    /// 同一フィールド競合時に新しい時刻が勝ち、同時刻ではリモートが優先されることを検証します。
    ///
    /// 責務: `resolveField` の `>` 条件と `==` リモート優先ルールが `load` と外部通知の双方で決定的であることを確認します。
    func testFieldConflictPrefersNewerTimestampAndRemoteOnSameTimestamp() throws {
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let t3 = Date(timeIntervalSince1970: 3_000)
        let sharedCloud = UbiquitousKeyValueStorePortFake()
        let center = NotificationCenter()
        let clockA = ManualDateClock(t1)
        let deviceA = try makeStore(cloud: sharedCloud, notificationCenter: center, clock: clockA)
        let initialLocal = AccountSettings(language: .english, appearance: .light, automaticSessionUploadEnabled: false)
        deviceA.store.save(initialLocal, for: "account-tie")
        let key = try XCTUnwrap(sharedCloud.savedData.keys.first)

        let remoteSource = try makeStore(clock: ManualDateClock(t2))
        let newerRemote = AccountSettings(language: .spanish, appearance: .dark, automaticSessionUploadEnabled: true)
        remoteSource.store.save(newerRemote, for: "account-tie")
        sharedCloud.savedData[key] = remoteSource.defaults.data(forKey: key)
        XCTAssertEqual(deviceA.store.load(for: "account-tie"), newerRemote)

        let localTie = try makeStore(cloud: sharedCloud, notificationCenter: center, clock: ManualDateClock(t3))
        localTie.store.save(initialLocal, for: "account-tie")
        let remoteTieSource = try makeStore(clock: ManualDateClock(t3))
        remoteTieSource.store.save(newerRemote, for: "account-tie")
        sharedCloud.savedData[key] = remoteTieSource.defaults.data(forKey: key)

        var notified: AccountSettings?
        localTie.store.startObserving(for: "account-tie") { notified = $0 }
        let userInfo = [NSUbiquitousKeyValueStoreChangedKeysKey: [key]]
        center.post(name: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: sharedCloud, userInfo: userInfo)
        XCTAssertEqual(notified, newerRemote)
        XCTAssertEqual(localTie.store.load(for: "account-tie"), newerRemote)
        localTie.store.stopObserving()
    }

    /// 固定時計でも連続保存時にタイムスタンプが単調増加し後の保存が勝つことを検証します。
    ///
    /// 責務: 時刻が進まない環境での連続 `save` が `+0.001` 補正により同時刻リモート変更へ負けないことを確認します。
    func testSequentialSavesWithFixedClockAdvanceMonotonicTimestamp() throws {
        let fixedDate = Date(timeIntervalSince1970: 5_000)
        let sharedCloud = UbiquitousKeyValueStorePortFake()
        let center = NotificationCenter()
        let deviceA = try makeStore(cloud: sharedCloud, notificationCenter: center, clock: ManualDateClock(fixedDate))

        deviceA.store.save(AccountSettings(language: .english), for: "account-monotonic")
        deviceA.store.save(AccountSettings(language: .spanish), for: "account-monotonic")
        let key = try XCTUnwrap(sharedCloud.savedData.keys.first)

        let competingSource = try makeStore(clock: ManualDateClock(fixedDate))
        competingSource.store.save(AccountSettings(language: .japanese), for: "account-monotonic")
        sharedCloud.savedData[key] = competingSource.defaults.data(forKey: key)

        var notified: AccountSettings?
        deviceA.store.startObserving(for: "account-monotonic") { notified = $0 }
        let userInfo = [NSUbiquitousKeyValueStoreChangedKeysKey: [key]]
        center.post(name: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: sharedCloud, userInfo: userInfo)

        XCTAssertEqual(notified?.language, .spanish)
        XCTAssertEqual(deviceA.store.load(for: "account-monotonic")?.language, .spanish)
        deviceA.store.stopObserving()
    }

    /// タイムスタンプなしの旧形式JSONとの後方互換復号と書き出しJSONキー互換を検証します。
    ///
    /// 責務: 旧形式データが `distantPast` 扱いとなりローカル変更が優先されること、およびトップレベル3キー出力を確認します。
    func testLegacyJSONCompatibilityAndExportedTopLevelKeys() throws {
        let sharedCloud = UbiquitousKeyValueStorePortFake()
        let t1 = Date(timeIntervalSince1970: 1_000)
        let localOnly = try makeStore(clock: ManualDateClock(t1))
        localOnly.store.save(AccountSettings(language: .english), for: "account-legacy")
        let online = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: localOnly.defaults,
            ubiquitousStore: sharedCloud,
            notificationCenter: NotificationCenter()
        )
        let savedData = try XCTUnwrap(localOnly.defaults.data(forKey: try XCTUnwrap(localOnly.cloud.savedData.keys.first)))
        let key = try XCTUnwrap(localOnly.cloud.savedData.keys.first)

        let jsonObject = try XCTUnwrap(JSONSerialization.jsonObject(with: savedData) as? [String: Any])
        let requiredKeys = ["language", "appearance", "automaticSessionUploadEnabled", "automaticWeatherFetchEnabled"]
        XCTAssertTrue(requiredKeys.allSatisfy { jsonObject[$0] != nil })
        let decodedLegacy = try JSONDecoder().decode(AccountSettings.self, from: savedData)
        XCTAssertEqual(decodedLegacy, AccountSettings(language: .english))

        let legacyRemote = AccountSettings(language: .spanish, appearance: .light, automaticSessionUploadEnabled: true)
        sharedCloud.savedData[key] = try JSONEncoder().encode(legacyRemote)
        let merged = online.load(for: "account-legacy")
        XCTAssertEqual(merged, AccountSettings(language: .english, appearance: .light, automaticSessionUploadEnabled: true))

        let legacyLocalStore = try makeStore(cloud: sharedCloud, clock: ManualDateClock(t1))
        legacyLocalStore.defaults.set(try JSONEncoder().encode(AccountSettings(language: .spanish)), forKey: key)
        sharedCloud.savedData[key] = savedData
        XCTAssertEqual(legacyLocalStore.store.load(for: "account-legacy")?.language, .english)
    }

    /// 初回未保存ベースラインや既存保存からの更新で未変更フィールドが他端末変更を上書きしないことを検証します。
    ///
    /// 責務: 既定値から変化していない項目のタイムスタンプが更新されず、別端末の変更が保持されることを確認します。
    func testInitialBaselineSaveDoesNotOverwriteRemoteChangesOnUnchangedFields() throws {
        let sharedCloud = UbiquitousKeyValueStorePortFake()
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let t3 = Date(timeIntervalSince1970: 3_000)
        let clockB = ManualDateClock(t1)
        let deviceB = try makeStore(cloud: sharedCloud, clock: clockB)
        deviceB.store.save(AccountSettings(language: .japanese, appearance: .dark, automaticSessionUploadEnabled: true), for: "account-baseline")

        let deviceAClock = ManualDateClock(t2)
        let deviceA = try makeStore(cloud: sharedCloud, clock: deviceAClock)
        deviceA.store.save(AccountSettings(language: .english, appearance: .system, automaticSessionUploadEnabled: false), for: "account-baseline")
        XCTAssertEqual(deviceA.store.load(for: "account-baseline"), AccountSettings(language: .english, appearance: .dark, automaticSessionUploadEnabled: true))

        let offlineA = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: deviceA.defaults,
            ubiquitousStore: UbiquitousKeyValueStorePortFake(),
            notificationCenter: NotificationCenter(),
            now: { deviceAClock.now() }
        )
        clockB.set(Date(timeIntervalSince1970: 2_500))
        deviceB.store.save(AccountSettings(language: .spanish, appearance: .dark, automaticSessionUploadEnabled: true), for: "account-baseline")
        deviceAClock.set(t3)
        offlineA.save(AccountSettings(language: .english, appearance: .light, automaticSessionUploadEnabled: true), for: "account-baseline")

        let expected = AccountSettings(language: .spanish, appearance: .light, automaticSessionUploadEnabled: true)
        XCTAssertEqual(deviceA.store.load(for: "account-baseline"), expected)
    }

    /// 未保存・リモートのみ・破損データ・監視解除の境界条件を検証します。
    ///
    /// 責務: `nil` 返却、リモート初回ローカルキャッシュ、破損JSON無視、別キー無視と `remove` 時購読解除を確認します。
    func testLoadCachesRemoteLocallyAndHandlesEdgeCases() throws {
        let sharedCloud = UbiquitousKeyValueStorePortFake()
        let center = NotificationCenter()
        let freshDevice = try makeStore(cloud: sharedCloud, notificationCenter: center)
        XCTAssertNil(freshDevice.store.load(for: "missing-account"))
        XCTAssertTrue(sharedCloud.savedData.isEmpty)

        let uploader = try makeStore(cloud: sharedCloud)
        let expected = AccountSettings(language: .spanish, appearance: .dark, automaticSessionUploadEnabled: true)
        uploader.store.save(expected, for: "remote-only")
        let key = try XCTUnwrap(sharedCloud.savedData.keys.first)

        XCTAssertEqual(freshDevice.store.load(for: "remote-only"), expected)
        let offline = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: freshDevice.defaults,
            ubiquitousStore: UbiquitousKeyValueStorePortFake(),
            notificationCenter: NotificationCenter()
        )
        XCTAssertEqual(offline.load(for: "remote-only"), expected)

        var receivedCount = 0
        freshDevice.store.startObserving(for: "remote-only") { _ in receivedCount += 1 }
        let noteName = NSUbiquitousKeyValueStore.didChangeExternallyNotification
        center.post(name: noteName, object: sharedCloud, userInfo: [NSUbiquitousKeyValueStoreChangedKeysKey: ["other.key"]])
        sharedCloud.savedData[key] = Data("invalid-json".utf8)
        center.post(name: noteName, object: sharedCloud, userInfo: [NSUbiquitousKeyValueStoreChangedKeysKey: [key]])
        XCTAssertEqual(receivedCount, 0)

        freshDevice.store.remove(for: "remote-only")
        uploader.store.save(AccountSettings(language: .english), for: "remote-only")
        center.post(name: noteName, object: sharedCloud, userInfo: [NSUbiquitousKeyValueStoreChangedKeysKey: [key]])
        XCTAssertEqual(receivedCount, 0)
    }

    /// `automaticWeatherFetchEnabled` の旧 JSON 欠落互換と項目単位 LWW マージを検証します。
    ///
    /// 責務: キー欠落時の `true`/`.distantPast` 復元と、他項目との独立マージを確認します。
    func testAutomaticWeatherFetchCompatibilityAndLWWMerge() throws {
        let json = #"{"language":"english","appearance":"dark","automaticSessionUploadEnabled":true,"#
            + #""languageUpdatedAt":1000,"appearanceUpdatedAt":1000,"automaticSessionUploadEnabledUpdatedAt":1000}"#
        let decoded = try XCTUnwrap(TimestampedAccountSettingsPayload.decode(from: Data(json.utf8)))
        XCTAssertTrue(decoded.automaticWeatherFetchEnabled)
        XCTAssertEqual(decoded.automaticWeatherFetchEnabledUpdatedAt, .distantPast)

        let cloud = UbiquitousKeyValueStorePortFake()
        let clockA = ManualDateClock(Date(timeIntervalSince1970: 2_000))
        let clockB = ManualDateClock(Date(timeIntervalSince1970: 1_000))
        let deviceA = try makeStore(cloud: cloud, clock: clockA)
        let deviceB = try makeStore(cloud: cloud, clock: clockB)
        deviceB.store.save(AccountSettings(), for: "weather-lww")
        _ = deviceA.store.load(for: "weather-lww")
        let offlineA = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: deviceA.defaults, ubiquitousStore: UbiquitousKeyValueStorePortFake(),
            notificationCenter: NotificationCenter(), now: { clockA.now() }
        )
        offlineA.save(AccountSettings(automaticWeatherFetchEnabled: false), for: "weather-lww")
        clockB.set(Date(timeIntervalSince1970: 3_000))
        deviceB.store.save(AccountSettings(language: .spanish, automaticWeatherFetchEnabled: true), for: "weather-lww")
        let merged = AccountSettings(language: .spanish, automaticWeatherFetchEnabled: false)
        XCTAssertEqual(deviceA.store.load(for: "weather-lww"), merged)
    }

    /// 独立した `UserDefaults` スイートとストア境界を生成します。
    ///
    /// 責務: テスト終了時に自動掃除される分離ストア一式を構築します。
    private func makeStore(
        cloud: UbiquitousKeyValueStorePortFake = UbiquitousKeyValueStorePortFake(),
        notificationCenter: NotificationCenter = NotificationCenter(),
        clock: ManualDateClock = ManualDateClock(Date(timeIntervalSince1970: 0))
    ) throws -> (defaults: UserDefaults, cloud: UbiquitousKeyValueStorePortFake, store: UbiquitousKeyValueStoreAccountSettingsStore) {
        let suiteName = "UbiquitousKeyValueStoreAccountSettingsStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let store = UbiquitousKeyValueStoreAccountSettingsStore(
            defaults: defaults,
            ubiquitousStore: cloud,
            notificationCenter: notificationCenter,
            now: { clock.now() }
        )
        return (defaults, cloud, store)
    }
}

/// iCloud KVSテストでキー別データと同期要求を記録します。
private final class UbiquitousKeyValueStorePortFake: UbiquitousKeyValueStorePort {
    /// キーごとに保存されたテスト用同期データです。
    var savedData: [String: Data] = [:]

    /// 同期要求を受け取った回数です。
    private(set) var synchronizationCount = 0

    /// 指定キーのテスト用同期データを返します。
    ///
    /// 責務: 1件のキーに対応するFakeデータを読み込みます。
    func data(forKey key: String) -> Data? { savedData[key] }

    /// 指定キーへテスト用同期データを保存します。
    ///
    /// 責務: 1件の同期保存要求をキー別Fake領域へ記録します。
    func setData(_ data: Data, forKey key: String) { savedData[key] = data }

    /// 指定キーのテスト用同期データを削除します。
    ///
    /// 責務: 1件の削除要求をFakeのキー別データへ反映します。
    func removeObject(forKey key: String) { savedData.removeValue(forKey: key) }

    /// テスト用の同期要求を記録します。
    ///
    /// 責務: 1回の同期要求をテストから観測可能な回数へ加算します。
    @discardableResult
    func synchronize() -> Bool {
        synchronizationCount += 1
        return true
    }
}
