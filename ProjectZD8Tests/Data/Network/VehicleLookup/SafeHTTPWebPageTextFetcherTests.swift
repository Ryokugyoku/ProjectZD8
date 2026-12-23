import XCTest
@testable import ProjectZD8

/// `SafeHTTPWebPageTextFetcher` の SSRF 防御・`robots.txt`・手動リダイレクト・2MB 実受信上限・MIME 制限を検証します。
final class SafeHTTPWebPageTextFetcherTests: XCTestCase {
    private let publicDNS = VehicleLookupStubDNSResolver(
        responses: [
            "docs.example": .success(["93.184.216.34"]),
            "cdn.example": .success(["93.184.216.35"]),
            "evil.example": .success(["10.0.0.5"])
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

    /// `text/html`・`application/xhtml+xml`・`text/plain`（charset 付き含む）の正常取得と抽出を確認します。
    ///
    /// 責務: 許可 3 種別の MIME タイプ正規化・HTML 抽出・ISO-8859-1 デコード・受信バイト数を検証します。
    func testFetchesAllowedContentTypesAndCharsets() async throws {
        let fetcher = makeFetcher()
        let html = "<html><script>x=1</script><body><p>BRZ ZD8</p></body></html>"
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/robots.txt",
            .response(status: 200, headers: ["Content-Type": "text/plain"], body: Data("User-agent: *\nAllow: /\n".utf8))
        )
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/page.html",
            .response(status: 200, headers: ["Content-Type": "TEXT/HTML; charset=UTF-8"], body: Data(html.utf8))
        )
        let htmlResult = try await fetcher.fetchText(from: try makeURL("https://docs.example/page.html"))
        XCTAssertEqual(htmlResult.contentType, "text/html")
        XCTAssertEqual(htmlResult.text, "BRZ ZD8")
        XCTAssertEqual(htmlResult.receivedByteCount, html.utf8.count)

        let xhtml = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><div>GR86</div></body></html>"
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/page.xhtml",
            .response(status: 200, headers: ["Content-Type": "application/xhtml+xml"], body: Data(xhtml.utf8))
        )
        let xhtmlResult = try await fetcher.fetchText(from: try makeURL("https://docs.example/page.xhtml"))
        XCTAssertEqual(xhtmlResult.contentType, "application/xhtml+xml")
        XCTAssertEqual(xhtmlResult.text, "GR86")

        let latin1Data = try XCTUnwrap("Café  Spec\r\n<script>kept</script>".data(using: .isoLatin1))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 410))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/note.txt",
            .response(status: 200, headers: ["Content-Type": "text/plain; charset=\"ISO-8859-1\""], body: latin1Data)
        )
        let textResult = try await fetcher.fetchText(from: try makeURL("https://docs.example/note.txt"))
        XCTAssertEqual(textResult.contentType, "text/plain")
        XCTAssertEqual(textResult.text, "Café Spec\n<script>kept</script>")
    }

    /// 送信された `URLRequest` で Cookie・キャッシュ無効・タイムアウト・固定 `User-Agent` が適用されることを確認します。
    ///
    /// 責務: `SafeHTTPWebPageTextFetcher` 実行時の実送信リクエストにおけるプライバシー設定を検証します。
    func testSentRequestsDisableCookiesCacheAndSendFixedUserAgent() async throws {
        let fetcher = makeFetcher()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/privacy",
            .response(status: 200, headers: ["Content-Type": "text/plain"], body: Data("ok".utf8))
        )

        _ = try await fetcher.fetchText(from: try makeURL("https://docs.example/privacy"))

        let requests = VehicleLookupStubbedNetwork.shared.requests
        XCTAssertEqual(requests.count, 2)
        for request in requests {
            XCTAssertFalse(request.httpShouldHandleCookies)
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
            XCTAssertEqual(request.timeoutInterval, 10)
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "RevTorqueInsight")
        }
    }

    /// 初期 URL およびリダイレクト先の SSRF 違反が拒否され、安全でない通信が発生しないことを確認します。
    ///
    /// 責務: private IP・`http://`・非 443 ポート・認証情報・リダイレクト先 private IP への到達を遮断します。
    func testRejectsSSRFOnInitialURLAndRedirectTargets() async throws {
        let fetcher = makeFetcher()
        let initialSSRFURLs = [
            "http://docs.example/page",
            "https://docs.example:8443/page",
            "https://user:pass@docs.example/page",
            "https://127.0.0.1/admin",
            "https://169.254.169.254/latest/meta-data",
            "https://evil.example/secret"
        ]
        for raw in initialSSRFURLs {
            await assertFetchError(fetcher: fetcher, urlString: raw) { error in
                guard case .urlValidationFailed = error else {
                    XCTFail("urlValidationFailed が期待された: \(error)")
                    return
                }
            }
        }
        XCTAssertTrue(VehicleLookupStubbedNetwork.shared.requests.isEmpty)

        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/hop",
            .redirect(status: 302, location: "https://127.0.0.1/internal")
        )
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/hop") { error in
            XCTAssertEqual(error, .urlValidationFailed(.disallowedIPAddress))
        }
        XCTAssertEqual(VehicleLookupStubbedNetwork.shared.requests.map(\.url?.absoluteString), [
            "https://docs.example/robots.txt",
            "https://docs.example/hop"
        ])
    }

    /// 相対リダイレクト解決・3 回以内成功・4 回目超過・`Location` 欠落・リダイレクト先 `robots.txt` 再検証を確認します。
    ///
    /// 責務: ホップ数上限とリダイレクト先オリジンでの `robots.txt` 再検査を検証します。
    func testRedirectHandlingAndTargetOriginRobotsRevalidation() async throws {
        let fetcher = makeFetcher()
        VehicleLookupStubbedNetwork.shared.enqueue("https://docs.example/robots.txt", responses: [
            .response(status: 404),
            .response(status: 404),
            .response(status: 404)
        ])
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/start", .redirect(status: 301, location: "/step2"))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/step2", .redirect(status: 302, location: "/step3"))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/step3", .redirect(status: 307, location: "https://cdn.example/final"))
        VehicleLookupStubbedNetwork.shared.stub("https://cdn.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://cdn.example/final",
            .response(status: 200, headers: ["Content-Type": "text/plain"], body: Data("Reached".utf8))
        )

        let success = try await fetcher.fetchText(from: try makeURL("https://docs.example/start"))
        XCTAssertEqual(success.finalURL.absoluteString, "https://cdn.example/final")
        XCTAssertEqual(success.text, "Reached")

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.enqueue("https://docs.example/robots.txt", responses: [
            .response(status: 404), .response(status: 404), .response(status: 404), .response(status: 404)
        ])
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/1", .redirect(status: 302, location: "/2"))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/2", .redirect(status: 302, location: "/3"))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/3", .redirect(status: 302, location: "/4"))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/4", .redirect(status: 302, location: "/5"))
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/1") { error in
            XCTAssertEqual(error, .tooManyRedirects)
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/missing-loc", .redirect(status: 302, location: nil))
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/missing-loc") { error in
            XCTAssertEqual(error, .invalidRedirect)
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/go", .redirect(status: 302, location: "https://cdn.example/blocked"))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://cdn.example/robots.txt",
            .response(status: 200, headers: ["Content-Type": "text/plain"], body: Data("User-agent: *\nDisallow: /blocked\n".utf8))
        )
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/go") { error in
            XCTAssertEqual(error, .disallowedByRobotsTxt)
        }
        XCTAssertFalse(VehicleLookupStubbedNetwork.shared.requests.contains { $0.url?.absoluteString == "https://cdn.example/blocked" })
    }

    /// `robots.txt` の fail-closed 動作（401/403/429/5xx/通信失敗/リダイレクト超過/サイズ超過で中止）を確認します。
    ///
    /// 責務: 取得不能時は安全側で中断し、200 + Disallow は `.disallowedByRobotsTxt` でページ本体を取得しないことを検証します。
    func testRobotsTxtFailClosedAndDisallowed() async throws {
        let fetcher = makeFetcher(maxRobotsTxtBytes: 64)
        let failStatuses = [401, 403, 429, 500, 503]
        for status in failStatuses {
            VehicleLookupStubbedNetwork.shared.reset()
            VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: status))
            await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/page") { error in
                XCTAssertEqual(error, .robotsTxtUnavailable, "status: \(status)")
            }
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .failure(.timedOut))
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/page") { error in
            XCTAssertEqual(error, .robotsTxtUnavailable)
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/robots.txt",
            .response(status: 200, body: Data(repeating: 0x41, count: 65))
        )
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/page") { error in
            XCTAssertEqual(error, .robotsTxtUnavailable)
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .redirect(status: 302, location: "/r1"))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/r1", .redirect(status: 302, location: "/r2"))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/r2", .redirect(status: 302, location: "/r3"))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/r3", .redirect(status: 302, location: "/r4"))
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/page") { error in
            XCTAssertEqual(error, .robotsTxtUnavailable)
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .redirect(status: 302, location: nil))
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/page") { error in
            XCTAssertEqual(error, .robotsTxtUnavailable)
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/robots.txt",
            .response(status: 200, body: Data("User-agent: RevTorqueInsight\nDisallow: /secret\n".utf8))
        )
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/secret/info") { error in
            XCTAssertEqual(error, .disallowedByRobotsTxt)
        }
        XCTAssertEqual(VehicleLookupStubbedNetwork.shared.requests.count, 1)
    }

    /// `robots.txt` リダイレクト先の SSRF 拒否・正当リダイレクト許可・ジャスト上限サイズ境界を確認します。
    ///
    /// 責務: `robots.txt` が private IP や `http://` へリダイレクトされた際の `.urlValidationFailed` 再送出と `maxBytes` ジャスト境界を検証します。
    func testRobotsTxtRedirectSSRFRejectionValidRedirectAndExactMaxBytesBoundary() async throws {
        let fetcher = makeFetcher(maxResponseBytes: 64, maxRobotsTxtBytes: 64)

        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/robots.txt",
            .redirect(status: 302, location: "https://127.0.0.1/robots.txt")
        )
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/page") { error in
            XCTAssertEqual(error, .urlValidationFailed(.disallowedIPAddress))
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/robots.txt",
            .redirect(status: 302, location: "http://cdn.example/robots.txt")
        )
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/page") { error in
            XCTAssertEqual(error, .urlValidationFailed(.insecureScheme))
        }

        VehicleLookupStubbedNetwork.shared.reset()
        let exactRobots = Data("User-agent: *\nAllow: /\n".padding(toLength: 64, withPad: " ", startingAt: 0).utf8)
        let exactPage = Data(String(repeating: "A", count: 64).utf8)
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/robots.txt",
            .redirect(status: 301, location: "https://cdn.example/robots.txt")
        )
        VehicleLookupStubbedNetwork.shared.stub(
            "https://cdn.example/robots.txt",
            .response(status: 200, headers: ["Content-Type": "text/plain"], body: exactRobots)
        )
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/exact",
            .response(status: 200, headers: ["Content-Type": "text/plain"], body: exactPage)
        )

        let result = try await fetcher.fetchText(from: try makeURL("https://docs.example/exact"))
        XCTAssertEqual(result.receivedByteCount, 64)
        XCTAssertEqual(result.text.count, 64)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/over",
            .response(status: 200, headers: ["Content-Type": "text/plain"], body: Data(repeating: 0x41, count: 65))
        )
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/over") { error in
            XCTAssertEqual(error, .responseTooLarge)
        }
    }

    /// `Content-Length` を小さく偽装されても実受信 2MB 超過で即打ち切りエラーになることを確認します。
    ///
    /// 責務: 既定の 2MB 上限が実受信バイト数に対して強制されることを検証します。
    func testAbortsWhenActualStreamExceeds2MBDespiteSpoofedContentLength() async throws {
        let fetcher = makeFetcher()
        let overLimitBody = Data(repeating: 0x41, count: SafeHTTPWebPageTextFetcher.defaultMaxResponseBytes + 1)
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/huge.html",
            .response(
                status: 200,
                headers: ["Content-Type": "text/html", "Content-Length": "100"],
                body: overLimitBody,
                chunkSize: 262_144
            )
        )

        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/huge.html") { error in
            XCTAssertEqual(error, .responseTooLarge)
        }
    }

    /// 許可外 `Content-Type`・非 2xx ステータス・通信エラーが適切なエラーに変換されることを確認します。
    ///
    /// 責務: `application/json`・`Content-Type` 欠落・404/500・通信失敗のエラー変換を検証します。
    func testRejectsUnsupportedContentTypeHTTPErrorsAndNetworkFailure() async throws {
        let fetcher = makeFetcher()
        for headers in [["Content-Type": "application/json"], [:]] {
            VehicleLookupStubbedNetwork.shared.reset()
            VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
            VehicleLookupStubbedNetwork.shared.stub(
                "https://docs.example/data",
                .response(status: 200, headers: headers, body: Data("{}".utf8))
            )
            await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/data") { error in
                XCTAssertEqual(error, .unsupportedContentType)
            }
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/notfound", .response(status: 404))
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/notfound") { error in
            XCTAssertEqual(error, .httpStatusError(404))
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/broken", .failure(.cannotConnectToHost))
        await assertFetchError(fetcher: fetcher, urlString: "https://docs.example/broken") { error in
            XCTAssertEqual(error, .networkFailed)
        }
    }

    /// テスト用 `SafeHTTPWebPageTextFetcher` を構築します。
    private func makeFetcher(
        maxResponseBytes: Int = SafeHTTPWebPageTextFetcher.defaultMaxResponseBytes,
        maxRobotsTxtBytes: Int = SafeHTTPWebPageTextFetcher.defaultMaxRobotsTxtBytes
    ) -> SafeHTTPWebPageTextFetcher {
        SafeHTTPWebPageTextFetcher(
            dnsResolver: publicDNS,
            sessionConfiguration: VehicleLookupStubbedNetwork.makeSessionConfiguration(),
            maxResponseBytes: maxResponseBytes,
            maxRobotsTxtBytes: maxRobotsTxtBytes
        )
    }

    /// テスト用 URL を安全に生成します。
    private func makeURL(_ raw: String) throws -> URL {
        try XCTUnwrap(URL(string: raw))
    }

    /// ページ取得で期待するエラーが返ることを検証します。
    private func assertFetchError(
        fetcher: SafeHTTPWebPageTextFetcher,
        urlString: String,
        file: StaticString = #filePath,
        line: UInt = #line,
        validate: (SafeHTTPWebPageFetchError) -> Void
    ) async {
        guard let url = URL(string: urlString) else {
            XCTFail("URL 生成失敗: \(urlString)", file: file, line: line)
            return
        }
        do {
            _ = try await fetcher.fetchText(from: url)
            XCTFail("エラーが期待されたが成功: \(urlString)", file: file, line: line)
        } catch let error as SafeHTTPWebPageFetchError {
            validate(error)
        } catch {
            XCTFail("想定外エラー型: \(error)", file: file, line: line)
        }
    }
}
