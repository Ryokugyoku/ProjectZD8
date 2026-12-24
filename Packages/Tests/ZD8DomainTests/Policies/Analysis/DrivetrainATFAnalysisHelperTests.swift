import Foundation
import XCTest
@testable import ZD8Domain

/// `DrivetrainATFAnalysisHelper` の `at_fluid_temperature` 集計・優先採用・`usedPIDs` 出力・`.experimental` 除外を検証します。
final class DrivetrainATFAnalysisHelperTests: XCTestCase {
    private let baseDate = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
    private let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
    private let standardATF = OBDPIDRequest(service: 0x01, pid: 0xA9)

    /// 16bit 拡張 `at_fluid_temperature` と旧 `0x21 0x17` 共存時の重複排除および手動優先・標準優先を検証します。
    ///
    /// 責務: 手動優先 → 標準 → `at_fluid_temperature` 拡張 → 旧 `0x21 0x17` の順でセッション内単一PIDのみを採用することを確認します。
    func testDeduplicatesCandidatesByPreferenceStandardCanonicalAndLegacyOrder() {
        let samples = [
            makeSample(seq: 1, offset: 0, request: legacyATF, nameKey: nil, value: 90, canonicalKey: nil),
            makeSample(seq: 2, offset: 2, request: legacyATF, nameKey: nil, value: 92, canonicalKey: nil),
            makeSample(
                seq: 3, offset: 0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                value: 112, canonicalKey: "  at_fluid_temperature "
            ),
            makeSample(
                seq: 4, offset: 2, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                value: 116, canonicalKey: "at_fluid_temperature"
            )
        ]
        let session = DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: samples)

        // 1. 優先指定なしでは旧 21/17 より at_fluid_temperature 拡張 PID を採用
        let canonicalSelected = DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [session],
            highThresholdCelsius: 110.0
        )
        XCTAssertEqual(canonicalSelected?.sampleCount, 2)
        XCTAssertEqual(canonicalSelected?.maxTemperatureCelsius ?? -1, 116.0, accuracy: 1e-9)
        XCTAssertEqual(canonicalSelected?.evidence.usedPIDs.map(\.request), [extendedATF])
        XCTAssertEqual(canonicalSelected?.evidence.usedPIDs.map(\.label), ["obd.pid.zd8.atf"])

        // 2. 手動優先で legacyATF を明示した場合は legacyATF を採用（重複計上なし）
        let preferredLegacy = DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [session],
            highThresholdCelsius: 110.0,
            preferredRequest: legacyATF
        )
        XCTAssertEqual(preferredLegacy?.sampleCount, 2)
        XCTAssertEqual(preferredLegacy?.maxTemperatureCelsius ?? -1, 92.0, accuracy: 1e-9)
        XCTAssertEqual(preferredLegacy?.evidence.usedPIDs.map(\.request), [legacyATF])
        XCTAssertEqual(preferredLegacy?.evidence.usedPIDs.map(\.label), ["obd.pid.21.17.name"])

        // 3. 標準 PID（service 0x01, header nil）が存在する場合は拡張より標準を優先
        let withStandard = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: samples + [
                makeSample(
                    seq: 5, offset: 0, request: standardATF, nameKey: nil,
                    value: 105, canonicalKey: "at_fluid_temperature"
                )
            ]
        )
        let standardSelected = DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [withStandard],
            highThresholdCelsius: 110.0
        )
        XCTAssertEqual(standardSelected?.sampleCount, 1)
        XCTAssertEqual(standardSelected?.evidence.usedPIDs.map(\.request), [standardATF])
        XCTAssertEqual(standardSelected?.evidence.usedPIDs.map(\.label), ["obd.pid.01.A9.name"])
    }

    /// `.experimental` サンプルの完全除外と、複数セッション時の `usedPIDs` 重複排除および 16bit 名補完を検証します。
    ///
    /// 責務: `.experimental` のみの場合は `nil`、混在時は `.verified` のみ集計され、16bit PID 名フォールバックが `%04X` になることを確認します。
    func testExcludesExperimentalSamplesAndFormats16BitFallbackLabel() {
        let experimentalOnly = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: [
                makeSample(
                    seq: 1, offset: 0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 150, canonicalKey: "at_fluid_temperature", status: .experimental
                )
            ]
        )
        XCTAssertNil(DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [experimentalOnly],
            highThresholdCelsius: 110.0
        ))

        let session1 = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: [
                makeSample(
                    seq: 1, offset: 0, request: extendedATF, nameKey: "  ",
                    value: 95, canonicalKey: "at_fluid_temperature"
                ),
                makeSample(
                    seq: 2, offset: 2, request: extendedATF, nameKey: nil,
                    value: 180, canonicalKey: "at_fluid_temperature", status: .experimental
                )
            ]
        )
        let session2 = DrivetrainAnalysisSessionInput(
            startedAt: baseDate.addingTimeInterval(100),
            samples: [
                makeSample(
                    seq: 1, offset: 0, request: extendedATF, nameKey: nil,
                    value: 105, canonicalKey: "at_fluid_temperature"
                )
            ]
        )
        let result = DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [session1, session2],
            highThresholdCelsius: 110.0
        )
        XCTAssertEqual(result?.sampleCount, 2)
        XCTAssertEqual(result?.maxTemperatureCelsius ?? -1, 105.0, accuracy: 1e-9)
        XCTAssertEqual(result?.evidence.usedPIDs.count, 1)
        XCTAssertEqual(result?.evidence.usedPIDs.first?.request, extendedATF)
        XCTAssertEqual(result?.evidence.usedPIDs.first?.label, "obd.pid.22.10D2.name")
    }

    private func makeSample(
        seq: Int64,
        offset: TimeInterval,
        request: OBDPIDRequest,
        nameKey: String?,
        value: Double?,
        canonicalKey: String?,
        status: OBDPIDVerificationStatus = .verified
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
