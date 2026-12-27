#if os(iOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// iOS 整備画面の寸法定数が HIG タップ基準や描画比率の不変条件を満たすことを検証します。
final class IOSMaintenanceMetricsTests: XCTestCase {
    /// タップ対象部品の寸法が Apple HIG 推奨の 44pt 以上であることを検証します。
    ///
    /// 責務: 損傷図マーカー・チェックボタン・期限行・一覧サムネイルの最小ヒット領域を確認します。
    func testTapAndListThumbnailMetricsMeetMinimumHitTargetSize() {
        XCTAssertGreaterThanOrEqual(IOSMaintenanceMetrics.diagramMarkerTapSize, 44)
        XCTAssertGreaterThanOrEqual(IOSMaintenanceMetrics.checkButtonSize, 44)
        XCTAssertGreaterThanOrEqual(IOSMaintenanceMetrics.dueRowMinHeight, 44)
        XCTAssertGreaterThanOrEqual(IOSMaintenanceMetrics.listPhotoThumbnailSize, 44)
    }

    /// 損傷図およびサムネイル関連の寸法定数が正値かつ整合した包含関係を保つことを検証します。
    ///
    /// 責務: マーカー直径とタップ領域、車体輪郭比率、バッジ寸法、メモ行数の不変条件を確認します。
    func testDiagramAndThumbnailLayoutConstantsMaintainInvariants() {
        XCTAssertGreaterThan(IOSMaintenanceMetrics.diagramMarkerSize, 0)
        XCTAssertGreaterThanOrEqual(
            IOSMaintenanceMetrics.diagramMarkerTapSize,
            IOSMaintenanceMetrics.diagramMarkerSize
        )
        XCTAssertGreaterThan(IOSMaintenanceMetrics.diagramMarkerBadgeSize, 0)
        XCTAssertGreaterThan(IOSMaintenanceMetrics.diagramMarkerBadgeOffset, 0)
        XCTAssertGreaterThan(IOSMaintenanceMetrics.diagramAspectRatio, 0)
        XCTAssertLessThan(IOSMaintenanceMetrics.diagramAspectRatio, 1)
        XCTAssertGreaterThan(IOSMaintenanceMetrics.diagramMaxWidth, 0)
        XCTAssertGreaterThan(IOSMaintenanceMetrics.diagramBodyX, 0)
        XCTAssertGreaterThan(IOSMaintenanceMetrics.diagramBodyWidth, 0)
        XCTAssertLessThan(IOSMaintenanceMetrics.diagramBodyX + IOSMaintenanceMetrics.diagramBodyWidth, 1)
        XCTAssertGreaterThan(IOSMaintenanceMetrics.photoThumbnailWidth, IOSMaintenanceMetrics.listPhotoThumbnailSize)
        XCTAssertGreaterThan(IOSMaintenanceMetrics.photoThumbnailHeight, IOSMaintenanceMetrics.listPhotoThumbnailSize)
        XCTAssertGreaterThan(IOSMaintenanceMetrics.notesLineRange.lowerBound, 0)
        XCTAssertLessThanOrEqual(
            IOSMaintenanceMetrics.notesLineRange.lowerBound,
            IOSMaintenanceMetrics.notesLineRange.upperBound
        )
    }
}
#endif
