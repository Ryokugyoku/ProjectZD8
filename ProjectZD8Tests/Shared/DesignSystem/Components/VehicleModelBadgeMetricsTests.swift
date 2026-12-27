import CoreGraphics
import XCTest
@testable import ProjectZD8

/// `VehicleModelBadgeMetrics` の既定値・比例スケーリング・下限クランプ・異常値処理・同値性を検証します。
final class VehicleModelBadgeMetricsTests: XCTestCase {
    /// 既定初期化および静的基準定数が設計仕様と一致することを検証します。
    ///
    /// 責務: 既定直径 38pt 時にフォント 9pt・枠線 1.5pt・影半径 7pt・影Yオフセット 3pt となることを確認します。
    func testDefaultInitializationMatchesReferenceConstants() {
        let metrics = VehicleModelBadgeMetrics()

        XCTAssertEqual(VehicleModelBadgeMetrics.defaultSize, 38)
        XCTAssertEqual(VehicleModelBadgeMetrics.minimumSize, 16)
        XCTAssertEqual(metrics.diameter, 38, accuracy: 0.0001)
        XCTAssertEqual(metrics.fontSize, 9, accuracy: 0.0001)
        XCTAssertEqual(metrics.borderWidth, 1.5, accuracy: 0.0001)
        XCTAssertEqual(metrics.shadowRadius, 7, accuracy: 0.0001)
        XCTAssertEqual(metrics.shadowYOffset, 3, accuracy: 0.0001)
    }

    /// 最小直径以上の有効サイズに対して各描画寸法が比例計算されることを検証します。
    ///
    /// 責務: 2 倍サイズ（76pt）および 0.5 倍サイズ（19pt）で全寸法が直径比率どおりに算出されることを確認します。
    func testProportionalScalingForValidSizes() {
        let doubled = VehicleModelBadgeMetrics.metrics(for: 76)
        XCTAssertEqual(doubled.diameter, 76, accuracy: 0.0001)
        XCTAssertEqual(doubled.fontSize, 18, accuracy: 0.0001)
        XCTAssertEqual(doubled.borderWidth, 3.0, accuracy: 0.0001)
        XCTAssertEqual(doubled.shadowRadius, 14, accuracy: 0.0001)
        XCTAssertEqual(doubled.shadowYOffset, 6, accuracy: 0.0001)

        let halved = VehicleModelBadgeMetrics(size: 19)
        XCTAssertEqual(halved.diameter, 19, accuracy: 0.0001)
        XCTAssertEqual(halved.fontSize, 4.5, accuracy: 0.0001)
        XCTAssertEqual(halved.borderWidth, 0.75, accuracy: 0.0001)
        XCTAssertEqual(halved.shadowRadius, 3.5, accuracy: 0.0001)
        XCTAssertEqual(halved.shadowYOffset, 1.5, accuracy: 0.0001)
    }

    /// 最小直径（16pt）の境界値および下限未満の値が 16pt へクランプされることを検証します。
    ///
    /// 責務: 16pt ちょうど・15.9pt・0pt・負値入力時にすべて 16pt 基準のメトリクスが返却されることを確認します。
    func testMinimumSizeBoundaryAndBelowMinimumClampToMinimumSize() {
        let minimumScale = VehicleModelBadgeMetrics.minimumSize / VehicleModelBadgeMetrics.defaultSize
        let boundary = VehicleModelBadgeMetrics(size: 16)

        XCTAssertEqual(boundary.diameter, 16, accuracy: 0.0001)
        XCTAssertEqual(boundary.fontSize, 9 * minimumScale, accuracy: 0.0001)
        XCTAssertEqual(boundary.borderWidth, 1.5 * minimumScale, accuracy: 0.0001)
        XCTAssertEqual(boundary.shadowRadius, 7 * minimumScale, accuracy: 0.0001)
        XCTAssertEqual(boundary.shadowYOffset, 3 * minimumScale, accuracy: 0.0001)

        for belowMinimum in [CGFloat(15.9), 0, -10] {
            XCTAssertEqual(VehicleModelBadgeMetrics.metrics(for: belowMinimum), boundary)
        }
    }

    /// 非有限値（`NaN`・正の無限大・負の無限大）が最小直径へ安全にクランプされることを検証します。
    ///
    /// 責務: 不正浮動小数点入力でも `NaN` や無限大を伝播させず、`minimumSize` 相当の有限値を返すことを確認します。
    func testNonFiniteSizesClampToMinimumSize() {
        let minimum = VehicleModelBadgeMetrics(size: VehicleModelBadgeMetrics.minimumSize)

        for invalidSize in [CGFloat.nan, .infinity, -.infinity] {
            let result = VehicleModelBadgeMetrics.metrics(for: invalidSize)
            XCTAssertEqual(result, minimum)
            XCTAssertTrue(result.diameter.isFinite)
            XCTAssertTrue(result.fontSize.isFinite)
            XCTAssertTrue(result.borderWidth.isFinite)
            XCTAssertTrue(result.shadowRadius.isFinite)
            XCTAssertTrue(result.shadowYOffset.isFinite)
        }
    }

    /// `Equatable` 比較が計算後の寸法に基づいて正しく判定されることを検証します。
    ///
    /// 責務: `init` と `metrics(for:)` の結果一致、および異なる直径同士の不一致を確認します。
    func testEquatableConformance() {
        XCTAssertEqual(VehicleModelBadgeMetrics(), VehicleModelBadgeMetrics.metrics(for: 38))
        XCTAssertNotEqual(VehicleModelBadgeMetrics(size: 38), VehicleModelBadgeMetrics(size: 44))
    }
}
