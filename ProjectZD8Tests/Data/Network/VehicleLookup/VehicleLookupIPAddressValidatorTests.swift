import XCTest
@testable import ProjectZD8

/// `VehicleLookupIPAddressValidator` の IPv4・IPv6・IPv4-mapped IPv6・スコープ ID 判定を検証します。
final class VehicleLookupIPAddressValidatorTests: XCTestCase {
    /// パブリック IPv4 とパブリック IPv6（角括弧付き含む）が許可されることを確認します。
    ///
    /// 責務: 既知のパブリックアドレスと境界外の隣接アドレスが許可されることを検証します。
    func testPublicIPv4AndIPv6AddressesAreAllowed() {
        let publicAddresses = [
            "1.1.1.1",
            "8.8.8.8",
            "93.184.216.34",
            "[93.184.216.34]",
            "  8.8.4.4  ",
            "2001:4860:4860::8888",
            "[2001:4860:4860::8888]",
            "2606:4700:4700::1111",
            "2001:db7:ffff::1",
            "2001:db9::1",
            "2001:30::1",
            "3ffe:ffff::1"
        ]
        for address in publicAddresses {
            XCTAssertTrue(
                VehicleLookupIPAddressValidator.isPublicIPAddress(address),
                "パブリック IP が許可されるべき: \(address)"
            )
        }
    }

    /// 予約・非パブリック IPv4 CIDR 全 14 範囲の境界が拒否され、隣接パブリック IP が許可されることを確認します。
    ///
    /// 責務: `0/8` から `240/4` までの各範囲の先頭・末尾が拒否され、直前直後のパブリック境界が許可されることを検証します。
    func testReservedIPv4CIDRBoundariesAndAdjacentPublicIPs() {
        let reservedIPs = [
            "0.0.0.0", "0.255.255.255",
            "10.0.0.0", "10.255.255.255",
            "100.64.0.0", "100.127.255.255",
            "127.0.0.0", "127.0.0.1", "127.255.255.255",
            "169.254.0.0", "169.254.169.254", "169.254.255.255",
            "172.16.0.0", "172.31.255.255",
            "192.0.0.0", "192.0.0.255",
            "192.0.2.0", "192.0.2.255",
            "192.168.0.0", "192.168.255.255",
            "198.18.0.0", "198.19.255.255",
            "198.51.100.0", "198.51.100.255",
            "203.0.113.0", "203.0.113.255",
            "224.0.0.0", "239.255.255.255",
            "240.0.0.0", "255.255.255.255"
        ]
        for address in reservedIPs {
            XCTAssertFalse(
                VehicleLookupIPAddressValidator.isPublicIPAddress(address),
                "非パブリック IPv4 が拒否されるべき: \(address)"
            )
        }

        let adjacentPublicIPs = [
            "1.0.0.0",
            "9.255.255.255", "11.0.0.0",
            "100.63.255.255", "100.128.0.0",
            "126.255.255.255", "128.0.0.0",
            "169.253.255.255", "169.255.0.0",
            "172.15.255.255", "172.32.0.0",
            "191.255.255.255", "192.0.1.0",
            "192.0.1.255", "192.0.3.0",
            "192.167.255.255", "192.169.0.0",
            "198.17.255.255", "198.20.0.0",
            "198.51.99.255", "198.51.101.0",
            "203.0.112.255", "203.0.114.0",
            "223.255.255.255"
        ]
        for address in adjacentPublicIPs {
            XCTAssertTrue(
                VehicleLookupIPAddressValidator.isPublicIPAddress(address),
                "隣接パブリック IPv4 が許可されるべき: \(address)"
            )
        }
    }

    /// 予約・非パブリック IPv6 および 6to4 埋め込みプライベート IPv4 が拒否されることを確認します。
    ///
    /// 責務: `::`, `::1`, ULA, リンクローカル, マルチキャスト, 文書用・ベンチマーク用・6to4 プライベート範囲を拒否します。
    func testReservedIPv6And6to4AddressesAreRejected() {
        let reservedIPv6 = [
            "::",
            "::1",
            "fc00::1",
            "fdff:ffff::1",
            "fe80::1",
            "febf::1",
            "ff00::1",
            "ff02::1",
            "100::1",
            "4000::1",
            "2001:db8::1",
            "2001:db8:ffff::ffff",
            "2001:2::1",
            "2001:2:0:ffff::1",
            "2001:10::1",
            "2001:1f::1",
            "2001:20::1",
            "2001:2f::1",
            "3fff::1",
            "3fff:0fff::1",
            "2002:0a00:0001::1",
            "2002:7f00:0001::1",
            "2002:a9fe:a9fe::1"
        ]
        for address in reservedIPv6 {
            XCTAssertFalse(
                VehicleLookupIPAddressValidator.isPublicIPAddress(address),
                "予約 IPv6 が拒否されるべき: \(address)"
            )
        }
        XCTAssertTrue(VehicleLookupIPAddressValidator.isPublicIPAddress("2002:0808:0808::1"))
    }

    /// IPv4-mapped IPv6（`::ffff:0:0/96`）がアンラップされてパブリック／プライベート判定されることを確認します。
    ///
    /// 責務: ドット表記・16 進表記・角括弧付きの IPv4-mapped IPv6 を正しく判定できることを検証します。
    func testIPv4MappedIPv6Unwrapping() {
        let rejected = [
            "::ffff:127.0.0.1",
            "::ffff:169.254.169.254",
            "::ffff:7f00:1",
            "::ffff:10.0.0.1",
            "::ffff:192.168.1.1",
            "[::ffff:127.0.0.1]"
        ]
        for address in rejected {
            XCTAssertFalse(
                VehicleLookupIPAddressValidator.isPublicIPAddress(address),
                "非パブリック IPv4-mapped IPv6 が拒否されるべき: \(address)"
            )
        }

        let allowed = [
            "::ffff:93.184.216.34",
            "[::ffff:93.184.216.34]",
            "::ffff:5db8:d822"
        ]
        for address in allowed {
            XCTAssertTrue(
                VehicleLookupIPAddressValidator.isPublicIPAddress(address),
                "パブリック IPv4-mapped IPv6 が許可されるべき: \(address)"
            )
        }
    }

    /// スコープ ID 付き IPv6 や不正文字列が拒否され、`isIPLiteral` / `stripBrackets` が正しく動くことを確認します。
    ///
    /// 責務: スコープ ID を持つアドレスや非 IP 文字列への防御とヘルパー関数の境界を検証します。
    func testScopedIPv6InvalidStringsAndLiteralHelpers() {
        let rejected = [
            "fe80::1%en0",
            "2001:4860:4860::8888%en0",
            "[2001:4860:4860::8888%en0]",
            "",
            "   ",
            "example.com",
            "999.999.999.999",
            "127.0.0.1.1",
            "gggg::1",
            "[]"
        ]
        for address in rejected {
            XCTAssertFalse(
                VehicleLookupIPAddressValidator.isPublicIPAddress(address),
                "不正またはスコープ付き入力が拒否されるべき: \(address)"
            )
        }

        XCTAssertTrue(VehicleLookupIPAddressValidator.isIPLiteral("127.0.0.1"))
        XCTAssertTrue(VehicleLookupIPAddressValidator.isIPLiteral("[::1]"))
        XCTAssertTrue(VehicleLookupIPAddressValidator.isIPLiteral("fe80::1%en0"))
        XCTAssertTrue(VehicleLookupIPAddressValidator.isIPLiteral("2001:4860:4860::8888%en0"))
        XCTAssertFalse(VehicleLookupIPAddressValidator.isIPLiteral("example.com"))
        XCTAssertFalse(VehicleLookupIPAddressValidator.isIPLiteral("not-an-ip%en0"))
        XCTAssertEqual(VehicleLookupIPAddressValidator.stripBrackets(from: "[::1]"), "::1")
        XCTAssertEqual(VehicleLookupIPAddressValidator.stripBrackets(from: "[]"), "")
        XCTAssertEqual(VehicleLookupIPAddressValidator.stripBrackets(from: "[::1"), "[::1")
    }
}
