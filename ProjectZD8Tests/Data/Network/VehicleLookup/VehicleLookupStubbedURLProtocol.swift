import Foundation
@testable import ProjectZD8

/// オフライン単体テスト用の固定 HTTP 応答種別です。
nonisolated enum VehicleLookupStubResponse: Sendable {
    /// 指定ステータス・ヘッダ・ボディ（任意チャンク分割）を返します。
    case response(status: Int, headers: [String: String] = [:], body: Data = Data(), chunkSize: Int? = nil)
    /// 3xx リダイレクト応答を返します。
    case redirect(status: Int = 302, location: String?)
    /// 非 HTTP 応答（`URLResponse`）を返します。
    case nonHTTPResponse
    /// 指定 `URLError` で失敗します。
    case failure(URLError.Code)
}

/// `VehicleLookupStubbedURLProtocol` へ応答を登録し、送信済みリクエストを記録するスレッドセーフなレジストリです。
nonisolated final class VehicleLookupStubbedNetwork: @unchecked Sendable {
    /// `URLProtocol` インスタンスから参照される共有レジストリ。
    static let shared = VehicleLookupStubbedNetwork()

    private let lock = NSLock()
    private var queuesByURL: [String: [VehicleLookupStubResponse]] = [:]
    private var recorded: [URLRequest] = []

    /// 受信したすべてのリクエストを時系列で返します。
    var requests: [URLRequest] {
        lock.withLock { recorded }
    }

    /// 登録済みスタブとリクエスト履歴を初期化します。
    ///
    /// 責務: テスト間の状態リークを防止します。
    func reset() {
        lock.withLock {
            queuesByURL = [:]
            recorded = []
        }
    }

    /// 指定 URL に対して順番に返す応答列を登録します。
    ///
    /// 責務: リダイレクトループやリトライ確認向けに同一 URL への複数応答を順序返却できるようにします。
    func enqueue(_ urlString: String, responses: [VehicleLookupStubResponse]) {
        lock.withLock {
            queuesByURL[urlString, default: []].append(contentsOf: responses)
        }
    }

    /// 指定 URL に単一の応答を登録します。
    ///
    /// 責務: 1 回限りの HTTP 応答を簡潔に登録します。
    func stub(_ urlString: String, _ response: VehicleLookupStubResponse) {
        enqueue(urlString, responses: [response])
    }

    /// リクエストを記録し、次の登録済み応答を取り出します。
    ///
    /// 責務: 最後の 1 件のみ残っている場合は繰り返し利用せず消費して返します。
    func dequeue(for request: URLRequest) -> VehicleLookupStubResponse? {
        lock.withLock {
            recorded.append(request)
            guard let urlString = request.url?.absoluteString,
                  var queue = queuesByURL[urlString],
                  !queue.isEmpty else {
                return nil
            }
            let first = queue.removeFirst()
            queuesByURL[urlString] = queue
            return first
        }
    }

    /// テスト用 `ephemeral` な `URLSessionConfiguration` を生成します。
    ///
    /// 責務: `VehicleLookupStubbedURLProtocol` のみをプロトコルに組み込んだセッション構成を返します。
    static func makeSessionConfiguration(
        userAgent: String = VehicleLookupSessionConfiguration.defaultUserAgent
    ) -> URLSessionConfiguration {
        VehicleLookupSessionConfiguration.make(
            userAgent: userAgent,
            protocolClasses: [VehicleLookupStubbedURLProtocol.self]
        )
    }
}

/// 登録済みスタブ応答のみを返し、実ネットワーク通信を完全に遮断するテスト用 `URLProtocol` です。
nonisolated final class VehicleLookupStubbedURLProtocol: URLProtocol, @unchecked Sendable {
    /// すべてのリクエストを捕捉します。
    override class func canInit(with request: URLRequest) -> Bool { true }

    /// リクエストをそのまま返します。
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    /// 登録済みの応答を配送します。
    ///
    /// 責務: スタブ未登録時は `.badURL` エラーで即失敗し、実ネットワーク通信を一切発生させません。
    override func startLoading() {
        guard let url = request.url,
              let stub = VehicleLookupStubbedNetwork.shared.dequeue(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        switch stub {
        case .response(let status, let headers, let body, let chunkSize):
            sendResponse(url: url, status: status, headers: headers, body: body, chunkSize: chunkSize)
        case .redirect(let status, let location):
            sendRedirect(url: url, status: status, location: location)
        case .nonHTTPResponse:
            let response = URLResponse(url: url, mimeType: "text/plain", expectedContentLength: 0, textEncodingName: nil)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }

    /// 読み込み停止時の後処理を行います。
    override func stopLoading() {}

    /// 通常の HTTP 応答とチャンク分割ボディを送信します。
    private func sendResponse(
        url: URL,
        status: Int,
        headers: [String: String],
        body: Data,
        chunkSize: Int?
    ) {
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotParseResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in Self.split(body, chunkSize: chunkSize) where !chunk.isEmpty {
            client?.urlProtocol(self, didLoad: chunk)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    /// 3xx リダイレクト応答を送信します（`URLSession` が自動リダイレクトを抑止した際に受け取る 3xx 応答を模倣）。
    private func sendRedirect(url: URL, status: Int, location: String?) {
        var headers: [String: String] = [:]
        if let location {
            headers["Location"] = location
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotParseResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// ボディデータを指定サイズで分割します。
    private static func split(_ body: Data, chunkSize: Int?) -> [Data] {
        guard let chunkSize, chunkSize > 0, body.count > chunkSize else {
            return [body]
        }
        return stride(from: 0, to: body.count, by: chunkSize).map {
            body.subdata(in: $0..<min($0 + chunkSize, body.count))
        }
    }
}
