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

    /// Service/PIDを既定の表示分類へ割り当てます。
    ///
    /// 責務: 1件の標準または未登録PID要求を5系統の既定表示分類へ変換します。
    /// - Parameter request: 分類するService/PID要求。
    /// - Returns: 要求に対応する表示分類（非標準・未登録要求は `.electrical`）。
    public static func category(for request: OBDPIDRequest) -> OBDPIDCategory {
        guard request.service == 0x01 else { return .electrical }
        return switch request.pid {
        case 0x04, 0x06...0x0B, 0x0C, 0x0E, 0x10, 0x14...0x1B,
             0x22...0x2E, 0x32, 0x34...0x3B, 0x43, 0x44, 0x50,
             0x53, 0x54, 0x59, 0x5D, 0x5E, 0x61...0x63, 0x8E, 0xA2, 0xA5:
            .engine
        case 0x05, 0x0F, 0x3C...0x3F, 0x5C, 0x67, 0x78, 0x79, 0x7C:
            .thermalManagement
        case 0x0D, 0x11, 0x45, 0x47...0x4C, 0x5A, 0x8D, 0xA4:
            .drivetrain
        default:
            .electrical
        }
    }
}
