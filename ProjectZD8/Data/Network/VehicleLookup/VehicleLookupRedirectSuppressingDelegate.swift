import Foundation

/// `URLSession` の自動リダイレクトを抑止し、呼び出し側で手動検証できるようにする delegate です。
nonisolated final class VehicleLookupRedirectSuppressingDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    /// delegate を初期化します。
    ///
    /// 責務: 自動リダイレクト抑止用 delegate インスタンスを生成します。
    override init() {
        super.init()
    }

    /// HTTP リダイレクト要求を受け取った際に自動追従を拒否します。
    ///
    /// 責務: `completionHandler(nil)` を呼び、3xx 応答をそのまま呼び出し側へ返させます。
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
