import Foundation
import ZD8Domain

/// 車の上面図(車の前が上)の領域配置と、タップ位置の判定です。
nonisolated enum MaintenanceDamageDiagramLayout: Sendable {
    /// 全18か所の領域です。重なりません。`wheels` は代表として左前の位置に置きます。
    static let regions: [MaintenanceDamageDiagramRegion] = table.map { row in
        MaintenanceDamageDiagramRegion(
            location: row.0,
            rect: MaintenanceDamageDiagramRect(x: row.1, y: row.2, width: row.3, height: row.4)
        )
    }

    /// 領域の表です。(場所, x, y, 幅, 高さ)。0.01単位の整数です。
    private static let table: [(MaintenanceDamageLocation, Int, Int, Int, Int)] = [
        (.frontBumper, 20, 0, 60, 8),
        (.hood, 25, 8, 50, 20),
        (.windshield, 25, 28, 50, 7),
        (.roof, 25, 35, 50, 30),
        (.rearWindow, 25, 65, 50, 7),
        (.trunk, 25, 72, 50, 20),
        (.rearBumper, 20, 92, 60, 8),
        (.leftMirror, 5, 30, 10, 5),
        (.rightMirror, 85, 30, 10, 5),
        (.leftFrontFender, 15, 8, 10, 20),
        (.leftFrontDoor, 15, 35, 10, 15),
        (.leftRearDoor, 15, 50, 10, 15),
        (.leftRearFender, 15, 72, 10, 20),
        (.rightFrontFender, 75, 8, 10, 20),
        (.rightFrontDoor, 75, 35, 10, 15),
        (.rightRearDoor, 75, 50, 10, 15),
        (.rightRearFender, 75, 72, 10, 20),
        (.wheels, 0, 12, 15, 10)
    ]

    /// 図の上の点にある場所を返します。
    ///
    /// 責務: 領域の内側なら場所を返し、外なら nil を返します。境界は左・上を含み右・下を含みません。
    /// - Parameters:
    ///   - x: 図の左からの位置(0〜1)。
    ///   - y: 図の上からの位置(0〜1)。
    /// - Returns: 該当する場所。なければ nil。
    static func location(at x: Double, y: Double) -> MaintenanceDamageLocation? {
        regions.first { $0.rect.contains(x: x, y: y) }?.location
    }
}
