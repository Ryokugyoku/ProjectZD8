import Foundation

/// 項目別の更新日時と旧バージョン互換キーを同一階層で保持するアカウント設定エンベロープです。
struct TimestampedAccountSettingsPayload: Codable, Equatable, Sendable {
    /// 未保存時の初期比較基準となる既定値エンベロープです。
    static let baseline = Self(
        settings: AccountSettings(),
        languageUpdatedAt: .distantPast,
        appearanceUpdatedAt: .distantPast,
        automaticSessionUploadEnabledUpdatedAt: .distantPast,
        automaticWeatherFetchEnabledUpdatedAt: .distantPast
    )

    /// アプリ内表示に使用する言語です。
    var language: SettingsLanguage

    /// アプリ全体へ適用する外観です。
    var appearance: SettingsAppearance

    /// セッション終了時にRawログをiCloudへ自動送信するかを示します。
    var automaticSessionUploadEnabled: Bool

    /// 走行終了後に気象データを自動取得するかを示します。
    var automaticWeatherFetchEnabled: Bool

    /// `language` 項目の最終更新日時です。
    var languageUpdatedAt: Date

    /// `appearance` 項目の最終更新日時です。
    var appearanceUpdatedAt: Date

    /// `automaticSessionUploadEnabled` 項目の最終更新日時です。
    var automaticSessionUploadEnabledUpdatedAt: Date

    /// `automaticWeatherFetchEnabled` 項目の最終更新日時です。
    var automaticWeatherFetchEnabledUpdatedAt: Date

    /// エンコードおよびデコードに使用するキー定義です。
    private enum CodingKeys: String, CodingKey {
        case language
        case appearance
        case automaticSessionUploadEnabled
        case automaticWeatherFetchEnabled
        case languageUpdatedAt
        case appearanceUpdatedAt
        case automaticSessionUploadEnabledUpdatedAt
        case automaticWeatherFetchEnabledUpdatedAt
    }

    /// 設定値と項目別更新日時を指定して生成します。
    ///
    /// 責務: 4項目の設定値と対応する更新日時を1件の永続化エンベロープへまとめます。
    /// - Parameters:
    ///   - settings: 保存または同期対象のアカウント設定。
    ///   - languageUpdatedAt: `language` 項目の更新日時。
    ///   - appearanceUpdatedAt: `appearance` 項目の更新日時。
    ///   - automaticSessionUploadEnabledUpdatedAt: `automaticSessionUploadEnabled` 項目の更新日時。
    ///   - automaticWeatherFetchEnabledUpdatedAt: `automaticWeatherFetchEnabled` 項目の更新日時。
    init(
        settings: AccountSettings,
        languageUpdatedAt: Date,
        appearanceUpdatedAt: Date,
        automaticSessionUploadEnabledUpdatedAt: Date,
        automaticWeatherFetchEnabledUpdatedAt: Date = .distantPast
    ) {
        self.language = settings.language
        self.appearance = settings.appearance
        self.automaticSessionUploadEnabled = settings.automaticSessionUploadEnabled
        self.automaticWeatherFetchEnabled = settings.automaticWeatherFetchEnabled
        self.languageUpdatedAt = languageUpdatedAt
        self.appearanceUpdatedAt = appearanceUpdatedAt
        self.automaticSessionUploadEnabledUpdatedAt = automaticSessionUploadEnabledUpdatedAt
        self.automaticWeatherFetchEnabledUpdatedAt = automaticWeatherFetchEnabledUpdatedAt
    }

    /// 旧エンベロープJSONとの後方互換を保ちながら復元します。
    ///
    /// 責務: `automaticWeatherFetchEnabled` 関連キーが欠落した旧JSONを既定値 `true`・`.distantPast` として復号します。
    /// - Parameter decoder: 永続化または同期データのデコーダ。
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.language = try container.decode(SettingsLanguage.self, forKey: .language)
        self.appearance = try container.decode(SettingsAppearance.self, forKey: .appearance)
        self.automaticSessionUploadEnabled = try container.decode(
            Bool.self,
            forKey: .automaticSessionUploadEnabled
        )
        self.automaticWeatherFetchEnabled =
            try container.decodeIfPresent(Bool.self, forKey: .automaticWeatherFetchEnabled) ?? true
        self.languageUpdatedAt = try container.decode(Date.self, forKey: .languageUpdatedAt)
        self.appearanceUpdatedAt = try container.decode(Date.self, forKey: .appearanceUpdatedAt)
        self.automaticSessionUploadEnabledUpdatedAt = try container.decode(
            Date.self,
            forKey: .automaticSessionUploadEnabledUpdatedAt
        )
        self.automaticWeatherFetchEnabledUpdatedAt =
            try container.decodeIfPresent(
                Date.self,
                forKey: .automaticWeatherFetchEnabledUpdatedAt
            ) ?? .distantPast
    }

    /// エンベロープが保持するアカウント設定値へ変換します。
    var settings: AccountSettings {
        AccountSettings(
            language: language,
            appearance: appearance,
            automaticSessionUploadEnabled: automaticSessionUploadEnabled,
            automaticWeatherFetchEnabled: automaticWeatherFetchEnabled
        )
    }

    /// 任意の保存データを更新日時付きのアカウント設定エンベロープへ復元します。
    ///
    /// 責務: 新形式エンベロープを優先復号し、旧形式JSONは各項目の更新日時を `.distantPast` として復元します。
    /// - Parameter data: iCloudまたはローカル保存先から読み込んだデータ。
    /// - Returns: 復号できたエンベロープ。不完全または未保存の場合は `nil`。
    static func decode(from data: Data?) -> Self? {
        guard let data else { return nil }
        let decoder = JSONDecoder()
        if let payload = try? decoder.decode(Self.self, from: data) {
            return payload
        }
        guard let legacySettings = try? decoder.decode(AccountSettings.self, from: data) else {
            return nil
        }
        return Self(
            settings: legacySettings,
            languageUpdatedAt: .distantPast,
            appearanceUpdatedAt: .distantPast,
            automaticSessionUploadEnabledUpdatedAt: .distantPast,
            automaticWeatherFetchEnabledUpdatedAt: .distantPast
        )
    }

    /// 新しい設定値とローカル基準値を比較し、変更された項目だけを更新日時付きで構築します。
    ///
    /// 責務: ローカル基準値から値が変化した項目だけ単調時刻を進め、未変更項目の既存日時を維持します。
    /// - Parameters:
    ///   - newSettings: 保存要求された設定値。
    ///   - localBase: ローカル保存済みエンベロープ、または未保存ベースライン。
    ///   - remote: 現在のiCloud側エンベロープ。
    ///   - currentTimestamp: 変更項目へ割り当てる現在時刻。
    /// - Returns: 変更追跡済みのアカウント設定エンベロープ。
    static func trackingLocalChanges(
        _ newSettings: AccountSettings,
        against localBase: Self,
        remote: Self?,
        currentTimestamp: Date
    ) -> Self {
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
        let automaticWeatherFetch = trackFieldUpdate(
            newValue: newSettings.automaticWeatherFetchEnabled,
            localValue: localBase.automaticWeatherFetchEnabled,
            localUpdatedAt: localBase.automaticWeatherFetchEnabledUpdatedAt,
            remoteUpdatedAt: remote?.automaticWeatherFetchEnabledUpdatedAt,
            currentTimestamp: currentTimestamp
        )
        return Self(
            settings: AccountSettings(
                language: language.value,
                appearance: appearance.value,
                automaticSessionUploadEnabled: automaticUpload.value,
                automaticWeatherFetchEnabled: automaticWeatherFetch.value
            ),
            languageUpdatedAt: language.updatedAt,
            appearanceUpdatedAt: appearance.updatedAt,
            automaticSessionUploadEnabledUpdatedAt: automaticUpload.updatedAt,
            automaticWeatherFetchEnabledUpdatedAt: automaticWeatherFetch.updatedAt
        )
    }

    /// ローカルとiCloudの設定エンベロープを項目単位でLWWマージします。
    ///
    /// 責務: 4項目それぞれで更新日時が真に新しいローカル値を優先し、同値・同時刻はリモートを採用します。
    /// - Parameters:
    ///   - local: ローカル側のアカウント設定エンベロープ。
    ///   - remote: iCloud側のアカウント設定エンベロープ。
    /// - Returns: 項目単位で統合されたエンベロープ。
    static func merge(local: Self, remote: Self) -> Self {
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
        let automaticWeatherFetch = resolveField(
            localValue: local.automaticWeatherFetchEnabled,
            localUpdatedAt: local.automaticWeatherFetchEnabledUpdatedAt,
            remoteValue: remote.automaticWeatherFetchEnabled,
            remoteUpdatedAt: remote.automaticWeatherFetchEnabledUpdatedAt
        )
        return Self(
            settings: AccountSettings(
                language: language.value,
                appearance: appearance.value,
                automaticSessionUploadEnabled: automaticUpload.value,
                automaticWeatherFetchEnabled: automaticWeatherFetch.value
            ),
            languageUpdatedAt: language.updatedAt,
            appearanceUpdatedAt: appearance.updatedAt,
            automaticSessionUploadEnabledUpdatedAt: automaticUpload.updatedAt,
            automaticWeatherFetchEnabledUpdatedAt: automaticWeatherFetch.updatedAt
        )
    }

    /// 1フィールドの更新有無を判定し、変化した場合だけ単調増加する更新日時を割り当てます。
    ///
    /// 責務: 値変化時のみ既存最大時刻より進んだ現在時刻を返し、未変更時はローカル日時を保ちます。
    private static func trackFieldUpdate<Value: Equatable>(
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

    /// 1フィールドのローカル候補とリモート候補を更新日時で調停します。
    ///
    /// 責務: ローカル更新日時がリモートより厳密に新しい場合のみローカルを選択し、その他はリモートを採用します。
    private static func resolveField<Value>(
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
}
