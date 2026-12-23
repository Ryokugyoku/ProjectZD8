import Foundation
@testable import ProjectZD8

/// オフライン単体テスト向けにホスト名ごとの解決結果を固定返却するスタブ DNS リゾルバです。
nonisolated final class VehicleLookupStubDNSResolver: VehicleLookupDNSResolver, @unchecked Sendable {
    private let lock = NSLock()
    private let handler: @Sendable (String) async throws -> [String]
    private var recordedHosts: [String] = []

    /// 呼び出されたホスト名の履歴を返します。
    var queriedHosts: [String] {
        lock.withLock { recordedHosts }
    }

    /// 固定マップまたはエラーを返すスタブリゾルバを生成します。
    ///
    /// 責務: ホスト名ごとの IP リストまたはエラーを返却し、問い合わせ履歴を記録します。
    init(responses: [String: Result<[String], Error>] = [:]) {
        self.handler = { host in
            guard let result = responses[host] else {
                throw VehicleLookupURLValidationError.dnsResolutionFailed
            }
            return try result.get()
        }
    }

    /// 任意のクロージャで解決結果を制御するスタブリゾルバを生成します。
    ///
    /// 責務: キャンセルや動的応答のテスト用にカスタムリゾルバ処理を差し替えます。
    init(handler: @escaping @Sendable (String) async throws -> [String]) {
        self.handler = handler
    }

    /// ホスト名を記録し、設定済みのスタブ結果を返します。
    ///
    /// 責務: 実 DNS 通信を一切行わずにテスト用解決結果を返却します。
    func resolveIPAddresses(for host: String) async throws -> [String] {
        lock.withLock {
            recordedHosts.append(host)
        }
        return try await handler(host)
    }
}
