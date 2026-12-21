import Foundation
import ZD8Domain

/// 車の上面図の1つの領域です。
nonisolated struct MaintenanceDamageDiagramRegion: Equatable, Sendable {
    /// 領域が示す場所です。
    let location: MaintenanceDamageLocation
    /// 図の上の矩形です。
    let rect: MaintenanceDamageDiagramRect
}
