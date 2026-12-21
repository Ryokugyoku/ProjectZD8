import Foundation

/// 傷・損傷の種類です。
nonisolated public enum MaintenanceDamageKind: String, Codable, CaseIterable, Sendable {
    /// ドアパンチです。
    case doorDing = "door_ding"
    /// 飛び石です。
    case stoneChip = "stone_chip"
    /// 擦り傷です。
    case scratch = "scratch"
    /// へこみです。
    case dent = "dent"
    /// 割れです。
    case crack = "crack"
    /// 塗装はがれです。
    case paintPeel = "paint_peel"
    /// その他です。
    case other = "other"
}
