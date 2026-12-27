import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisWorkspaceDefinitionResolver` の CVT 車両 AT 油温解決保護およびカテゴリのみ拡張 PID 採用を検証します。
final class AnalysisWorkspaceDefinitionResolverCVTAndCategoryTests: XCTestCase {
    private let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)

    /// `transmissionProfile.mode == .cvt` の ZD8 車両で `0x22/0x10D2`（`.at`）が脱落しないことを検証します。
    ///
    /// 責務: 実機 DB 条件（`ZD8` / `2025` / `.cvt`）で `VehicleContext` が `.at` 定義を誤除外しないことを確認します。
    func testDefinitionLookupPreservesATFluidTemperatureForZD8CVTVehicle() {
        let zd8CVT = VehicleProfile(
            vin: "JF1ZD8AA1S9000001",
            name: "ZD8 2025 CVT",
            modelYear: 2025,
            analysisPreferences: VehicleAnalysisPreferences(
                transmissionProfile: TransmissionAnalysisProfile(mode: .cvt)
            ),
            modelCode: "ZD8"
        )
        let context = AnalysisWorkspaceDefinitionResolver.VehicleContext(vehicle: zd8CVT)
        let atfDef = makeDefinition(
            service: 0x22,
            pid: 0x10D2,
            header: 0x7A3,
            vehicleModelCode: "ZD8",
            canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
            transmissionType: .at,
            modelYearFrom: 2022,
            modelYearTo: 2026
        )

        let lookup = AnalysisWorkspaceDefinitionResolver.definitionLookup(
            from: [atfDef],
            vehicleContext: context
        )
        XCTAssertEqual(lookup[extendedATF], atfDef)
    }

    /// `explicitTransmissionType: .cvt` 明示指定時は従来どおり `.at` 定義が除外されることを検証します。
    ///
    /// 責務: 明示指定の `.cvt` コンテキストでは `.at` 定義が除外され、`.cvt` および `.any` 定義のみ残ることを確認します。
    func testDefinitionLookupExcludesATDefinitionWhenExplicitCVTTransmissionSpecified() {
        let zd8CVT = VehicleProfile(
            vin: "JF1ZD8AA1S9000001",
            name: "ZD8 2025 CVT",
            modelYear: 2025,
            analysisPreferences: VehicleAnalysisPreferences(
                transmissionProfile: TransmissionAnalysisProfile(mode: .cvt)
            ),
            modelCode: "ZD8"
        )
        let explicitCVT = AnalysisWorkspaceDefinitionResolver.VehicleContext(
            vehicle: zd8CVT,
            explicitTransmissionType: .cvt
        )
        let atDef = makeDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
            canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue, transmissionType: .at
        )
        let cvtDef = makeDefinition(
            service: 0x22, pid: 0x10D4, header: 0x7A3, vehicleModelCode: "ZD8",
            transmissionType: .cvt
        )
        let anyDef = makeDefinition(
            service: 0x22, pid: 0x10D5, header: 0x7E0, vehicleModelCode: "ZD8",
            transmissionType: .any
        )

        let lookup = AnalysisWorkspaceDefinitionResolver.definitionLookup(
            from: [atDef, cvtDef, anyDef],
            vehicleContext: explicitCVT
        )
        XCTAssertNil(lookup[atDef.request])
        XCTAssertEqual(lookup[cvtDef.request], cvtDef)
        XCTAssertEqual(lookup[anyDef.request], anyDef)
    }

    /// `canonicalMetricKey` なし・`category != nil`・`isDecodable`・`.verified` 定義の採用と `.localCustom` 除外を検証します。
    ///
    /// 責務: カテゴリのみを持つ拡張 PID が採用され、`.localCustom`・`isDeprecated`・未分類が除外されることを確認します。
    func testRequiredPIDRequestsIncludesCategoryOnlyVerifiedAndExcludesLocalCustomAndDeprecated() {
        let categoryOnlyVerified = makeDefinition(
            service: 0x22, pid: 0x1601, header: 0x7E0,
            category: .engine, verificationStatus: .verified, originKind: .officialAdmin
        )
        let localCustomCategory = makeDefinition(
            service: 0x22, pid: 0x1602, header: 0x7E0,
            category: .engine, verificationStatus: .verified, originKind: .localCustom
        )
        let deprecatedCategory = makeDefinition(
            service: 0x22, pid: 0x1603, header: 0x7E0,
            category: .thermalManagement, verificationStatus: .verified, isDeprecated: true
        )
        let unclassifiedVerified = makeDefinition(
            service: 0x22, pid: 0x1604, header: 0x7E0,
            category: nil, verificationStatus: .verified, originKind: .officialAdmin
        )
        let undecodableCategory = makeDefinition(
            service: 0x22, pid: 0x1605, header: 0x7E0,
            category: .drivetrain, verificationStatus: .verified, originKind: .officialAdmin,
            requiredByteCount: nil, formula: nil
        )

        let required = AnalysisWorkspaceDefinitionResolver.requiredPIDRequests(from: [
            categoryOnlyVerified.request: categoryOnlyVerified,
            localCustomCategory.request: localCustomCategory,
            deprecatedCategory.request: deprecatedCategory,
            unclassifiedVerified.request: unclassifiedVerified,
            undecodableCategory.request: undecodableCategory
        ])
        XCTAssertTrue(required.contains(categoryOnlyVerified.request))
        XCTAssertFalse(required.contains(localCustomCategory.request))
        XCTAssertFalse(required.contains(deprecatedCategory.request))
        XCTAssertFalse(required.contains(unclassifiedVerified.request))
        XCTAssertFalse(required.contains(undecodableCategory.request))
    }

    /// テスト用の `OBDPIDDefinition` を生成します。
    ///
    /// 責務: 車両属性・カテゴリ・検証状態・由来を指定した定義を簡潔に構築します。
    private func makeDefinition(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        vehicleModelCode: String? = nil,
        canonicalMetricKey: String? = nil,
        category: OBDPIDCategory? = nil,
        transmissionType: OBDPIDTransmissionFilter = .any,
        modelYearFrom: Int? = nil,
        modelYearTo: Int? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        originKind: OBDPIDOriginKind = .officialAdmin,
        requiredByteCount: Int? = 1,
        formula: String? = "A"
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            vehicleModelCode: vehicleModelCode,
            canonicalMetricKey: canonicalMetricKey,
            category: category,
            transmissionType: transmissionType,
            modelYearFrom: modelYearFrom,
            modelYearTo: modelYearTo,
            nameKey: "pid.\(service).\(pid)",
            requiredByteCount: requiredByteCount,
            formula: formula,
            unit: "°C",
            minimumValue: nil,
            maximumValue: nil,
            priority: 1,
            verificationStatus: verificationStatus,
            isDeprecated: isDeprecated,
            sourceURI: "test://resolver",
            revision: 1,
            originKind: originKind
        )
    }
}
