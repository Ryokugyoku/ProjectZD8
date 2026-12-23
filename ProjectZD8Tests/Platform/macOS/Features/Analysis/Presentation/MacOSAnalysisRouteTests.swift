#if os(macOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSAnalysisRoute` の 5 系統マッピング網羅性と `Hashable` 契約を検証します。
final class MacOSAnalysisRouteTests: XCTestCase {
    /// `AnalysisHubSystemKind` の全ケースが重複なく対応ルートへ写像されることを検証します。
    ///
    /// 責務: 5 系統すべての `init(systemKind:)` 分岐と 1 対 1 対応を確かめます。
    func testInitFromSystemKindMapsAllCasesOneToOne() {
        let mapped = AnalysisHubSystemKind.allCases.map(MacOSAnalysisRoute.init(systemKind:))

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
        let routes: Set<MacOSAnalysisRoute> = [
            MacOSAnalysisRoute(systemKind: .engine),
            .engine,
            MacOSAnalysisRoute(systemKind: .electrical),
            .electrical
        ]

        XCTAssertEqual(routes, [.engine, .electrical])
        XCTAssertNotEqual(MacOSAnalysisRoute.thermalManagement, .drivetrain)
        XCTAssertNotEqual(MacOSAnalysisRoute.drivetrain, .drivingBehavior)
    }
}
#endif
