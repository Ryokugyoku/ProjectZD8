import XCTest
@testable import ProjectZD8

/// `SafeHTTPWebPageTextFetcher` の `VehicleWebPageTextFetchPort` 適合を検証します。
final class SafeHTTPWebPageTextFetcherPortTests: XCTestCase {
    private let dnsResolver = VehicleLookupStubDNSResolver(
        responses: [
            "docs.example": .success(["93.184.216.34"]),
            "loopback.example": .success(["127.0.0.1"]),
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

    /// 正常取得で `VehicleWebPageTextFetchResult` に可視テキストと解決済み URL が返ることを検証します。
    ///
    /// 責務: ポート経由の取得成功時にリダイレクト後の最終 URL が `resolvedURL` へ保持されることを確認します。
    func testFetchVisibleTextReturnsResultWithResolvedURL() async throws {
        let port: any VehicleWebPageTextFetchPort = makeFetcher()
        VehicleLookupStubbedNetwork.shared.enqueue(
            "https://docs.example/robots.txt",
            responses: [.response(status: 404), .response(status: 404)]
        )
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/start",
            .redirect(status: 302, location: "/final")
        )
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/final",
            .response(status: 200, headers: ["Content-Type": "text/html"], body: Data("<h1>BRZ</h1><p>FA24</p>".utf8))
        )

        let result = try await port.fetchVisibleText(from: try XCTUnwrap(URL(string: "https://docs.example/start")))
        XCTAssertEqual(result.resolvedURL.absoluteString, "https://docs.example/final")
        XCTAssertEqual(result.text, "BRZ\nFA24")
    }

    /// SSRF・`robots.txt`・サイズ超過・MIME 拒否・タイムアウト・通信失敗が個別 `VehicleWebPageTextFetchError` へ写像されることを検証します。
    ///
    /// 責務: ポート境界で失敗種別が潰されず明示区別されることを確認します。
    func testFetchVisibleTextMapsDistinctPortErrors() async throws {
        let port: any VehicleWebPageTextFetchPort = makeFetcher(maxResponseBytes: 32)

        await assertPortError(port, urlString: "http://docs.example/spec", expected: .ssrfBlocked)
        await assertPortError(port, urlString: "https://loopback.example/spec", expected: .ssrfBlocked)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/robots.txt",
            .response(status: 200, body: Data("User-agent: *\nDisallow: /private\n".utf8))
        )
        await assertPortError(port, urlString: "https://docs.example/private/spec", expected: .disallowedByRobotsTxt)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 503))
        await assertPortError(port, urlString: "https://docs.example/spec", expected: .robotsTxtUnavailable)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/large",
            .response(status: 200, headers: ["Content-Type": "text/plain"], body: Data(repeating: 0x41, count: 64))
        )
        await assertPortError(port, urlString: "https://docs.example/large", expected: .responseTooLarge)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub(
            "https://docs.example/json",
            .response(status: 200, headers: ["Content-Type": "application/json"], body: Data("{}".utf8))
        )
        await assertPortError(port, urlString: "https://docs.example/json", expected: .unsupportedContentType)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/timeout", .failure(.timedOut))
        await assertPortError(port, urlString: "https://docs.example/timeout", expected: .timedOut)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/broken", .failure(.cannotConnectToHost))
        await assertPortError(port, urlString: "https://docs.example/broken", expected: .networkFailed)
    }

    /// リダイレクト異常と HTTP ステータス異常が個別ポートエラーへ写像されることを検証します。
    ///
    /// 責務: `.tooManyRedirects`・`.invalidRedirect`・`.httpStatusError` が潰されないことを確認します。
    func testFetchVisibleTextMapsRedirectAndHTTPStatusErrors() async throws {
        let port: any VehicleWebPageTextFetchPort = makeFetcher(maxRedirects: 1)

        VehicleLookupStubbedNetwork.shared.enqueue(
            "https://docs.example/robots.txt",
            responses: [.response(status: 404), .response(status: 404)]
        )
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/hop1", .redirect(status: 302, location: "/hop2"))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/hop2", .redirect(status: 302, location: "/hop3"))
        await assertPortError(port, urlString: "https://docs.example/hop1", expected: .tooManyRedirects)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/bad-redirect", .redirect(status: 302, location: nil))
        await assertPortError(port, urlString: "https://docs.example/bad-redirect", expected: .invalidRedirect)

        VehicleLookupStubbedNetwork.shared.reset()
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/robots.txt", .response(status: 404))
        VehicleLookupStubbedNetwork.shared.stub("https://docs.example/missing", .response(status: 404))
        await assertPortError(port, urlString: "https://docs.example/missing", expected: .httpStatusError(404))
    }

    /// DNS 待機中のキャンセルで `CancellationError` がそのまま伝播することを検証します。
    ///
    /// 責務: `Task.yield()` に依存せず開始シグナル待機後にキャンセルし、`.networkFailed` へ誤変換されないことを確認します。
    func testFetchVisibleTextPropagatesCancellationError() async throws {
        let gate = PortCancellationDNSGate()
        let port: any VehicleWebPageTextFetchPort = makeFetcher(
            dnsResolver: VehicleLookupStubDNSResolver { _ in try await gate.awaitDNSOrCancel() }
        )
        let url = try XCTUnwrap(URL(string: "https://docs.example/spec"))

        let cancelledFetch = Task<VehicleWebPageTextFetchResult, Error> {
            try await port.fetchVisibleText(from: url)
        }
        await gate.waitUntilStarted()
        cancelledFetch.cancel()

        do {
            _ = try await cancelledFetch.value
            XCTFail("CancellationError を期待したが成功")
        } catch is CancellationError {
            XCTAssertTrue(VehicleLookupStubbedNetwork.shared.requests.isEmpty)
        } catch {
            XCTFail("CancellationError 以外のエラー: \(error)")
        }
    }

    /// テスト用 `SafeHTTPWebPageTextFetcher` を生成します。
    ///
    /// 責務: テストケースごとに DNS リゾルバ・受信上限・リダイレクト上限を差し替えたインスタンスを提供します。
    private func makeFetcher(
        dnsResolver: (any VehicleLookupDNSResolver)? = nil,
        maxResponseBytes: Int = SafeHTTPWebPageTextFetcher.defaultMaxResponseBytes,
        maxRedirects: Int = SafeHTTPWebPageTextFetcher.defaultMaxRedirects
    ) -> SafeHTTPWebPageTextFetcher {
        SafeHTTPWebPageTextFetcher(
            dnsResolver: dnsResolver ?? self.dnsResolver,
            sessionConfiguration: VehicleLookupStubbedNetwork.makeSessionConfiguration(),
            maxResponseBytes: maxResponseBytes,
            maxRedirects: maxRedirects
        )
    }

    /// ポート呼び出しが期待した `VehicleWebPageTextFetchError` を送出することを検証します。
    private func assertPortError(
        _ port: any VehicleWebPageTextFetchPort,
        urlString: String,
        expected: VehicleWebPageTextFetchError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        guard let url = URL(string: urlString) else {
            XCTFail("URL 生成失敗", file: file, line: line)
            return
        }
        do {
            _ = try await port.fetchVisibleText(from: url)
            XCTFail("エラー \(expected) を期待したが成功", file: file, line: line)
        } catch let error as VehicleWebPageTextFetchError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("想定外エラー: \(error)", file: file, line: line)
        }
    }
}

/// DNS 解決開始を通知し、タスクキャンセルまで決定論的に待機するテスト用ゲートです。
private nonisolated final class PortCancellationDNSGate: @unchecked Sendable {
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
