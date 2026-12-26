/// リアルタイム表示および解析・設定でPIDを意味の近い5系統へ分類します。
nonisolated public enum OBDPIDCategory: String, CaseIterable, Equatable, Hashable, Codable, Sendable {
    /// エンジンに関する項目です。
    case engine
    /// 熱マネジメントに関する項目です。
    case thermalManagement
    /// 駆動・ミッションに関する項目です。
    case drivetrain
    /// 走行・ドライビングに関する項目です。
    case drivingBehavior
    /// 電装・ヘルスに関する項目です。
    case electrical

    /// 画面表示に使用するローカライズキーです。
    public var nameKey: String {
        "telemetry.category.\(rawValue)"
    }

    /// 画面表示に使用するタイトルローカライズキーです。
    public var titleKey: String {
        nameKey
    }

    /// 対応する解析ハブ5系統識別子です。
    public var analysisSystemKind: AnalysisHubSystemKind {
        switch self {
        case .engine: .engine
        case .thermalManagement: .thermalManagement
        case .drivetrain: .drivetrain
        case .drivingBehavior: .drivingBehavior
        case .electrical: .electrical
        }
    }

    /// 分類一覧で代表値として優先するPID要求です。
    public var representativeRequest: OBDPIDRequest {
        switch self {
        case .engine: OBDPIDRequest(service: 0x01, pid: 0x0C)
        case .thermalManagement: OBDPIDRequest(service: 0x01, pid: 0x05)
        case .drivetrain: OBDPIDRequest(service: 0x01, pid: 0x0D)
        case .drivingBehavior: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        case .electrical: OBDPIDRequest(service: 0x01, pid: 0x42)
        }
    }

    /// 既知の標準Service 01 PIDに割り当てられたカテゴリ対応表です。
    private static let knownStandardCategorySets: [(category: OBDPIDCategory, pids: Set<UInt8>)] = [
        (
            .engine,
            Set(
                [
                    0x04, 0x0C, 0x0E, 0x10, 0x32, 0x43, 0x44, 0x50,
                    0x53, 0x54, 0x59, 0x5D, 0x5E, 0x8E, 0xA2, 0xA5
                ]
                + Array(0x06...0x0B)
                + Array(0x14...0x1B)
                + Array(0x22...0x2E)
                + Array(0x34...0x3B)
                + Array(0x61...0x63)
            )
        ),
        (
            .thermalManagement,
            Set([0x05, 0x0F, 0x5C, 0x67, 0x78, 0x79, 0x7C] + Array(0x3C...0x3F))
        ),
        (
            .drivetrain,
            Set([0x0D, 0x11, 0x45, 0x5A, 0x8D, 0xA4] + Array(0x47...0x4C))
        ),
        (
            .electrical,
            Set([0x1F, 0x21, 0x2F, 0x30, 0x31, 0x33, 0x42, 0x46, 0x4D, 0x4E, 0x52, 0x5B, 0xA6])
        )
    ]

    /// Service/PIDが既知の標準Service 01定義に一致する場合にのみ5系統カテゴリを返します。
    ///
    /// 責務: 既知の標準Service 01 PID要求のみを5系統へ分類し、未確認・非標準要求は `nil` とします。
    /// - Parameter request: 分類するService/PID要求。
    /// - Returns: 既知の標準PIDに対応する5系統カテゴリ（未確認・非Service 01要求は `nil`）。
    public static func knownCategory(for request: OBDPIDRequest) -> OBDPIDCategory? {
        guard request.service == 0x01,
              let pid = UInt8(exactly: request.pid) else {
            return nil
        }
        return knownStandardCategorySets.first { $0.pids.contains(pid) }?.category
    }

    /// Service/PIDを既定の表示分類へ割り当てます。
    ///
    /// 責務: 1件の標準または未登録PID要求を5系統の既定表示分類へ変換します。
    /// - Parameter request: 分類するService/PID要求。
    /// - Returns: 要求に対応する表示分類（非標準・未登録要求は `.electrical`）。
    public static func category(for request: OBDPIDRequest) -> OBDPIDCategory {
        knownCategory(for: request) ?? .electrical
    }
}
