import XCTest
@testable import ProjectZD8

/// `WikidataWikipediaVehicleLookupClient` の PII フィルタ・候補生成・言語選択・異常系を検証します。
final class WikidataWikipediaVehicleLookupClientTests: XCTestCase {
    private let publicDNS = VehicleLookupStubDNSResolver(
        responses: [
            "www.wikidata.org": .success(["93.184.216.34"]),
            "ja.wikipedia.org": .success(["93.184.216.35"]),
            "en.wikipedia.org": .success(["93.184.216.36"]),
            "zh-hans.wikipedia.org": .success(["93.184.216.37"])
        ]
    )

    override func setUp() {
        super.setUp()
        VehicleLookupStubbedNetwork.shared.reset()
    }

    override func tearDown() {
        VehicleLookupStubbedNetwork.shared.reset()
        super.tearDown()
    }

    /// PII 混入クエリがフィルタ後に非 PII のみ送信され、全トークンが PII なら通信せず終了することを確認します。
    ///
    /// 責務: 送信 URL クエリパラメータに VIN・メール・ナンバーが含まれないこと、空クエリ時はリクエスト 0 回であることを検証します。
    func testSanitizesPIIBeforeSendingAndAbortsWhenQueryBecomesEmpty() async throws {
        let client = makeClient()

        await assertSearchError(
            client: client,
            request: WikidataWikipediaVehicleLookupRequest(
                query: "JF1ZD8A10N9000123 品川 300 あ 12-34 ZD8-012345 user@example.com"
            ),
            expected: .emptyQuery
        )
        XCTAssertTrue(VehicleLookupStubbedNetwork.shared.requests.isEmpty)

        let wikidataURL = "https://www.wikidata.org/w/api.php?action=wbsearchentities"
            + "&search=SUBARU%20BRZ%203BA-ZD8&language=ja&uselang=ja&format=json&limit=5"
        let wikipediaURL = "https://ja.wikipedia.org/w/api.php?action=query&list=search"
            + "&srsearch=SUBARU%20BRZ%203BA-ZD8&srlimit=5&utf8=1&format=json"
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 200, body: Data("{\"search\":[]}".utf8)))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 200, body: Data("{\"query\":{\"search\":[]}}".utf8)))

        let result = try await client.search(
            WikidataWikipediaVehicleLookupRequest(
                query: "JF1ZD8A10N9000123 品川 300 あ 12-34 owner@example.com SUBARU BRZ 3BA-ZD8"
            )
        )
        XCTAssertEqual(result.sanitizedQuery, "SUBARU BRZ 3BA-ZD8")
        let sentURLs = VehicleLookupStubbedNetwork.shared.requests.compactMap(\.url?.absoluteString)
        XCTAssertEqual(sentURLs.count, 2)
        for sent in sentURLs {
            XCTAssertFalse(sent.contains("JF1ZD8A10N9000123"))
            XCTAssertFalse(sent.contains("owner"))
            XCTAssertFalse(sent.contains("example.com"))
        }
    }

    /// 固定 JSON フィクスチャから Wikidata / Wikipedia 候補と出典 URL が正しく生成されることを確認します。
    ///
    /// 責務: 必須フィールド欠損エントリの除外、HTML スニペット抽出、出典 URL 生成、`limit` 丸めを検証します。
    func testParsesWikidataAndWikipediaCandidatesWithSourceURLs() async throws {
        let client = makeClient()
        let wikidataURL = "https://www.wikidata.org/w/api.php?action=wbsearchentities"
            + "&search=Toyota%20GR86&language=en&uselang=en&format=json&limit=10"
        let wikipediaURL = "https://en.wikipedia.org/w/api.php?action=query&list=search"
            + "&srsearch=Toyota%20GR86&srlimit=10&utf8=1&format=json"

        let wikidataJSON = """
        {
          "search": [
            { "id": "Q109536932", "label": "Toyota GR86", "description": "sports car" },
            { "id": "", "label": "Invalid Empty ID", "description": "ignored" },
            { "id": "Q999", "label": "Minimal", "description": "   " }
          ]
        }
        """
        let wikipediaJSON = """
        {
          "query": {
            "search": [
              { "pageid": 674321, "title": "Toyota GR86", "snippet": "<span class=\\"searchmatch\\">Sports</span> car by Toyota &amp; Subaru" },
              { "pageid": 123, "title": "   ", "snippet": "ignored" }
            ]
          }
        }
        """
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 200, body: Data(wikidataJSON.utf8)))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 200, body: Data(wikipediaJSON.utf8)))

        let result = try await client.search(
            WikidataWikipediaVehicleLookupRequest(query: "Toyota GR86", languageCode: " EN ", limit: 99)
        )
        XCTAssertEqual(result.candidates.count, 3)

        XCTAssertEqual(result.candidates[0], WikidataWikipediaVehicleCandidate(
            source: .wikidata,
            identifier: "Q109536932",
            title: "Toyota GR86",
            summary: "sports car",
            sourceURL: try makeURL("https://www.wikidata.org/wiki/Q109536932")
        ))
        XCTAssertEqual(result.candidates[1].identifier, "Q999")
        XCTAssertNil(result.candidates[1].summary)
        XCTAssertEqual(result.candidates[2], WikidataWikipediaVehicleCandidate(
            source: .wikipedia,
            identifier: "674321",
            title: "Toyota GR86",
            summary: "Sports car by Toyota & Subaru",
            sourceURL: try makeURL("https://en.wikipedia.org/wiki/Toyota_GR86")
        ))
    }

    /// ロケール言語コードの選択・上限下限クランプ・不正言語コード拒否を確認します。
    ///
    /// 責務: `zh-Hans` 等の正規化・`limit: 0` の 1 丸め・ホストインジェクション文字列拒否を検証します。
    func testLanguageCodeValidationAndLimitClamping() async throws {
        let client = makeClient()
        for invalid in ["", "a", "ja.evil.com", "en/us", "123"] {
            await assertSearchError(
                client: client,
                request: WikidataWikipediaVehicleLookupRequest(query: "BRZ", languageCode: invalid),
                expected: .invalidLanguageCode
            )
        }
        XCTAssertTrue(VehicleLookupStubbedNetwork.shared.requests.isEmpty)

        let wikidataURL = "https://www.wikidata.org/w/api.php?action=wbsearchentities"
            + "&search=BRZ&language=zh-hans&uselang=zh-hans&format=json&limit=1"
        let wikipediaURL = "https://zh-hans.wikipedia.org/w/api.php?action=query&list=search"
            + "&srsearch=BRZ&srlimit=1&utf8=1&format=json"
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 200, body: Data("{\"search\":[]}".utf8)))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 200, body: Data("{\"query\":{\"search\":[]}}".utf8)))

        let result = try await client.search(
            WikidataWikipediaVehicleLookupRequest(query: "BRZ", languageCode: "zh-Hans", limit: 0)
        )
        XCTAssertEqual(result.sanitizedQuery, "BRZ")
    }

    /// 片系エラー・両系エラー・不正 JSON・サイズ超過・SSRF 拒否を確認します。
    ///
    /// 責務: Wikidata/Wikipedia いずれかの失敗時に適切なエラーが返ることを検証します。
    func testSingleAndBothSourceFailuresAndDecodingErrors() async throws {
        let client = makeClient(maxResponseBytes: 64)
        let wikidataURL = "https://www.wikidata.org/w/api.php?action=wbsearchentities"
            + "&search=BRZ&language=ja&uselang=ja&format=json&limit=5"
        let wikipediaURL = "https://ja.wikipedia.org/w/api.php?action=query&list=search"
            + "&srsearch=BRZ&srlimit=5&utf8=1&format=json"
        let request = WikidataWikipediaVehicleLookupRequest(query: "BRZ")

        let exactWikidataPayload = Data("{\"search\":[{\"id\":\"Q1\",\"label\":\"BRZ\"}]}".utf8)
        let exactWikipediaPayload = Data("{\"query\":{\"search\":[]}}".utf8)
        let exactLimit = max(exactWikidataPayload.count, exactWikipediaPayload.count)
        let exactClient = makeClient(maxResponseBytes: exactLimit)
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 200, body: exactWikidataPayload))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 200, body: exactWikipediaPayload))
        let exactResult = try await exactClient.search(request)
        XCTAssertEqual(exactResult.candidates.count, 1)

        // Wikidata のみ成功し Wikipedia が HTTP 500 の場合、Wikidata 候補が活かされる
        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 200, body: exactWikidataPayload))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 500))
        let wdOnlyResult = try await client.search(request)
        XCTAssertEqual(wdOnlyResult.candidates.count, 1)
        XCTAssertEqual(wdOnlyResult.candidates.first?.source, .wikidata)

        // Wikidata が HTTP 500 でも Wikipedia が成功した場合、Wikipedia 候補が活かされる
        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 500))
        VehicleLookupStubbedNetwork.shared.stub(
            wikipediaURL,
            .response(
                status: 200,
                body: Data("{\"query\":{\"search\":[{\"pageid\":10,\"title\":\"BRZ\"}]}}".utf8)
            )
        )
        let wpOnlyResult = try await client.search(request)
        XCTAssertEqual(wpOnlyResult.candidates.count, 1)
        XCTAssertEqual(wpOnlyResult.candidates.first?.source, .wikipedia)

        // 両系とも HTTP 500 ならエラー
        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 500))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 500))
        await assertSearchError(client: client, request: request, expected: .httpStatusError(500))

        // 両系とも不正 JSON / キー欠落なら decodingFailed
        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 200, body: Data("not-json".utf8)))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 200, body: Data("{bad".utf8)))
        await assertSearchError(client: client, request: request, expected: .decodingFailed)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 200, body: Data("{}".utf8)))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 200, body: Data("{}".utf8)))
        await assertSearchError(client: client, request: request, expected: .decodingFailed)

        // サイズ超過・ネットワークエラー・SSRF 拒否（両系失敗）
        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 200, body: Data(repeating: 0x20, count: 65)))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .response(status: 200, body: Data(repeating: 0x20, count: 65)))
        await assertSearchError(client: client, request: request, expected: .responseTooLarge)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .failure(.timedOut))
        VehicleLookupStubbedNetwork.shared.stub(wikipediaURL, .failure(.timedOut))
        await assertSearchError(client: client, request: request, expected: .networkFailed)

        let ssrfClient = WikidataWikipediaVehicleLookupClient(
            wikidataBaseURL: try makeURL("http://www.wikidata.org"),
            dnsResolver: publicDNS,
            sessionConfiguration: VehicleLookupStubbedNetwork.makeSessionConfiguration()
        )
        await assertSearchError(client: ssrfClient, request: request, expected: .urlValidationFailed(.insecureScheme))
    }

    /// Wikidata が HTTP 500 で失敗し、Wikipedia が URL/IP 検証失敗で両系失敗した場合に SSRF 検証エラーを優先することを検証します。
    ///
    /// 責務: `mergeSourceOutcomes` が Wikipedia 側の `urlValidationFailed` を非検証エラーより優先して上位へ返すことを確認します。
    func testWikipediaURLValidationFailureIsPrioritizedOverWikidataHTTPError() async throws {
        let mixedDNS = VehicleLookupStubDNSResolver(
            responses: [
                "www.wikidata.org": .success(["93.184.216.34"]),
                "ja.loopback.example": .success(["127.0.0.1"])
            ]
        )
        let client = WikidataWikipediaVehicleLookupClient(
            wikipediaHostDomain: "loopback.example",
            dnsResolver: mixedDNS,
            sessionConfiguration: VehicleLookupStubbedNetwork.makeSessionConfiguration()
        )
        let wikidataURL = "https://www.wikidata.org/w/api.php?action=wbsearchentities"
            + "&search=BRZ&language=ja&uselang=ja&format=json&limit=5"
        VehicleLookupStubbedNetwork.shared.stub(wikidataURL, .response(status: 500))

        await assertSearchError(
            client: client,
            request: WikidataWikipediaVehicleLookupRequest(query: "BRZ"),
            expected: .urlValidationFailed(.disallowedIPAddress)
        )
    }

    /// DNS 待機中のタスクキャンセル時に片系障害として捕捉せず `CancellationError` を伝播することを検証します。
    ///
    /// 責務: 開始シグナル待機後のキャンセルにより `fetchSourceResult` が失敗 `Result` へ握り潰さないことを決定論的に確認します。
    func testSearchPropagatesCancellationError() async throws {
        let gate = ClientCancellationDNSGate()
        let client = makeClient(
            dnsResolver: VehicleLookupStubDNSResolver { _ in try await gate.awaitDNSOrCancel() }
        )
        let task = Task<WikidataWikipediaVehicleLookupResult, Error> {
            try await client.search(WikidataWikipediaVehicleLookupRequest(query: "BRZ"))
        }
        await gate.waitUntilStarted()
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("CancellationError を期待したが成功")
        } catch is CancellationError {
            XCTAssertTrue(VehicleLookupStubbedNetwork.shared.requests.isEmpty)
        } catch {
            XCTFail("CancellationError 以外のエラー: \(error)")
        }
    }

    /// テスト用 `WikidataWikipediaVehicleLookupClient` を構築します。
    private func makeClient(
        dnsResolver: (any VehicleLookupDNSResolver)? = nil,
        maxResponseBytes: Int = WikidataWikipediaVehicleLookupClient.defaultMaxResponseBytes
    ) -> WikidataWikipediaVehicleLookupClient {
        WikidataWikipediaVehicleLookupClient(
            dnsResolver: dnsResolver ?? publicDNS,
            sessionConfiguration: VehicleLookupStubbedNetwork.makeSessionConfiguration(),
            maxResponseBytes: maxResponseBytes
        )
    }

    /// テスト用 URL を安全に生成します。
    private func makeURL(_ raw: String) throws -> URL {
        try XCTUnwrap(URL(string: raw))
    }

    /// `search` が想定するエラーを送出することを検証します。
    private func assertSearchError(
        client: WikidataWikipediaVehicleLookupClient,
        request: WikidataWikipediaVehicleLookupRequest,
        expected: WikidataWikipediaVehicleLookupError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await client.search(request)
            XCTFail("エラー \(expected) が期待されたが成功", file: file, line: line)
        } catch let error as WikidataWikipediaVehicleLookupError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("想定外エラー型: \(error)", file: file, line: line)
        }
    }
}

/// DNS 解決開始を通知し、タスクキャンセルまで決定論的に待機するテスト用ゲートです。
private nonisolated final class ClientCancellationDNSGate: @unchecked Sendable {
    private let lock = NSLock()
    private var startedContinuation: CheckedContinuation<Void, Never>?
    private var hasStarted = false
    private var waitContinuation: CheckedContinuation<[String], Error>?
    private var isCancelled = false

    /// DNS リゾルバが呼び出されるまで待機します。
    func waitUntilStarted() async {
        await withCheckedContinuation { continuation in
            let resumeImmediately: Bool = lock.withLock {
                if hasStarted { return true }
                startedContinuation = continuation
                return false
            }
            if resumeImmediately { continuation.resume() }
        }
    }

    /// 開始通知を送り、キャンセルされるまで待機して `CancellationError` を送出します。
    func awaitDNSOrCancel() async throws -> [String] {
        signalStarted()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let cancelNow: Bool = lock.withLock {
                    if isCancelled { return true }
                    waitContinuation = continuation
                    return false
                }
                if cancelNow { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            cancelPendingWait()
        }
    }

    private func signalStarted() {
        let cont: CheckedContinuation<Void, Never>? = lock.withLock {
            hasStarted = true
            let pending = startedContinuation
            startedContinuation = nil
            return pending
        }
        cont?.resume()
    }

    private func cancelPendingWait() {
        let cont: CheckedContinuation<[String], Error>? = lock.withLock {
            isCancelled = true
            let pending = waitContinuation
            waitContinuation = nil
            return pending
        }
        cont?.resume(throwing: CancellationError())
    }
}
