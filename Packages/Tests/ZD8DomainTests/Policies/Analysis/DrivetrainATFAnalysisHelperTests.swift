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

    /// 41 秒間隔の低頻度 AT 油温が途絶にならず正しく積算され、実測中央間隔注記が出力されることを検証します。
    ///
    /// 責務: `.slowThermalOrState` の上限 90 秒により 41 秒間隔が時間積分され、`limitations` に注記が付くことを確認します。
    func testSlow41SecondSamplingIntegratesWithoutDropoutAndEmitsSamplingNote() {
        let session = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: [
                makeSample(
                    seq: 1, offset: 0.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 112.0, canonicalKey: "at_fluid_temperature"
                ),
                makeSample(
                    seq: 2, offset: 41.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 115.0, canonicalKey: "at_fluid_temperature"
                ),
                makeSample(
                    seq: 3, offset: 82.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 105.0, canonicalKey: "at_fluid_temperature"
                )
            ]
        )

        let result = DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [session],
            highThresholdCelsius: 110.0
        )
        XCTAssertEqual(result?.highTemperatureDurationSeconds ?? -1, 61.5, accuracy: 1e-9)
        XCTAssertEqual(result?.highTemperatureRatio ?? -1, 0.75, accuracy: 1e-9)
        XCTAssertTrue(
            result?.evidence.extractionConditions.contains {
                $0.contains("適応途絶上限 90.0 秒超の空白を除外して時間積分")
            } ?? false
        )
        XCTAssertTrue(
            result?.evidence.limitations.contains(
                "実測中央サンプリング間隔 約 41.0 秒に基づく補間限界あり"
            ) ?? false
        )
    }

    /// 300 秒通信途絶の 0 秒除外と複数セッション時の最粗サンプリング注記選定を検証します。
    ///
    /// 責務: 長時間途絶を時間積分から除外し、異なる周期セッション間で途絶上限範囲と最粗注記が出力されることを確認します。
    func testExcludes300SecondDropoutAndSelectsCoarsestSamplingNoteAcrossSessions() {
        // ギャップ: [2, 300, 2] -> median=2 -> maxGap=5.0 -> 300秒区間は 0 秒除外
        let dropoutSession = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: [
                makeSample(
                    seq: 1, offset: 0.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 112.0, canonicalKey: "at_fluid_temperature"
                ),
                makeSample(
                    seq: 2, offset: 2.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 114.0, canonicalKey: "at_fluid_temperature"
                ),
                makeSample(
                    seq: 3, offset: 302.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 116.0, canonicalKey: "at_fluid_temperature"
                ),
                makeSample(
                    seq: 4, offset: 304.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 100.0, canonicalKey: "at_fluid_temperature"
                )
            ]
        )
        let singleResult = DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [dropoutSession],
            highThresholdCelsius: 110.0
        )
        XCTAssertEqual(singleResult?.highTemperatureDurationSeconds ?? -1, 3.0, accuracy: 1e-9)
        XCTAssertEqual(singleResult?.highTemperatureRatio ?? -1, 0.75, accuracy: 1e-9)

        // セッション2（10 秒間隔 -> maxGap = 25.0, median = 10.0）を追加
        let coarseSession = DrivetrainAnalysisSessionInput(
            startedAt: baseDate.addingTimeInterval(400),
            samples: [
                makeSample(
                    seq: 1, offset: 0.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 100.0, canonicalKey: "at_fluid_temperature"
                ),
                makeSample(
                    seq: 2, offset: 10.0, request: extendedATF, nameKey: "obd.pid.zd8.atf",
                    value: 102.0, canonicalKey: "at_fluid_temperature"
                )
            ]
        )
        let combined = DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [dropoutSession, coarseSession],
            highThresholdCelsius: 110.0
        )
        XCTAssertEqual(combined?.highTemperatureDurationSeconds ?? -1, 3.0, accuracy: 1e-9)
        XCTAssertEqual(combined?.highTemperatureRatio ?? -1, 3.0 / 14.0, accuracy: 1e-9)
        XCTAssertTrue(
            combined?.evidence.extractionConditions.contains {
                $0.contains("適応途絶上限 5.0〜25.0 秒超の空白を除外して時間積分")
            } ?? false
        )
        XCTAssertTrue(
            combined?.evidence.limitations.contains(
                "実測中央サンプリング間隔 約 10.0 秒に基づく補間限界あり"
            ) ?? false
        )
        XCTAssertFalse(
            combined?.evidence.limitations.contains(
                "実測中央サンプリング間隔 約 2.0 秒に基づく補間限界あり"
            ) ?? true
        )
    }

    /// `.localCustom` サンプルが優先 PID 指定時も含めて完全に除外されることを検証します。
    ///
    /// 責務: `.localCustom` のみの場合は `nil`、混在時は `.communityApproved` 等のみ採用されることを確認します。
    func testExcludesLocalCustomOriginSamplesEvenWhenPreferred() {
        let localOnly = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: [
                makeSample(
                    seq: 1, offset: 0.0, request: extendedATF, nameKey: "obd.pid.custom.atf",
                    value: 145.0, canonicalKey: "at_fluid_temperature", originKind: .localCustom
                )
            ]
        )
        XCTAssertNil(DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [localOnly],
            highThresholdCelsius: 110.0,
            preferredRequest: extendedATF
        ))

        let mixed = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: [
                makeSample(
                    seq: 1, offset: 0.0, request: extendedATF, nameKey: "obd.pid.custom.atf",
                    value: 145.0, canonicalKey: "at_fluid_temperature", originKind: .localCustom
                ),
                makeSample(
                    seq: 2, offset: 0.0, request: legacyATF, nameKey: "obd.pid.21.17.name",
                    value: 98.0, canonicalKey: nil, originKind: .communityApproved
                )
            ]
        )
        let result = DrivetrainATFAnalysisHelper.analyzeATFTemperature(
            sessions: [mixed],
            highThresholdCelsius: 110.0,
            preferredRequest: extendedATF
        )
        XCTAssertEqual(result?.sampleCount, 1)
        XCTAssertEqual(result?.maxTemperatureCelsius ?? -1, 98.0, accuracy: 1e-9)
        XCTAssertEqual(result?.evidence.usedPIDs.map(\.request), [legacyATF])
    }

    private func makeSample(
        seq: Int64,
        offset: TimeInterval,
        request: OBDPIDRequest,
        nameKey: String?,
        value: Double?,
        canonicalKey: String?,
        status: OBDPIDVerificationStatus = .verified,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            request: request,
            nameKey: nameKey,
            value: value,
            canonicalMetricKey: canonicalKey,
            verificationStatus: status,
            originKind: originKind
        )
    }
}
