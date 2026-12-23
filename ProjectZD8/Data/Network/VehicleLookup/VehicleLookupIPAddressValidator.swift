import Darwin
import Foundation

/// IPv4 / IPv6 アドレス（IPv4-mapped IPv6 含む）のパブリック性を検証する検証器です。
nonisolated enum VehicleLookupIPAddressValidator {
    /// 非パブリックおよび予約済み IPv4 CIDR 範囲（ネットワーク値・マスク値）。
    private static let reservedIPv4Ranges: [(network: UInt32, mask: UInt32)] = [
        (0x0000_0000, 0xFF00_0000), // 0.0.0.0/8 (This network)
        (0x0A00_0000, 0xFF00_0000), // 10.0.0.0/8 (Private)
        (0x6440_0000, 0xFFC0_0000), // 100.64.0.0/10 (Shared Address Space / CGNAT)
        (0x7F00_0000, 0xFF00_0000), // 127.0.0.0/8 (Loopback)
        (0xA9FE_0000, 0xFFFF_0000), // 169.254.0.0/16 (Link-Local / Cloud Metadata)
        (0xAC10_0000, 0xFFF0_0000), // 172.16.0.0/12 (Private)
        (0xC000_0000, 0xFFFF_FF00), // 192.0.0.0/24 (IETF Protocol Assignments)
        (0xC000_0200, 0xFFFF_FF00), // 192.0.2.0/24 (TEST-NET-1)
        (0xC0A8_0000, 0xFFFF_0000), // 192.168.0.0/16 (Private)
        (0xC612_0000, 0xFFFE_0000), // 198.18.0.0/15 (Benchmarking)
        (0xC633_6400, 0xFFFF_FF00), // 198.51.100.0/24 (TEST-NET-2)
        (0xCB00_7100, 0xFFFF_FF00), // 203.0.113.0/24 (TEST-NET-3)
        (0xE000_0000, 0xF000_0000), // 224.0.0.0/4 (Multicast)
        (0xF000_0000, 0xF000_0000)  // 240.0.0.0/4 (Reserved / Broadcast)
    ]

    /// 指定された文字列表現が IP リテラル（IPv4 または `[IPv6]` / `IPv6`）かどうかを判定します。
    ///
    /// 責務: スコープ ID 付きや角括弧付きを含め、IP リテラル表記に該当するかを返します。
    /// - Parameter host: URL から抽出したホスト文字列。
    /// - Returns: IP リテラル形式であれば `true`。
    static func isIPLiteral(_ host: String) -> Bool {
        let candidate = stripBrackets(from: host)
        if candidate.contains("%") {
            let withoutScope = String(candidate.prefix { $0 != "%" })
            return parseIPv6(withoutScope) != nil
        }
        return parseIPv4(candidate) != nil || parseIPv6(candidate) != nil
    }

    /// 指定された IP アドレスまたは IP リテラルが安全に通信可能なパブリック IP かを判定します。
    ///
    /// 責務: スコープ ID を拒否し、IPv4・IPv6・IPv4-mapped IPv6（`::ffff:0:0/96`）をアンラップして全予約範囲を除外します。
    /// - Parameter address: IP アドレス文字列（`[...]` 付きも許容）。
    /// - Returns: パブリック到達可能 IP であれば `true`、予約・非パブリック・不正形式なら `false`。
    static func isPublicIPAddress(_ address: String) -> Bool {
        let candidate = stripBrackets(from: address.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !candidate.isEmpty, !candidate.contains("%") else {
            return false
        }
        if let ipv4 = parseIPv4(candidate) {
            return isPublicIPv4(ipv4)
        }
        if let ipv6Bytes = parseIPv6(candidate) {
            return isPublicIPv6(ipv6Bytes)
        }
        return false
    }

    /// ホスト文字列の外側の角括弧 `[` `]` を取り除きます。
    ///
    /// 責務: IPv6 リテラル表現から外側の `[` `]` を剥がします。
    static func stripBrackets(from host: String) -> String {
        guard host.hasPrefix("["), host.hasSuffix("]"), host.count >= 2 else {
            return host
        }
        return String(host.dropFirst().dropLast())
    }

    /// IPv4 文字列をビッグエンディアンの `UInt32` へ変換します。
    ///
    /// 責務: `inet_pton(AF_INET)` により厳格にドット区切り 4 オクテットを解釈します。
    private static func parseIPv4(_ address: String) -> UInt32? {
        var addr = in_addr()
        guard inet_pton(AF_INET, address, &addr) == 1 else {
            return nil
        }
        return UInt32(bigEndian: addr.s_addr)
    }

    /// IPv6 文字列を 16 バイト配列へ変換します。
    ///
    /// 責務: `inet_pton(AF_INET6)` により短縮表記や埋め込み IPv4 表記を含め正規化して解釈します。
    private static func parseIPv6(_ address: String) -> [UInt8]? {
        var addr = in6_addr()
        guard inet_pton(AF_INET6, address, &addr) == 1 else {
            return nil
        }
        return withUnsafeBytes(of: &addr) { Array($0) }
    }

    /// 32 ビット IPv4 アドレスが予約済み範囲外（パブリック）かを判定します。
    ///
    /// 責務: IANA 予約・プライベート・ループバック・リンクローカル等の全非パブリック範囲を拒否します。
    private static func isPublicIPv4(_ address: UInt32) -> Bool {
        !reservedIPv4Ranges.contains { (address & $0.mask) == $0.network }
    }

    /// 16 バイト IPv6 アドレスがパブリックかを判定します。
    ///
    /// 責務: `::ffff:0:0/96` を IPv4 へアンラップ検証し、`2000::/3` 外や文書・ベンチマーク等の予約帯域を拒否します。
    private static func isPublicIPv6(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 16 else { return false }
        if isIPv4MappedIPv6(bytes) {
            return isPublicIPv4(readUInt32(bytes, offset: 12))
        }
        // Global Unicast (2000::/3) 以外はすべて非パブリック（::, ::1, ULA fc00::/7, fe80::/10, ff00::/8 等）
        guard (bytes[0] & 0xE0) == 0x20 else {
            return false
        }
        // 6to4 (2002::/16) は埋め込み IPv4 を検証
        if bytes[0] == 0x20, bytes[1] == 0x02 {
            return isPublicIPv4(readUInt32(bytes, offset: 2))
        }
        return !isReservedGlobalUnicastPrefix(bytes)
    }

    /// `::ffff:0:0/96`（IPv4-mapped IPv6）かを判定します。
    ///
    /// 責務: 先頭 10 バイトが `0x00`、続く 2 バイトが `0xFF` かを確認します。
    private static func isIPv4MappedIPv6(_ bytes: [UInt8]) -> Bool {
        bytes[0..<10].allSatisfy { $0 == 0 } && bytes[10] == 0xFF && bytes[11] == 0xFF
    }

    /// `2000::/3` 内の文書・実験・ベンチマーク用予約プレフィックスかを判定します。
    ///
    /// 責務: `2001:db8::/32`、`2001:2::/48`、`2001:10::/28`、`2001:20::/28`、`3fff::/20` を検出します。
    private static func isReservedGlobalUnicastPrefix(_ bytes: [UInt8]) -> Bool {
        let reservedPrefixes: [(prefix: [UInt8], lastMask: UInt8)] = [
            ([0x20, 0x01, 0x0D, 0xB8], 0xFF),             // 2001:db8::/32
            ([0x20, 0x01, 0x00, 0x02, 0x00, 0x00], 0xFF), // 2001:2::/48
            ([0x20, 0x01, 0x00, 0x10], 0xF0),             // 2001:10::/28
            ([0x20, 0x01, 0x00, 0x20], 0xF0),             // 2001:20::/28
            ([0x3F, 0xFF, 0x00], 0xF0)                    // 3fff::/20
        ]
        return reservedPrefixes.contains { matchesPrefix(bytes, prefix: $0.prefix, lastMask: $0.lastMask) }
    }

    /// 16 バイト配列が指定プレフィックス（最終バイトのみビットマスク指定）に一致するかを判定します。
    ///
    /// 責務: バイト境界および半バイト境界のプレフィックス一致を共通判定します。
    private static func matchesPrefix(_ bytes: [UInt8], prefix: [UInt8], lastMask: UInt8) -> Bool {
        guard !prefix.isEmpty, bytes.count >= prefix.count else { return false }
        let lastIndex = prefix.count - 1
        for index in 0..<lastIndex where bytes[index] != prefix[index] {
            return false
        }
        return (bytes[lastIndex] & lastMask) == prefix[lastIndex]
    }

    /// バイト配列の指定位置からビッグエンディアン `UInt32` を読み取ります。
    ///
    /// 責務: 4 バイトを 32 ビット符号なし整数へ合成します。
    private static func readUInt32(_ bytes: [UInt8], offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }
}
