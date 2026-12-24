import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisWorkspaceDefinitionResolver` の車両属性解決・動的 PID 抽出・重複排除・決定的ダイジェストを検証します。
final class AnalysisWorkspaceDefinitionResolverTests: XCTestCase {
    private let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
    private let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
    private let standardATF = OBDPIDRequest(service: 0x01, pid: 0xA9)

    /// `VehicleContext` のプロフィール抽出・空白トリム・`nil` 正規化・明示引数優先を検証します。
    ///
    /// 責務: 型式・年式・VIN・変速機区分（CVT/有段/未設定）が安全に正規化されることを確認します。
    func testVehicleContextExtractsTrimsAndHandlesNilAndOverrides() {
        let emptyContext = AnalysisWorkspaceDefinitionResolver.VehicleContext(
            vehicle: nil,
            fallbackModelCode: "   \n ",
            explicitVINPrefix: "  "
        )
        XCTAssertNil(emptyContext.vehicleModelCode)
        XCTAssertNil(emptyContext.modelYear)
        XCTAssertNil(emptyContext.vinPrefix)
        XCTAssertNil(emptyContext.transmissionType)

        let cvtVehicle = VehicleProfile(
            vin: "  jf1zd8aa1p9000001 ",
            name: "CVT Car",
            modelYear: 2023,
            analysisPreferences: VehicleAnalysisPreferences(
                transmissionProfile: TransmissionAnalysisProfile(mode: .cvt)
            ),
            modelCode: " zd8 "
        )
        let cvtContext = AnalysisWorkspaceDefinitionResolver.VehicleContext(vehicle: cvtVehicle)
        XCTAssertEqual(cvtContext.vehicleModelCode, "ZD8")
        XCTAssertEqual(cvtContext.modelYear, 2023)
        XCTAssertEqual(cvtContext.vinPrefix, "JF1ZD8AA1P9000001")
        XCTAssertEqual(cvtContext.transmissionType, .cvt)

        let steppedVehicle = VehicleProfile(
            vin: "JF1ZN8AA1P9000002",
            name: "MT Car",
            modelYear: 2022,
            analysisPreferences: VehicleAnalysisPreferences(
                transmissionProfile: TransmissionAnalysisProfile(mode: .stepped)
            )
        )
        let steppedContext = AnalysisWorkspaceDefinitionResolver.VehicleContext(
            vehicle: steppedVehicle,
            fallbackModelCode: " zn8 ",
            explicitModelYear: 2024,
            explicitVINPrefix: " jf1zn8 ",
            explicitTransmissionType: .mt
        )
        XCTAssertEqual(steppedContext.vehicleModelCode, "ZN8")
        XCTAssertEqual(steppedContext.modelYear, 2024)
        XCTAssertEqual(steppedContext.vinPrefix, "JF1ZN8")
        XCTAssertEqual(steppedContext.transmissionType, .mt)
    }

    /// 動的 `requiredPIDRequests` が有効定義・`.experimental`・旧 `0x21 0x17` を結合し、廃止や無関係定義を除外することを検証します。
    ///
    /// 責務: 基準集合に `canonicalMetricKey` 付き復号可能定義と `.experimental` のみが動的に加わることを確認します。
    func testRequiredPIDRequestsIncludesActiveCanonicalAndExperimentalAndExcludesDeprecated() {
        let activeATF = makeDefinition(
            service: 0x22,
            pid: 0x10D2,
            header: 0x7A3,
            canonicalMetricKey: " at_fluid_temperature ",
            formula: "A-40",
            revision: 2
        )
        let experimentalRaw = makeDefinition(
            service: 0x22,
            pid: 0x1099,
            header: 0x7B0,
            canonicalMetricKey: nil,
            requiredByteCount: nil,
            formula: nil,
            verificationStatus: .experimental,
            revision: 1
        )
        let deprecatedATF = makeDefinition(
            service: 0x22,
            pid: 0x10D3,
            header: 0x7A3,
            canonicalMetricKey: "at_fluid_temperature",
            formula: "A",
            isDeprecated: true,
            revision: 9
        )
        let verifiedNoCanonical = makeDefinition(
            service: 0x22,
            pid: 0x10F0,
            header: 0x7E0,
            canonicalMetricKey: "   ",
            formula: "A",
            revision: 1
        )
        let verifiedNonDecodable = makeDefinition(
            service: 0x22,
            pid: 0x10F1,
            header: 0x7E0,
            canonicalMetricKey: "odometer",
            requiredByteCount: nil,
            formula: nil,
            revision: 1
        )
        let resolved: [OBDPIDRequest: OBDPIDDefinition] = [
            activeATF.request: activeATF,
            experimentalRaw.request: experimentalRaw,
            deprecatedATF.request: deprecatedATF,
            verifiedNoCanonical.request: verifiedNoCanonical,
            verifiedNonDecodable.request: verifiedNonDecodable
        ]

        let required = AnalysisWorkspaceDefinitionResolver.requiredPIDRequests(from: resolved)

        XCTAssertTrue(required.contains(legacyATF))
        XCTAssertTrue(required.contains(OBDPIDRequest(service: 0x01, pid: 0x0C)))
        XCTAssertTrue(required.contains(activeATF.request))
        XCTAssertTrue(required.contains(experimentalRaw.request))
        XCTAssertFalse(required.contains(deprecatedATF.request))
        XCTAssertFalse(required.contains(verifiedNoCanonical.request))
        XCTAssertFalse(required.contains(verifiedNonDecodable.request))
    }

    /// 車両属性（型式・年式境界・VIN 接頭辞・変速機区分）によるフィルタリングを検証します。
    ///
    /// 責務: 一致する定義のみを残し、他車種・年式外・VIN 不一致・変速機不一致定義を除外することを確認します。
    func testDefinitionLookupFiltersByVehicleAttributesAndYearBoundaries() {
        let context = AnalysisWorkspaceDefinitionResolver.VehicleContext(
            fallbackModelCode: "ZD8",
            explicitModelYear: 2023,
            explicitVINPrefix: "JF1ZD8AA1P",
            explicitTransmissionType: .at
        )
        let matching = makeDefinition(
            service: 0x22,
            pid: 0x10D2,
            header: 0x7A3,
            vehicleModelCode: "ZD8",
            transmissionType: .at,
            modelYearFrom: 2023,
            modelYearTo: 2023,
            vinPrefix: "jf1zd8",
            revision: 1
        )
        let wrongModel = makeDefinition(
            service: 0x22,
            pid: 0x10E1,
            header: 0x7A3,
            vehicleModelCode: "ZC6",
            revision: 1
        )
        let wrongTransmission = makeDefinition(
            service: 0x22,
            pid: 0x10E2,
            header: 0x7A3,
            vehicleModelCode: "ZD8",
            transmissionType: .mt,
            revision: 1
        )
        let outOfYearLow = makeDefinition(
            service: 0x22,
            pid: 0x10E3,
            header: 0x7A3,
            vehicleModelCode: "ZD8",
            modelYearFrom: 2024,
            revision: 1
        )
        let outOfYearHigh = makeDefinition(
            service: 0x22,
            pid: 0x10E4,
            header: 0x7A3,
            vehicleModelCode: "ZD8",
            modelYearTo: 2022,
            revision: 1
        )
        let wrongVIN = makeDefinition(
            service: 0x22,
            pid: 0x10E5,
            header: 0x7A3,
            vehicleModelCode: "ZD8",
            vinPrefix: "JF1ZN8",
            revision: 1
        )

        let lookup = AnalysisWorkspaceDefinitionResolver.definitionLookup(
            from: [matching, wrongModel, wrongTransmission, outOfYearLow, outOfYearHigh, wrongVIN],
            vehicleContext: context
        )

        XCTAssertEqual(Set(lookup.keys), [matching.request])
        XCTAssertEqual(lookup[matching.request], matching)
    }

    /// 同一 `OBDPIDRequest` 候補間の優先順位決定性を検証します。
    ///
    /// 責務: `!isDeprecated` → `.verified` → 条件特異性（VIN/年式/変速機）→ `priority` → `revision` → `definitionKey` 順を確認します。
    func testDefinitionLookupResolvesDuplicatesDeterministicallyAcrossAllTieBreakers() {
        let context = AnalysisWorkspaceDefinitionResolver.VehicleContext(
            fallbackModelCode: "ZD8",
            explicitModelYear: 2023,
            explicitVINPrefix: "JF1ZD8AA",
            explicitTransmissionType: .at
        )
        let deprecatedHighRev = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3,
            vehicleModelCode: "ZD8", isDeprecated: true, revision: 99
        )
        let experimentalHighSpec = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3,
            vehicleModelCode: "ZD8", vinPrefix: "JF1ZD8", verificationStatus: .experimental, revision: 50
        )
        let genericVerified = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3,
            vehicleModelCode: "ZD8", priority: 100, revision: 10
        )
        let yearScoped = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3,
            vehicleModelCode: "ZD8", modelYearFrom: 2022, modelYearTo: 2025, priority: 1, revision: 1
        )
        let vinScopedLowPriority = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3,
            vehicleModelCode: "ZD8", vinPrefix: "JF1ZD8", priority: 1, revision: 1
        )
        let vinScopedHighPriorityRev1 = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3,
            vehicleModelCode: "ZD8", vinPrefix: "JF1ZD8", priority: 5, revision: 1
        )
        let vinScopedHighPriorityRev2 = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3,
            vehicleModelCode: "ZD8", vinPrefix: "JF1ZD8", priority: 5, revision: 2
        )

        let candidates = [
            deprecatedHighRev, experimentalHighSpec, genericVerified,
            yearScoped, vinScopedLowPriority, vinScopedHighPriorityRev1, vinScopedHighPriorityRev2
        ]
        let forward = AnalysisWorkspaceDefinitionResolver.definitionLookup(from: candidates, vehicleContext: context)
        let reversed = AnalysisWorkspaceDefinitionResolver.definitionLookup(from: candidates.reversed(), vehicleContext: context)

        XCTAssertEqual(forward[extendedATF], vinScopedHighPriorityRev2)
        XCTAssertEqual(reversed[extendedATF], vinScopedHighPriorityRev2)

        // 同特異性・同優先度・同改訂時は definitionKey 昇順で決定
        let keyA = makeDefinition(service: 0x22, pid: 0x10D3, header: 0x7A3, vehicleModelCode: "ZD8", transmissionType: .at, revision: 1)
        let keyB = makeDefinition(service: 0x22, pid: 0x10D3, header: 0x7A3, vehicleModelCode: "ZD8", transmissionType: .cvt, revision: 1)
        let noContextA = AnalysisWorkspaceDefinitionResolver.definitionLookup(from: [keyB, keyA], vehicleContext: nil)
        let noContextB = AnalysisWorkspaceDefinitionResolver.definitionLookup(from: [keyA, keyB], vehicleContext: nil)
        XCTAssertEqual(noContextA[keyA.request], keyA)
        XCTAssertEqual(noContextB[keyA.request], keyA)
    }

    /// 手動採用元辞書の空白トリムと同義指標重複排除（手動設定 → 標準 → 拡張 → 旧互換、および `.experimental` 保護）を検証します。
    ///
    /// 責務: `.experimental` が重複排除前に除外され同義 `.verified` が保護されること、および優先順が仕様通りであることを確認します。
    func testResolveSessionAdoptedRequestsProtectsVerifiedFromExperimentalAndHonorsPriority() {
        let vehicleID = VehicleID()
        let prefs = AnalysisWorkspaceDefinitionResolver.preferenceDictionary(from: [
            CanonicalMetricPreference(vehicleID: vehicleID, canonicalMetricKey: "   ", preferredRequest: legacyATF, updatedAt: Date()),
            CanonicalMetricPreference(vehicleID: vehicleID, canonicalMetricKey: " at_fluid_temperature ", preferredRequest: legacyATF, updatedAt: Date())
        ])
        XCTAssertEqual(prefs, [CanonicalMetricKey.atFluidTemperature.rawValue: legacyATF])

        let expStandard = makeDefinition(
            service: 0x01, pid: 0xA9, canonicalMetricKey: "at_fluid_temperature",
            verificationStatus: .experimental, revision: 9
        )
        let verifiedExt = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
            canonicalMetricKey: "at_fluid_temperature", priority: 2, revision: 1
        )
        let verifiedStd = makeDefinition(
            service: 0x01, pid: 0xA9, canonicalMetricKey: "at_fluid_temperature",
            priority: 1, verificationStatus: .verified, revision: 1
        )
        let otherStd = OBDPIDRequest(service: 0x01, pid: 0x0C)

        // 1. .experimental 標準と .verified 拡張共存時：.experimental 除外により .verified 拡張が保護・採用される
        let defsWithExp: [OBDPIDRequest: OBDPIDDefinition] = [
            standardATF: expStandard,
            extendedATF: verifiedExt
        ]
        let adoptedProtected = AnalysisWorkspaceDefinitionResolver.resolveSessionAdoptedRequests(
            for: [standardATF, extendedATF, otherStd],
            definitions: defsWithExp,
            preferences: [:]
        )
        XCTAssertEqual(adoptedProtected, [extendedATF, otherStd])

        // 2. 手動優先が legacyATF を指定していれば legacyATF を採用
        let defsVerified: [OBDPIDRequest: OBDPIDDefinition] = [
            standardATF: verifiedStd,
            extendedATF: verifiedExt
        ]
        let adoptedPreferred = AnalysisWorkspaceDefinitionResolver.resolveSessionAdoptedRequests(
            for: [standardATF, extendedATF, legacyATF],
            definitions: defsVerified,
            preferences: [" at_fluid_temperature ": legacyATF]
        )
        XCTAssertEqual(adoptedPreferred, [legacyATF])

        // 3. 手動指定なし時は標準 PID が拡張 PID より優先
        let adoptedStandard = AnalysisWorkspaceDefinitionResolver.resolveSessionAdoptedRequests(
            for: [standardATF, extendedATF, legacyATF],
            definitions: defsVerified,
            preferences: [:]
        )
        XCTAssertEqual(adoptedStandard, [standardATF])

        // 4. 標準なし時は拡張 PID が旧 0x21 0x17 より優先
        let adoptedExtended = AnalysisWorkspaceDefinitionResolver.resolveSessionAdoptedRequests(
            for: [extendedATF, legacyATF],
            definitions: [extendedATF: verifiedExt],
            preferences: [:]
        )
        XCTAssertEqual(adoptedExtended, [extendedATF])
    }

    /// `definitionDigest` の入力順非依存性と変更検知を検証します。
    ///
    /// 責務: 改訂番号・検証状態・廃止フラグ・数式・新規追加で必ずダイジェスト値が変化することを確認します。
    func testDefinitionDigestIsDeterministicAndDetectsChanges() {
        let rpmReq = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let rpmRev1 = makeDefinition(service: 0x01, pid: 0x0C, formula: "((A*256)+B)/4", revision: 1)
        let atfRev1 = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
            canonicalMetricKey: "at_fluid_temperature", formula: "A-40", revision: 1
        )

        let digestA = AnalysisWorkspaceDefinitionResolver.definitionDigest(
            for: [rpmReq, extendedATF],
            definitions: [rpmReq: rpmRev1, extendedATF: atfRev1]
        )
        let digestB = AnalysisWorkspaceDefinitionResolver.definitionDigest(
            for: [extendedATF, rpmReq],
            definitions: [extendedATF: atfRev1, rpmReq: rpmRev1]
        )
        XCTAssertEqual(digestA, digestB)

        let variants: [OBDPIDDefinition] = [
            makeDefinition(
                service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
                canonicalMetricKey: "at_fluid_temperature", formula: "A-40", revision: 2
            ),
            makeDefinition(
                service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
                canonicalMetricKey: "at_fluid_temperature", formula: "A-35", revision: 1
            ),
            makeDefinition(
                service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
                canonicalMetricKey: "at_fluid_temperature", formula: "A-40", verificationStatus: .experimental, revision: 1
            ),
            makeDefinition(
                service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
                canonicalMetricKey: "at_fluid_temperature", formula: "A-40", isDeprecated: true, revision: 1
            )
        ]

        XCTAssertNotEqual(
            digestA,
            AnalysisWorkspaceDefinitionResolver.definitionDigest(
                for: [rpmReq, extendedATF],
                definitions: [rpmReq: rpmRev1]
            )
        )
        for variant in variants {
            XCTAssertNotEqual(
                digestA,
                AnalysisWorkspaceDefinitionResolver.definitionDigest(
                    for: [rpmReq, extendedATF],
                    definitions: [rpmReq: rpmRev1, extendedATF: variant]
                )
            )
        }
    }

    /// `metricPreferencesDigest` の入力順非依存性・空白トリム・採用元切替検知を検証します。
    ///
    /// 責務: 空キー除外と手動採用元 PID 変更時のダイジェスト変化を確認します。
    func testMetricPreferencesDigestIsDeterministicAndDetectsChanges() {
        let pref1 = AnalysisWorkspaceDefinitionResolver.metricPreferencesDigest(
            preferenceMap: [" at_fluid_temperature ": extendedATF, "odometer": OBDPIDRequest(service: 0x01, pid: 0xA6), "  ": legacyATF]
        )
        let pref2 = AnalysisWorkspaceDefinitionResolver.metricPreferencesDigest(
            preferenceMap: ["odometer": OBDPIDRequest(service: 0x01, pid: 0xA6), "at_fluid_temperature": extendedATF]
        )
        let prefChanged = AnalysisWorkspaceDefinitionResolver.metricPreferencesDigest(
            preferenceMap: ["odometer": OBDPIDRequest(service: 0x01, pid: 0xA6), "at_fluid_temperature": legacyATF]
        )
        XCTAssertEqual(pref1, pref2)
        XCTAssertNotEqual(pref1, prefChanged)
    }

    private func makeDefinition(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        vehicleModelCode: String? = nil,
        canonicalMetricKey: String? = nil,
        transmissionType: OBDPIDTransmissionFilter = .any,
        modelYearFrom: Int? = nil,
        modelYearTo: Int? = nil,
        vinPrefix: String? = nil,
        requiredByteCount: Int? = 1,
        formula: String? = "A",
        priority: Int = 1,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        revision: Int
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            vehicleModelCode: vehicleModelCode,
            canonicalMetricKey: canonicalMetricKey,
            transmissionType: transmissionType,
            modelYearFrom: modelYearFrom,
            modelYearTo: modelYearTo,
            vinPrefix: vinPrefix,
            nameKey: "pid.\(service).\(pid)",
            requiredByteCount: requiredByteCount,
            formula: formula,
            unit: "°C",
            minimumValue: nil,
            maximumValue: nil,
            priority: priority,
            verificationStatus: verificationStatus,
            isDeprecated: isDeprecated,
            sourceURI: "test://resolver",
            revision: revision
        )
    }
}
