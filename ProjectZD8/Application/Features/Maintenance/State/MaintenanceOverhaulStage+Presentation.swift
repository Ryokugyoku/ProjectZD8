import Foundation
import ZD8Domain

/// オーバーホールの段階の表示用キーです。
nonisolated extension MaintenanceOverhaulStage {
    /// 段階名のローカライズキーです。
    var localizationKey: String {
        "maintenance.overhaul.stage.\(rawValue)"
    }
}
