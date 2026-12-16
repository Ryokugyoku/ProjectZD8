import CryptoKit
import Foundation

/// iCloud同期と端末ローカル保持を組み合わせてアカウント設定を保存します。
@MainActor
final class UbiquitousKeyValueStoreAccountSettingsStore: AccountSettingsStorePort {
    /// iCloudが利用できない場合も次回起動へ値を残すローカル保存先です。
    private let defaults: UserDefaults

    /// Appleアカウント間で軽量設定を同期する保存先です。
    private let ubiquitousStore: any UbiquitousKeyValueStorePort

    /// iCloudから届く外部変更を購読する通知中心です。
    private let notificationCenter: NotificationCenter

    /// 更新タイムスタンプの生成に使う現在時刻プロバイダです。
    private let now: @Sendable () -> Date

    /// 現在購読中のiCloud変更通知です。
    private var observer: NSObjectProtocol?

    /// 現在購読中のアカウント設定キーです。
    private var observedKey: String?

    /// 有効な外部変更をApplicationへ返す処理です。
    private var receiveExternalSettings: ((AccountSettings) -> Void)?

    /// ローカル保存、iCloud保存、通知中心、時刻取得を注入して生成します。
    ///
    /// 責務: アカウント設定のローカル保持・iCloud同期・更新日時記録に使う境界を固定します。
    /// - Parameters:
    ///   - defaults: オフライン再起動用のローカル保存先。
    ///   - ubiquitousStore: 端末間同期用のiCloud Key-Value Store。
    ///   - notificationCenter: iCloud外部変更を通知する中心。
    ///   - now: 変更項目へ付与する現在時刻の取得処理。
    init(
        defaults: UserDefaults = .standard,
        ubiquitousStore: any UbiquitousKeyValueStorePort = NSUbiquitousKeyValueStore.default,
        notificationCenter: NotificationCenter = .default,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.ubiquitousStore = ubiquitousStore
        self.notificationCenter = notificationCenter
        self.now = now
    }

    /// 指定アカウントの同期値とローカル値を項目単位で統合して読み込みます。
    ///
    /// 責務: 1件のアカウントキーについてiCloud値とローカル値を更新日時でマージし、差分を書き戻します。
    /// - Parameter accountIdentifier: Appleがアプリへ割り当てた空でないユーザー識別子。
    /// - Returns: 復元できた設定。未保存または不完全な場合は `nil`。
    func load(for accountIdentifier: String) -> AccountSettings? {
        let key = settingsKey(for: accountIdentifier)
        ubiquitousStore.synchronize()

        let local = decodePayload(defaults.data(forKey: key))
        let remote = decodePayload(ubiquitousStore.data(forKey: key))

        switch (local, remote) {
        case (nil, nil):
            return nil
        case let (local?, nil):
            persistRemotely(local, forKey: key)
            return local.settings
        case let (nil, remote?):
            persistLocally(remote, forKey: key)
            return remote.settings
        case let (local?, remote?):
            let merged = merge(local: local, remote: remote)
            if merged != local {
                persistLocally(merged, forKey: key)
            }
            if merged != remote {
                persistRemotely(merged, forKey: key)
            }
            return merged.settings
        }
    }

    /// 指定アカウントの設定を変更項目だけタイムスタンプ更新してローカルとiCloudへ保存します。
    ///
    /// 責務: ローカル基準値から変化した項目だけ更新日時を進め、iCloud側とのLWWマージ結果を両保存先へ反映します。
    /// - Parameters:
    ///   - settings: Connectionを含まない保存対象設定。
    ///   - accountIdentifier: Appleがアプリへ割り当てた空でないユーザー識別子。
    func save(_ settings: AccountSettings, for accountIdentifier: String) {
        let key = settingsKey(for: accountIdentifier)
        let localBase = decodePayload(defaults.data(forKey: key)) ?? .baseline
        let remote = decodePayload(ubiquitousStore.data(forKey: key))
        let tracked = trackLocalChanges(settings, against: localBase, remote: remote)
        let merged = remote.map { merge(local: tracked, remote: $0) } ?? tracked
        persistLocally(merged, forKey: key)
        persistRemotely(merged, forKey: key)
    }

    /// 指定アカウントのローカル設定とiCloud共有設定を削除します。
    ///
    /// 責務: 1件のアカウント設定キーを両方の保存先から除去して同期を要求します。
    /// - Parameter accountIdentifier: Appleがアプリへ割り当てた空でないユーザー識別子。
    func remove(for accountIdentifier: String) {
        let key = settingsKey(for: accountIdentifier)
        if observedKey == key {
            stopObserving()
        }
        defaults.removeObject(forKey: key)
        ubiquitousStore.removeObject(forKey: key)
        ubiquitousStore.synchronize()
    }

    /// 指定アカウントのiCloud外部変更を購読します。
    ///
    /// 責務: 1件のアカウント設定キーだけをiCloud変更通知から選別して購読します。
    /// - Parameters:
    ///   - accountIdentifier: Appleがアプリへ割り当てた空でないユーザー識別子。
    ///   - receive: 有効な同期設定を受け取る処理。
    func startObserving(
        for accountIdentifier: String,
        receive: @escaping (AccountSettings) -> Void
    ) {
        stopObserving()
        observedKey = settingsKey(for: accountIdentifier)
        receiveExternalSettings = receive
        observer = notificationCenter.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: ubiquitousStore,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.receiveExternalChange(notification)
            }
        }
    }

    /// 現在のiCloud外部変更購読を終了します。
    ///
    /// 責務: 登録済みの1件の通知購読とアカウント固有コールバックを破棄します。
    func stopObserving() {
        if let observer {
            notificationCenter.removeObserver(observer)
        }
        observer = nil
        observedKey = nil
        receiveExternalSettings = nil
    }

    /// iCloud変更通知から現在のアカウント設定をローカルとマージして反映します。
    ///
    /// 責務: 外部変更キーを現在のアカウントへ照合し、項目単位マージと差分書き戻し後に設定を通知します。
    /// - Parameter notification: iCloud Key-Value Storeが発行した外部変更通知。
    private func receiveExternalChange(_ notification: Notification) {
        guard
            let observedKey,
            let changedKeys = notification.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey]
                as? [String],
            changedKeys.contains(observedKey),
            let remote = decodePayload(ubiquitousStore.data(forKey: observedKey))
        else { return }

        let local = decodePayload(defaults.data(forKey: observedKey))
        let merged = local.map { merge(local: $0, remote: remote) } ?? remote
        if merged != local {
            persistLocally(merged, forKey: observedKey)
        }
        if merged != remote {
            persistRemotely(merged, forKey: observedKey)
        }
        receiveExternalSettings?(merged.settings)
    }

    /// Appleユーザー識別子を直接保存しないアカウント固有キーへ変換します。
    ///
    /// 責務: 1件のAppleユーザー識別子をSHA-256名前空間付き設定キーへ変換します。
    /// - Parameter accountIdentifier: Appleがアプリへ割り当てたユーザー識別子。
    /// - Returns: スキーマ世代と不可逆フィンガープリントを含む保存キー。
    private func settingsKey(for accountIdentifier: String) -> String {
        let digest = SHA256.hash(data: Data(accountIdentifier.utf8))
        let fingerprint = digest.map { String(format: "%02x", $0) }.joined()
        return "settings.account.v1.\(fingerprint)"
    }

    /// 任意の保存データを更新日時付きのアカウント設定エンベロープへ復元します。
    ///
    /// 責務: 新形式エンベロープを優先復号し、旧形式JSONは各項目の更新日時を `distantPast` として復元します。
    /// - Parameter data: iCloudまたはローカル保存先から読み込んだデータ。
    /// - Returns: 復号できたエンベロープ。不完全または未保存の場合は `nil`。
    private func decodePayload(_ data: Data?) -> TimestampedAccountSettingsPayload? {
        guard let data else { return nil }
        let decoder = JSONDecoder()
        if let payload = try? decoder.decode(TimestampedAccountSettingsPayload.self, from: data) {
            return payload
        }
        guard let legacySettings = try? decoder.decode(AccountSettings.self, from: data) else {
            return nil
        }
        return TimestampedAccountSettingsPayload(
            settings: legacySettings,
            languageUpdatedAt: .distantPast,
            appearanceUpdatedAt: .distantPast,
            automaticSessionUploadEnabledUpdatedAt: .distantPast
        )
    }

    /// 統合済みの設定エンベロープをローカル保存へ反映します。
    ///
    /// 責務: 1件のアカウント設定エンベロープをオフライン再起動用データとして保存します。
    /// - Parameters:
    ///   - payload: 保存する更新日時付きアカウント設定。
    ///   - key: アカウント固有の保存キー。
    private func persistLocally(_ payload: TimestampedAccountSettingsPayload, forKey key: String) {
        guard let data = try? JSONEncoder().encode(payload) else { return }
        defaults.set(data, forKey: key)
    }

    /// 統合済みの設定エンベロープをiCloudへ保存して同期を要求します。
    ///
    /// 責務: 1件のアカウント設定エンベロープをiCloud Key-Value Storeへ書き出し即時同期を促します。
    /// - Parameters:
    ///   - payload: 同期する更新日時付きアカウント設定。
    ///   - key: アカウント固有の保存キー。
    private func persistRemotely(_ payload: TimestampedAccountSettingsPayload, forKey key: String) {
        guard let data = try? JSONEncoder().encode(payload) else { return }
        ubiquitousStore.setData(data, forKey: key)
        ubiquitousStore.synchronize()
    }

    /// 新しい設定値とローカル基準値を比較し、変更された項目だけを更新日時付きで構築します。
    ///
    /// 責務: ローカル基準値から値が変化した項目だけ単調時刻を進め、未変更項目の既存日時を維持します。
    /// - Parameters:
    ///   - newSettings: 保存要求された設定値。
    ///   - localBase: ローカル保存済みエンベロープ、または未保存ベースライン。
    ///   - remote: 現在のiCloud側エンベロープ。
    /// - Returns: 変更追跡済みのアカウント設定エンベロープ。
    private func trackLocalChanges(
        _ newSettings: AccountSettings,
        against localBase: TimestampedAccountSettingsPayload,
        remote: TimestampedAccountSettingsPayload?
    ) -> TimestampedAccountSettingsPayload {
        let currentTimestamp = now()
        let language = trackFieldUpdate(
            newValue: newSettings.language,
            localValue: localBase.language,
            localUpdatedAt: localBase.languageUpdatedAt,
            remoteUpdatedAt: remote?.languageUpdatedAt,
            currentTimestamp: currentTimestamp
        )
        let appearance = trackFieldUpdate(
            newValue: newSettings.appearance,
            localValue: localBase.appearance,
            localUpdatedAt: localBase.appearanceUpdatedAt,
            remoteUpdatedAt: remote?.appearanceUpdatedAt,
            currentTimestamp: currentTimestamp
        )
        let automaticUpload = trackFieldUpdate(
            newValue: newSettings.automaticSessionUploadEnabled,
            localValue: localBase.automaticSessionUploadEnabled,
            localUpdatedAt: localBase.automaticSessionUploadEnabledUpdatedAt,
            remoteUpdatedAt: remote?.automaticSessionUploadEnabledUpdatedAt,
            currentTimestamp: currentTimestamp
        )
        return TimestampedAccountSettingsPayload(
            settings: AccountSettings(
                language: language.value,
                appearance: appearance.value,
                automaticSessionUploadEnabled: automaticUpload.value
            ),
            languageUpdatedAt: language.updatedAt,
            appearanceUpdatedAt: appearance.updatedAt,
            automaticSessionUploadEnabledUpdatedAt: automaticUpload.updatedAt
        )
    }

    /// 1フィールドの更新有無を判定し、変化した場合だけ単調増加する更新日時を割り当てます。
    ///
    /// 責務: 値変化時のみ既存最大時刻より進んだ現在時刻を返し、未変更時はローカル日時を保ちます。
    private func trackFieldUpdate<Value: Equatable>(
        newValue: Value,
        localValue: Value,
        localUpdatedAt: Date,
        remoteUpdatedAt: Date?,
        currentTimestamp: Date
    ) -> (value: Value, updatedAt: Date) {
        guard newValue != localValue else {
            return (localValue, localUpdatedAt)
        }
        let existingMaxUpdatedAt = max(localUpdatedAt, remoteUpdatedAt ?? .distantPast)
        let monotonicTimestamp = max(currentTimestamp, existingMaxUpdatedAt.addingTimeInterval(0.001))
        return (newValue, monotonicTimestamp)
    }

    /// ローカルとiCloudの設定エンベロープを項目単位でLWWマージします。
    ///
    /// 責務: 3項目それぞれで更新日時が真に新しいローカル値を優先し、同値・同時刻はリモートを採用します。
    /// - Parameters:
    ///   - local: ローカル側のアカウント設定エンベロープ。
    ///   - remote: iCloud側のアカウント設定エンベロープ。
    /// - Returns: 項目単位で統合されたエンベロープ。
    private func merge(
        local: TimestampedAccountSettingsPayload,
        remote: TimestampedAccountSettingsPayload
    ) -> TimestampedAccountSettingsPayload {
        let language = resolveField(
            localValue: local.language,
            localUpdatedAt: local.languageUpdatedAt,
            remoteValue: remote.language,
            remoteUpdatedAt: remote.languageUpdatedAt
        )
        let appearance = resolveField(
            localValue: local.appearance,
            localUpdatedAt: local.appearanceUpdatedAt,
            remoteValue: remote.appearance,
            remoteUpdatedAt: remote.appearanceUpdatedAt
        )
        let automaticUpload = resolveField(
            localValue: local.automaticSessionUploadEnabled,
            localUpdatedAt: local.automaticSessionUploadEnabledUpdatedAt,
            remoteValue: remote.automaticSessionUploadEnabled,
            remoteUpdatedAt: remote.automaticSessionUploadEnabledUpdatedAt
        )
        return TimestampedAccountSettingsPayload(
            settings: AccountSettings(
                language: language.value,
                appearance: appearance.value,
                automaticSessionUploadEnabled: automaticUpload.value
            ),
            languageUpdatedAt: language.updatedAt,
            appearanceUpdatedAt: appearance.updatedAt,
            automaticSessionUploadEnabledUpdatedAt: automaticUpload.updatedAt
        )
    }

    /// 1フィールドのローカル候補とリモート候補を更新日時で調停します。
    ///
    /// 責務: ローカル更新日時がリモートより厳密に新しい場合のみローカルを選択し、その他はリモートを採用します。
    private func resolveField<Value>(
        localValue: Value,
        localUpdatedAt: Date,
        remoteValue: Value,
        remoteUpdatedAt: Date
    ) -> (value: Value, updatedAt: Date) {
        if localUpdatedAt > remoteUpdatedAt {
            return (localValue, localUpdatedAt)
        }
        return (remoteValue, remoteUpdatedAt)
    }

    /// 項目別の更新日時と旧バージョン互換3キーを同一階層で保持する内部エンベロープです。
    private struct TimestampedAccountSettingsPayload: Codable, Equatable {
        /// 未保存時の初期比較基準となる既定値エンベロープです。
        static let baseline = Self(
            settings: AccountSettings(),
            languageUpdatedAt: .distantPast,
            appearanceUpdatedAt: .distantPast,
            automaticSessionUploadEnabledUpdatedAt: .distantPast
        )

        /// アプリ内表示に使用する言語です。
        var language: SettingsLanguage

        /// アプリ全体へ適用する外観です。
        var appearance: SettingsAppearance

        /// セッション終了時にRawログをiCloudへ自動送信するかを示します。
        var automaticSessionUploadEnabled: Bool

        /// `language` 項目の最終更新日時です。
        var languageUpdatedAt: Date

        /// `appearance` 項目の最終更新日時です。
        var appearanceUpdatedAt: Date

        /// `automaticSessionUploadEnabled` 項目の最終更新日時です。
        var automaticSessionUploadEnabledUpdatedAt: Date

        /// 設定値と項目別更新日時を指定して生成します。
        ///
        /// 責務: 3項目の設定値と対応する更新日時を1件の永続化エンベロープへまとめます。
        init(
            settings: AccountSettings,
            languageUpdatedAt: Date,
            appearanceUpdatedAt: Date,
            automaticSessionUploadEnabledUpdatedAt: Date
        ) {
            self.language = settings.language
            self.appearance = settings.appearance
            self.automaticSessionUploadEnabled = settings.automaticSessionUploadEnabled
            self.languageUpdatedAt = languageUpdatedAt
            self.appearanceUpdatedAt = appearanceUpdatedAt
            self.automaticSessionUploadEnabledUpdatedAt = automaticSessionUploadEnabledUpdatedAt
        }

        /// エンベロープが保持するアカウント設定値へ変換します。
        var settings: AccountSettings {
            AccountSettings(
                language: language,
                appearance: appearance,
                automaticSessionUploadEnabled: automaticSessionUploadEnabled
            )
        }
    }
}
