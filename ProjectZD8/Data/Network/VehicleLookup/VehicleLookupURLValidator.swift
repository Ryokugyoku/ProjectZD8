import Foundation

/// 車両調査用外部通信の SSRF 対策として URL と解決先 IP を検証する検証器です。
nonisolated struct VehicleLookupURLValidator: Sendable {
    private let dnsResolver: any VehicleLookupDNSResolver

    /// 検証器を生成します。
    ///
    /// 責務: 名前解決に使用する `VehicleLookupDNSResolver` を保持します。
    /// - Parameter dnsResolver: ドメイン名解決に用いるリゾルバ。既定は `SystemVehicleLookupDNSResolver`。
    init(dnsResolver: any VehicleLookupDNSResolver = SystemVehicleLookupDNSResolver()) {
        self.dnsResolver = dnsResolver
    }

    /// URL 構文・ホスト制約・名前解決後の全 IP アドレスが安全かを検証します。
    ///
    /// 責務: HTTPS / ポート 443 限定 / 認証情報禁止 / 予約ホスト拒否 / 全解決 IP のパブリック検証を行います。
    /// - Parameter url: 検証対象の URL。
    /// - Returns: 検証を通過した URL。
    /// - Throws: いずれかの条件に反する場合は `VehicleLookupURLValidationError`。
    func validate(_ url: URL) async throws -> URL {
        let host = try validateSyntaxAndHost(url)
        if host.contains("%") {
            throw VehicleLookupURLValidationError.disallowedIPAddress
        }
        if VehicleLookupIPAddressValidator.isIPLiteral(host) {
            guard VehicleLookupIPAddressValidator.isPublicIPAddress(host) else {
                throw VehicleLookupURLValidationError.disallowedIPAddress
            }
            return url
        }
        let resolvedIPs = try await resolveIPs(for: host)
        guard !resolvedIPs.isEmpty else {
            throw VehicleLookupURLValidationError.dnsResolutionFailed
        }
        guard resolvedIPs.allSatisfy({ VehicleLookupIPAddressValidator.isPublicIPAddress($0) }) else {
            throw VehicleLookupURLValidationError.disallowedIPAddress
        }
        return url
    }

    /// URL のスキーム・ポート・認証情報・ホスト名制約を同期検証します。
    ///
    /// 責務: ネットワーク名前解決に先立ち、構文上の危険要素をすべて弾きます。
    func validateSyntaxAndHost(_ url: URL) throws -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            throw VehicleLookupURLValidationError.invalidURL
        }
        try validateTransportPolicy(components: components, url: url)
        return try extractValidatedHost(from: components)
    }

    /// スキーム・認証情報・ポートの輸送ポリシーを検証します。
    ///
    /// 責務: `https` 限定、埋込資格情報禁止、ポート `nil`/`443` 限定を強制します。
    private func validateTransportPolicy(components: URLComponents, url: URL) throws {
        guard components.scheme?.lowercased() == "https" else {
            throw VehicleLookupURLValidationError.insecureScheme
        }
        let hasCredentials = components.user != nil || components.password != nil
            || url.user != nil || url.password != nil
        guard !hasCredentials else {
            throw VehicleLookupURLValidationError.embeddedCredentialsNotAllowed
        }
        if let port = components.port, port != 443 {
            throw VehicleLookupURLValidationError.disallowedPort
        }
    }

    /// `URLComponents` から安全なホスト文字列を抽出して検証します。
    ///
    /// 責務: スコープ ID 混入やローカル・内部予約ホスト名を除外したホスト文字列を返します。
    private func extractValidatedHost(from components: URLComponents) throws -> String {
        if let encodedHost = components.percentEncodedHost, encodedHost.contains("%") {
            throw VehicleLookupURLValidationError.disallowedIPAddress
        }
        guard let rawHost = components.host, !rawHost.isEmpty else {
            throw VehicleLookupURLValidationError.missingOrDisallowedHost
        }
        let host = VehicleLookupIPAddressValidator.stripBrackets(from: rawHost)
        guard !isDisallowedHostname(host) else {
            throw VehicleLookupURLValidationError.missingOrDisallowedHost
        }
        return host
    }

    /// ホスト名がローカル・内部予約ドメインまたは不正表記かを判定します。
    ///
    /// 責務: `localhost`、`*.localhost`、`.local`、`.internal` とその末尾ドット付き変種および空白混入を拒否します。
    private func isDisallowedHostname(_ host: String) -> Bool {
        if host.contains(where: { $0.isWhitespace || $0.isNewline }) {
            return true
        }
        let lowered = host.lowercased()
        let withoutTrailingDots = trimTrailingDots(lowered)
        guard !withoutTrailingDots.isEmpty else {
            return true
        }
        if withoutTrailingDots == "localhost"
            || withoutTrailingDots == "local"
            || withoutTrailingDots == "internal" {
            return true
        }
        return withoutTrailingDots.hasSuffix(".localhost")
            || withoutTrailingDots.hasSuffix(".local")
            || withoutTrailingDots.hasSuffix(".internal")
    }

    /// ホスト名末尾のドットをすべて取り除きます。
    ///
    /// 責務: `localhost.` や `host.local.` のような FQDN 末尾ドット変種を正規化します。
    private func trimTrailingDots(_ value: String) -> String {
        var result = value
        while result.hasSuffix(".") {
            result.removeLast()
        }
        return result
    }

    /// DNS リゾルバを呼び出し、失敗を `VehicleLookupURLValidationError` へ正規化します。
    ///
    /// 責務: キャンセルを伝播しつつ名前解決失敗を `dnsResolutionFailed` に揃えます。
    private func resolveIPs(for host: String) async throws -> [String] {
        do {
            return try await dnsResolver.resolveIPAddresses(for: host)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as VehicleLookupURLValidationError {
            throw error
        } catch {
            throw VehicleLookupURLValidationError.dnsResolutionFailed
        }
    }
}
