import Foundation
import XCTest
@testable import ProjectZD8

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
            OBDPIDRequest(service: 0x21, pid: 0x17)
        ]
        let threePart = system.partitionMetrics(threePIDs, requestOf: { $0 })
        XCTAssertEqual(threePart.primary, [
            OBDPIDRequest(service: 0x01, pid: 0x05),
            OBDPIDRequest(service: 0x21, pid: 0x17),
            OBDPIDRequest(service: 0x01, pid: 0x3C)
        ])
        XCTAssertTrue(threePart.secondary.isEmpty)

        let fivePIDs = threePIDs + [
            OBDPIDRequest(service: 0x01, pid: 0x5C),
            OBDPIDRequest(service: 0x01, pid: 0x7C)
        ]
        let fivePart = system.partitionMetrics(fivePIDs, requestOf: { $0 })
        XCTAssertEqual(fivePart.primary, [
            OBDPIDRequest(service: 0x01, pid: 0x05),
            OBDPIDRequest(service: 0x01, pid: 0x5C),
            OBDPIDRequest(service: 0x21, pid: 0x17)
        ])
        XCTAssertEqual(fivePart.secondary, [
            OBDPIDRequest(service: 0x01, pid: 0x3C),
            OBDPIDRequest(service: 0x01, pid: 0x7C)
        ])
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

    /// 35+ PID（標準PID＋ZD8専用 `2102`/`2117`）が全5系統へ漏れなく振り分けられ分割されることを検証します。
    ///
    /// 責務: 35件超の標準およびZD8専用PID投入時、5系統すべてでPrimary最大3件とSecondaryへ過不足なく分割されることを確認します。
    func testThirtyFivePlusStandardAndZD8PIDsPartitionAcrossAllFiveSystems() {
        let standardSubset = StandardOBDPIDSeed.definitions.prefix(38).map {
            OBDPIDRequest(service: $0.service, pid: $0.pid)
        }
        let zd8Requests = ZD8OBDPIDSeed.definitions.map {
            OBDPIDRequest(service: $0.service, pid: $0.pid)
        }
        let allRequests = Array(standardSubset) + zd8Requests
        XCTAssertGreaterThanOrEqual(allRequests.count, 40)
        XCTAssertEqual(
            TelemetryObservationSystem.system(for: OBDPIDRequest(service: 0x21, pid: 0x02)),
            .diagnosticsAndRuntime
        )
        XCTAssertEqual(
            TelemetryObservationSystem.system(for: OBDPIDRequest(service: 0x21, pid: 0x17)),
            .thermalManagement
        )

        let grouped = Dictionary(grouping: allRequests) { TelemetryObservationSystem.system(for: $0) }
        var totalPartitioned = 0
        for system in TelemetryObservationSystem.allCases {
            let items = grouped[system] ?? []
            let result = system.partitionMetrics(items, requestOf: { $0 })
            XCTAssertLessThanOrEqual(result.primary.count, 3)
            XCTAssertEqual(result.primary.count + result.secondary.count, items.count)
            totalPartitioned += result.primary.count + result.secondary.count
        }
        XCTAssertEqual(totalPartitioned, allRequests.count)
    }

    /// 100+ PID（全標準シード＋ZD8専用＋未定義拡張PID）が5系統へ漏れなく振り分けられることを検証します。
    ///
    /// 責務: 100件超の混合PIDで欠落・重複が発生せず、未定義拡張PIDもフォールバック規則で5系統へ収容されることを確認します。
    func testHundredPlusMixedAndUndefinedExtendedPIDsPartitionWithoutLoss() {
        let standardRequests = StandardOBDPIDSeed.definitions.map {
            OBDPIDRequest(service: $0.service, pid: $0.pid)
        }
        let zd8Requests = ZD8OBDPIDSeed.definitions.map {
            OBDPIDRequest(service: $0.service, pid: $0.pid)
        }
        let extendedRequests = [
            OBDPIDRequest(service: 0x22, pid: 0x05),
            OBDPIDRequest(service: 0x22, pid: 0x0C),
            OBDPIDRequest(service: 0x22, pid: 0x10),
            OBDPIDRequest(service: 0x22, pid: 0x48),
            OBDPIDRequest(service: 0x22, pid: 0x3E),
            OBDPIDRequest(service: 0x22, pid: 0xFE)
        ]
        let allRequests = standardRequests + zd8Requests + extendedRequests
        XCTAssertGreaterThan(allRequests.count, 100)

        XCTAssertEqual(TelemetryObservationSystem.system(for: extendedRequests[0]), .thermalManagement)
        XCTAssertEqual(TelemetryObservationSystem.system(for: extendedRequests[1]), .drivetrainLoadThrottle)
        XCTAssertEqual(TelemetryObservationSystem.system(for: extendedRequests[2]), .intakeCombustionIgnition)
        XCTAssertEqual(TelemetryObservationSystem.system(for: extendedRequests[3]), .drivetrainLoadThrottle)
        XCTAssertEqual(TelemetryObservationSystem.system(for: extendedRequests[4]), .thermalManagement)
        XCTAssertEqual(TelemetryObservationSystem.system(for: extendedRequests[5]), .diagnosticsAndRuntime)

        let grouped = Dictionary(grouping: allRequests) { TelemetryObservationSystem.system(for: $0) }
        var recovered: [OBDPIDRequest] = []
        for system in TelemetryObservationSystem.allCases {
            let items = grouped[system] ?? []
            let partitioned = system.partitionMetrics(items, requestOf: { $0 })
            XCTAssertLessThanOrEqual(partitioned.primary.count, 3)
            XCTAssertEqual(partitioned.primary.count + partitioned.secondary.count, items.count)
            recovered.append(contentsOf: partitioned.primary)
            recovered.append(contentsOf: partitioned.secondary)
        }
        XCTAssertEqual(Set(recovered), Set(allRequests))
        XCTAssertEqual(recovered.count, allRequests.count)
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
}
