import Foundation

/// 車の上面図の座標(幅1・高さ1、左上が原点)で表す矩形です。
nonisolated struct MaintenanceDamageDiagramRect: Equatable, Sendable {
    /// 左端のxです。
    let x: Double
    /// 上端のyです。
    let y: Double
    /// 幅です。
    let width: Double
    /// 高さです。
    let height: Double
    /// 判定に使う右端です。0.01単位の整数で足して求めます。
    let maxX: Double
    /// 判定に使う下端です。0.01単位の整数で足して求めます。
    let maxY: Double

    /// 0.01単位の整数から矩形を作ります。
    ///
    /// 責務: 右端・下端を整数の足し算で求め、隣の領域の端と同じ値にします。
    init(x: Int, y: Int, width: Int, height: Int) {
        self.x = Double(x) / 100.0
        self.y = Double(y) / 100.0
        self.width = Double(width) / 100.0
        self.height = Double(height) / 100.0
        maxX = Double(x + width) / 100.0
        maxY = Double(y + height) / 100.0
    }

    /// 点が矩形の内側にあるかを返します。左・上の境界を含み、右・下の境界を含みません。
    ///
    /// 責務: 領域の判定を矩形に閉じ込めます。
    func contains(x px: Double, y py: Double) -> Bool {
        px >= x && px < maxX && py >= y && py < maxY
    }
}
