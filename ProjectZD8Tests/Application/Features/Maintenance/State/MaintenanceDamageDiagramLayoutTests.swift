import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 車の図の座標表 `MaintenanceDamageDiagramLayout` を、仕様の表と幾何の性質から検証します。
final class MaintenanceDamageDiagramLayoutTests: XCTestCase {
    private typealias Layout = MaintenanceDamageDiagramLayout
    private let epsilon = 1e-9

    private func location(_ x: Double, _ y: Double) -> MaintenanceDamageLocation? {
        Layout.location(at: x, y: y)
    }

    /// 全18か所が、ちょうど1つずつ領域になっています。
    ///
    /// 責務: 場所の網羅と重複のなさを確認します。
    func testEveryLocationHasExactlyOneRegion() {
        let locations = Layout.regions.map(\.location)

        XCTAssertEqual(locations.count, 18)
        XCTAssertEqual(Set(locations).count, 18)
        XCTAssertEqual(Set(locations), Set(MaintenanceDamageLocation.allCases))
    }

    /// どの2つの領域も重なりません(接するのは可)。
    ///
    /// 責務: 全組み合わせで矩形の交差の面積がないことを確認します。
    func testRegionsDoNotOverlap() {
        let regions = Layout.regions
        for (index, a) in regions.enumerated() {
            for b in regions[(index + 1)...] {
                let overlapX = min(a.rect.x + a.rect.width, b.rect.x + b.rect.width) - max(a.rect.x, b.rect.x)
                let overlapY = min(a.rect.y + a.rect.height, b.rect.y + b.rect.height) - max(a.rect.y, b.rect.y)
                XCTAssertFalse(overlapX > epsilon && overlapY > epsilon, "\(a.location) と \(b.location) が重なっています")
            }
        }
    }

    /// すべての領域は幅1・高さ1の図の内側にあり、大きさは正です。
    ///
    /// 責務: 座標の範囲を確認します。
    func testRegionsAreInsideUnitSquare() {
        for region in Layout.regions {
            XCTAssertGreaterThanOrEqual(region.rect.x, 0, "\(region.location)")
            XCTAssertGreaterThanOrEqual(region.rect.y, 0, "\(region.location)")
            XCTAssertGreaterThan(region.rect.width, 0, "\(region.location)")
            XCTAssertGreaterThan(region.rect.height, 0, "\(region.location)")
            XCTAssertLessThanOrEqual(region.rect.x + region.rect.width, 1 + epsilon, "\(region.location)")
            XCTAssertLessThanOrEqual(region.rect.y + region.rect.height, 1 + epsilon, "\(region.location)")
        }
    }

    /// 仕様の表の座標と一致します。
    ///
    /// 責務: 代表的な領域の x・y・幅・高さを確認します。
    func testRegionRectsMatchSpecificationTable() throws {
        let expected: [(MaintenanceDamageLocation, Double, Double, Double, Double)] = [
            (.frontBumper, 0.2, 0.0, 0.6, 0.08), (.roof, 0.25, 0.35, 0.5, 0.3),
            (.rightMirror, 0.85, 0.3, 0.1, 0.05), (.leftRearDoor, 0.15, 0.5, 0.1, 0.15),
            (.wheels, 0.0, 0.12, 0.15, 0.1), (.rearBumper, 0.2, 0.92, 0.6, 0.08)
        ]
        for (location, x, y, width, height) in expected {
            let region = try XCTUnwrap(Layout.regions.first { $0.location == location })
            XCTAssertEqual(region.rect.x, x, accuracy: epsilon, "\(location)")
            XCTAssertEqual(region.rect.y, y, accuracy: epsilon, "\(location)")
            XCTAssertEqual(region.rect.width, width, accuracy: epsilon, "\(location)")
            XCTAssertEqual(region.rect.height, height, accuracy: epsilon, "\(location)")
        }
    }

    /// 各領域の中心は、その場所を返します。
    ///
    /// 責務: 全領域で判定が領域の表と一致することを確認します。
    func testCenterOfEachRegionReturnsItsLocation() {
        for region in Layout.regions {
            let r = region.rect
            XCTAssertEqual(location(r.x + r.width / 2, r.y + r.height / 2), region.location, "\(region.location)")
        }
    }

    /// 0.01 単位の整数で足してから 100 で割った、矩形の右端・下端の値です。
    private func edge(_ start: Double, _ length: Double) -> Double {
        let sum = Int((start * 100).rounded()) + Int((length * 100).rounded())
        return Double(sum) / 100
    }

    /// 左・上の境界は含み、右・下の境界は含みません。
    ///
    /// 責務: 全領域で、左辺・上辺の中点とその左上の角がその領域を返し、右辺・下辺の中点は返さないことを確認します。
    func testBoundariesIncludeLeftTopAndExcludeRightBottom() {
        for region in Layout.regions {
            let r = region.rect
            let midX = r.x + r.width / 2
            let midY = r.y + r.height / 2
            XCTAssertEqual(location(r.x, midY), region.location, "左辺 \(region.location)")
            XCTAssertEqual(location(midX, r.y), region.location, "上辺 \(region.location)")
            XCTAssertEqual(location(r.x, r.y), region.location, "左上 \(region.location)")
            XCTAssertNotEqual(location(edge(r.x, r.width), midY), region.location, "右辺 \(region.location)")
            XCTAssertNotEqual(location(midX, edge(r.y, r.height)), region.location, "下辺 \(region.location)")
        }
    }

    /// 隣り合う領域の境界の点は、右・下の領域に属します。
    ///
    /// 責務: 表から拾った境界の点を確認します。
    func testSharedBoundariesBelongToNextRegion() {
        XCTAssertEqual(location(0.5, 0.35), .roof)
        XCTAssertEqual(location(0.5, 0.28), .windshield)
        XCTAssertEqual(location(0.5, 0.65), .rearWindow)
        XCTAssertEqual(location(0.5, 0.72), .trunk)
        XCTAssertEqual(location(0.5, 0.92), .rearBumper)
        XCTAssertEqual(location(0.5, 0.08), .hood)
        XCTAssertEqual(location(0.25, 0.5), .roof)
        XCTAssertEqual(location(0.75, 0.5), .rightRearDoor)
        XCTAssertEqual(location(0.15, 0.17), .leftFrontFender)
    }

    /// 表から決まる代表点の判定です。
    ///
    /// 責務: 図の中の具体的な点が期待の場所を返すことを確認します。
    func testRepresentativePoints() {
        XCTAssertEqual(location(0.5, 0.5), .roof)
        XCTAssertEqual(location(0.5, 0.18), .hood)
        XCTAssertEqual(location(0.5, 0.04), .frontBumper)
        XCTAssertEqual(location(0.5, 0.31), .windshield)
        XCTAssertEqual(location(0.5, 0.68), .rearWindow)
        XCTAssertEqual(location(0.5, 0.8), .trunk)
        XCTAssertEqual(location(0.5, 0.96), .rearBumper)
        XCTAssertEqual(location(0.1, 0.17), .wheels)
        XCTAssertEqual(location(0.9, 0.32), .rightMirror)
        XCTAssertEqual(location(0.8, 0.42), .rightFrontDoor)
        XCTAssertEqual(location(0.2, 0.6), .leftRearDoor)
    }

    /// 図の外や、どの領域でもない隙間は nil です。
    ///
    /// 責務: 範囲外の値と隙間を確認します。
    func testPointsOutsideAnyRegionReturnNil() {
        XCTAssertNil(location(0.02, 0.5))
        XCTAssertNil(location(0.0, 0.0))
        XCTAssertNil(location(-0.1, 0.5))
        XCTAssertNil(location(0.5, -0.1))
        XCTAssertNil(location(1.0, 0.5))
        XCTAssertNil(location(0.5, 1.0))
        XCTAssertNil(location(1.5, 1.5))
        XCTAssertNil(location(0.97, 0.5))
    }
}
