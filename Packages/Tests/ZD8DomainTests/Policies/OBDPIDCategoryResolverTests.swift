import XCTest
@testable import ZD8Domain

/// `OBDPIDCategoryResolver` の3段優先フォールバックと `OBDPIDCategory` の全5系統定義を検証します。
final class OBDPIDCategoryResolverTests: XCTestCase {
    private let resolver = OBDPIDCategoryResolver()

    /// ① カタログ → ② 定義明示カテゴリ → ③ 標準 `0x01` 既定系統 → `.electrical` の3段優先解決を検証します。
    ///
    /// 責務: カタログ一致が最優先され、未登録時のみ明示カテゴリ・標準PID表・最終 `.electrical` へフォールバックすることを確認します。
    func testResolvesCategoryWithThreeStageFallback() {
        // ① カタログ一致は明示カテゴリやリクエスト既定系統より優先される
        let catalogOverridesExplicit = makeDefinition(
            service: 0x01,
            pid: 0x05,
            canonicalMetricKey: CanonicalMetricKey.steeringAngle.rawValue,
            category: .electrical
        )
        XCTAssertEqual(resolver.resolve(for: catalogOverridesExplicit), .drivingBehavior)
        XCTAssertEqual(OBDPIDCategoryResolver.resolve(for: catalogOverridesExplicit), .drivingBehavior)

        // ② カタログ未一致（nil または未知キー）は定義の明示カテゴリを優先する
        let explicitFallback = makeDefinition(
            service: 0x22,
            pid: 0x1099,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: "custom_unregistered_key",
            category: .drivetrain
        )
        XCTAssertEqual(resolver.resolve(for: explicitFallback), .drivetrain)

        // ③ 明示カテゴリも nil の場合は標準 0x01 の既定系統にフォールバックする
        let standardThermal = makeDefinition(service: 0x01, pid: 0x05, canonicalMetricKey: nil, category: nil)
        XCTAssertEqual(resolver.resolve(for: standardThermal), .thermalManagement)

        let standardEngine = makeDefinition(service: 0x01, pid: 0x0C, canonicalMetricKey: nil, category: nil)
        XCTAssertEqual(resolver.resolve(for: standardEngine), .engine)

        let standardDrivetrain = makeDefinition(service: 0x01, pid: 0x0D, canonicalMetricKey: nil, category: nil)
        XCTAssertEqual(resolver.resolve(for: standardDrivetrain), .drivetrain)

        // ④ 非標準 Service や未登録標準 PID は最終フォールバック .electrical となる
        let nonStandard = makeDefinition(
            service: 0x22,
            pid: 0x1099,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: nil,
            category: nil
        )
        XCTAssertEqual(resolver.resolve(for: nonStandard), .electrical)

        let unknownStandard = makeDefinition(service: 0x01, pid: 0xFE, canonicalMetricKey: nil, category: nil)
        XCTAssertEqual(resolver.resolve(for: unknownStandard), .electrical)
    }

    /// 定義オブジェクトを持たない引数オーバーロードでも同一の3段フォールバックが動作することを検証します。
    ///
    /// 責務: `resolve(canonicalMetricKey:explicitCategory:request:)` が空白キーを無視し3段順で判定することを確認します。
    func testStaticResolveWithExplicitParametersMatchesThreeStageRule() {
        let req = OBDPIDRequest(service: 0x01, pid: 0x0C)
        XCTAssertEqual(
            OBDPIDCategoryResolver.resolve(
                canonicalMetricKey: "  at_fluid_temperature ",
                explicitCategory: .electrical,
                request: req
            ),
            .thermalManagement
        )
        XCTAssertEqual(
            OBDPIDCategoryResolver.resolve(
                canonicalMetricKey: "  ",
                explicitCategory: .drivingBehavior,
                request: req
            ),
            .drivingBehavior
        )
        XCTAssertEqual(
            OBDPIDCategoryResolver.resolve(
                canonicalMetricKey: nil,
                explicitCategory: nil,
                request: req
            ),
            .engine
        )
    }

    /// `OBDPIDCategory` 全 5 系統の `nameKey`・`titleKey`・`analysisSystemKind`・`representativeRequest`・既定表を検証します。
    ///
    /// 責務: 全5系統でキー・解析系統・代表PIDが欠落や不整合なく定義されていることを確認します。
    func testCategoryMetadataAndRepresentativeRequestsForAllFiveCases() {
        XCTAssertEqual(OBDPIDCategory.allCases.count, 5)
        let expectedKinds: [OBDPIDCategory: AnalysisHubSystemKind] = [
            .engine: .engine,
            .thermalManagement: .thermalManagement,
            .drivetrain: .drivetrain,
            .drivingBehavior: .drivingBehavior,
            .electrical: .electrical
        ]

        for category in OBDPIDCategory.allCases {
            XCTAssertEqual(category.nameKey, "telemetry.category.\(category.rawValue)")
            XCTAssertEqual(category.titleKey, category.nameKey)
            XCTAssertEqual(category.analysisSystemKind, expectedKinds[category])
        }

        XCTAssertEqual(OBDPIDCategory.engine.representativeRequest, OBDPIDRequest(service: 0x01, pid: 0x0C))
        XCTAssertEqual(OBDPIDCategory.thermalManagement.representativeRequest, OBDPIDRequest(service: 0x01, pid: 0x05))
        XCTAssertEqual(OBDPIDCategory.drivetrain.representativeRequest, OBDPIDRequest(service: 0x01, pid: 0x0D))
        XCTAssertEqual(
            OBDPIDCategory.drivingBehavior.representativeRequest,
            OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        )
        XCTAssertEqual(OBDPIDCategory.electrical.representativeRequest, OBDPIDRequest(service: 0x01, pid: 0x42))

        XCTAssertEqual(OBDPIDCategory.category(for: OBDPIDRequest(service: 0x01, pid: 0x10)), .engine)
        XCTAssertEqual(OBDPIDCategory.category(for: OBDPIDRequest(service: 0x01, pid: 0x5C)), .thermalManagement)
        XCTAssertEqual(OBDPIDCategory.category(for: OBDPIDRequest(service: 0x01, pid: 0x49)), .drivetrain)
        XCTAssertEqual(OBDPIDCategory.category(for: OBDPIDRequest(service: 0x01, pid: 0x42)), .electrical)
        XCTAssertEqual(OBDPIDCategory.category(for: OBDPIDRequest(service: 0x21, pid: 0x17)), .electrical)
    }

    private func makeDefinition(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        modelCode: String? = nil,
        canonicalMetricKey: String?,
        category: OBDPIDCategory?
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            vehicleModelCode: modelCode,
            canonicalMetricKey: canonicalMetricKey,
            category: category,
            nameKey: "test.pid",
            requiredByteCount: 1,
            formula: "A",
            unit: "°C",
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "projectzd8://test",
            revision: 1
        )
    }
}
