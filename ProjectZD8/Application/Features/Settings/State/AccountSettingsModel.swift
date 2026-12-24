import Foundation
import Observation

/// アカウント設定操作を保存、復元、端末間同期へ変換します。
@MainActor
@Observable
final class AccountSettingsModel {
    /// ルート画面と設定画面が描画する現在の設定です。
    var settings: AccountSettings

    /// アカウント設定の保存、復元、同期監視を行うユースケースです。
    @ObservationIgnored
    private let useCase: AccountSettingsUseCase

    /// 現在設定を読み書きするAppleユーザー識別子です。
    @ObservationIgnored
    private var accountIdentifier: String?

    /// 非 `@MainActor` コンテキストから現在設定のロケールを安全に参照するためのロック付き保持値です。
    @ObservationIgnored
    private let currentLocaleLock: AccountSettingsLocaleLock

    /// 初期設定とユースケースを注入してモデルを生成します。
    ///
    /// 責務: アカウント設定の状態遷移を保存と同期のユースケースへ結び付けます。
    /// - Parameters:
    ///   - settings: アカウント確定前に表示する初期設定。
    ///   - useCase: 設定の保存、復元、同期監視を行うユースケース。
    init(
        settings: AccountSettings,
        useCase: AccountSettingsUseCase
    ) {
        self.settings = settings
        self.useCase = useCase
        self.currentLocaleLock = AccountSettingsLocaleLock(
            initialLocale: Locale(identifier: settings.language.localeIdentifier)
        )
    }

    /// 任意のアクターから現在のアカウント設定言語に対応するロケールを取得します。
    ///
    /// 責務: `FoundationModels` 等バックグラウンド実行処理へアプリ内言語設定を安全に提供します。
    nonisolated var currentLocale: Locale {
        currentLocaleLock.current()
    }

    /// 受け取った設定操作をアカウント状態または保存済み設定へ反映します。
    ///
    /// 責務: 1件のアカウント設定操作を対応する状態遷移と保存要求へ変換します。
    /// - Parameter action: App層または設定画面から通知された型付き操作。
    func send(_ action: AccountSettingsAction) {
        switch action {
        case let .accountIdentifierChanged(identifier):
            activateAccount(identifier)
        case let .languageSelected(language):
            var updated = settings
            updated.language = language
            applySettings(updated)
            saveIfAccountIsActive()
        case let .appearanceSelected(appearance):
            settings.appearance = appearance
            saveIfAccountIsActive()
        case let .automaticSessionUploadChanged(isEnabled):
            settings.automaticSessionUploadEnabled = isEnabled
            saveIfAccountIsActive()
        case let .automaticWeatherFetchChanged(isEnabled):
            settings.automaticWeatherFetchEnabled = isEnabled
            saveIfAccountIsActive()
        case let .showsExperimentalPIDsChanged(isEnabled):
            settings.showsExperimentalPIDs = isEnabled
            saveIfAccountIsActive()
        case .refreshRequested:
            refreshIfAccountIsActive()
        }
    }

    /// 認証済みアカウントが存在する場合だけ設定を再読込し、変化があれば表示状態へ反映します。
    ///
    /// 責務: 前面復帰時にiCloud同期とローカル保存をLWWマージで再読込し、不要な通知を抑えつつ最新値を反映します。
    private func refreshIfAccountIsActive() {
        guard let accountIdentifier, !accountIdentifier.isEmpty else { return }
        let reloaded = useCase.load(for: accountIdentifier)
        if reloaded != settings {
            applySettings(reloaded)
        }
    }

    /// 指定されたアカウントへ保存・同期スコープを切り替えます。
    ///
    /// 責務: 以前の監視を終了して現在のアカウント設定だけを復元および購読します。
    /// - Parameter identifier: 新しいAppleユーザー識別子。未認証の場合は `nil`。
    private func activateAccount(_ identifier: String?) {
        guard identifier != accountIdentifier else { return }
        useCase.stopObserving()
        accountIdentifier = identifier

        guard let identifier, !identifier.isEmpty else {
            applySettings(AccountSettings())
            return
        }

        applySettings(useCase.load(for: identifier))
        useCase.startObserving(for: identifier) { [weak self] synchronizedSettings in
            self?.applySettings(synchronizedSettings)
        }
    }

    /// 設定値を更新し、別アクター参照用の現在ロケールも同期します。
    ///
    /// 責務: 画面状態とスレッドセーフなロケール保持値の整合を保ちます。
    private func applySettings(_ newValue: AccountSettings) {
        settings = newValue
        let nextLocale = Locale(identifier: newValue.language.localeIdentifier)
        currentLocaleLock.update(nextLocale)
    }

    /// 認証済みアカウントが存在する場合だけ現在設定を保存します。
    ///
    /// 責務: 現在の表示設定とセッション自動送信設定を有効な1件のアカウントスコープへ保存します。
    private func saveIfAccountIsActive() {
        guard let accountIdentifier else { return }
        useCase.save(settings, for: accountIdentifier)
    }
}
