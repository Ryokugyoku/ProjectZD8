import Foundation
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `TelemetryObservationSystem` による実シード（標準PID・ZD8専用PID）の5系統振り分けを検証します。
final class TelemetryObservationSystemSeedIntegrationTests: XCTestCase {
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
}
