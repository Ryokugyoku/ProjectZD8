/// Appleアカウント単位で保持するConnection以外の設定値です。
struct AccountSettings: Codable, Equatable, Sendable {
    /// アプリ内表示に使用する言語です。
    var language: SettingsLanguage

    /// アプリ全体へ適用する外観です。
    var appearance: SettingsAppearance

    /// セッション終了時にRawログをiCloudへ自動送信するかを示します。
    var automaticSessionUploadEnabled: Bool

    /// 走行終了後に気象データを自動取得するかを示します。
    var automaticWeatherFetchEnabled: Bool

    /// 未校正（`experimental`）PIDの生値・バイト列を表示するかを示します。
    var showsExperimentalPIDs: Bool

    /// エンコードおよびデコードに使用するキー定義です。
    private enum CodingKeys: String, CodingKey {
        case language
        case appearance
        case automaticSessionUploadEnabled
        case automaticWeatherFetchEnabled
        case showsExperimentalPIDs
    }

    /// アカウント設定を構成する値を指定して生成します。
    ///
    /// 責務: 同期対象である表示設定・自動送信設定・気象自動取得設定・実験的PID表示設定を1件のアカウント設定へまとめます。
    /// - Parameters:
    ///   - language: アプリ内表示に使用する言語。
    ///   - appearance: アプリ全体へ適用する外観。
    ///   - automaticSessionUploadEnabled: セッション終了時にiCloudへ自動送信する場合は `true`。
    ///   - automaticWeatherFetchEnabled: 走行終了後に気象データを自動取得する場合は `true`。
    ///   - showsExperimentalPIDs: 未校正の実験的PIDを表示する場合は `true`。
    init(
        language: SettingsLanguage = .japanese,
        appearance: SettingsAppearance = .system,
        automaticSessionUploadEnabled: Bool = false,
        automaticWeatherFetchEnabled: Bool = true,
        showsExperimentalPIDs: Bool = false
    ) {
        self.language = language
        self.appearance = appearance
        self.automaticSessionUploadEnabled = automaticSessionUploadEnabled
        self.automaticWeatherFetchEnabled = automaticWeatherFetchEnabled
        self.showsExperimentalPIDs = showsExperimentalPIDs
    }

    /// 旧JSONとの後方互換を保ちながらアカウント設定を復元します。
    ///
    /// 責務: `automaticWeatherFetchEnabled` 欠落時は `true`、`showsExperimentalPIDs` 欠落時は `false` を補完してデコードします。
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
        self.showsExperimentalPIDs =
            try container.decodeIfPresent(Bool.self, forKey: .showsExperimentalPIDs) ?? false
    }
}

/// iOSとmacOSで共有するアプリ内表示言語です。
enum SettingsLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    /// 日本語表示を選択します。
    case japanese

    /// 英語表示を選択します。
    case english

    /// スペイン語表示を選択します。
    case spanish

    /// 選択状態とアクセシビリティ参照に使う安定識別子です。
    var id: String { rawValue }

    /// ロケール生成と SwiftUI の環境ロケールへ渡す言語識別子です。
    nonisolated var localeIdentifier: String {
        switch self {
        case .japanese:
            "ja"
        case .english:
            "en"
        case .spanish:
            "es"
        }
    }
}

/// iOSとmacOSで共有するアプリ外観設定です。
enum SettingsAppearance: String, CaseIterable, Codable, Identifiable, Sendable {
    /// システムの外観設定へ追従します。
    case system

    /// 明るい外観を選択します。
    case light

    /// 暗い外観を選択します。
    case dark

    /// 選択状態とアクセシビリティ参照に使う安定識別子です。
    var id: String { rawValue }
}
