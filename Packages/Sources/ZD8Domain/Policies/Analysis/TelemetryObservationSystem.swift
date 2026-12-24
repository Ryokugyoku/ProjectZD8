import Foundation

/// 車両テレメトリを動的5系統へ分類し、優先指標と基準カバレッジ規則を提供するドメイン分類です。
nonisolated public enum TelemetryObservationSystem: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    /// ① 熱マネジメント（冷却水・油温・AT油温・触媒/DPF温度）。
    case thermalManagement
    /// ② 吸気・燃焼・点火（MAF・吸気圧・点火時期・燃料トリム・O2・燃圧・EGR）。
    case intakeCombustionIgnition
    /// ③ ドライブトレイン・負荷・スロットル（回転数・車速・負荷・スロットル・ペダル・トルク・ギア）。
    case drivetrainLoadThrottle
    /// ④ 電源・環境（ECU電圧・外気温・大気圧・燃料残量・HV電池・気象要約）。
    case powerAndEnvironment
    /// ⑤ 診断・稼働履歴（始動後稼働時間・MIL距離/時間・コード消去後指標・オドメータ）。
    case diagnosticsAndRuntime

    /// `Identifiable` が使用する安定識別子です。
    public var id: String { rawValue }

    /// 画面・帳票での固定表示順序（0始まり）です。
    public var displayOrder: Int {
        switch self {
        case .thermalManagement: 0
        case .intakeCombustionIgnition: 1
        case .drivetrainLoadThrottle: 2
        case .powerAndEnvironment: 3
        case .diagnosticsAndRuntime: 4
        }
    }

    /// 系統名のローカライズキーです。
    public var titleKey: String {
        "analysis.system.\(rawValue).title"
    }

    /// 系統概要のローカライズキーです。
    public var summaryKey: String {
        "analysis.system.\(rawValue).summary"
    }

    /// カバレッジ判定の基準として期待する標準PID一覧です。
    public var baselineExpectedRequests: [OBDPIDRequest] {
        switch self {
        case .thermalManagement:
            [
                OBDPIDRequest(service: 0x01, pid: 0x05),
                OBDPIDRequest(service: 0x01, pid: 0x5C),
                OBDPIDRequest(service: 0x01, pid: 0x3C)
            ]
        case .intakeCombustionIgnition:
            [
                OBDPIDRequest(service: 0x01, pid: 0x10),
                OBDPIDRequest(service: 0x01, pid: 0x0B),
                OBDPIDRequest(service: 0x01, pid: 0x0E)
            ]
        case .drivetrainLoadThrottle:
            [
                OBDPIDRequest(service: 0x01, pid: 0x0C),
                OBDPIDRequest(service: 0x01, pid: 0x0D),
                OBDPIDRequest(service: 0x01, pid: 0x04)
            ]
        case .powerAndEnvironment:
            [
                OBDPIDRequest(service: 0x01, pid: 0x42),
                OBDPIDRequest(service: 0x01, pid: 0x46),
                OBDPIDRequest(service: 0x01, pid: 0x33)
            ]
        case .diagnosticsAndRuntime:
            [
                OBDPIDRequest(service: 0x01, pid: 0x1F),
                OBDPIDRequest(service: 0x01, pid: 0x21),
                OBDPIDRequest(service: 0x01, pid: 0x31)
            ]
        }
    }

    /// 系統内で主要指標（最大3件）を選出するための優先順PID一覧です。
    public var priorityRequests: [OBDPIDRequest] {
        switch self {
        case .thermalManagement:
            [
                OBDPIDRequest(service: 0x01, pid: 0x05),
                OBDPIDRequest(service: 0x01, pid: 0x5C),
                OBDPIDRequest(service: 0x21, pid: 0x17),
                OBDPIDRequest(service: 0x01, pid: 0x3C),
                OBDPIDRequest(service: 0x01, pid: 0x3D),
                OBDPIDRequest(service: 0x01, pid: 0x7C)
            ]
        case .intakeCombustionIgnition:
            [
                OBDPIDRequest(service: 0x01, pid: 0x10),
                OBDPIDRequest(service: 0x01, pid: 0x0B),
                OBDPIDRequest(service: 0x01, pid: 0x0E),
                OBDPIDRequest(service: 0x01, pid: 0x06),
                OBDPIDRequest(service: 0x01, pid: 0x07),
                OBDPIDRequest(service: 0x01, pid: 0x0F),
                OBDPIDRequest(service: 0x01, pid: 0x44),
                OBDPIDRequest(service: 0x01, pid: 0x5E)
            ]
        case .drivetrainLoadThrottle:
            [
                OBDPIDRequest(service: 0x01, pid: 0x0C),
                OBDPIDRequest(service: 0x01, pid: 0x0D),
                OBDPIDRequest(service: 0x01, pid: 0x04),
                OBDPIDRequest(service: 0x01, pid: 0x11),
                OBDPIDRequest(service: 0x01, pid: 0x43),
                OBDPIDRequest(service: 0x01, pid: 0x49),
                OBDPIDRequest(service: 0x01, pid: 0x62),
                OBDPIDRequest(service: 0x01, pid: 0xA4)
            ]
        case .powerAndEnvironment:
            [
                OBDPIDRequest(service: 0x01, pid: 0x42),
                OBDPIDRequest(service: 0x01, pid: 0x46),
                OBDPIDRequest(service: 0x01, pid: 0x33),
                OBDPIDRequest(service: 0x01, pid: 0x2F),
                OBDPIDRequest(service: 0x01, pid: 0x5B),
                OBDPIDRequest(service: 0x01, pid: 0x52)
            ]
        case .diagnosticsAndRuntime:
            [
                OBDPIDRequest(service: 0x01, pid: 0x1F),
                OBDPIDRequest(service: 0x01, pid: 0x21),
                OBDPIDRequest(service: 0x01, pid: 0x31),
                OBDPIDRequest(service: 0x21, pid: 0x02),
                OBDPIDRequest(service: 0x01, pid: 0xA6),
                OBDPIDRequest(service: 0x01, pid: 0x4D),
                OBDPIDRequest(service: 0x01, pid: 0x4E),
                OBDPIDRequest(service: 0x01, pid: 0x30)
            ]
        }
    }

    /// 任意のOBD PID要求を漏れなく5系統のいずれかへ割り当てます。
    ///
    /// 責務: 既知の標準PID・ZD8専用PIDを明示マッピングし、未登録PIDも `OBDPIDCategory` 準拠規則で必ず5系統へ収容します。
    /// - Parameter request: 分類対象のOBD要求識別子。
    /// - Returns: 対応する観察系統。
    public static func system(for request: OBDPIDRequest) -> TelemetryObservationSystem {
        if let mapped = explicitRequestMapping[request] {
            return mapped
        }
        return fallbackSystem(for: request)
    }

    /// 系統に属する要素列を優先順位で整列し、主要指標（最大3件）とその他指標へ分割します。
    ///
    /// 責務: 優先度テーブル上位3件を主要指標、残りを折りたたみ展開対象のその他指標へ決定論的に分けます。
    /// - Parameters:
    ///   - items: 同一系統に属する指標要素列。
    ///   - maxPrimaryCount: 主要指標の最大件数（既定は3）。
    ///   - requestOf: 要素から `OBDPIDRequest` を取り出すクロージャ。
    /// - Returns: 主要指標列とその他指標列の組。
    public func partitionMetrics<Item>(
        _ items: [Item],
        maxPrimaryCount: Int = 3,
        requestOf: (Item) -> OBDPIDRequest
    ) -> (primary: [Item], secondary: [Item]) {
        let rankByRequest = Dictionary(uniqueKeysWithValues: priorityRequests.enumerated().map { ($0.element, $0.offset) })
        let sorted = items.sorted { lhs, rhs in
            let leftRequest = requestOf(lhs)
            let rightRequest = requestOf(rhs)
            let leftRank = rankByRequest[leftRequest] ?? Int.max
            let rightRank = rankByRequest[rightRequest] ?? Int.max
            if leftRank != rightRank {
                return leftRank < rightRank
            }
            if leftRequest.service != rightRequest.service {
                return leftRequest.service < rightRequest.service
            }
            return leftRequest.pid < rightRequest.pid
        }
        let limit = max(0, maxPrimaryCount)
        return (Array(sorted.prefix(limit)), Array(sorted.dropFirst(limit)))
    }

    /// 未登録・拡張PIDに対する `OBDPIDCategory` 準拠の5系統フォールバック変換を行います。
    ///
    /// 責務: `OBDPIDCategory` が `@MainActor` 隔離である制約を回避しつつ、同等のカテゴリ規則で無言破棄せず5系統へ写像します。
    /// - Parameter request: OBD要求識別子。
    /// - Returns: フォールバック先の観察系統。
    private static func fallbackSystem(for request: OBDPIDRequest) -> TelemetryObservationSystem {
        guard request.service == 0x01, let bytePID = UInt8(exactly: request.pid) else {
            return .diagnosticsAndRuntime
        }
        return fallbackPIDMapping[bytePID] ?? .diagnosticsAndRuntime
    }

    /// `OBDPIDCategory.category(for:)` と整合する未登録PIDフォールバック表です。
    private static let fallbackPIDMapping: [UInt8: TelemetryObservationSystem] = {
        var map: [UInt8: TelemetryObservationSystem] = [:]
        for pid in [0x04, 0x0C, 0x0E, 0x43, 0x0D, 0x11, 0x45] as [UInt8] {
            map[pid] = .drivetrainLoadThrottle
        }
        for pid in UInt8(0x47)...UInt8(0x4C) {
            map[pid] = .drivetrainLoadThrottle
        }
        for pid in [0x05, 0x0F, 0x46] as [UInt8] {
            map[pid] = .thermalManagement
        }
        for pid in UInt8(0x3C)...UInt8(0x3F) {
            map[pid] = .thermalManagement
        }
        for pid in (Array(0x06...0x0B) + [0x10] + Array(0x14...0x1B) + [0x22, 0x23] + Array(0x2C...0x2F) + [0x32, 0x33, 0x44]) {
            map[UInt8(pid)] = .intakeCombustionIgnition
        }
        return map
    }()

    /// Service 01およびZD8専用PID（`2102`, `2117`）の明示マッピング表です。
    private static let explicitRequestMapping: [OBDPIDRequest: TelemetryObservationSystem] = {
        var table: [OBDPIDRequest: TelemetryObservationSystem] = [:]
        for pid in thermalStandardPIDs {
            table[OBDPIDRequest(service: 0x01, pid: UInt16(pid))] = .thermalManagement
        }
        for pid in intakeStandardPIDs {
            table[OBDPIDRequest(service: 0x01, pid: UInt16(pid))] = .intakeCombustionIgnition
        }
        for pid in drivetrainStandardPIDs {
            table[OBDPIDRequest(service: 0x01, pid: UInt16(pid))] = .drivetrainLoadThrottle
        }
        for pid in powerAndEnvironmentStandardPIDs {
            table[OBDPIDRequest(service: 0x01, pid: UInt16(pid))] = .powerAndEnvironment
        }
        for pid in diagnosticsStandardPIDs {
            table[OBDPIDRequest(service: 0x01, pid: UInt16(pid))] = .diagnosticsAndRuntime
        }
        table[OBDPIDRequest(service: 0x21, pid: 0x17)] = .thermalManagement
        table[OBDPIDRequest(service: 0x21, pid: 0x02)] = .diagnosticsAndRuntime
        return table
    }()

    /// ① 熱マネジメントに属するService 01 PID群です。
    private static let thermalStandardPIDs: [UInt8] = [
        0x05, 0x3C, 0x3D, 0x3E, 0x3F, 0x5C, 0x67, 0x78, 0x79, 0x7C
    ]

    /// ② 吸気・燃焼・点火に属するService 01 PID群です。
    private static let intakeStandardPIDs: [UInt8] = [
        0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0E, 0x0F, 0x10,
        0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B,
        0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x2B,
        0x2C, 0x2D, 0x2E, 0x32,
        0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x3B,
        0x44, 0x50, 0x53, 0x54, 0x59, 0x5D, 0x5E, 0x68, 0xA2, 0xA5
    ]

    /// ③ ドライブトレイン・負荷・スロットルに属するService 01 PID群です。
    private static let drivetrainStandardPIDs: [UInt8] = [
        0x04, 0x0C, 0x0D, 0x11, 0x43, 0x45, 0x47, 0x48,
        0x49, 0x4A, 0x4B, 0x4C, 0x5A, 0x61, 0x62, 0x63,
        0x8D, 0x8E, 0xA4
    ]

    /// ④ 電源・環境に属するService 01 PID群です。
    private static let powerAndEnvironmentStandardPIDs: [UInt8] = [
        0x2F, 0x33, 0x42, 0x46, 0x52, 0x5B
    ]

    /// ⑤ 診断・稼働履歴に属するService 01 PID群です。
    private static let diagnosticsStandardPIDs: [UInt8] = [
        0x1F, 0x21, 0x30, 0x31, 0x4D, 0x4E, 0xA6
    ]
}
