import Foundation
import XCTest
@testable import ZD8Domain

/// `CategoryDynamicMetricCatalogPolicy` および `CategoryDynamicMetricSummary` の P0 境界・5 系統分類・Tier 1 除外・ロバスト統計を検証します。
final class CategoryDynamicMetricCatalogPolicyTests: XCTestCase {
    private let baseDate = Date(timeIntervalSinceReferenceDate: 4_000_000)

    /// 観測サンプルを生成します。
    ///
    /// 責務: テスト用の `SessionTelemetrySampleInput` を簡潔に構築します。
    private func makeSample(
        sequence: Int64,
        offsetSeconds: TimeInterval,
        request: OBDPIDRequest,
        value: Double?,
        nameKey: String? = nil,
        unit: String? = nil,
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        canonicalMetricKey: String? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDecodable: Bool = true,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            request: request,
            nameKey: nameKey,
            value: value,
            unit: unit,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            canonicalMetricKey: canonicalMetricKey,
            verificationStatus: verificationStatus,
            isDecodable: isDecodable,
            originKind: originKind
        )
    }

    /// PID 定義を生成します。
    ///
    /// 責務: テスト用の `OBDPIDDefinition` を必要な属性付きで構築します。
    private func makeDefinition(
        request: OBDPIDRequest,
        canonicalMetricKey: String? = nil,
        category: OBDPIDCategory? = nil,
        nameKey: String = "obd.pid.custom.name",
        unit: String = "kPa",
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        masterSource: OBDPIDMasterSource = .cloudkitPublic,
        revision: Int = 3,
        originKind: OBDPIDOriginKind = .communityApproved
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: request.service,
            pid: request.pid,
            header: request.header,
            canonicalMetricKey: canonicalMetricKey,
            category: category,
            nameKey: nameKey,
            requiredByteCount: 2,
            formula: "A",
            unit: unit,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            verificationStatus: verificationStatus,
            masterSource: masterSource,
            sourceURI: "https://example.invalid/pid",
            revision: revision,
            originKind: originKind
        )
    }

    /// 空入力・0 件防御および `CategoryDynamicMetricSummary` の負数クランプを検証します。
    ///
    /// 責務: 空サンプル時に全 5 系統が空サマリーとなり、負の除外件数が 0 に正規化されることを確認します。
    func testEmptySamplesAndSummaryNegativeCountClamping() {
        let summaries = CategoryDynamicMetricCatalogPolicy.summarizeAll(samples: [])
        XCTAssertEqual(summaries.count, OBDPIDCategory.allCases.count)
        for category in OBDPIDCategory.allCases {
            let summary = summaries[category]
            XCTAssertNotNil(summary)
            XCTAssertEqual(summary?.items, [])
            XCTAssertEqual(summary?.excludedExperimentalOrLocalCount, 0)
            XCTAssertEqual(summary?.excludedUnclassifiedCount, 0)
        }

        let clamped = CategoryDynamicMetricSummary(
            category: .electrical,
            items: [],
            excludedExperimentalOrLocalCount: -3,
            excludedUnclassifiedCount: -7
        )
        XCTAssertEqual(clamped.excludedExperimentalOrLocalCount, 0)
        XCTAssertEqual(clamped.excludedUnclassifiedCount, 0)
    }

    /// P0 境界（`.experimental` / `.localCustom`）が `resolveOptional` 前に除外されることを検証します。
    ///
    /// 責務: サンプル側・定義側の双方で未校正/独自定義が分類前カウントへ計上され、未分類カウントや 5 系統に混入しないことを確認します。
    func testP0ExclusionBeforeCategoryResolutionForSampleAndDefinition() {
        let engineExt = OBDPIDRequest(service: 0x22, pid: 0x1101, header: 0x7E0)
        let defBlockedReq = OBDPIDRequest(service: 0x22, pid: 0x1102, header: 0x7E0)
        let unknownExpReq = OBDPIDRequest(service: 0x22, pid: 0x9901, header: 0x7FF)
        let validReq = OBDPIDRequest(service: 0x22, pid: 0x1103, header: 0x7E0)

        let samples = [
            makeSample(
                sequence: 1, offsetSeconds: 0, request: engineExt, value: 12.0,
                canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue,
                verificationStatus: .experimental, originKind: .officialAdmin
            ),
            makeSample(
                sequence: 2, offsetSeconds: 1, request: engineExt, value: 14.0,
                canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue,
                verificationStatus: .verified, originKind: .localCustom
            ),
            makeSample(
                sequence: 3, offsetSeconds: 2, request: defBlockedReq, value: 100.0,
                canonicalMetricKey: CanonicalMetricKey.fuelRailAbsolutePressure.rawValue,
                verificationStatus: .verified, originKind: .officialAdmin
            ),
            // 未分類 PID でも .experimental なら resolveOptional 前に P0 で弾かれるため unclassified は 0 のまま
            makeSample(
                sequence: 4, offsetSeconds: 3, request: unknownExpReq, value: 55.0,
                verificationStatus: .experimental, originKind: .officialAdmin
            ),
            makeSample(
                sequence: 5, offsetSeconds: 4, request: validReq, value: 2.5,
                canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue,
                verificationStatus: .verified, originKind: .communityApproved
            )
        ]

        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            defBlockedReq: makeDefinition(
                request: defBlockedReq,
                canonicalMetricKey: CanonicalMetricKey.fuelRailAbsolutePressure.rawValue,
                verificationStatus: .experimental,
                originKind: .officialAdmin
            ),
            validReq: makeDefinition(
                request: validReq,
                canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue,
                nameKey: "engine.knock.label",
                unit: "°",
                revision: 5,
                originKind: .communityApproved
            )
        ]

        let all = CategoryDynamicMetricCatalogPolicy.summarizeAll(
            samples: samples,
            resolvedDefinitions: definitions
        )
        for category in OBDPIDCategory.allCases {
            let summary = all[category]!
            XCTAssertEqual(summary.excludedExperimentalOrLocalCount, 4)
            XCTAssertEqual(summary.excludedUnclassifiedCount, 0)
        }
        XCTAssertEqual(all[.engine]?.items.map(\.request), [validReq])
        XCTAssertEqual(all[.electrical]?.items, [])
    }

    /// 定義側の `.localCustom` も P0 境界で除外されることを検証します。
    ///
    /// 責務: サンプルが `.officialAdmin` でも定義が `.localCustom` なら P0 で除外されることを確認します。
    func testDefinitionLocalCustomIsExcludedBeforeResolution() {
        let req = OBDPIDRequest(service: 0x22, pid: 0x1201, header: 0x7E0)
        let samples = [
            makeSample(
                sequence: 1, offsetSeconds: 0, request: req, value: 50.0,
                canonicalMetricKey: CanonicalMetricKey.batterySOC.rawValue
            )
        ]
        let defs = [
            req: makeDefinition(
                request: req,
                canonicalMetricKey: CanonicalMetricKey.batterySOC.rawValue,
                verificationStatus: .verified,
                originKind: .localCustom
            )
        ]

        let summary = CategoryDynamicMetricCatalogPolicy().summarize(
            category: .electrical,
            samples: samples,
            resolvedDefinitions: defs
        )
        XCTAssertTrue(summary.items.isEmpty)
        XCTAssertEqual(summary.excludedExperimentalOrLocalCount, 1)
        XCTAssertEqual(summary.excludedUnclassifiedCount, 0)
    }

    /// `resolveOptional == nil` の未知・非標準 PID が `.electrical` を含む 5 系統に混入しないことを検証します。
    ///
    /// 責務: 未知 UDS PID や未知 `canonicalMetricKey` がどの系統にも入らず `excludedUnclassifiedCount` へ計上されることを確認します。
    func testUnclassifiedPIDNeverLeaksIntoElectricalOrAnyCategory() {
        let unknownUDS = OBDPIDRequest(service: 0x22, pid: 0x9999, header: 0x7DF)
        let unknownService01 = OBDPIDRequest(service: 0x01, pid: 0xFE)
        let unknownCanonicalReq = OBDPIDRequest(service: 0x22, pid: 0x8888)

        let samples = [
            makeSample(sequence: 1, offsetSeconds: 0, request: unknownUDS, value: 12.3),
            makeSample(sequence: 2, offsetSeconds: 1, request: unknownService01, value: 45.6),
            makeSample(
                sequence: 3, offsetSeconds: 2, request: unknownCanonicalReq, value: 78.9,
                canonicalMetricKey: "unknown_metric_key_xyz"
            )
        ]

        let all = CategoryDynamicMetricCatalogPolicy.summarizeAll(samples: samples)
        for category in OBDPIDCategory.allCases {
            let summary = all[category]!
            XCTAssertTrue(summary.items.isEmpty, "Unexpected item leaked into \(category)")
            XCTAssertEqual(summary.excludedExperimentalOrLocalCount, 0)
            XCTAssertEqual(summary.excludedUnclassifiedCount, 3)
        }
    }

    /// 5 系統すべての Tier 1 消費済み指標が Tier 2 に重複出現しないことを検証します。
    ///
    /// 責務: 5 系統それぞれの Tier 1 消費済み `CanonicalMetricKey` と `OBDPIDRequest` が Tier 2 出力から除外されることを確認します。
    func testTier1ConsumedKeysAndRequestsAreExcludedAcrossAllFiveCategories() {
        XCTAssertTrue(CategoryDynamicMetricCatalogPolicy.tier1ConsumedCanonicalKeys(for: .drivingBehavior).isEmpty)
        XCTAssertTrue(CategoryDynamicMetricCatalogPolicy.tier1ConsumedCanonicalKeys(for: .thermalManagement).contains(.atFluidTemperature))
        XCTAssertTrue(CategoryDynamicMetricCatalogPolicy.tier1ConsumedRequests(for: .thermalManagement).contains(OBDPIDRequest(service: 0x21, pid: 0x17)))
        XCTAssertTrue(
            CategoryDynamicMetricCatalogPolicy.tier1ConsumedRequests(for: .thermalManagement)
                .contains(OBDPIDRequest(service: 0x21, pid: 0x17, header: 0x7E1))
        )

        let samples = [
            makeSample(
                sequence: 1, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x0C),
                value: 2500, canonicalMetricKey: CanonicalMetricKey.engineSpeed.rawValue
            ),
            makeSample(
                sequence: 2, offsetSeconds: 0, request: OBDPIDRequest(service: 0x22, pid: 0x2001),
                value: 45, canonicalMetricKey: CanonicalMetricKey.calculatedEngineLoad.rawValue
            ),
            makeSample(
                sequence: 3, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x05),
                value: 88, canonicalMetricKey: CanonicalMetricKey.engineCoolantTemperature.rawValue
            ),
            makeSample(
                sequence: 4, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x5C),
                value: 96, canonicalMetricKey: CanonicalMetricKey.engineOilTemperature.rawValue
            ),
            makeSample(
                sequence: 5, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x0D),
                value: 60, canonicalMetricKey: CanonicalMetricKey.vehicleSpeed.rawValue
            ),
            makeSample(
                sequence: 6, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x11),
                value: 25, canonicalMetricKey: CanonicalMetricKey.absoluteThrottlePosition.rawValue
            ),
            makeSample(sequence: 7, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x5E), value: 5.5),
            makeSample(
                sequence: 8, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x42),
                value: 14.1, canonicalMetricKey: CanonicalMetricKey.batteryVoltage.rawValue
            ),
            makeSample(
                sequence: 9, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x46),
                value: 22.0, canonicalMetricKey: CanonicalMetricKey.ambientAirTemperature.rawValue
            )
        ]
        let defs = [
            OBDPIDRequest(service: 0x01, pid: 0x5E): makeDefinition(
                request: OBDPIDRequest(service: 0x01, pid: 0x5E),
                category: .drivingBehavior,
                nameKey: "obd.pid.01.5E.name",
                unit: "L/h"
            )
        ]

        let all = CategoryDynamicMetricCatalogPolicy.summarizeAll(samples: samples, resolvedDefinitions: defs)
        for category in OBDPIDCategory.allCases {
            XCTAssertTrue(all[category]?.items.isEmpty ?? false, "Tier 1 consumed item leaked in \(category)")
        }
    }

    /// #14（`.thermalManagement`）から `.atFluidTemperature` および旧 `0x21/0x17` が完全に除外されることを検証します。
    ///
    /// 責務: AT 油温（拡張 PID・旧 `0x21/0x17`・`0x7E1` ヘッダー付き）が #14 熱マネジメントの Tier 2 に表示されないことを確認します。
    func testThermalManagementExcludesATFluidTemperatureAndLegacy2117() {
        let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let legacyATFHeader = OBDPIDRequest(service: 0x21, pid: 0x17, header: 0x7E1)
        let catalystReq = OBDPIDRequest(service: 0x22, pid: 0x10E0, header: 0x7E0)

        let samples = [
            makeSample(
                sequence: 1, offsetSeconds: 0, request: extendedATF, value: 92.0,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue
            ),
            makeSample(sequence: 2, offsetSeconds: 1, request: legacyATF, value: 91.0),
            makeSample(sequence: 3, offsetSeconds: 2, request: legacyATFHeader, value: 93.0),
            makeSample(
                sequence: 4, offsetSeconds: 0, request: catalystReq, value: 620.0,
                canonicalMetricKey: CanonicalMetricKey.catalystTemperatureB1S1.rawValue
            )
        ]
        let defs: [OBDPIDRequest: OBDPIDDefinition] = [
            legacyATF: makeDefinition(request: legacyATF, category: .thermalManagement, nameKey: "obd.pid.21.17", unit: "°C"),
            legacyATFHeader: makeDefinition(request: legacyATFHeader, category: .thermalManagement, nameKey: "obd.pid.21.17", unit: "°C")
        ]

        let thermal = CategoryDynamicMetricCatalogPolicy.summarize(
            category: .thermalManagement,
            samples: samples,
            resolvedDefinitions: defs
        )
        XCTAssertEqual(thermal.items.map(\.request), [catalystReq])
        XCTAssertFalse(thermal.items.contains { $0.canonicalMetricKey == .atFluidTemperature })
        XCTAssertFalse(thermal.items.contains { $0.request.service == 0x21 && $0.request.pid == 0x17 })
    }

    /// 未消費の検証済み拡張 PID が Tier 2 へ自動参加し統計値・ギャップ・算出根拠が算出されることを検証します。
    ///
    /// 責務: 非順序入力の整列、`min/median/p95/max/latest`、`medianGapSeconds`、`evidence`、表示名・単位フォールバックを確認します。
    func testVerifiedExtendedPIDAutoParticipatesWithStatisticsGapAndEvidence() {
        let vvtReq = OBDPIDRequest(service: 0x22, pid: 0x1055, header: 0x7E0)
        let yawReq = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        let socReq = OBDPIDRequest(service: 0x22, pid: 0x1301, header: 0x7E4)
        let iatReq = OBDPIDRequest(service: 0x01, pid: 0x0F)

        let vvtKey = CanonicalMetricKey.vvtIntakeAngleBank1.rawValue
        let socKey = CanonicalMetricKey.batterySOC.rawValue

        // 時刻・sequence 混在入力で [10, 20, 30, 40, 50] -> min 10, med 30, p95 48, max 50, latest 50
        let samples = [
            makeSample(sequence: 2, offsetSeconds: 20, request: vvtReq, value: 30.0, unit: "deg", canonicalMetricKey: vvtKey),
            makeSample(sequence: 5, offsetSeconds: 30, request: vvtReq, value: 50.0, unit: "deg", canonicalMetricKey: vvtKey),
            makeSample(sequence: 1, offsetSeconds: 0, request: vvtReq, value: 10.0, unit: "deg", canonicalMetricKey: vvtKey),
            makeSample(sequence: 4, offsetSeconds: 30, request: vvtReq, value: 40.0, unit: "deg", canonicalMetricKey: vvtKey),
            makeSample(sequence: 3, offsetSeconds: 10, request: vvtReq, value: 20.0, unit: "deg", canonicalMetricKey: vvtKey),
            makeSample(sequence: 6, offsetSeconds: 0, request: yawReq, value: 12.5, canonicalMetricKey: CanonicalMetricKey.yawRate.rawValue),
            makeSample(sequence: 7, offsetSeconds: 0, request: socReq, value: 82.0, nameKey: "sample.soc.name", canonicalMetricKey: socKey),
            makeSample(sequence: 8, offsetSeconds: 0, request: iatReq, value: 28.0)
        ]

        let defs: [OBDPIDRequest: OBDPIDDefinition] = [
            vvtReq: makeDefinition(
                request: vvtReq,
                canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue,
                nameKey: "engine.vvt.label",
                unit: "°",
                revision: 7,
                originKind: .communityApproved
            ),
            socReq: makeDefinition(
                request: socReq,
                canonicalMetricKey: CanonicalMetricKey.batterySOC.rawValue,
                nameKey: "  ",
                unit: "%",
                revision: 2,
                originKind: .officialAdmin
            )
        ]

        let all = CategoryDynamicMetricCatalogPolicy.summarizeAll(samples: samples, resolvedDefinitions: defs)
        guard let vvtItem = all[.engine]?.items.first else {
            return XCTFail("Expected VVT item in engine Tier 2")
        }
        XCTAssertEqual(vvtItem.id, vvtReq.formattedCode)
        XCTAssertEqual(vvtItem.sampleCount, 5)
        XCTAssertEqual(vvtItem.minValue, 10.0, accuracy: 1e-9)
        XCTAssertEqual(vvtItem.medianValue, 30.0, accuracy: 1e-9)
        XCTAssertEqual(vvtItem.p95Value, 48.0, accuracy: 1e-9)
        XCTAssertEqual(vvtItem.maxValue, 50.0, accuracy: 1e-9)
        XCTAssertEqual(vvtItem.latestValue ?? -1, 50.0, accuracy: 1e-9)
        XCTAssertEqual(vvtItem.medianGapSeconds ?? -1, 10.0, accuracy: 1e-9)
        XCTAssertEqual(vvtItem.displayName, "engine.vvt.label")
        XCTAssertEqual(vvtItem.unit, "deg")
        XCTAssertEqual(vvtItem.definitionRevision, 7)
        XCTAssertEqual(vvtItem.originKind, .communityApproved)
        XCTAssertEqual(vvtItem.evidence.usedPIDs.first?.definitionRevision, 7)
        XCTAssertTrue(vvtItem.evidence.extractionConditions.contains { $0.contains("rev.7") })
        XCTAssertTrue(vvtItem.evidence.limitations.contains { $0.contains("良否断定を行うものではありません") })
        XCTAssertTrue(vvtItem.evidence.limitations.contains { $0.contains("10.0 秒に基づく補間限界あり") })

        XCTAssertEqual(all[.drivingBehavior]?.items.first?.displayName, "obd.pid.22.1029.name")
        XCTAssertEqual(all[.drivingBehavior]?.items.first?.unit, CanonicalMetricUnit.degreesPerSecond)
        XCTAssertEqual(all[.electrical]?.items.first?.displayName, "sample.soc.name")
        XCTAssertEqual(all[.electrical]?.items.first?.unit, "%")
        XCTAssertEqual(all[.thermalManagement]?.items.first?.displayName, "obd.pid.01.0F.name")
        XCTAssertEqual(all[.thermalManagement]?.items.first?.unit, "")
    }

    /// 非有限値・未デコード・値域外が除外され、全件不正の PID が出力されないことを検証します。
    ///
    /// 責務: `NaN`・`Inf`・`nil`・`isDecodable == false`・値域外を弾き、有効値が 1 件もない PID が結果から消えることを確認します。
    func testExcludesNonFiniteNonDecodableOutOfBoundsAndOmitsInvalidOnlyPID() {
        let partialValidReq = OBDPIDRequest(service: 0x22, pid: 0x1501, header: 0x7E0)
        let allInvalidReq = OBDPIDRequest(service: 0x22, pid: 0x1502, header: 0x7E0)

        let lineKey = CanonicalMetricKey.linePressure.rawValue
        let wheelKey = CanonicalMetricKey.wheelSpeedFL.rawValue
        let samples = [
            makeSample(sequence: 1, offsetSeconds: 0, request: partialValidReq, value: .nan, canonicalMetricKey: lineKey),
            makeSample(sequence: 2, offsetSeconds: 1, request: partialValidReq, value: .infinity, canonicalMetricKey: lineKey),
            makeSample(sequence: 3, offsetSeconds: 2, request: partialValidReq, value: -.infinity, canonicalMetricKey: lineKey),
            makeSample(sequence: 4, offsetSeconds: 3, request: partialValidReq, value: nil, canonicalMetricKey: lineKey),
            makeSample(sequence: 5, offsetSeconds: 4, request: partialValidReq, value: 300, canonicalMetricKey: lineKey, isDecodable: false),
            makeSample(sequence: 6, offsetSeconds: 5, request: partialValidReq, value: -10, minimumValue: 0, maximumValue: 2000, canonicalMetricKey: lineKey),
            makeSample(sequence: 7, offsetSeconds: 6, request: partialValidReq, value: 2500, minimumValue: 0, maximumValue: 2000, canonicalMetricKey: lineKey),
            makeSample(sequence: 8, offsetSeconds: 7, request: partialValidReq, value: 420.0, minimumValue: 0, maximumValue: 2000, canonicalMetricKey: lineKey),
            SessionTelemetrySampleInput(
                sequence: 9,
                observedAt: Date(timeIntervalSinceReferenceDate: .infinity),
                request: allInvalidReq,
                value: 100.0,
                canonicalMetricKey: wheelKey
            ),
            makeSample(sequence: 10, offsetSeconds: 1, request: allInvalidReq, value: 350.0, canonicalMetricKey: wheelKey)
        ]
        let defs = [
            allInvalidReq: makeDefinition(
                request: allInvalidReq,
                canonicalMetricKey: CanonicalMetricKey.wheelSpeedFL.rawValue,
                unit: "km/h",
                minimumValue: 0,
                maximumValue: 300
            )
        ]

        let drivetrain = CategoryDynamicMetricCatalogPolicy.summarize(
            category: .drivetrain,
            samples: samples,
            resolvedDefinitions: defs
        )
        XCTAssertEqual(drivetrain.items.count, 1)
        XCTAssertEqual(drivetrain.items[0].request, partialValidReq)
        XCTAssertEqual(drivetrain.items[0].sampleCount, 1)
        XCTAssertEqual(drivetrain.items[0].minValue, 420.0, accuracy: 1e-9)
        XCTAssertNil(drivetrain.items[0].medianGapSeconds)
    }

    /// 複数 PID のソート順序（service → pid → header）が決定論的であることを検証します。
    ///
    /// 責務: ヘッダーなし（`-1`）→ 小さいヘッダー → 大きいヘッダー、PID 昇順で安定出力されることを確認します。
    func testDeterministicSortingByServicePIDAndHeader() {
        let reqA = OBDPIDRequest(service: 0x22, pid: 0x1010, header: nil)
        let reqB = OBDPIDRequest(service: 0x22, pid: 0x1010, header: 0x7E0)
        let reqC = OBDPIDRequest(service: 0x22, pid: 0x1020, header: 0x7A0)

        let samples = [
            makeSample(sequence: 1, offsetSeconds: 0, request: reqC, value: 3, canonicalMetricKey: CanonicalMetricKey.linePressure.rawValue),
            makeSample(sequence: 2, offsetSeconds: 0, request: reqB, value: 2, canonicalMetricKey: CanonicalMetricKey.shiftPosition.rawValue),
            makeSample(sequence: 3, offsetSeconds: 0, request: reqA, value: 1, canonicalMetricKey: CanonicalMetricKey.gearPosition.rawValue)
        ]

        let summary = CategoryDynamicMetricCatalogPolicy.summarize(category: .drivetrain, samples: samples)
        XCTAssertEqual(summary.items.map(\.request), [reqA, reqB, reqC])
    }

    /// インスタンス/静的 `summarize(category:sessions:)` と `summarizeAll(sessions:)` のギャップ非汚染・後方互換を検証します。
    ///
    /// 責務: セッション間大空白があっても `medianGapSeconds` と `samplingNote` がセッション内実測間隔を維持することを確認します。
    func testSummarizeAndSummarizeAllSessionsIgnoreInterSessionGaps() throws {
        let vvtReq = OBDPIDRequest(service: 0x22, pid: 0x1601, header: 0x7E0)
        let vvtKey = CanonicalMetricKey.vvtIntakeAngleBank1.rawValue
        let session1 = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: vvtReq, value: 10.0, unit: "°", canonicalMetricKey: vvtKey),
            makeSample(sequence: 2, offsetSeconds: 2.0, request: vvtReq, value: 12.0, unit: "°", canonicalMetricKey: vvtKey)
        ]
        let session2 = [
            makeSample(sequence: 3, offsetSeconds: 10_800.0, request: vvtReq, value: 14.0, unit: "°", canonicalMetricKey: vvtKey),
            makeSample(sequence: 4, offsetSeconds: 10_802.0, request: vvtReq, value: 16.0, unit: "°", canonicalMetricKey: vvtKey)
        ]
        let instancePolicy = CategoryDynamicMetricCatalogPolicy()
        XCTAssertTrue(CategoryDynamicMetricCatalogPolicy.summarizeAll(sessions: []).values.allSatisfy { $0.items.isEmpty })

        let instanceSummary = instancePolicy.summarize(category: .engine, sessions: [session1, session2])
        XCTAssertEqual(instanceSummary, CategoryDynamicMetricCatalogPolicy.summarize(category: .engine, sessions: [session1, session2]))
        XCTAssertEqual(instanceSummary, CategoryDynamicMetricCatalogPolicy.summarizeAll(sessions: [session1, session2])[.engine])

        let item = try XCTUnwrap(instanceSummary.items.first)
        XCTAssertEqual(item.sampleCount, 4)
        XCTAssertEqual(item.medianGapSeconds ?? -1, 2.0, accuracy: 1e-9)
        XCTAssertTrue(item.evidence.limitations.contains { $0.contains("約 2.0 秒") })
        XCTAssertEqual(
            instancePolicy.summarize(category: .engine, samples: session1),
            instancePolicy.summarize(category: .engine, sessions: [session1])
        )
        XCTAssertEqual(
            CategoryDynamicMetricCatalogPolicy.summarizeAll(samples: session1),
            CategoryDynamicMetricCatalogPolicy.summarizeAll(sessions: [session1])
        )
    }
}
