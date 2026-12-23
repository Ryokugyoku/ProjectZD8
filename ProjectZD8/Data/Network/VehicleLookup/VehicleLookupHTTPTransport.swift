import Foundation

/// SSRF 検証・自動リダイレクト抑止・実受信バイト上限付きストリーミング取得を担う共通 HTTP トランスポートです。
nonisolated struct VehicleLookupHTTPTransport: Sendable {
    /// 単一ホップ HTTP 応答の分類結果。
    nonisolated enum SingleHopOutcome: Sendable, Equatable {
        /// 3xx リダイレクト応答。
        case redirect(statusCode: Int, location: String?)
        /// 非リダイレクト応答。
        case response(statusCode: Int, rawContentType: String?, mimeType: String?, body: Data)
    }

    private let urlValidator: VehicleLookupURLValidator
    private let sessionConfiguration: URLSessionConfiguration
    private let redirectDelegate = VehicleLookupRedirectSuppressingDelegate()

    /// トランスポートを生成します。
    ///
    /// 責務: URL 検証器と非永続 `URLSessionConfiguration` を保持します。
    /// - Parameters:
    ///   - urlValidator: 各リクエストおよびリダイレクト先を検証する URL 検証器。
    ///   - sessionConfiguration: 通信に使用する構成（既定は `VehicleLookupSessionConfiguration.make()`）。
    init(
        urlValidator: VehicleLookupURLValidator = VehicleLookupURLValidator(),
        sessionConfiguration: URLSessionConfiguration = VehicleLookupSessionConfiguration.make()
    ) {
        self.urlValidator = urlValidator
        self.sessionConfiguration = (sessionConfiguration.copy() as? URLSessionConfiguration)
            ?? sessionConfiguration
    }

    /// URL を SSRF 検証した上で単一ホップの HTTP リクエストを実行します。
    ///
    /// 責務: 自動リダイレクトを抑止し、許可 `Content-Type` 確認後に `URLSession.bytes(for:)` で実受信バイト数を監視して読み取ります。
    /// - Parameters:
    ///   - url: 取得対象の URL。
    ///   - maxBytes: 許可する最大受信バイト数（超過時は即座に打ち切ります）。
    ///   - allowedMimeTypes: 2xx 応答時に許可する小文字 MIME タイプ集合（`nil` の場合は検査しません）。
    /// - Returns: リダイレクトまたは実受信ボディ付きの応答。
    func sendSingleHop(
        url: URL,
        maxBytes: Int,
        allowedMimeTypes: Set<String>? = nil
    ) async throws -> SingleHopOutcome {
        try Task.checkCancellation()
        let validatedURL = try await validateURL(url)
        let session = URLSession(configuration: sessionConfiguration, delegate: redirectDelegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        do {
            let request = makeRequest(for: validatedURL)
            let (asyncBytes, response) = try await session.bytes(for: request, delegate: redirectDelegate)
            return try await processSingleHopResponse(
                asyncBytes: asyncBytes,
                response: response,
                maxBytes: maxBytes,
                allowedMimeTypes: allowedMimeTypes
            )
        } catch let error as SafeHTTPWebPageFetchError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .timedOut {
            try Task.checkCancellation()
            throw SafeHTTPWebPageFetchError.timedOut
        } catch {
            try Task.checkCancellation()
            throw SafeHTTPWebPageFetchError.networkFailed
        }
    }

    /// 単一ホップの HTTP 応答ヘッダ・ステータス・MIME 検証と本文ストリーム読取を実行します。
    ///
    /// 責務: `sendSingleHop` の複雑度を抑えつつリダイレクト・許可 MIME・受信サイズ制限を強制します。
    private func processSingleHopResponse(
        asyncBytes: URLSession.AsyncBytes,
        response: URLResponse,
        maxBytes: Int,
        allowedMimeTypes: Set<String>?
    ) async throws -> SingleHopOutcome {
        guard let http = response as? HTTPURLResponse else {
            throw SafeHTTPWebPageFetchError.networkFailed
        }
        if isRedirectStatus(http.statusCode) {
            return .redirect(
                statusCode: http.statusCode,
                location: http.value(forHTTPHeaderField: "Location")
            )
        }
        let rawContentType = http.value(forHTTPHeaderField: "Content-Type")
        let mimeType = Self.extractMimeType(from: rawContentType)
        guard (200..<300).contains(http.statusCode) else {
            return .response(statusCode: http.statusCode, rawContentType: rawContentType, mimeType: mimeType, body: Data())
        }
        if let allowedMimeTypes {
            guard let mimeType, allowedMimeTypes.contains(mimeType) else {
                throw SafeHTTPWebPageFetchError.unsupportedContentType
            }
        }
        let body = try await readLimitedBytes(from: asyncBytes, maxBytes: maxBytes)
        return .response(statusCode: http.statusCode, rawContentType: rawContentType, mimeType: mimeType, body: body)
    }

    /// JSON API 等向けに検証付きリダイレクト追従を行って 2xx 応答を取得します。
    ///
    /// 責務: 各ホップで相対 URL 解決と SSRF 再検証を行い、最大リダイレクト回数と実受信バイト数上限を強制します。
    func fetchDataWithValidatedRedirects(
        initialURL: URL,
        maxRedirects: Int = 3,
        maxBytes: Int = 2 * 1024 * 1024
    ) async throws -> (finalURL: URL, statusCode: Int, data: Data) {
        var currentURL = initialURL
        var redirectCount = 0

        while true {
            let outcome = try await sendSingleHop(url: currentURL, maxBytes: maxBytes, allowedMimeTypes: nil)
            switch outcome {
            case .redirect(_, let location):
                redirectCount += 1
                guard redirectCount <= maxRedirects else {
                    throw SafeHTTPWebPageFetchError.tooManyRedirects
                }
                currentURL = try Self.resolveRedirectURL(location: location, relativeTo: currentURL)
            case .response(let statusCode, _, _, let body):
                guard (200..<300).contains(statusCode) else {
                    throw SafeHTTPWebPageFetchError.httpStatusError(statusCode)
                }
                return (currentURL, statusCode, body)
            }
        }
    }

    /// 相対／絶対 `Location` ヘッダ値から次ホップの URL を解決します。
    ///
    /// 責務: `Location` の欠落や不正文字列を検出し、現在 URL 基準の絶対 URL を返します。
    static func resolveRedirectURL(location: String?, relativeTo currentURL: URL) throws -> URL {
        guard let rawLocation = location?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawLocation.isEmpty,
              let resolved = URL(string: rawLocation, relativeTo: currentURL)?.absoluteURL else {
            throw SafeHTTPWebPageFetchError.invalidRedirect
        }
        return resolved
    }

    /// `Content-Type` ヘッダからパラメータを除いた小文字 MIME タイプを取り出します。
    ///
    /// 責務: `"text/html; charset=UTF-8"` を `"text/html"` に正規化します。
    static func extractMimeType(from rawContentType: String?) -> String? {
        guard let rawContentType else { return nil }
        let mainPart = rawContentType
            .split(separator: ";", maxSplits: 1)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard let mainPart, !mainPart.isEmpty else { return nil }
        return mainPart
    }

    /// `Content-Type` ヘッダから `charset` 指定を推定してテキストへデコードします。
    ///
    /// 責務: 明示 charset・UTF-8・ISO-8859-1 の順に安全なデコードを試みます。
    static func decodeText(from data: Data, rawContentType: String?) -> String? {
        if let encoding = extractEncoding(from: rawContentType),
           let decoded = String(data: data, encoding: encoding) {
            return decoded
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return String(data: data, encoding: .isoLatin1)
    }

    /// URL 検証エラーを `SafeHTTPWebPageFetchError` へ変換して検証します。
    ///
    /// 責務: `VehicleLookupURLValidator` のエラーをフェッチエラー型へ包みます。
    private func validateURL(_ url: URL) async throws -> URL {
        do {
            return try await urlValidator.validate(url)
        } catch let error as VehicleLookupURLValidationError {
            throw SafeHTTPWebPageFetchError.urlValidationFailed(error)
        }
    }

    /// キャッシュと Cookie を使用しない `URLRequest` を構築します。
    ///
    /// 責務: クッキー無効・キャッシュ無視のリクエストを返します。
    private func makeRequest(for url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpShouldHandleCookies = false
        request.timeoutInterval = sessionConfiguration.timeoutIntervalForRequest
        return request
    }

    /// `Content-Length` を信用せず、実受信バイト数を監視しながらストリームを読み切ります。
    ///
    /// 責務: `maxBytes` を超過した時点で即座に `responseTooLarge` を送出して読み込みを打ち切ります。
    private func readLimitedBytes(from asyncBytes: URLSession.AsyncBytes, maxBytes: Int) async throws -> Data {
        var data = Data()
        for try await byte in asyncBytes {
            if data.count & 0x3FFF == 0 {
                try Task.checkCancellation()
            }
            if data.count >= maxBytes {
                throw SafeHTTPWebPageFetchError.responseTooLarge
            }
            data.append(byte)
        }
        return data
    }

    /// リダイレクト応答として扱う 3xx ステータスかを判定します。
    ///
    /// 責務: `301`, `302`, `303`, `307`, `308`（および `300`）をリダイレクトとして識別します。
    private func isRedirectStatus(_ statusCode: Int) -> Bool {
        switch statusCode {
        case 300, 301, 302, 303, 307, 308:
            return true
        default:
            return false
        }
    }

    /// `Content-Type` の `charset=...` パラメータから `String.Encoding` を解決します。
    ///
    /// 責務: IANA 文字セット名を Foundation のエンコーディングへ変換します。
    private static func extractEncoding(from rawContentType: String?) -> String.Encoding? {
        guard let rawContentType else { return nil }
        let segments = rawContentType.split(separator: ";").dropFirst()
        for segment in segments {
            let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = trimmed.split(separator: "=", maxSplits: 1)
            guard parts.count == 2,
                  parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "charset" else {
                continue
            }
            let charset = parts[1]
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
            guard cfEncoding != kCFStringEncodingInvalidId else { continue }
            let nsEncoding = CFStringConvertEncodingToNSStringEncoding(cfEncoding)
            return String.Encoding(rawValue: nsEncoding)
        }
        return nil
    }
}
