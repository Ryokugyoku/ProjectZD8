import Foundation

/// SSRF 防御・`robots.txt`（fail-closed）・手動リダイレクト検証・受信サイズ上限を備えた安全な Web テキスト取得クライアントです。
nonisolated struct SafeHTTPWebPageTextFetcher: Sendable {
    /// 既定のページ本文最大受信サイズ（2MB）。
    static let defaultMaxResponseBytes = 2 * 1024 * 1024
    /// 既定の `robots.txt` 最大受信サイズ（512KB）。
    static let defaultMaxRobotsTxtBytes = 512 * 1024
    /// 既定の最大リダイレクト回数。
    static let defaultMaxRedirects = 3
    /// 許可する `Content-Type` の MIME タイプ集合。
    static let allowedMimeTypes: Set<String> = [
        "text/html",
        "application/xhtml+xml",
        "text/plain"
    ]

    private let userAgent: String
    private let transport: VehicleLookupHTTPTransport
    private let maxResponseBytes: Int
    private let maxRobotsTxtBytes: Int
    private let maxRedirects: Int

    /// 安全 Web ページ取得クライアントを生成します。
    ///
    /// 責務: UA・DNS リゾルバ・`ephemeral` 通信構成・各サイズおよびリダイレクト上限を保持します。
    /// - Parameters:
    ///   - userAgent: `User-Agent` および `robots.txt` 評価に使う製品トークン。
    ///   - dnsResolver: ドメイン名解決に使う DNS リゾルバ。
    ///   - sessionConfiguration: 通信構成（テスト時は `protocolClasses` を設定した `ephemeral` 構成を注入可）。
    ///   - maxResponseBytes: ページ本体の実受信上限バイト数（既定 2MB）。
    ///   - maxRobotsTxtBytes: `robots.txt` の実受信上限バイト数（既定 512KB）。
    ///   - maxRedirects: 手動リダイレクト追従の最大回数（既定 3 回）。
    init(
        userAgent: String = VehicleLookupSessionConfiguration.defaultUserAgent,
        dnsResolver: any VehicleLookupDNSResolver = SystemVehicleLookupDNSResolver(),
        sessionConfiguration: URLSessionConfiguration? = nil,
        maxResponseBytes: Int = defaultMaxResponseBytes,
        maxRobotsTxtBytes: Int = defaultMaxRobotsTxtBytes,
        maxRedirects: Int = defaultMaxRedirects
    ) {
        self.userAgent = userAgent
        let configuration = sessionConfiguration ?? VehicleLookupSessionConfiguration.make(userAgent: userAgent)
        self.transport = VehicleLookupHTTPTransport(
            urlValidator: VehicleLookupURLValidator(dnsResolver: dnsResolver),
            sessionConfiguration: configuration
        )
        self.maxResponseBytes = maxResponseBytes
        self.maxRobotsTxtBytes = maxRobotsTxtBytes
        self.maxRedirects = maxRedirects
    }

    /// 指定 URL から `robots.txt` 準拠・SSRF 検証済みで可視テキストを取得します。
    ///
    /// 責務: リダイレクト先ごとに SSRF と `robots.txt` を再検証し、許可 MIME タイプかつ 2MB 以内のテキストのみ抽出して返します。
    /// - Parameter url: 取得開始 URL（HTTPS のみ）。
    /// - Returns: 最終 URL・MIME タイプ・抽出テキスト・実受信バイト数を含む結果 DTO。
    func fetchText(from url: URL) async throws -> SafeHTTPWebPageTextResult {
        var currentURL = url
        var redirectCount = 0

        while true {
            try Task.checkCancellation()
            try await ensureAllowedByRobotsTxt(for: currentURL)

            let outcome = try await transport.sendSingleHop(
                url: currentURL,
                maxBytes: maxResponseBytes,
                allowedMimeTypes: Self.allowedMimeTypes
            )
            switch outcome {
            case .redirect(_, let location):
                redirectCount += 1
                guard redirectCount <= maxRedirects else {
                    throw SafeHTTPWebPageFetchError.tooManyRedirects
                }
                currentURL = try VehicleLookupHTTPTransport.resolveRedirectURL(
                    location: location,
                    relativeTo: currentURL
                )
            case .response(let statusCode, let rawContentType, let mimeType, let body):
                return try buildResult(
                    finalURL: currentURL,
                    statusCode: statusCode,
                    rawContentType: rawContentType,
                    mimeType: mimeType,
                    body: body
                )
            }
        }
    }

    /// 対象 URL のオリジンから `robots.txt` を取得し、fail-closed で許可可否を検証します。
    ///
    /// 責務: 404/410 のみ全許可、2xx はルール評価、それ以外のステータスや通信・サイズ・リダイレクト失敗時は即中止します。
    private func ensureAllowedByRobotsTxt(for targetURL: URL) async throws {
        var currentRobotsURL = try makeRobotsTxtURL(for: targetURL)
        var redirectCount = 0

        while true {
            let outcome = try await fetchRobotsSingleHop(url: currentRobotsURL)
            switch outcome {
            case .redirect(_, let location):
                redirectCount += 1
                guard redirectCount <= maxRedirects else {
                    throw SafeHTTPWebPageFetchError.robotsTxtUnavailable
                }
                currentRobotsURL = try resolveRobotsRedirectURL(location: location, relativeTo: currentRobotsURL)
            case .response(let statusCode, let rawContentType, _, let body):
                try evaluateRobotsResponse(
                    statusCode: statusCode,
                    rawContentType: rawContentType,
                    body: body,
                    targetURL: targetURL
                )
                return
            }
        }
    }

    /// `robots.txt` 単一ホップ取得を実行し、URL 検証以外の失敗を `robotsTxtUnavailable` へ倒します。
    ///
    /// 責務: fail-closed 原則に従い通信・タイムアウト・サイズ超過を `robotsTxtUnavailable` として扱います。
    private func fetchRobotsSingleHop(url: URL) async throws -> VehicleLookupHTTPTransport.SingleHopOutcome {
        do {
            return try await transport.sendSingleHop(
                url: url,
                maxBytes: maxRobotsTxtBytes,
                allowedMimeTypes: nil
            )
        } catch let error as SafeHTTPWebPageFetchError {
            if case .urlValidationFailed = error {
                throw error
            }
            throw SafeHTTPWebPageFetchError.robotsTxtUnavailable
        }
    }

    /// `robots.txt` のリダイレクト先 URL を解決し、不正な場合は `robotsTxtUnavailable` を送出します。
    ///
    /// 責務: リダイレクト先解決失敗を `robots.txt` 取得不可として fail-closed 処理します。
    private func resolveRobotsRedirectURL(location: String?, relativeTo baseURL: URL) throws -> URL {
        do {
            return try VehicleLookupHTTPTransport.resolveRedirectURL(location: location, relativeTo: baseURL)
        } catch {
            throw SafeHTTPWebPageFetchError.robotsTxtUnavailable
        }
    }

    /// `robots.txt` の HTTP ステータスと本文を RFC 9309 かつ fail-closed で評価します。
    ///
    /// 責務: 404/410 は全許可、2xx はルール解析・評価、401/403/429/5xx 等はすべて拒否します。
    private func evaluateRobotsResponse(
        statusCode: Int,
        rawContentType: String?,
        body: Data,
        targetURL: URL
    ) throws {
        if statusCode == 404 || statusCode == 410 {
            return
        }
        guard (200..<300).contains(statusCode) else {
            throw SafeHTTPWebPageFetchError.robotsTxtUnavailable
        }
        guard let text = VehicleLookupHTTPTransport.decodeText(from: body, rawContentType: rawContentType) else {
            throw SafeHTTPWebPageFetchError.robotsTxtUnavailable
        }
        let rules = RobotsTxtRuleSet(content: text)
        guard rules.isAllowed(url: targetURL, userAgent: userAgent) else {
            throw SafeHTTPWebPageFetchError.disallowedByRobotsTxt
        }
    }

    /// 対象 URL のオリジン直下 `/robots.txt` URL を生成します。
    ///
    /// 責務: スキーム・ホスト・ポートのみを引き継ぎ `/robots.txt` パスを設定します。
    private func makeRobotsTxtURL(for targetURL: URL) throws -> URL {
        guard var components = URLComponents(url: targetURL, resolvingAgainstBaseURL: true) else {
            throw SafeHTTPWebPageFetchError.urlValidationFailed(.invalidURL)
        }
        components.path = "/robots.txt"
        components.query = nil
        components.fragment = nil
        guard let robotsURL = components.url else {
            throw SafeHTTPWebPageFetchError.urlValidationFailed(.invalidURL)
        }
        return robotsURL
    }

    /// 最終 2xx 応答からテキストを抽出して結果 DTO を組み立てます。
    ///
    /// 責務: ステータス確認・デコード・`text/plain` または HTML 本文抽出を行います。
    private func buildResult(
        finalURL: URL,
        statusCode: Int,
        rawContentType: String?,
        mimeType: String?,
        body: Data
    ) throws -> SafeHTTPWebPageTextResult {
        guard (200..<300).contains(statusCode) else {
            throw SafeHTTPWebPageFetchError.httpStatusError(statusCode)
        }
        guard let mimeType, Self.allowedMimeTypes.contains(mimeType) else {
            throw SafeHTTPWebPageFetchError.unsupportedContentType
        }
        guard let rawText = VehicleLookupHTTPTransport.decodeText(from: body, rawContentType: rawContentType) else {
            throw SafeHTTPWebPageFetchError.unreadableTextEncoding
        }
        let extractedText: String
        if mimeType == "text/plain" {
            extractedText = HTMLVisibleTextExtractor.normalizeWhitespace(in: rawText)
        } else {
            extractedText = HTMLVisibleTextExtractor.extract(from: rawText)
        }
        return SafeHTTPWebPageTextResult(
            finalURL: finalURL,
            contentType: mimeType,
            text: extractedText,
            receivedByteCount: body.count
        )
    }
}
