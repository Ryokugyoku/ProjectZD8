import Foundation

/// アカウント設定の現在ロケールを複数アクター間で安全に保持・共有します。
nonisolated final class AccountSettingsLocaleLock: @unchecked Sendable {
    /// 読み書きを直列化するロックです。
    private let lock = NSLock()

    /// ロック保護下で保持する現在のロケールです。
    private var locale: Locale

    /// 初期ロケールを指定して保持インスタンスを生成します。
    ///
    /// 責務: 初期表示言語に対応するロケールをスレッドセーフな保持状態へ設定します。
    /// - Parameter initialLocale: 初期状態のロケール。
    init(initialLocale: Locale) {
        self.locale = initialLocale
    }

    /// 現在保持しているロケールを取得します。
    ///
    /// 責務: 非 `@MainActor` コンテキストを含む任意のスレッドから最新のロケールを競合なく読み取ります。
    /// - Returns: ロック下で読み取られた現在のロケール。
    func current() -> Locale {
        lock.lock()
        defer { lock.unlock() }
        return locale
    }

    /// 保持しているロケールを新しい値へ更新します。
    ///
    /// 責務: 設定変更やアカウント切替時に参照元へ最新のロケールを原子的に反映します。
    /// - Parameter nextLocale: 更新後のロケール。
    func update(_ nextLocale: Locale) {
        lock.lock()
        defer { lock.unlock() }
        locale = nextLocale
    }
}
