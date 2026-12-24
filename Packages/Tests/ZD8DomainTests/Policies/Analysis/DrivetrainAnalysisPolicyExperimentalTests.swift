import Foundation
import XCTest
@testable import ZD8Domain

/// `DrivetrainAnalysisPolicy` における `.experimental` サンプル完全除外と `preferredATFRequest` 伝播を検証します。
final class DrivetrainAnalysisPolicyExperimentalTests: XCTestCase {
    private let policy = DrivetrainAnalysisPolicy()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 1_000_000)

    /// `.experimental` サンプルが駆動・ミッション解析全体（回転数/車速/電スロ/AT油温）から除外されることを検証します。
    ///
    /// 責務: `.experimental` の異常値が解析結果へ混入せず、実採用AT油温PIDの指定が機能することを確認します。
    func testExcludesExperimentalSamplesFromAllDrivetrainMetricsAndRespectsPreferredATF() {
        let rpmPID = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let speedPID = OBDPIDRequest(service: 0x01, pid: 0x0D)
        let pedalPID = OBDPIDRequest(service: 0x01, pid: 0x49)
        let throttlePID = OBDPIDRequest(service: 0x01, pid: 0x11)
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)

        let session = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: [
                makeSample(1, offset: 0.0, request: rpmPID, value: 5000, status: .experimental),
                makeSample(2, offset: 0.05, request: speedPID, value: 100, status: .experimental),
                makeSample(3, offset: 0.0, request: pedalPID, value: 80, status: .experimental),
                makeSample(4, offset: 0.0, request: throttlePID, value: 80, status: .experimental),
                makeSample(
                    5, offset: 0.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 160, canonicalKey: CanonicalMetricKey.atFluidTemperature.rawValue, status: .experimental
                ),
                makeSample(
                    6, offset: 1.0, request: legacyATF, nameKey: "obd.pid.21.17.name",
                    value: 95, canonicalKey: nil, status: .verified
                ),
                makeSample(
                    7, offset: 2.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 102, canonicalKey: CanonicalMetricKey.atFluidTemperature.rawValue, status: .verified
                )
            ]
        )
        let result = policy.analyze(sessions: [session], preferredATFRequest: legacyATF)

        XCTAssertEqual(result.validDrivingWindowCount, 0)
        XCTAssertNil(result.throttleResponse)
        XCTAssertEqual(result.atfTemperature?.sampleCount, 1)
        XCTAssertEqual(result.atfTemperature?.maxTemperatureCelsius ?? -1, 95, accuracy: 1e-9)
        XCTAssertEqual(result.atfTemperature?.evidence.usedPIDs.map(\.request), [legacyATF])
    }

    private func makeSample(
        _ seq: Int64,
        offset: TimeInterval,
        request: OBDPIDRequest,
        nameKey: String? = nil,
        value: Double?,
        canonicalKey: String? = nil,
        status: OBDPIDVerificationStatus
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            request: request,
            nameKey: nameKey,
            value: value,
            canonicalMetricKey: canonicalKey,
            verificationStatus: status
        )
    }
}
