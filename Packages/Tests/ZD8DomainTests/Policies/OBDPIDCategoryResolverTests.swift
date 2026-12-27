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

    /// `resolveOptional(for:)` のインスタンス＆静的呼び出しで3段優先順と `nil` 返却を検証します。
    ///
    /// 責務: ①カタログ一致 → ②明示カテゴリ → ③既知標準表 → `nil` の各段階と未分類境界を確認します。
    func testResolveOptionalThreeStageFallbackWithInstanceAndStatic() {
        // ① カタログ一致は明示カテゴリおよび標準PID表を上書きする
        let catalogOverrides = makeDefinition(
            service: 0x01,
            pid: 0x05,
            canonicalMetricKey: CanonicalMetricKey.steeringAngle.rawValue,
            category: .electrical
        )
        XCTAssertEqual(resolver.resolveOptional(for: catalogOverrides), .drivingBehavior)
        XCTAssertEqual(OBDPIDCategoryResolver.resolveOptional(for: catalogOverrides), .drivingBehavior)

        // ② カタログ未一致時は明示カテゴリを優先する（Service 0x22 や標準PID上書き）
        let explicitNonStandard = makeDefinition(
            service: 0x22,
            pid: 0x1099,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: "unknown_metric_key",
            category: .drivetrain
        )
        XCTAssertEqual(resolver.resolveOptional(for: explicitNonStandard), .drivetrain)
        XCTAssertEqual(OBDPIDCategoryResolver.resolveOptional(for: explicitNonStandard), .drivetrain)

        // ③ 明示カテゴリが nil の場合は既知の Service 0x01 標準PID表にフォールバックする
        let knownStandard = makeDefinition(service: 0x01, pid: 0x67, canonicalMetricKey: nil, category: nil)
        XCTAssertEqual(resolver.resolveOptional(for: knownStandard), .thermalManagement)
        XCTAssertEqual(OBDPIDCategoryResolver.resolveOptional(for: knownStandard), .thermalManagement)

        // ④ 未確認 0x01 や非 0x01（明示カテゴリなし・カタログなし）は nil を返す
        let unconfirmedStandard = makeDefinition(service: 0x01, pid: 0x00, canonicalMetricKey: nil, category: nil)
        XCTAssertNil(resolver.resolveOptional(for: unconfirmedStandard))
        XCTAssertNil(OBDPIDCategoryResolver.resolveOptional(for: unconfirmedStandard))

        let uncategorizedService22 = makeDefinition(
            service: 0x22,
            pid: 0x1099,
            header: 0x7A2,
            modelCode: "ZD8",
            canonicalMetricKey: nil,
            category: nil
        )
        XCTAssertNil(resolver.resolveOptional(for: uncategorizedService22))
        XCTAssertNil(OBDPIDCategoryResolver.resolveOptional(for: uncategorizedService22))
    }

    /// `resolveOptional(canonicalMetricKey:explicitCategory:request:)` の空白・未知キー処理を検証します。
    ///
    /// 責務: 前後空白付き登録キーが第1段で解決され、空白のみ・空文字・未知キーは第2/3段または `nil` へ進むことを確認します。
    func testResolveOptionalWithExplicitParametersAndBlankOrUnknownKeys() {
        let knownReq = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let unknownReq = OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7A2)

        XCTAssertEqual(
            OBDPIDCategoryResolver.resolveOptional(
                canonicalMetricKey: "  at_fluid_temperature \n",
                explicitCategory: .electrical,
                request: knownReq
            ),
            .thermalManagement
        )

        for fallbackKey in [nil, "", "   ", "custom_unregistered_key"] {
            XCTAssertEqual(
                OBDPIDCategoryResolver.resolveOptional(
                    canonicalMetricKey: fallbackKey,
                    explicitCategory: .drivingBehavior,
                    request: unknownReq
                ),
                .drivingBehavior
            )
            XCTAssertEqual(
                OBDPIDCategoryResolver.resolveOptional(
                    canonicalMetricKey: fallbackKey,
                    explicitCategory: nil,
                    request: knownReq
                ),
                .engine
            )
            XCTAssertNil(
                OBDPIDCategoryResolver.resolveOptional(
                    canonicalMetricKey: fallbackKey,
                    explicitCategory: nil,
                    request: unknownReq
                )
            )
        }
    }

    /// `OBDPIDCategory.knownCategory(for:)` の真の `.electrical` 13件と他3系統代表値を検証します。
    ///
    /// 責務: 電装・ヘルス系統の厳密な13 PIDおよびエンジン・熱・駆動系統の代表PIDが正しく解決されることを確認します。
    func testKnownCategoryCoversElectrical13AndRepresentativeCategories() {
        let electricalPIDs: [UInt16] = [
            0x1F, 0x21, 0x2F, 0x30, 0x31, 0x33, 0x42,
            0x46, 0x4D, 0x4E, 0x52, 0x5B, 0xA6
        ]
        XCTAssertEqual(electricalPIDs.count, 13)
        for pid in electricalPIDs {
            XCTAssertEqual(
                OBDPIDCategory.knownCategory(for: OBDPIDRequest(service: 0x01, pid: pid)),
                .electrical,
                String(format: "0x%02X should be .electrical", pid)
            )
        }

        let representatives: [(UInt16, OBDPIDCategory?)] = [
            (0x04, .engine), (0x05, .thermalManagement), (0x06, .engine), (0x0B, .engine),
            (0x0C, .engine), (0x0D, .drivetrain), (0x0F, .thermalManagement),
            (0x1B, .engine), (0x1C, nil), (0x24, .engine),
            (0x3B, .engine), (0x3C, .thermalManagement), (0x3F, .thermalManagement), (0x40, nil),
            (0x46, .electrical), (0x47, .drivetrain), (0x4C, .drivetrain), (0x4D, .electrical),
            (0x5B, .electrical), (0x5C, .thermalManagement), (0x5D, .engine),
            (0x63, .engine), (0x67, .thermalManagement), (0x78, .thermalManagement),
            (0x79, .thermalManagement), (0x7B, nil), (0x7C, .thermalManagement), (0x7D, nil),
            (0xA2, .engine), (0xA4, .drivetrain)
        ]
        for (pid, expected) in representatives {
            XCTAssertEqual(
                OBDPIDCategory.knownCategory(for: OBDPIDRequest(service: 0x01, pid: pid)),
                expected,
                String(format: "0x%02X mismatch", pid)
            )
        }
    }

    /// `OBDPIDCategory.knownCategory(for:)` が未確認・非標準要求で `nil` を返す境界を検証します。
    ///
    /// 責務: Service `0x22`/`0x21`、8bit超過PID、未確認 Service `0x01` PID が強制的に `.electrical` へ分類されないことを確認します。
    func testKnownCategoryReturnsNilForUnconfirmedAndNonStandardRequests() {
        let unconfirmedStandardPIDs: [UInt16] = [0x00, 0x01, 0x20, 0x40, 0x60, 0x64, 0x80, 0xA0, 0xC0]
        for pid in unconfirmedStandardPIDs {
            XCTAssertNil(
                OBDPIDCategory.knownCategory(for: OBDPIDRequest(service: 0x01, pid: pid)),
                String(format: "0x%02X should be nil", pid)
            )
        }

        XCTAssertNil(OBDPIDCategory.knownCategory(for: OBDPIDRequest(service: 0x01, pid: 0x0100)))
        XCTAssertNil(OBDPIDCategory.knownCategory(for: OBDPIDRequest(service: 0x21, pid: 0x02, header: 0x7E0)))
        XCTAssertNil(OBDPIDCategory.knownCategory(for: OBDPIDRequest(service: 0x21, pid: 0x17, header: 0x7E1)))
        XCTAssertNil(OBDPIDCategory.knownCategory(for: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)))
        XCTAssertNil(OBDPIDCategory.knownCategory(for: OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)))
    }

    /// 回帰: 非オプショナルAPIの `resolve` と `category(for:)` が従来通り `.electrical` へフォールバックすることを検証します。
    ///
    /// 責務: 既存互換APIが未確認標準PIDおよび非標準サービスに対して `.electrical` を返す後方互換性を確認します。
    func testLegacyResolveAndCategoryFallbackToElectrical() {
        let unconfirmedReq = OBDPIDRequest(service: 0x01, pid: 0x64)
        let service21Req = OBDPIDRequest(service: 0x21, pid: 0x02, header: 0x7E0)
        let service22Req = OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7A2)

        XCTAssertEqual(OBDPIDCategory.category(for: unconfirmedReq), .electrical)
        XCTAssertEqual(OBDPIDCategory.category(for: service21Req), .electrical)
        XCTAssertEqual(OBDPIDCategory.category(for: service22Req), .electrical)

        let unconfirmedDef = makeDefinition(service: 0x01, pid: 0x64, canonicalMetricKey: nil, category: nil)
        XCTAssertEqual(resolver.resolve(for: unconfirmedDef), .electrical)
        XCTAssertEqual(OBDPIDCategoryResolver.resolve(for: unconfirmedDef), .electrical)
        XCTAssertEqual(
            OBDPIDCategoryResolver.resolve(
                canonicalMetricKey: "unknown_key",
                explicitCategory: nil,
                request: service22Req
            ),
            .electrical
        )
    }

    /// 案 A 回帰: 4 輪車輪速（`wheel_speed_fl/fr/rl/rr`）が `.drivingBehavior` へ解決されることを検証します。
    ///
    /// 責務: カタログ一致により明示カテゴリや UDS 要求に関わらず 4 輪車輪速が `.drivingBehavior` と判定されることを確認します。
    func testWheelSpeedCanonicalKeysResolveToDrivingBehavior() {
        let keys: [CanonicalMetricKey] = [.wheelSpeedFL, .wheelSpeedFR, .wheelSpeedRL, .wheelSpeedRR]
        let udsReq = OBDPIDRequest(service: 0x22, pid: 0x10B0, header: 0x7B0)

        for (offset, key) in keys.enumerated() {
            let def = makeDefinition(
                service: 0x22,
                pid: 0x10B0 + UInt16(offset),
                header: 0x7B0,
                modelCode: "ZD8",
                canonicalMetricKey: key.rawValue,
                category: .drivetrain
            )
            XCTAssertEqual(resolver.resolve(for: def), .drivingBehavior)
            XCTAssertEqual(resolver.resolveOptional(for: def), .drivingBehavior)
            XCTAssertEqual(
                OBDPIDCategoryResolver.resolveOptional(
                    canonicalMetricKey: "  \(key.rawValue) ",
                    explicitCategory: .drivetrain,
                    request: udsReq
                ),
                .drivingBehavior
            )
        }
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
