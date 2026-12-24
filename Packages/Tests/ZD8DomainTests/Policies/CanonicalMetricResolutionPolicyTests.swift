import XCTest
@testable import ZD8Domain

/// `CanonicalMetricResolutionPolicy` の3分類標準優先フォールバックと決定的優先順位を検証します。
final class CanonicalMetricResolutionPolicyTests: XCTestCase {
    private let policy = CanonicalMetricResolutionPolicy()

    /// 標準PIDが対応済みの場合は同一 `canonicalMetricKey` の車種専用PIDを除外することを検証します。
    ///
    /// 責務: 標準 `01 A6` が存在するとき車種専用 `22 10E5` が除外され、標準 `01 A6` が採用されることを確認します。
    func testPrefersStandardPIDOverVehicleSpecificWhenCanonicalMetricKeyMatches() {
        let standardOdo = makeDef(service: 0x01, pid: 0xA6, canonicalMetricKey: "odometer")
        let specificOdo = makeDef(
            service: 0x22,
            pid: 0x10E5,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: "odometer",
            priority: 10,
            revision: 5
        )
        let steering = makeDef(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            modelCode: "ZD8",
            canonicalMetricKey: "steering_angle"
        )

        let resolved = policy.resolve(
            standardDefinitions: [standardOdo],
            vehicleSpecificDefinitions: [specificOdo, steering]
        )

        XCTAssertEqual(resolved.map(\.request), [standardOdo.request, steering.request])
    }

    /// 標準PIDが不在の場合に `.verified` > `priority` 降順 > `revision` 降順 > `request` 昇順で1件採用することを検証します。
    ///
    /// 責務: 複数候補が競合した際に決定的な単一候補だけが選ばれることを確認します。
    func testResolvesCompetingVehicleSpecificCandidatesDeterministically() {
        let experimentalHighPriority = makeDef(
            service: 0x22,
            pid: 0x2001,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: "odometer",
            priority: 99,
            verificationStatus: .experimental,
            revision: 10
        )
        let verifiedLowPriority = makeDef(
            service: 0x22,
            pid: 0x10E5,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: "odometer",
            priority: 1,
            verificationStatus: .verified,
            revision: 1
        )
        let verifiedHighPriority = makeDef(
            service: 0x22,
            pid: 0x10E6,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: "odometer",
            priority: 5,
            verificationStatus: .verified,
            revision: 1
        )

        let resolved = policy.resolve(
            standardDefinitions: [],
            vehicleSpecificDefinitions: [experimentalHighPriority, verifiedLowPriority, verifiedHighPriority]
        )

        XCTAssertEqual(resolved.map(\.request), [verifiedHighPriority.request])
    }

    /// 廃止済み定義の除外と `canonicalMetricKey == nil` 定義の無条件保持を検証します。
    ///
    /// 責務: `isDeprecated == true` が候補から落ち、共通キーなし定義はそのまま残ることを確認します。
    func testExcludesDeprecatedAndRetainsNilCanonicalKey() {
        let deprecated = makeDef(
            service: 0x21,
            pid: 0x02,
            header: 0x7E0,
            modelCode: "ZD8",
            canonicalMetricKey: "odometer",
            isDeprecated: true
        )
        let ungrouped = makeDef(
            service: 0x22,
            pid: 0x101E,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: nil
        )

        let resolved = policy.resolve(
            standardDefinitions: [],
            vehicleSpecificDefinitions: [deprecated, ungrouped]
        )

        XCTAssertEqual(resolved.map(\.request), [ungrouped.request])
    }

    /// 同ランク・同優先度候補が `revision` 降順・`request` タプル昇順で決定的解決され、前後空白キーが正規化されることを検証します。
    ///
    /// 責務: `isHigherPriority` のタイブレーク（`revision` → `(service, pid, header)`）および `normalizedKey` の空白/空文字処理を確認します。
    func testTieBreaksByRevisionThenRequestTupleAndNormalizesCanonicalKeys() {
        let rev1 = makeDef(service: 0x22, pid: 0x10E5, header: 0x7A2, modelCode: "ZD8", canonicalMetricKey: " odometer ", revision: 1)
        let rev3HighPID = makeDef(service: 0x22, pid: 0x10E9, header: 0x7A2, modelCode: "ZD8", canonicalMetricKey: "odometer", revision: 3)
        let rev3LowPID = makeDef(service: 0x22, pid: 0x10E4, header: 0x7A3, modelCode: "ZD8", canonicalMetricKey: "odometer", revision: 3)
        let blankKey = makeDef(service: 0x22, pid: 0x10F0, header: 0x7A2, modelCode: "ZD8", canonicalMetricKey: "   ", revision: 1)

        let resolved = policy.resolve(
            standardDefinitions: [],
            vehicleSpecificDefinitions: [rev1, rev3HighPID, rev3LowPID, blankKey]
        )
        XCTAssertEqual(resolved.map(\.request), [rev3LowPID.request, blankKey.request])

        // header == nil (-1) が header != nil より requestTuple 昇順で先になること
        let nilHeader = makeDef(service: 0x22, pid: 0x10E4, header: nil, modelCode: "ZD8", canonicalMetricKey: "odometer", revision: 3)
        let withNil = policy.resolve(
            standardDefinitions: [],
            vehicleSpecificDefinitions: [rev3LowPID, nilHeader]
        )
        XCTAssertEqual(withNil.map(\.request), [nilHeader.request])
    }

    /// 手動採用元指定の優先と、候補外・廃止時の標準優先フォールバックを検証します。
    ///
    /// 責務: 有効な `preferences` 指定が標準PIDより優先され、候補外・廃止・空キーでは通常解決へ戻ることを確認します。
    func testPreferencesOverrideStandardWhenValidAndFallbackWhenMissingOrDeprecated() {
        let stdOdo = makeDef(service: 0x01, pid: 0xA6, canonicalMetricKey: "odometer")
        let specificOdo = makeDef(
            service: 0x22,
            pid: 0x10E5,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: "odometer",
            priority: 1,
            revision: 1
        )
        let deprecatedATF = makeDef(
            service: 0x21,
            pid: 0x17,
            header: 0x7E0,
            modelCode: "ZD8",
            canonicalMetricKey: "at_fluid_temperature",
            isDeprecated: true
        )
        let activeATFHigh = makeDef(
            service: 0x22,
            pid: 0x10D2,
            header: 0x7A3,
            modelCode: "ZD8",
            canonicalMetricKey: "at_fluid_temperature",
            priority: 5
        )
        let activeATFLow = makeDef(
            service: 0x22,
            pid: 0x10D3,
            header: 0x7A3,
            modelCode: "ZD8",
            canonicalMetricKey: "at_fluid_temperature",
            priority: 1
        )

        // 1. 手動選択が有効候補に一致すれば標準より優先（キー空白トリム・空キー無視を含む）
        let preferredSpecific = policy.resolve(
            standardDefinitions: [stdOdo],
            vehicleSpecificDefinitions: [specificOdo, activeATFHigh, activeATFLow],
            preferences: [
                " odometer ": specificOdo.request,
                "   ": OBDPIDRequest(service: 0x01, pid: 0x0C),
                "at_fluid_temperature": activeATFLow.request
            ]
        )
        XCTAssertEqual(preferredSpecific.map(\.request), [specificOdo.request, activeATFLow.request])

        // 2. 手動選択が廃止済みまたは候補外の場合、標準優先（なければ車種専用最優先）へフォールバック
        let fallbackToStandardAndBestSpecific = policy.resolve(
            standardDefinitions: [stdOdo],
            vehicleSpecificDefinitions: [specificOdo, deprecatedATF, activeATFHigh, activeATFLow],
            preferences: [
                "odometer": OBDPIDRequest(service: 0x22, pid: 0x9999, header: 0x7A2),
                "at_fluid_temperature": deprecatedATF.request
            ]
        )
        XCTAssertEqual(
            fallbackToStandardAndBestSpecific.map(\.request),
            [stdOdo.request, activeATFHigh.request]
        )
    }

    private func makeDef(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        modelCode: String? = nil,
        canonicalMetricKey: String?,
        priority: Int = 1,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        revision: Int = 1
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            vehicleModelCode: modelCode,
            canonicalMetricKey: canonicalMetricKey,
            nameKey: "test.\(pid)",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: nil,
            maximumValue: nil,
            priority: priority,
            verificationStatus: verificationStatus,
            isDeprecated: isDeprecated,
            sourceURI: "projectzd8://test",
            revision: revision
        )
    }
}
