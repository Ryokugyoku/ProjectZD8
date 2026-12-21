import Foundation

/// 整備記録の重さの区分です。明細の作業の型から導出する派生値として使います。
nonisolated public enum MaintenanceKind: String, Codable, CaseIterable, Sendable {
    /// 消耗品交換など日常的な軽整備です。
    case light
    /// 専門的な分解、修理、オーバーホールを含む重整備です。
    case heavy
}
