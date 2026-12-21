import Foundation

/// 旧形式の整備記録が持っていた作業種別です。旧データの復号と変換だけに使います。
nonisolated public enum MaintenanceLegacyOperation: String, Equatable, Codable, CaseIterable, Sendable {
    /// 点検です。
    case inspection
    /// 交換です。
    case replacement
    /// 修理です。
    case repair
    /// 調整です。
    case adjustment
    /// オーバーホールです。
    case overhaul
    /// 清掃です。
    case cleaning
    /// 診断です。
    case diagnosis
    /// 加工または製作です。
    case fabrication
}
