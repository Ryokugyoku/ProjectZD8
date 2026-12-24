import Foundation
import XCTest
@testable import ZD8Domain

/// `TelemetryObservationSystem` とカバレッジ型の全PID網羅振り分け・Primary/Secondary分割・状態判定を検証します。
final class TelemetryObservationSystemTests: XCTestCase {
    /// 5系統の固定表示順・識別子・キー・基準PIDの整合性を検証します。
    ///
    /// 責務: 5系統すべてが表示順0〜4で重複なく定義され、ローカライズキーと基準期待PIDを持つことを確認します。
    func testSystemMetadataAndDisplayOrderAreConsistent() {
        let systems = TelemetryObservationSystem.allCases.sorted { $0.displayOrder < $1.displayOrder }

        XCTAssertEqual(systems.count, 5)
        XCTAssertEqual(systems.map(\.displayOrder), [0, 1, 2, 3, 4])
        for system in systems {
            XCTAssertEqual(system.id, system.rawValue)
            XCTAssertEqual(system.titleKey, "analysis.system.\(system.rawValue).title")
            XCTAssertEqual(system.summaryKey, "analysis.system.\(system.rawValue).summary")
            XCTAssertFalse(system.baselineExpectedRequests.isEmpty)
            XCTAssertTrue(system.priorityRequests.count >= 3)
            for baseline in system.baselineExpectedRequests {
                XCTAssertEqual(TelemetryObservationSystem.system(for: baseline), system)
            }
        }
    }

    /// PID 0件・10件未満における分割と系統カバレッジの境界を確認します。
    ///
    /// 責務: 0件時の空分割、10件未満で3件以内なら全件Primary、4件以上で上位3件がPrimaryになることを確認します。
    func testPartitionMetricsForZeroAndUnderTenPIDs() {
        let system = TelemetryObservationSystem.thermalManagement
        let empty = system.partitionMetrics([OBDPIDRequest](), requestOf: { $0 })
        XCTAssertTrue(empty.primary.isEmpty)
        XCTAssertTrue(empty.secondary.isEmpty)

        let threePIDs = [
            OBDPIDRequest(service: 0x01, pid: 0x3C),
            OBDPIDRequest(service: 0x01, pid: 0x05),
            OBDPIDRequest(service: 0x01, pid: 0x5C)
        ]
        let threePart = system.partitionMetrics(threePIDs, requestOf: { $0 })
        XCTAssertEqual(threePart.primary, [
            OBDPIDRequest(service: 0x01, pid: 0x05),
            OBDPIDRequest(service: 0x01, pid: 0x5C),
            OBDPIDRequest(service: 0x01, pid: 0x3C)
        ])
        XCTAssertTrue(threePart.secondary.isEmpty)

        let fivePIDs = threePIDs + [
            OBDPIDRequest(service: 0x01, pid: 0x3D),
            OBDPIDRequest(service: 0x01, pid: 0x7C)
        ]
        let fivePart = system.partitionMetrics(fivePIDs, requestOf: { $0 })
        XCTAssertEqual(fivePart.primary, [
            OBDPIDRequest(service: 0x01, pid: 0x05),
            OBDPIDRequest(service: 0x01, pid: 0x5C),
            OBDPIDRequest(service: 0x01, pid: 0x3C)
        ])
        XCTAssertEqual(fivePart.secondary, [
            OBDPIDRequest(service: 0x01, pid: 0x3D),
            OBDPIDRequest(service: 0x01, pid: 0x7C)
        ])

        let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let canonicalPart = system.partitionMetrics(
            [
                OBDPIDRequest(service: 0x01, pid: 0x3C),
                extendedATF,
                OBDPIDRequest(service: 0x01, pid: 0x05),
                OBDPIDRequest(service: 0x01, pid: 0x7C)
            ],
            requestOf: { $0 },
            canonicalMetricKeyOf: { $0 == extendedATF ? CanonicalMetricKey.atFluidTemperature.rawValue : nil }
        )
        XCTAssertEqual(canonicalPart.primary, [
            OBDPIDRequest(service: 0x01, pid: 0x05),
            OBDPIDRequest(service: 0x01, pid: 0x3C),
            extendedATF
        ])
        XCTAssertEqual(canonicalPart.secondary, [OBDPIDRequest(service: 0x01, pid: 0x7C)])
    }

    /// `maxPrimaryCount` が0以下および未定義優先PIDのタイブレーク順序を検証します。
    ///
    /// 責務: `maxPrimaryCount <= 0` で全件Secondaryへ回り、優先リスト外はService・PID昇順で並ぶことを確認します。
    func testPartitionMetricsZeroLimitAndServicePIDTieBreak() {
        let system = TelemetryObservationSystem.diagnosticsAndRuntime
        let items = [
            OBDPIDRequest(service: 0x22, pid: 0x01),
            OBDPIDRequest(service: 0x01, pid: 0xFF),
            OBDPIDRequest(service: 0x01, pid: 0xFE),
            OBDPIDRequest(service: 0x01, pid: 0x1F)
        ]

        let normal = system.partitionMetrics(items, requestOf: { $0 })
        XCTAssertEqual(normal.primary, [
            OBDPIDRequest(service: 0x01, pid: 0x1F),
            OBDPIDRequest(service: 0x01, pid: 0xFE),
            OBDPIDRequest(service: 0x01, pid: 0xFF)
        ])
        XCTAssertEqual(normal.secondary, [OBDPIDRequest(service: 0x22, pid: 0x01)])

        let zeroLimit = system.partitionMetrics(items, maxPrimaryCount: -1, requestOf: { $0 })
        XCTAssertTrue(zeroLimit.primary.isEmpty)
        XCTAssertEqual(zeroLimit.secondary.count, 4)
    }

    /// `SystemTelemetryCoverage` と `TelemetryObservationCoverage` の充足状態を検証します。
    ///
    /// 責務: 0件時の `.insufficientData`、一部欠損時の `.partial`、5系統充足時の `.sufficient` を確認します。
    func testCoverageStatusesAndLocalizationKeys() {
        XCTAssertEqual(CoverageStatus.sufficient.localizationKey, "analysis.coverage.sufficient")
        XCTAssertEqual(CoverageStatus.partial.localizationKey, "analysis.coverage.partial")
        XCTAssertEqual(CoverageStatus.insufficientData.localizationKey, "analysis.coverage.insufficientData")

        let emptyCoverages = TelemetryObservationSystem.allCases.map {
            SystemTelemetryCoverage(
                system: $0,
                observedPIDCount: 0,
                baselineExpectedPIDCount: $0.baselineExpectedRequests.count,
                missingBaselinePIDs: $0.baselineExpectedRequests,
                totalSampleCount: 0,
                excludedOutOfRangeCount: 2
            )
        }
        let insufficientOverall = TelemetryObservationCoverage(systemCoverages: emptyCoverages)
        XCTAssertEqual(insufficientOverall.status, .insufficientData)
        XCTAssertEqual(insufficientOverall.excludedOutOfRangeCount, 10)
        XCTAssertEqual(insufficientOverall.coverage(for: .thermalManagement)?.status, .insufficientData)

        let partialCoverages = TelemetryObservationSystem.allCases.map { system in
            SystemTelemetryCoverage(
                system: system,
                observedPIDCount: system == .thermalManagement ? 3 : 0,
                baselineExpectedPIDCount: system.baselineExpectedRequests.count,
                missingBaselinePIDs: system == .thermalManagement ? [] : system.baselineExpectedRequests,
                totalSampleCount: system == .thermalManagement ? 5 : 0
            )
        }
        let partialOverall = TelemetryObservationCoverage(systemCoverages: partialCoverages)
        XCTAssertEqual(partialOverall.status, .partial)
        XCTAssertEqual(partialOverall.coverage(for: .thermalManagement)?.status, .sufficient)

        let missingOneSystem = TelemetryObservationCoverage(systemCoverages: Array(partialCoverages.prefix(1)))
        XCTAssertEqual(missingOneSystem.status, .partial)
        XCTAssertNil(missingOneSystem.coverage(for: .powerAndEnvironment))

        let sufficientCoverages = TelemetryObservationSystem.allCases.reversed().map { system in
            SystemTelemetryCoverage(
                system: system,
                observedPIDCount: 3,
                baselineExpectedPIDCount: system.baselineExpectedRequests.count,
                missingBaselinePIDs: [],
                totalSampleCount: 12
            )
        }
        let sufficientOverall = TelemetryObservationCoverage(systemCoverages: sufficientCoverages)
        XCTAssertEqual(sufficientOverall.status, .sufficient)
        XCTAssertEqual(sufficientOverall.systemCoverages.map(\.system.displayOrder), [0, 1, 2, 3, 4])
        XCTAssertEqual(sufficientOverall.observedPIDCount, 15)
        XCTAssertEqual(sufficientOverall.totalSampleCount, 60)
    }

    /// `OBDPIDCategory` と `AnalysisHubSystemKind` の双方向写像が全 5 系統で整合することを検証します。
    ///
    /// 責務: `category`・`analysisHubSystemKind`・`system(for category:)`・`system(for kind:)` の全分岐を確認します。
    func testCategoryAndHubSystemKindMappings() {
        XCTAssertEqual(TelemetryObservationSystem.thermalManagement.category, .thermalManagement)
        XCTAssertEqual(TelemetryObservationSystem.intakeCombustionIgnition.category, .engine)
        XCTAssertEqual(TelemetryObservationSystem.drivetrainLoadThrottle.category, .drivetrain)
        XCTAssertEqual(TelemetryObservationSystem.powerAndEnvironment.category, .electrical)
        XCTAssertEqual(TelemetryObservationSystem.diagnosticsAndRuntime.category, .electrical)
        for system in TelemetryObservationSystem.allCases {
            XCTAssertEqual(system.analysisHubSystemKind, system.category.analysisSystemKind)
        }

        XCTAssertEqual(TelemetryObservationSystem.system(for: OBDPIDCategory.engine), .intakeCombustionIgnition)
        XCTAssertEqual(TelemetryObservationSystem.system(for: OBDPIDCategory.thermalManagement), .thermalManagement)
        XCTAssertEqual(TelemetryObservationSystem.system(for: OBDPIDCategory.drivetrain), .drivetrainLoadThrottle)
        XCTAssertEqual(TelemetryObservationSystem.system(for: OBDPIDCategory.drivingBehavior), .drivetrainLoadThrottle)
        XCTAssertEqual(TelemetryObservationSystem.system(for: OBDPIDCategory.electrical), .diagnosticsAndRuntime)

        XCTAssertEqual(TelemetryObservationSystem.system(for: AnalysisHubSystemKind.engine), .intakeCombustionIgnition)
        XCTAssertEqual(TelemetryObservationSystem.system(for: AnalysisHubSystemKind.thermalManagement), .thermalManagement)
        XCTAssertEqual(TelemetryObservationSystem.system(for: AnalysisHubSystemKind.drivetrain), .drivetrainLoadThrottle)
        XCTAssertEqual(TelemetryObservationSystem.system(for: AnalysisHubSystemKind.drivingBehavior), .drivetrainLoadThrottle)
        XCTAssertEqual(TelemetryObservationSystem.system(for: AnalysisHubSystemKind.electrical), .diagnosticsAndRuntime)
    }

    /// `system(for definition:)`, `system(for request:canonicalMetricKey:)`, 旧 `0x21 0x17`/`0x21 0x02` 互換を検証します。
    ///
    /// 責務: 共通指標キー優先 → 明示カテゴリ → 旧互換・未登録フォールバックが仕様通り解決されることを確認します。
    func testDefinitionRequestAndLegacySystemMappings() {
        let defByCanonical = makeTestDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3,
            canonicalMetricKey: " at_fluid_temperature ", category: .electrical
        )
        XCTAssertEqual(TelemetryObservationSystem.system(for: defByCanonical), .thermalManagement)

        let defByExplicitCategory = makeTestDefinition(
            service: 0x22, pid: 0x1099, header: 0x7A2,
            canonicalMetricKey: "unknown_metric", category: .drivingBehavior
        )
        XCTAssertEqual(TelemetryObservationSystem.system(for: defByExplicitCategory), .drivetrainLoadThrottle)

        let defByLegacy = makeTestDefinition(
            service: 0x21, pid: 0x17, header: nil,
            canonicalMetricKey: nil, category: nil
        )
        XCTAssertEqual(TelemetryObservationSystem.system(for: defByLegacy), .thermalManagement)

        let customReq = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        XCTAssertEqual(
            TelemetryObservationSystem.system(for: customReq, canonicalMetricKey: "steering_angle"),
            .drivetrainLoadThrottle
        )
        XCTAssertEqual(
            TelemetryObservationSystem.system(for: OBDPIDRequest(service: 0x21, pid: 0x17), canonicalMetricKey: nil),
            .thermalManagement
        )
        XCTAssertEqual(
            TelemetryObservationSystem.system(for: OBDPIDRequest(service: 0x21, pid: 0x02), canonicalMetricKey: " "),
            .diagnosticsAndRuntime
        )
        XCTAssertEqual(TelemetryObservationSystem.system(for: OBDPIDRequest(service: 0x01, pid: 0xFE)), .diagnosticsAndRuntime)
        XCTAssertEqual(TelemetryObservationSystem.system(for: customReq), .diagnosticsAndRuntime)
    }

    private func makeTestDefinition(
        service: UInt8,
        pid: UInt16,
        header: UInt16?,
        canonicalMetricKey: String?,
        category: OBDPIDCategory?
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            vehicleModelCode: header == nil ? nil : "ZD8",
            canonicalMetricKey: canonicalMetricKey,
            category: category,
            nameKey: "test",
            requiredByteCount: 1,
            formula: "A",
            unit: "°C",
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "projectzd8://test",
            revision: 1
        )
    }
}
