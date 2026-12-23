import XCTest
@testable import ProjectZD8

/// `SystemVehicleLookupDNSResolver` のオフライン境界（空ホスト・ローカル IP リテラル・キャンセル）を検証します。
final class SystemVehicleLookupDNSResolverTests: XCTestCase {
    /// 空または空白のみのホスト名が即座に `.dnsResolutionFailed` で拒否されることを確認します。
    ///
    /// 責務: `getaddrinfo` を呼び出す前に空入力を拒否することを検証します。
    func testEmptyOrWhitespaceHostThrowsDNSResolutionFailed() async {
        let resolver = SystemVehicleLookupDNSResolver()
        for host in ["", "   \n\t  "] {
            do {
                _ = try await resolver.resolveIPAddresses(for: host)
                XCTFail("空ホストでエラーになるべき: \(host)")
            } catch let error as VehicleLookupURLValidationError {
                XCTAssertEqual(error, .dnsResolutionFailed)
            } catch {
                XCTFail("想定外エラー: \(error)")
            }
        }
    }

    /// 数値 IP リテラル（`127.0.0.1` / `::1`）が外部通信なしで解決・整形されることを確認します。
    ///
    /// 責務: `AF_INET` と `AF_INET6` の `sockaddr` 抽出・重複排除が正しく動くことを検証します。
    func testResolvesLoopbackNumericAddressesWithoutExternalNetwork() async throws {
        let resolver = SystemVehicleLookupDNSResolver()
        let ipv4Result = try await resolver.resolveIPAddresses(for: "127.0.0.1")
        XCTAssertEqual(ipv4Result, ["127.0.0.1"])

        let ipv6Result = try await resolver.resolveIPAddresses(for: "::1")
        XCTAssertEqual(ipv6Result, ["::1"])
    }

    /// キャンセル済みタスクでは即座に `CancellationError` が送出されることを確認します。
    ///
    /// 責務: 開始ゲートにより確実にキャンセル状態を確定させてから `resolveIPAddresses` を呼び出し、キャンセル伝播を検証します。
    func testCancelledTaskThrowsCancellationError() async {
        let resolver = SystemVehicleLookupDNSResolver()
        let (startedStream, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let (gateStream, gateContinuation) = AsyncStream.makeStream(of: Void.self)

        let task = Task {
            startedContinuation.yield()
            startedContinuation.finish()
            for await _ in gateStream { break }
            return try await resolver.resolveIPAddresses(for: "127.0.0.1")
        }

        for await _ in startedStream { break }
        task.cancel()
        gateContinuation.finish()

        do {
            _ = try await task.value
            XCTFail("キャンセル時は CancellationError になるべき")
        } catch is CancellationError {
            // 期待通り
        } catch {
            XCTFail("想定外エラー: \(error)")
        }
    }
}
