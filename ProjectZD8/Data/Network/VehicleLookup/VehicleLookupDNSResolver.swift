import Foundation

/// ホスト名から IP アドレス一覧を名前解決するためのポートです。
nonisolated protocol VehicleLookupDNSResolver: Sendable {
    /// 指定されたホスト名の IP アドレス一覧を解決します。
    ///
    /// 責務: ホスト名に対応する IPv4/IPv6 アドレス文字列表現を返します。解決に失敗した場合は失敗を送出します。
    /// - Parameter host: 解決対象のホスト名（IP リテラルではないドメイン名）。
    /// - Returns: 解決された IP アドレス文字列の配列。
    func resolveIPAddresses(for host: String) async throws -> [String]
}
