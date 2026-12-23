import XCTest
@testable import ProjectZD8

/// `VehicleLookupHTTPTransport` と `VehicleLookupRedirectSuppressingDelegate` の単体動作を検証します。
final class VehicleLookupHTTPTransportTests: XCTestCase {
    private let publicDNS = VehicleLookupStubDNSResolver(
        responses: ["api.example": .success(["93.184.216.34"])]
    )

    override func setUp() {
        super.setUp()
        VehicleLookupStubbedNetwork.shared.reset()
    }

    override func tearDown() {
        VehicleLookupStubbedNetwork.shared.reset()
        super.tearDown()
    }

    /// `extractMimeType` と `decodeText` が多様な `Content-Type`・charset・フォールバックを扱うことを確認します。
    ///
    /// 責務: パラメータ除去・不正 charset フォールバック・UTF-8 / ISO-8859-1 デコードを検証します。
    func testExtractMimeTypeAndDecodeText() throws {
        XCTAssertNil(VehicleLookupHTTPTransport.extractMimeType(from: nil))
        XCTAssertNil(VehicleLookupHTTPTransport.extractMimeType(from: " ; charset=utf-8"))
        XCTAssertEqual(
            VehicleLookupHTTPTransport.extractMimeType(from: " Application/JSON ; charset=UTF-8 "),
            "application/json"
        )

        let utf8Text = VehicleLookupHTTPTransport.decodeText(
            from: Data("こんにちは".utf8),
            rawContentType: "text/plain; charset=invalid-charset-name; charset=UTF-8"
        )
        XCTAssertEqual(utf8Text, "こんにちは")

        let latin1Data = Data([0xFF, 0xE9])
        let fallbackLatin1 = VehicleLookupHTTPTransport.decodeText(
            from: latin1Data,
            rawContentType: "text/plain"
        )
        XCTAssertEqual(fallbackLatin1, String(data: latin1Data, encoding: .isoLatin1))
    }

    /// `resolveRedirectURL` が相対・絶対・不正 `Location` を正しく処理することを確認します。
    ///
    /// 責務: 空白トリム・相対解決・欠落/空文字での `.invalidRedirect` 送出を検証します。
    func testResolveRedirectURL() throws {
        let base = try XCTUnwrap(URL(string: "https://api.example/v1/items"))
        XCTAssertEqual(
            try VehicleLookupHTTPTransport.resolveRedirectURL(location: " /v2/items ", relativeTo: base).absoluteString,
            "https://api.example/v2/items"
        )
        XCTAssertEqual(
            try VehicleLookupHTTPTransport.resolveRedirectURL(location: "https://other.example/x", relativeTo: base).absoluteString,
            "https://other.example/x"
        )
        for bad in [nil, "", "   "] {
            XCTAssertThrowsError(try VehicleLookupHTTPTransport.resolveRedirectURL(location: bad, relativeTo: base)) { error in
                XCTAssertEqual(error as? SafeHTTPWebPageFetchError, .invalidRedirect)
            }
        }
    }

    /// `sendSingleHop` の 3xx ステータス分類・非 HTTP 応答・4 回目リダイレクト超過を確認します。
    ///
    /// 責務: 300/303/308 のリダイレクト扱い、`URLResponse` 時の `.networkFailed`、リダイレクト上限超過を検証します。
    func testSingleHopRedirectStatusesNonHTTPResponseAndTooManyRedirects() async throws {
        let transport = makeTransport()
        let url = try XCTUnwrap(URL(string: "https://api.example/item"))

        for status in [300, 303, 308] {
            VehicleLookupStubbedNetwork.shared.reset()
            VehicleLookupStubbedNetwork.shared.stub(url.absoluteString, .redirect(status: status, location: "/next"))
            let outcome = try await transport.sendSingleHop(url: url, maxBytes: 1024)
            XCTAssertEqual(outcome, .redirect(statusCode: status, location: "/next"))
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(url.absoluteString, .nonHTTPResponse)
        do {
            _ = try await transport.sendSingleHop(url: url, maxBytes: 1024)
            XCTFail("非 HTTP 応答ではエラーになるべき")
        } catch let error as SafeHTTPWebPageFetchError {
            XCTAssertEqual(error, .networkFailed)
        }

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://api.example/1", .redirect(status: 302, location: "/2"))
        VehicleLookupStubbedNetwork.shared.stub("https://api.example/2", .redirect(status: 302, location: "/3"))
        VehicleLookupStubbedNetwork.shared.stub("https://api.example/3", .redirect(status: 302, location: "/4"))
        VehicleLookupStubbedNetwork.shared.stub("https://api.example/4", .redirect(status: 302, location: "/5"))
        do {
            _ = try await transport.fetchDataWithValidatedRedirects(initialURL: try XCTUnwrap(URL(string: "https://api.example/1")))
            XCTFail("4 回目のリダイレクトで tooManyRedirects になるべき")
        } catch let error as SafeHTTPWebPageFetchError {
            XCTAssertEqual(error, .tooManyRedirects)
        }
    }

    /// キャンセル状態が確定してから `sendSingleHop` を呼ぶ・または DNS 解決中にキャンセルした場合に `CancellationError` となることを確認します。
    ///
    /// 責務: 開始ゲートによりスケジュール競合を排除し、決定論的にキャンセル伝播を検証します。
    func testSendSingleHopCancellationIsDeterministic() async throws {
        let transport = makeTransport()
        let url = try XCTUnwrap(URL(string: "https://api.example/item"))

        let (preStarted, preStartedCont) = AsyncStream.makeStream(of: Void.self)
        let (preGate, preGateCont) = AsyncStream.makeStream(of: Void.self)
        let preCancelledTask = Task {
            preStartedCont.yield()
            preStartedCont.finish()
            for await _ in preGate { break }
            return try await transport.sendSingleHop(url: url, maxBytes: 1024)
        }
        for await _ in preStarted { break }
        preCancelledTask.cancel()
        preGateCont.finish()
        await assertThrowsCancellationError { _ = try await preCancelledTask.value }

        let (dnsStarted, dnsStartedCont) = AsyncStream.makeStream(of: Void.self)
        let (dnsGate, dnsGateCont) = AsyncStream.makeStream(of: Void.self)
        let gatedDNS = VehicleLookupStubDNSResolver { _ in
            dnsStartedCont.yield()
            dnsStartedCont.finish()
            for await _ in dnsGate { break }
            try Task.checkCancellation()
            return ["93.184.216.34"]
        }
        let gatedTransport = VehicleLookupHTTPTransport(
            urlValidator: VehicleLookupURLValidator(dnsResolver: gatedDNS),
            sessionConfiguration: VehicleLookupStubbedNetwork.makeSessionConfiguration()
        )
        let midTask = Task { try await gatedTransport.sendSingleHop(url: url, maxBytes: 1024) }
        for await _ in dnsStarted { break }
        midTask.cancel()
        dnsGateCont.finish()
        await assertThrowsCancellationError { _ = try await midTask.value }
    }

    /// 非同期処理が `CancellationError` を送出することを検証します。
    private func assertThrowsCancellationError(
        _ operation: () async throws -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await operation()
            XCTFail("CancellationError が送出されるべき", file: file, line: line)
        } catch is CancellationError {
            // 期待通り
        } catch {
            XCTFail("想定外エラー: \(error)", file: file, line: line)
        }
    }

    /// `VehicleLookupRedirectSuppressingDelegate` が常に `nil` を渡して自動追従を抑止することを確認します。
    ///
    /// 責務: delegate の `willPerformHTTPRedirection` が `completionHandler(nil)` を呼び出すことを直接検証します。
    func testRedirectSuppressingDelegatePassesNilToCompletionHandler() throws {
        let delegate = VehicleLookupRedirectSuppressingDelegate()
        let session = URLSession(configuration: VehicleLookupStubbedNetwork.makeSessionConfiguration())
        defer { session.invalidateAndCancel() }
        let url = try XCTUnwrap(URL(string: "https://api.example/1"))
        let task = session.dataTask(with: url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: nil))

        let expectation = expectation(description: "completionHandler called")
        delegate.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: URLRequest(url: url)
        ) { redirectedRequest in
            XCTAssertNil(redirectedRequest)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 1)
    }

    /// テスト用 `VehicleLookupHTTPTransport` を構築します。
    private func makeTransport() -> VehicleLookupHTTPTransport {
        VehicleLookupHTTPTransport(
            urlValidator: VehicleLookupURLValidator(dnsResolver: publicDNS),
            sessionConfiguration: VehicleLookupStubbedNetwork.makeSessionConfiguration()
        )
    }
}
