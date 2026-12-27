#if os(iOS)
import XCTest
@testable import ProjectZD8

/// iOS AppShell の `IOSDestinationWarningPresentation` が両警告の組み合わせと車両管理フェーズ境界を正しく解決するかを検証します。
@MainActor
final class IOSDestinationWarningPresentationTests: XCTestCase {
    /// 警告を表示できる車両管理の全段階です。
    private let visiblePhases: [VehicleManagementState.Phase] = [
        .idle, .loading, .readyToConnect, .failed
    ]

    /// 警告を抑止する車両管理の全段階です。
    private let suppressedPhases: [VehicleManagementState.Phase] = [
        .identifying, .confirmingIdentification, .registering, .editing
    ]

    /// 未登録車両の警告fixtureです。
    private var unregisteredWarning: UnassignedObservedVINWarning {
        UnassignedObservedVINWarning(
            sessions: [UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 1)]
        )
    }

    /// 両警告とも非表示の場合は、車両管理の全 8 段階でどちらも非表示かつ `hasAnyWarning == false` になります。
    ///
    /// 責務: `.hidden` と `.hidden` の組み合わせで全フェーズが全項目 `false` になることを確認します。
    func testBothHiddenNeverShowsAnyWarningAcrossAllPhases() {
        for phase in visiblePhases + suppressedPhases {
            let presentation = IOSDestinationWarningPresentation(
                unassignedVINWarning: .hidden,
                vehicleUnknownSessionWarning: .hidden,
                vehiclePhase: phase
            )

            XCTAssertFalse(presentation.showsVINWarning, "\(phase)")
            XCTAssertFalse(presentation.showsUnknownSessionWarning, "\(phase)")
            XCTAssertFalse(presentation.hasAnyWarning, "\(phase)")
        }
    }

    /// 未登録 VIN 警告のみ有効な場合は、表示許可フェーズのみ `showsVINWarning` と `hasAnyWarning` が `true` になります。
    ///
    /// 責務: 未登録・照会失敗の各 VIN 警告と車両不明 `.hidden` の組み合わせで片側表示と抑止境界を確認します。
    func testOnlyVINWarningActiveFollowsPhaseBoundary() {
        for warning in [unregisteredWarning, .loadFailed] {
            for phase in visiblePhases {
                let presentation = IOSDestinationWarningPresentation(
                    unassignedVINWarning: warning,
                    vehicleUnknownSessionWarning: .hidden,
                    vehiclePhase: phase
                )
                XCTAssertTrue(presentation.showsVINWarning, "\(phase)")
                XCTAssertFalse(presentation.showsUnknownSessionWarning, "\(phase)")
                XCTAssertTrue(presentation.hasAnyWarning, "\(phase)")
            }

            for phase in suppressedPhases {
                let presentation = IOSDestinationWarningPresentation(
                    unassignedVINWarning: warning,
                    vehicleUnknownSessionWarning: .hidden,
                    vehiclePhase: phase
                )
                XCTAssertFalse(presentation.showsVINWarning, "\(phase)")
                XCTAssertFalse(presentation.showsUnknownSessionWarning, "\(phase)")
                XCTAssertFalse(presentation.hasAnyWarning, "\(phase)")
            }
        }
    }

    /// 車両不明セッション警告のみ有効な場合は、表示許可フェーズのみ `showsUnknownSessionWarning` と `hasAnyWarning` が `true` になります。
    ///
    /// 責務: VIN `.hidden` と車両不明の各警告（件数あり・照会失敗）の組み合わせで片側表示と抑止境界を確認します。
    func testOnlyUnknownSessionWarningActiveFollowsPhaseBoundary() {
        for warning in [VehicleUnknownSessionWarning.sessions(count: 1), .loadFailed] {
            for phase in visiblePhases {
                let presentation = IOSDestinationWarningPresentation(
                    unassignedVINWarning: .hidden,
                    vehicleUnknownSessionWarning: warning,
                    vehiclePhase: phase
                )
                XCTAssertFalse(presentation.showsVINWarning, "\(phase)")
                XCTAssertTrue(presentation.showsUnknownSessionWarning, "\(phase)")
                XCTAssertTrue(presentation.hasAnyWarning, "\(phase)")
            }

            for phase in suppressedPhases {
                let presentation = IOSDestinationWarningPresentation(
                    unassignedVINWarning: .hidden,
                    vehicleUnknownSessionWarning: warning,
                    vehiclePhase: phase
                )
                XCTAssertFalse(presentation.showsVINWarning, "\(phase)")
                XCTAssertFalse(presentation.showsUnknownSessionWarning, "\(phase)")
                XCTAssertFalse(presentation.hasAnyWarning, "\(phase)")
            }
        }
    }

    /// 両警告が同時に有効な場合は、表示許可フェーズで両方 `true`、抑止フェーズで両方 `false` になります。
    ///
    /// 責務: 2段表示が発生する全組み合わせ（未登録/失敗 × 件数あり/失敗）について全 8 フェーズの境界を確認します。
    func testBothWarningsActiveShowTogetherOutsideFlowAndSuppressTogetherInFlow() {
        let activePairs: [(UnassignedObservedVINWarning, VehicleUnknownSessionWarning)] = [
            (unregisteredWarning, .sessions(count: 2)),
            (unregisteredWarning, .loadFailed),
            (.loadFailed, .sessions(count: 2)),
            (.loadFailed, .loadFailed)
        ]

        for (vinWarning, unknownWarning) in activePairs {
            for phase in visiblePhases {
                let presentation = IOSDestinationWarningPresentation(
                    unassignedVINWarning: vinWarning,
                    vehicleUnknownSessionWarning: unknownWarning,
                    vehiclePhase: phase
                )
                XCTAssertTrue(presentation.showsVINWarning, "\(phase)")
                XCTAssertTrue(presentation.showsUnknownSessionWarning, "\(phase)")
                XCTAssertTrue(presentation.hasAnyWarning, "\(phase)")
            }

            for phase in suppressedPhases {
                let presentation = IOSDestinationWarningPresentation(
                    unassignedVINWarning: vinWarning,
                    vehicleUnknownSessionWarning: unknownWarning,
                    vehiclePhase: phase
                )
                XCTAssertFalse(presentation.showsVINWarning, "\(phase)")
                XCTAssertFalse(presentation.showsUnknownSessionWarning, "\(phase)")
                XCTAssertFalse(presentation.hasAnyWarning, "\(phase)")
            }
        }
    }
}
#endif
