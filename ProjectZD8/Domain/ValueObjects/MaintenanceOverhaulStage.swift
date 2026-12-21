import Foundation

/// オーバーホールの作業の段階です。宣言の順が作業の順です。
nonisolated public enum MaintenanceOverhaulStage: String, Equatable, Codable, CaseIterable, Sendable {
    /// 分解です。
    case disassembly
    /// 測定・点検です。
    case measurement
    /// 部品の交換です。
    case partReplacement = "part_replacement"
    /// 組立です。
    case assembly
    /// 始動確認です。
    case startupCheck = "startup_check"
}
