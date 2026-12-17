import XCTest
@testable import ProjectZD8

/// `Domain/Entities/Acquisition` 配下の取得記録契約値型を検証します。
final class AcquisitionRecordingContractTests: XCTestCase {
    private let request = OBDPIDRequest(service: 0x01, pid: 0x0C)

    /// 未登録車両用の能力入力が `supported` かつ収集有効で生成されることを検証します。
    ///
    /// 責務: `AcquisitionPIDCapabilityInput.unregisteredVehicleSupported` の既定値を確認します。
    func testUnregisteredVehicleSupportedCapabilityInput() {
        let input = AcquisitionPIDCapabilityInput.unregisteredVehicleSupported(request)

        XCTAssertEqual(input.request, request)
        XCTAssertEqual(input.support, .supported)
        XCTAssertTrue(input.isCollectionEnabled)
    }

    /// 開始・周回・結果・再開入力およびエラー型が初期化した値を不変に保持することを検証します。
    ///
    /// 責務: `Domain` 取得記録契約の値型群の等価性とプロパティ保持を確認します。
    func testAcquisitionContractValueTypesRetainValues() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let definition = OBDPIDDefinition(
            service: 0x01,
            pid: 0x0C,
            nameKey: "obd.pid.010c",
            requiredByteCount: 2,
            formula: "((A*256)+B)/4",
            unit: "rpm",
            minimumValue: 0,
            maximumValue: 16_383.75,
            sourceURI: "https://example.invalid/sae-j1979",
            revision: 1
        )
        let capability = AcquisitionPIDCapabilityInput.unregisteredVehicleSupported(request)
        let probe = AcquisitionAdapterProbeEvidence(chipFamily: .stn, monitorProbeOutcome: .framesReceived)

        let startInput = AcquisitionStartInput(
            generation: 2,
            definitions: [definition],
            capabilities: [capability],
            orderedRequests: [request],
            adapterProbeEvidence: probe
        )
        XCTAssertEqual(startInput.generation, 2)
        XCTAssertEqual(startInput.definitions, [definition])
        XCTAssertEqual(startInput.capabilities, [capability])
        XCTAssertEqual(startInput.orderedRequests, [request])
        XCTAssertEqual(startInput.adapterProbeEvidence, probe)

        let roundInput = AcquisitionRoundInput(
            generation: 2,
            batchOrdinal: 10,
            policyTick: 3,
            startedAt: now,
            requests: [request]
        )
        XCTAssertEqual(roundInput.batchOrdinal, 10)
        XCTAssertEqual(roundInput.policyTick, 3)
        XCTAssertEqual(roundInput.startedAt, now)

        let result = AcquisitionRequestResult(
            generation: 2,
            batchOrdinal: 10,
            requestOrdinal: 0,
            request: request,
            outcome: .responded([0x1A, 0xF8]),
            valueOutcome: .decodedValid,
            elapsedNanoseconds: 12_345
        )
        XCTAssertEqual(result.outcome, .responded([0x1A, 0xF8]))
        XCTAssertEqual(result.valueOutcome, .decodedValid)
        XCTAssertEqual(result.elapsedNanoseconds, 12_345)

        let resumption = AcquisitionSegmentResumption(
            generation: 2,
            startReason: .reconnected,
            gapCause: .linkLost,
            gapStartedAt: now
        )
        XCTAssertEqual(resumption.startReason, .reconnected)
        XCTAssertEqual(resumption.gapCause, .linkLost)
        XCTAssertEqual(resumption.gapStartedAt, now)

        XCTAssertEqual(AcquisitionFlushTrigger.segmentEnded.rawValue, "segmentEnded")
        XCTAssertNotEqual(AcquisitionRecordingError.inactiveGeneration, .storageFailed)
    }
}
