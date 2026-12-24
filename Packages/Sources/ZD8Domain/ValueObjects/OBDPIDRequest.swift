import Foundation

/// OBDのService、PID、および任意送信ヘッダーを組にした読取要求識別子です。
nonisolated public struct OBDPIDRequest: Equatable, Hashable, Codable, Sendable {
    /// OBD Service番号です。
    public let service: UInt8
    /// Service内PID（標準1バイトまたはUDS 2バイトDID）番号です。
    public let pid: UInt16
    /// 送信先ECUを識別する11bit CANヘッダーです。標準機能アドレスの場合は `nil` です。
    public let header: UInt16?

    /// Service、PID、送信ヘッダーを複合識別子へ固定します。
    ///
    /// 責務: 1件のOBD読取対象をService/PID/ヘッダーの組として保持します。
    /// - Parameters:
    ///   - service: OBD Service番号。
    ///   - pid: Service内PID番号（`0...65535`）。
    ///   - header: 送信先ECUを固定する11bit CANヘッダー。標準PIDでは `nil`。
    public init(service: UInt8, pid: UInt16, header: UInt16? = nil) {
        self.service = service
        self.pid = pid
        self.header = header
    }

    /// 表示および診断ログ向けの16進整形文字列表現です。
    public var formattedCode: String {
        let pidText = (service == 0x22 || pid > 0xFF)
            ? String(format: "%04X", pid)
            : String(format: "%02X", pid)
        let requestText = "\(String(format: "%02X", service)) \(pidText)"
        guard let header else {
            return requestText
        }
        return "\(String(format: "%03X", header)) / \(requestText)"
    }
}
