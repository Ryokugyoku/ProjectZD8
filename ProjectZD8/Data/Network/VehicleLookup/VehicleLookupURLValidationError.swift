import Foundation

/// 車両調査用 URL 検証や DNS 解決で発生する失敗を表します。
nonisolated enum VehicleLookupURLValidationError: Error, Sendable, Equatable {
    /// URL の形式が不正です。
    case invalidURL
    /// HTTPS 以外のスキームは許可されません。
    case insecureScheme
    /// 443 番以外のポート指定は許可されません。
    case disallowedPort
    /// URL 内のユーザー名・パスワード埋め込みは許可されません。
    case embeddedCredentialsNotAllowed
    /// ホストが空、またはローカル・内部ホスト名のため拒否されました。
    case missingOrDisallowedHost
    /// DNS 名前解決に失敗したか、有効な IP アドレスが得られませんでした。
    case dnsResolutionFailed
    /// 解決結果またはリテラル IP に非パブリック／予約アドレスが含まれています。
    case disallowedIPAddress
}
