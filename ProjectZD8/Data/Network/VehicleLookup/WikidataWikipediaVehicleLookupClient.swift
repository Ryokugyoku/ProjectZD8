import Foundation

/// 非 PII クエリフィルタと SSRF 防御付きで Wikidata / Wikipedia から車両知識候補を取得するクライアントです。
nonisolated struct WikidataWikipediaVehicleLookupClient: Sendable {
    /// 既定の最大応答バイト数（2MB）。
    static let defaultMaxResponseBytes = 2 * 1024 * 1024
    private static let languageCodeRegex = try? NSRegularExpression(pattern: #"^[a-z]{2,3}(?:-[a-z]{2,4})?\z"#)

    private struct WikidataSearchResponse: Decodable {
        let search: [WikidataEntry]?
    }

    private struct WikidataEntry: Decodable {
        let id: String?
        let label: String?
        let description: String?
    }

    private struct WikipediaQueryResponse: Decodable {
        let query: WikipediaQueryBody?
    }

    private struct WikipediaQueryBody: Decodable {
        let search: [WikipediaEntry]?
    }

    private struct WikipediaEntry: Decodable {
        let pageid: Int?
        let title: String?
        let snippet: String?
    }

    private let wikidataBaseURL: URL
    private let wikipediaHostDomain: String
    private let transport: VehicleLookupHTTPTransport
    private let maxResponseBytes: Int

    /// Wikidata / Wikipedia 検索クライアントを生成します。
    ///
    /// 責務: エンドポイント接続先・DNS リゾルバ・`ephemeral` 通信構成・サイズ上限を保持します。
    /// - Parameters:
    ///   - wikidataBaseURL: Wikidata ベース URL（既定は `https://www.wikidata.org`）。
    ///   - wikipediaHostDomain: Wikipedia ドメインサフィックス（既定は `"wikipedia.org"`）。
    ///   - dnsResolver: ドメイン名解決に使う DNS リゾルバ。
    ///   - sessionConfiguration: テスト用 `protocolClasses` 等を注入できる通信構成。
    ///   - maxResponseBytes: 実受信バイト数上限（既定 2MB）。
    init(
        wikidataBaseURL: URL = URL(string: "https://www.wikidata.org")!,
        wikipediaHostDomain: String = "wikipedia.org",
        dnsResolver: any VehicleLookupDNSResolver = SystemVehicleLookupDNSResolver(),
        sessionConfiguration: URLSessionConfiguration? = nil,
        maxResponseBytes: Int = defaultMaxResponseBytes
    ) {
        self.wikidataBaseURL = wikidataBaseURL
        self.wikipediaHostDomain = wikipediaHostDomain
        let configuration = sessionConfiguration ?? VehicleLookupSessionConfiguration.make()
        self.transport = VehicleLookupHTTPTransport(
            urlValidator: VehicleLookupURLValidator(dnsResolver: dnsResolver),
            sessionConfiguration: configuration
        )
        self.maxResponseBytes = maxResponseBytes
    }

    /// 検索クエリから PII を除去し、Wikidata と Wikipedia から候補を取得します。
    ///
    /// 責務: `VehicleLookupQueryPIIFilter` で安全化したクエリが空でない場合のみ外部 API を照会し、片系失敗時ももう片系の有効候補を返します（両系失敗時のみエラー）。
    /// - Parameter request: 検索クエリ・言語コード・件数上限を含むリクエスト DTO。
    /// - Returns: サニタイズ済みクエリと出典 URL 付き候補配列。
    func search(_ request: WikidataWikipediaVehicleLookupRequest) async throws -> WikidataWikipediaVehicleLookupResult {
        let language = try Self.validateLanguageCode(request.languageCode)
        let sanitized = VehicleLookupQueryPIIFilter.sanitize(request.query)
        guard !sanitized.isEmpty else {
            throw WikidataWikipediaVehicleLookupError.emptyQuery
        }
        let clampedLimit = min(max(request.limit, 1), 10)

        let wikidataOutcome = try await fetchSourceResult {
            try await fetchWikidataCandidates(query: sanitized, language: language, limit: clampedLimit)
        }
        let wikipediaOutcome = try await fetchSourceResult {
            try await fetchWikipediaCandidates(query: sanitized, language: language, limit: clampedLimit)
        }
        return try Self.mergeSourceOutcomes(
            sanitizedQuery: sanitized,
            wikidata: wikidataOutcome,
            wikipedia: wikipediaOutcome
        )
    }

    /// 単一ソースの検索処理を実行し、キャンセル以外のエラーを `Result` へ包みます。
    ///
    /// 責務: 片系障害時に他のソースの取得結果を破棄せず保持できるよう失敗を値として捕捉します。
    private func fetchSourceResult(
        _ operation: () async throws -> [WikidataWikipediaVehicleCandidate]
    ) async throws -> Result<[WikidataWikipediaVehicleCandidate], any Error> {
        do {
            return .success(try await operation())
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
            return .failure(error)
        }
    }

    /// Wikidata と Wikipedia の取得結果を統合し、両系失敗時のみエラーを送出します。
    ///
    /// 責務: 片系成功時は有効候補を返し、両系失敗時は SSRF 検証失敗を優先して上位へ伝播します。
    private static func mergeSourceOutcomes(
        sanitizedQuery: String,
        wikidata: Result<[WikidataWikipediaVehicleCandidate], any Error>,
        wikipedia: Result<[WikidataWikipediaVehicleCandidate], any Error>
    ) throws -> WikidataWikipediaVehicleLookupResult {
        switch (wikidata, wikipedia) {
        case (.success(let wdCandidates), .success(let wpCandidates)):
            return WikidataWikipediaVehicleLookupResult(
                sanitizedQuery: sanitizedQuery,
                candidates: wdCandidates + wpCandidates
            )
        case (.success(let wdCandidates), .failure):
            return WikidataWikipediaVehicleLookupResult(sanitizedQuery: sanitizedQuery, candidates: wdCandidates)
        case (.failure, .success(let wpCandidates)):
            return WikidataWikipediaVehicleLookupResult(sanitizedQuery: sanitizedQuery, candidates: wpCandidates)
        case (.failure(let wdError), .failure(let wpError)):
            if case WikidataWikipediaVehicleLookupError.urlValidationFailed = wdError {
                throw wdError
            }
            if case WikidataWikipediaVehicleLookupError.urlValidationFailed = wpError {
                throw wpError
            }
            throw wdError
        }
    }

    /// Wikidata `wbsearchentities` API から候補を取得します。
    ///
    /// 責務: SSRF 防御・サイズ上限付きで検索 API を呼び出し、`https://www.wikidata.org/wiki/<id>` の出典 URL を付与します。
    private func fetchWikidataCandidates(
        query: String,
        language: String,
        limit: Int
    ) async throws -> [WikidataWikipediaVehicleCandidate] {
        let endpoint = try makeWikidataEndpointURL(query: query, language: language, limit: limit)
        let data = try await executeGET(url: endpoint)
        let decoded: WikidataSearchResponse
        do {
            decoded = try JSONDecoder().decode(WikidataSearchResponse.self, from: data)
        } catch {
            throw WikidataWikipediaVehicleLookupError.decodingFailed
        }
        guard let entries = decoded.search else {
            throw WikidataWikipediaVehicleLookupError.decodingFailed
        }
        return entries.compactMap { makeWikidataCandidate(from: $0) }
    }

    /// Wikipedia MediaWiki Action API から候補を取得します。
    ///
    /// 責務: SSRF 防御・サイズ上限付きで記事検索を実行し、`https://<lang>.wikipedia.org/wiki/<title>` の出典 URL を付与します。
    private func fetchWikipediaCandidates(
        query: String,
        language: String,
        limit: Int
    ) async throws -> [WikidataWikipediaVehicleCandidate] {
        let endpoint = try makeWikipediaEndpointURL(query: query, language: language, limit: limit)
        let data = try await executeGET(url: endpoint)
        let decoded: WikipediaQueryResponse
        do {
            decoded = try JSONDecoder().decode(WikipediaQueryResponse.self, from: data)
        } catch {
            throw WikidataWikipediaVehicleLookupError.decodingFailed
        }
        guard let entries = decoded.query?.search else {
            throw WikidataWikipediaVehicleLookupError.decodingFailed
        }
        return entries.compactMap { makeWikipediaCandidate(from: $0, language: language) }
    }

    /// 共通 HTTP トランスポートで GET リクエストを実行し、エラーをクライアント固有エラーへ変換します。
    ///
    /// 責務: 検証付きリダイレクト追従と実受信サイズ上限付き取得を行います。
    private func executeGET(url: URL) async throws -> Data {
        do {
            return try await transport.fetchDataWithValidatedRedirects(
                initialURL: url,
                maxRedirects: 3,
                maxBytes: maxResponseBytes
            ).data
        } catch let error as SafeHTTPWebPageFetchError {
            throw Self.mapFetchError(error)
        }
    }

    /// 言語コードが安全な小文字 ISO 形式かを検証します。
    ///
    /// 責務: ホスト名インジェクションを防ぐため `[a-z]{2,3}(-[a-z]{2,4})?` のみを許可します。
    private static func validateLanguageCode(_ code: String) throws -> String {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        guard let regex = languageCodeRegex,
              regex.firstMatch(in: normalized, range: range) != nil else {
            throw WikidataWikipediaVehicleLookupError.invalidLanguageCode
        }
        return normalized
    }

    /// Wikidata 検索 API の URL を構築します。
    ///
    /// 責務: `wbsearchentities` 用クエリパラメータを安全にエンコードして設定します。
    private func makeWikidataEndpointURL(query: String, language: String, limit: Int) throws -> URL {
        guard var components = URLComponents(url: wikidataBaseURL, resolvingAgainstBaseURL: true) else {
            throw WikidataWikipediaVehicleLookupError.urlValidationFailed(.invalidURL)
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = "\(basePath)/w/api.php"
        components.queryItems = [
            URLQueryItem(name: "action", value: "wbsearchentities"),
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "uselang", value: language),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        guard let url = components.url else {
            throw WikidataWikipediaVehicleLookupError.urlValidationFailed(.invalidURL)
        }
        return url
    }

    /// Wikipedia 検索 API の URL を構築します。
    ///
    /// 責務: 検証済み言語コードに基づく HTTPS ホストと `list=search` クエリを組み立てます。
    private func makeWikipediaEndpointURL(query: String, language: String, limit: Int) throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "\(language).\(wikipediaHostDomain)"
        components.path = "/w/api.php"
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: query),
            URLQueryItem(name: "srlimit", value: String(limit)),
            URLQueryItem(name: "utf8", value: "1"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components.url else {
            throw WikidataWikipediaVehicleLookupError.urlValidationFailed(.invalidURL)
        }
        return url
    }

    /// Wikidata 検索エントリから候補 DTO を構築します。
    ///
    /// 責務: エンティティ ID とラベルを検証し、HTTPS 出典 URL 付き DTO を生成します。
    private func makeWikidataCandidate(from entry: WikidataEntry) -> WikidataWikipediaVehicleCandidate? {
        guard let id = trimmedNonEmpty(entry.id),
              let title = trimmedNonEmpty(entry.label) else {
            return nil
        }
        var components = URLComponents(url: wikidataBaseURL, resolvingAgainstBaseURL: true)
        components?.path = "/wiki/\(id)"
        components?.query = nil
        components?.fragment = nil
        guard let sourceURL = components?.url else {
            return nil
        }
        return WikidataWikipediaVehicleCandidate(
            source: .wikidata,
            identifier: id,
            title: title,
            summary: trimmedNonEmpty(entry.description),
            sourceURL: sourceURL
        )
    }

    /// Wikipedia 検索エントリから候補 DTO を構築します。
    ///
    /// 責務: スニペット内の HTML マークアップを除去し、`https://<lang>.wikipedia.org/wiki/...` 出典 URL を生成します。
    private func makeWikipediaCandidate(
        from entry: WikipediaEntry,
        language: String
    ) -> WikidataWikipediaVehicleCandidate? {
        guard let pageid = entry.pageid,
              let title = trimmedNonEmpty(entry.title) else {
            return nil
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "\(language).\(wikipediaHostDomain)"
        components.path = "/wiki/\(title.replacingOccurrences(of: " ", with: "_"))"
        guard let sourceURL = components.url else {
            return nil
        }
        let cleanedSnippet = entry.snippet.map(HTMLVisibleTextExtractor.extract(from:))
        return WikidataWikipediaVehicleCandidate(
            source: .wikipedia,
            identifier: String(pageid),
            title: title,
            summary: trimmedNonEmpty(cleanedSnippet),
            sourceURL: sourceURL
        )
    }

    /// 前後空白を除き、空文字列を `nil` へ正規化します。
    ///
    /// 責務: 欠損・空白のみの説明文を統一的に `nil` に変換します。
    private func trimmedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// 共通トランスポートエラーを Wikidata / Wikipedia クライアントエラーへ変換します。
    ///
    /// 責務: URL 検証・ステータス・サイズ超過・通信失敗を対応ケースへ写像します。
    private static func mapFetchError(_ error: SafeHTTPWebPageFetchError) -> WikidataWikipediaVehicleLookupError {
        switch error {
        case .urlValidationFailed(let validationError):
            return .urlValidationFailed(validationError)
        case .httpStatusError(let code):
            return .httpStatusError(code)
        case .responseTooLarge:
            return .responseTooLarge
        case .tooManyRedirects, .invalidRedirect, .timedOut, .networkFailed,
             .robotsTxtUnavailable, .disallowedByRobotsTxt,
             .unsupportedContentType, .unreadableTextEncoding:
            return .networkFailed
        }
    }
}
