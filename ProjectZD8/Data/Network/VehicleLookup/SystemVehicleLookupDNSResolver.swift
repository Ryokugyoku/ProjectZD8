import Darwin
import Foundation

/// POSIX `getaddrinfo` を用いてホスト名を名前解決する `VehicleLookupDNSResolver` 実装です。
nonisolated struct SystemVehicleLookupDNSResolver: VehicleLookupDNSResolver {
    private static let resolutionQueue = DispatchQueue(
        label: "com.projectzd8.vehicle-lookup.dns",
        qos: .utility,
        attributes: .concurrent
    )

    /// 既定の DNS リゾルバを生成します。
    ///
    /// 責務: `getaddrinfo` による標準的な名前解決インスタンスを初期化します。
    init() {}

    /// 指定されたホスト名の IP アドレス一覧を解決します。
    ///
    /// 責務: `getaddrinfo` で IPv4/IPv6 アドレスをすべて取得し、重複を除いた文字列表現を返します。
    /// - Parameter host: 解決対象のホスト名。
    /// - Returns: 解決された IP アドレス文字列の配列。
    /// - Throws: 名前解決に失敗または結果が空の場合は `VehicleLookupURLValidationError.dnsResolutionFailed`。
    func resolveIPAddresses(for host: String) async throws -> [String] {
        try Task.checkCancellation()
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw VehicleLookupURLValidationError.dnsResolutionFailed
        }
        let addresses = try await resolveUsingGetAddrInfo(host: trimmed)
        try Task.checkCancellation()
        guard !addresses.isEmpty else {
            throw VehicleLookupURLValidationError.dnsResolutionFailed
        }
        return addresses
    }

    /// 非同期スレッド上で `getaddrinfo` を実行します。
    ///
    /// 責務: 協調スレッドプールを塞がないよう専用キューで `getaddrinfo` を呼び出します。
    private func resolveUsingGetAddrInfo(host: String) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            Self.resolutionQueue.async {
                do {
                    continuation.resume(returning: try Self.performGetAddrInfo(host: host))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// 同期的に `getaddrinfo` を呼び出して IP 文字列を抽出します。
    ///
    /// 責務: `AF_UNSPEC` で解決した全 `addrinfo` から重複なしの IP 文字列表現を組み立てます。
    private static func performGetAddrInfo(host: String) throws -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM

        var resultPointer: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &resultPointer)
        guard status == 0, let head = resultPointer else {
            throw VehicleLookupURLValidationError.dnsResolutionFailed
        }
        defer { freeaddrinfo(head) }

        var uniqueAddresses: [String] = []
        var seen: Set<String> = []
        var cursor: UnsafeMutablePointer<addrinfo>? = head
        while let current = cursor {
            if let ip = formatSocketAddress(current.pointee.ai_addr), seen.insert(ip).inserted {
                uniqueAddresses.append(ip)
            }
            cursor = current.pointee.ai_next
        }
        return uniqueAddresses
    }

    /// `sockaddr` から IPv4 または IPv6 文字列を取り出します。
    ///
    /// 責務: `AF_INET` と `AF_INET6` を `inet_ntop` で文字列化します。
    private static func formatSocketAddress(_ addressPointer: UnsafeMutablePointer<sockaddr>?) -> String? {
        guard let addressPointer else { return nil }
        switch Int32(addressPointer.pointee.sa_family) {
        case AF_INET:
            var ipv4 = addressPointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                $0.pointee.sin_addr
            }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &ipv4, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
                return nil
            }
            return String(cString: buffer)
        case AF_INET6:
            var ipv6 = addressPointer.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                $0.pointee.sin6_addr
            }
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            guard inet_ntop(AF_INET6, &ipv6, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil else {
                return nil
            }
            return String(cString: buffer)
        default:
            return nil
        }
    }
}
