#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSAnalysisRoute` の 5 系統マッピング網羅性と `Hashable` 契約を検証します。
final class IOSAnalysisRouteTests: XCTestCase {
    /// `AnalysisHubSystemKind` の全ケースが重複なく対応ルートへ写像されることを検証します。
    ///
    /// 責務: 5 系統すべての `from(_:)` 分岐と 1 対 1 対応を確かめます。
    func testFromSystemKindMapsAllCasesOneToOne() {
        let mapped = AnalysisHubSystemKind.allCases.map(IOSAnalysisRoute.from(_:))

        XCTAssertEqual(mapped, [
            .engine,
            .thermalManagement,
            .drivetrain,
            .drivingBehavior,
            .electrical
        ])
        XCTAssertEqual(Set(mapped).count, AnalysisHubSystemKind.allCases.count)
    }

    /// `Hashable` 実装が同一ルートを重複排除し、異なるルートを区別することを検証します。
    ///
    /// 責務: `NavigationStack` の遷移パス識別子としての同値性・ハッシュ整合性を確かめます。
    func testHashableDeduplicatesMatchingRoutesAndSeparatesDistinctRoutes() {
        let routes: Set<IOSAnalysisRoute> = [
            IOSAnalysisRoute.from(.engine),
            .engine,
            IOSAnalysisRoute.from(.electrical),
            .electrical
        ]

        XCTAssertEqual(routes, [.engine, .electrical])
        XCTAssertNotEqual(IOSAnalysisRoute.thermalManagement, .drivetrain)
        XCTAssertNotEqual(IOSAnalysisRoute.drivetrain, .drivingBehavior)
    }
}
#endif
