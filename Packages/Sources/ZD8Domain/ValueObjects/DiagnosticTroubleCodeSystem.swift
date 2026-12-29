/// SAE J2012 故障コード（DTC）の先頭文字に対応する系統区分を表します。
nonisolated public enum DiagnosticTroubleCodeSystem: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    /// パワートレイン系統（`P`）です。
    case powertrain = "P"
    /// シャシー系統（`C`）です。
    case chassis = "C"
    /// ボディ系統（`B`）です。
    case body = "B"
    /// ネットワーク／通信系統（`U`）です。
    case network = "U"

    /// SAE J2012 コード先頭の 1 文字（`P` / `C` / `B` / `U`）です。
    public var codePrefix: String {
        rawValue
    }

    /// 第 1 バイトの上位 2 ビット（`0...3`）から系統区分を生成します。
    ///
    /// 責務: OBD-II 生バイト上位 2 ビットを SAE J2012 の 4 系統（P/C/B/U）へ写像します。
    /// - Parameter categoryBits: 第 1 バイトを右に 6 ビットシフトした値（`0b00...0b11`）。
    public init?(categoryBits: UInt8) {
        switch categoryBits {
        case 0: self = .powertrain
        case 1: self = .chassis
        case 2: self = .body
        case 3: self = .network
        default: return nil
        }
    }
}
