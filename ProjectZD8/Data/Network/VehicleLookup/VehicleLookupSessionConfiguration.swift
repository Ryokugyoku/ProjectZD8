import Foundation

/// 車両調査用外部通信に使うプライバシー配慮・短時間タイムアウトの `URLSessionConfiguration` を生成します。
nonisolated enum VehicleLookupSessionConfiguration {
    /// 既定の User-Agent（端末情報やバージョンを含めない固定値）。
    static let defaultUserAgent = "RevTorqueInsight"
    /// 1 回のリクエストタイムアウト上限（秒）。
    static let requestTimeoutSeconds: TimeInterval = 10
    /// 1 回のリソース取得全体タイムアウト上限（秒）。
    static let resourceTimeoutSeconds: TimeInterval = 10

    /// 車両調査用の `ephemeral` な `URLSessionConfiguration` を生成します。
    ///
    /// 責務: Cookie 無効・URL キャッシュ無効・10 秒タイムアウト・固定 UA を設定した構成を返します。
    /// - Parameters:
    ///   - userAgent: 送信する `User-Agent` ヘッダ値。既定は `RevTorqueInsight`。
    ///   - protocolClasses: テスト用の `URLProtocol` サブクラス配列（本番では `nil`）。
    /// - Returns: 非永続かつタイムアウト制限付きの `URLSessionConfiguration`。
    static func make(
        userAgent: String = defaultUserAgent,
        protocolClasses: [AnyClass]? = nil
    ) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = ["User-Agent": userAgent]
        configuration.timeoutIntervalForRequest = requestTimeoutSeconds
        configuration.timeoutIntervalForResource = resourceTimeoutSeconds
        if let protocolClasses {
            configuration.protocolClasses = protocolClasses
        }
        return configuration
    }
}
