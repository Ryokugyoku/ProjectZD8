import XCTest
@testable import ProjectZD8

/// `VehicleLookupURLValidator` のスキーム・ポート・認証情報・予約ホスト・IP リテラル・DNS 検証を検証します。
final class VehicleLookupURLValidatorTests: XCTestCase {
    /// `https` 以外のスキームが `.insecureScheme` で拒否されることを確認します。
    ///
    /// 責務: `http`, `file`, `ftp`, カスタムスキームを拒否することを検証します。
    func testRejectsNonHTTPSSchemes() async {
        let validator = VehicleLookupURLValidator(dnsResolver: VehicleLookupStubDNSResolver())
        let urls = [
            "http://example.com/path",
            "file:///etc/passwd",
            "ftp://example.com/resource",
            "custom://example.com/resource"
        ]
        for raw in urls {
            await assertValidationError(validator: validator, urlString: raw, expected: .insecureScheme)
        }
    }

    /// ポート `nil` と `443` が許可され、その他のポートが `.disallowedPort` で拒否されることを確認します。
    ///
    /// 責務: ポート 443 以外の明示指定をすべて拒否することを検証します。
    func testPortPolicyAllowsOnlyNilAnd443() async throws {
        let dns = VehicleLookupStubDNSResolver(responses: ["example.com": .success(["93.184.216.34"])])
        let validator = VehicleLookupURLValidator(dnsResolver: dns)

        let implicitPortURL = try XCTUnwrap(URL(string: "https://example.com/a"))
        let explicit443URL = try XCTUnwrap(URL(string: "https://example.com:443/b"))
        let validatedImplicit = try await validator.validate(implicitPortURL)
        let validated443 = try await validator.validate(explicit443URL)
        XCTAssertEqual(validatedImplicit, implicitPortURL)
        XCTAssertEqual(validated443, explicit443URL)

        for raw in ["https://example.com:80/", "https://example.com:8443/", "https://example.com:0/"] {
            await assertValidationError(validator: validator, urlString: raw, expected: .disallowedPort)
        }
    }

    /// URL へのユーザー名・パスワード埋め込みが `.embeddedCredentialsNotAllowed` で拒否されることを確認します。
    ///
    /// 責務: 資格情報を含む URL を送信前に拒否することを検証します。
    func testRejectsEmbeddedCredentials() async {
        let validator = VehicleLookupURLValidator(dnsResolver: VehicleLookupStubDNSResolver())
        let urls = [
            "https://user@example.com/path",
            "https://:secret@example.com/path",
            "https://user:secret@example.com/path"
        ]
        for raw in urls {
            await assertValidationError(validator: validator, urlString: raw, expected: .embeddedCredentialsNotAllowed)
        }
    }

    /// `localhost`・`.local`・`.internal` 等の予約・空ホストが `.missingOrDisallowedHost` で拒否されることを確認します。
    ///
    /// 責務: 末尾ドット・大文字・サブドメインを含むローカル／内部ホスト名を拒否することを検証します。
    func testRejectsDisallowedAndMissingHostnames() async {
        let validator = VehicleLookupURLValidator(dnsResolver: VehicleLookupStubDNSResolver())
        let disallowedHosts = [
            "https:///path",
            "https://localhost/path",
            "https://LOCALHOST/path",
            "https://sub.localhost/path",
            "https://foo.local/path",
            "https://bar.internal/path",
            "https://localhost./path",
            "https://sub.localhost../path",
            "https://local/path",
            "https://internal/path",
            "https://.../path"
        ]
        for raw in disallowedHosts {
            await assertValidationError(validator: validator, urlString: raw, expected: .missingOrDisallowedHost)
        }
    }

    /// スコープ ID 混入ホストが `.disallowedIPAddress` で拒否されることを確認します。
    ///
    /// 責務: `%` を含むホストおよび `%25` エンコードされたスコープ ID を拒否することを検証します。
    func testRejectsPercentEncodedScopeIDInHost() async {
        let validator = VehicleLookupURLValidator(dnsResolver: VehicleLookupStubDNSResolver())
        await assertValidationError(
            validator: validator,
            urlString: "https://[fe80::1%25en0]/",
            expected: .disallowedIPAddress
        )
        await assertValidationError(
            validator: validator,
            urlString: "https://[2001:4860:4860::8888%25en0]/",
            expected: .disallowedIPAddress
        )
    }

    /// IP リテラルは DNS を呼ばずに直接パブリック／非パブリック判定されることを確認します。
    ///
    /// 責務: パブリック IP リテラルが許可され、プライベート／予約／IPv4-mapped IPv6 リテラルが拒否されることを検証します。
    func testIPLiteralsAreValidatedWithoutDNSLookup() async throws {
        let dns = VehicleLookupStubDNSResolver()
        let validator = VehicleLookupURLValidator(dnsResolver: dns)

        let allowed = [
            "https://93.184.216.34/info",
            "https://[2001:4860:4860::8888]/info",
            "https://[::ffff:93.184.216.34]/info"
        ]
        for raw in allowed {
            let url = try XCTUnwrap(URL(string: raw))
            let result = try await validator.validate(url)
            XCTAssertEqual(result, url)
        }

        let rejected = [
            "https://127.0.0.1/",
            "https://169.254.169.254/latest/meta-data",
            "https://10.0.0.1/",
            "https://[::1]/",
            "https://[fe80::1]/",
            "https://[::ffff:127.0.0.1]/",
            "https://[::ffff:7f00:1]/"
        ]
        for raw in rejected {
            await assertValidationError(validator: validator, urlString: raw, expected: .disallowedIPAddress)
        }
        XCTAssertTrue(dns.queriedHosts.isEmpty)
    }

    /// DNS 解決結果が空・1 件でも非パブリック混在・全パブリック・エラー伝播を正しく処理することを確認します。
    ///
    /// 責務: 空配列で `.dnsResolutionFailed`、混在 IP で `.disallowedIPAddress`、全パブリックで許可、エラー正規化を検証します。
    func testDNSResolutionOutcomes() async throws {
        let emptyDNS = VehicleLookupStubDNSResolver(responses: ["empty.example": .success([])])
        await assertValidationError(
            validator: VehicleLookupURLValidator(dnsResolver: emptyDNS),
            urlString: "https://empty.example/",
            expected: .dnsResolutionFailed
        )

        let mixedDNS = VehicleLookupStubDNSResolver(
            responses: ["mixed.example": .success(["93.184.216.34", "10.0.0.1"])]
        )
        await assertValidationError(
            validator: VehicleLookupURLValidator(dnsResolver: mixedDNS),
            urlString: "https://mixed.example/",
            expected: .disallowedIPAddress
        )

        let mixedV6DNS = VehicleLookupStubDNSResolver(
            responses: ["mixed6.example": .success(["2001:4860:4860::8888", "::ffff:127.0.0.1"])]
        )
        await assertValidationError(
            validator: VehicleLookupURLValidator(dnsResolver: mixedV6DNS),
            urlString: "https://mixed6.example/",
            expected: .disallowedIPAddress
        )

        let publicDNS = VehicleLookupStubDNSResolver(
            responses: ["ok.example": .success(["93.184.216.34", "2001:4860:4860::8888"])]
        )
        let okURL = try XCTUnwrap(URL(string: "https://ok.example/path"))
        let validated = try await VehicleLookupURLValidator(dnsResolver: publicDNS).validate(okURL)
        XCTAssertEqual(validated, okURL)
        XCTAssertEqual(publicDNS.queriedHosts, ["ok.example"])
    }

    /// DNS リゾルバの一般エラー・`VehicleLookupURLValidationError`・`CancellationError` の伝播を確認します。
    ///
    /// 責務: キャンセル伝播および未知エラーの `.dnsResolutionFailed` 変換を検証します。
    func testDNSResolverErrorPropagation() async throws {
        struct DummyError: Error {}
        let failingDNS = VehicleLookupStubDNSResolver { _ in throw DummyError() }
        await assertValidationError(
            validator: VehicleLookupURLValidator(dnsResolver: failingDNS),
            urlString: "https://fail.example/",
            expected: .dnsResolutionFailed
        )

        let explicitDNS = VehicleLookupStubDNSResolver { _ in throw VehicleLookupURLValidationError.disallowedIPAddress }
        await assertValidationError(
            validator: VehicleLookupURLValidator(dnsResolver: explicitDNS),
            urlString: "https://explicit.example/",
            expected: .disallowedIPAddress
        )

        let cancelDNS = VehicleLookupStubDNSResolver { _ in throw CancellationError() }
        let url = try XCTUnwrap(URL(string: "https://cancel.example/"))
        do {
            _ = try await VehicleLookupURLValidator(dnsResolver: cancelDNS).validate(url)
            XCTFail("CancellationError が送出されるべき")
        } catch is CancellationError {
            // 期待通り
        } catch {
            XCTFail("予期しないエラー: \(error)")
        }
    }

    /// URL 文字列の検証が想定した `VehicleLookupURLValidationError` を投げることを検証します。
    private func assertValidationError(
        validator: VehicleLookupURLValidator,
        urlString: String,
        expected: VehicleLookupURLValidationError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        guard let url = URL(string: urlString) else {
            XCTFail("テスト用 URL 生成失敗: \(urlString)", file: file, line: line)
            return
        }
        do {
            _ = try await validator.validate(url)
            XCTFail("エラー \(expected) が期待されたが成功: \(urlString)", file: file, line: line)
        } catch let error as VehicleLookupURLValidationError {
            XCTAssertEqual(error, expected, "URL: \(urlString)", file: file, line: line)
        } catch {
            XCTFail("想定外のエラー型: \(error)", file: file, line: line)
        }
    }
}
