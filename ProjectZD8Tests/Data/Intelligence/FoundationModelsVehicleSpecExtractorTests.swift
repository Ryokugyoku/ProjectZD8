import Foundation
import XCTest
import os
@testable import ProjectZD8
import ZD8Domain

/// `FoundationModelsVehicleSpecExtractor` の構造化抽出・境界検証・信頼度・フォールバック・キャンセルを検証します。
final class FoundationModelsVehicleSpecExtractorTests: XCTestCase {
    private static let fixedCurrentYear = 2026
    private let jaLocale = Locale(identifier: "ja_JP")
    private let enLocale = Locale(identifier: "en_US")

    /// モック LLM による `documentOCR` と `webText` の正常構造化抽出および `sourceURL` 復元を検証します。
    ///
    /// 責務: `.documentOCRLLM` / `.webTextLLM` の切り分け・`isAIGenerated == true`・`requiresConfirmation == true`・URL 強制復元を確認します。
    func testLLMStructuredExtractionAndSourceURLRestoration() async throws {
        let sourceURL = try XCTUnwrap(URL(string: "https://manufacturer.example.com/brz"))
        let client = MockFoundationModelsVehicleSpecClient { _, _ in
            VehicleSpecificationExtractionOutput(
                manufacturer: "Subaru",
                name: "BRZ",
                modelCode: "3BA-ZD8",
                engineModel: "FA24",
                powertrainRawValue: "combustion",
                energySourceRawValues: ["gasolinePremium"],
                tankCapacityLiters: 50.0,
                modelYear: 2024
            )
        }
        let extractor = makeExtractor(client: client)

        let rawOCR = try await extractor.extractSpecification(
            from: "メーカー: スバル 型式: 3BA-ZD8", sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
        )
        let rawWeb = try await extractor.extractSpecification(
            from: "Subaru BRZ 3BA-ZD8", sourceKind: .webText, sourceURL: sourceURL, locale: enLocale
        )

        let ocrSuggestion = try XCTUnwrap(rawOCR)
        XCTAssertEqual(ocrSuggestion.sourceKind, .documentOCRLLM)
        XCTAssertNil(ocrSuggestion.sourceURL)
        XCTAssertEqual(ocrSuggestion.confidence, .medium)
        XCTAssertTrue(ocrSuggestion.requiresConfirmation)
        XCTAssertTrue(ocrSuggestion.isAIGenerated)
        XCTAssertEqual(ocrSuggestion.modelCode, "3BA-ZD8")

        let webSuggestion = try XCTUnwrap(rawWeb)
        XCTAssertEqual(webSuggestion.sourceKind, .webTextLLM)
        XCTAssertEqual(webSuggestion.sourceURL, sourceURL)
        XCTAssertTrue(webSuggestion.requiresConfirmation)
        XCTAssertTrue(webSuggestion.isAIGenerated)
    }

    /// 項目数に応じた `confidence` 算出境界（AI 1/2 項目・ルール 2/3 項目）を検証します。
    ///
    /// 責務: AI は 2 項目以上、ルールベースは 3 項目以上で `.medium` になる境界条件を確認します。
    func testConfidenceThresholdBoundaries() async throws {
        let aiOne = try await runWithLLMOutput(VehicleSpecificationExtractionOutput(name: "BRZ"))
        XCTAssertEqual(aiOne?.confidence, .low)

        let aiTwo = try await runWithLLMOutput(
            VehicleSpecificationExtractionOutput(manufacturer: "Subaru", name: "BRZ")
        )
        XCTAssertEqual(aiTwo?.confidence, .medium)

        let ruleExtractor = makeExtractor(client: nil)
        let ruleTwo = try await ruleExtractor.extractSpecification(
            from: "メーカー: スバル\n型式: 3BA-ZD8", sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
        )
        XCTAssertEqual(ruleTwo?.confidence, .low)
        XCTAssertEqual(ruleTwo?.isAIGenerated, false)

        let ruleThree = try await ruleExtractor.extractSpecification(
            from: "メーカー: スバル\n車種名: BRZ\n型式: 3BA-ZD8",
            sourceKind: .documentOCR,
            sourceURL: nil,
            locale: jaLocale
        )
        XCTAssertEqual(ruleThree?.confidence, .medium)
        XCTAssertEqual(ruleThree?.isAIGenerated, false)
    }

    /// タンク容量（`10.0...200.0`）とモデル年式（`1950...currentYear+2`）の境界値検証をテストします。
    ///
    /// 責務: 範囲内境界値が保持され、範囲外・`NaN`・無限大が破棄されることを確認します。
    func testOutputBoundaryValidationForTankCapacityAndModelYear() async throws {
        let minAccepted = try await runWithLLMOutput(
            VehicleSpecificationExtractionOutput(name: "Test", tankCapacityLiters: 10.0, modelYear: 1950)
        )
        XCTAssertEqual(minAccepted?.tankCapacityLiters, 10.0)
        XCTAssertEqual(minAccepted?.modelYear, 1950)

        let maxAccepted = try await runWithLLMOutput(
            VehicleSpecificationExtractionOutput(name: "Test", tankCapacityLiters: 200.0, modelYear: 2028)
        )
        XCTAssertEqual(maxAccepted?.tankCapacityLiters, 200.0)
        XCTAssertEqual(maxAccepted?.modelYear, 2028)

        let invalidNumbers: [(Double?, Int?)] = [(9.99, 1949), (200.01, 2029), (.nan, nil), (.infinity, nil)]
        for (tank, year) in invalidNumbers {
            let suggestion = try await runWithLLMOutput(
                VehicleSpecificationExtractionOutput(name: "ValidName", tankCapacityLiters: tank, modelYear: year)
            )
            XCTAssertEqual(suggestion?.name, "ValidName")
            XCTAssertNil(suggestion?.tankCapacityLiters)
            XCTAssertNil(suggestion?.modelYear)
        }
    }

    /// 出力文字列長上限（80 文字）・制御文字除去・enum の大文字小文字無視と重複排除を検証します。
    ///
    /// 責務: 不正な改行・不可視文字や過長文字列の無害化、未知/重複 enum 値の除外を確認します。
    func testOutputStringTruncationControlCharRemovalAndEnumParsing() async throws {
        let longName = String(repeating: "X", count: 100)
        let output = VehicleSpecificationExtractionOutput(
            manufacturer: "  Sub\u{200B}aru \n\t Motors ",
            name: longName,
            powertrainRawValue: "HYBRID",
            energySourceRawValues: ["GasolineRegular", "invalidSource", "gasolineregular", "ELECTRICITY"]
        )
        let rawSuggestion = try await runWithLLMOutput(output)
        let suggestion = try XCTUnwrap(rawSuggestion)

        XCTAssertEqual(suggestion.manufacturer, "Subaru Motors")
        XCTAssertEqual(suggestion.name?.count, FoundationModelsVehicleSpecExtractor.maximumFieldLength)
        XCTAssertEqual(suggestion.powertrain, .hybrid)
        XCTAssertEqual(suggestion.energySources, [.gasolineRegular, .electricity])
    }

    /// LLM 非利用・非対応ロケール・`nil`・空 DTO 返却・生成エラー時のルールベースフォールバックを検証します。
    ///
    /// 責務: いかなる非利用・空応答・エラー状態でもクラウド送信せず決定論的抽出へ切り替わることを確認します。
    func testFallbackToDeterministicRulesAcrossUnavailableEmptyAndErrorStates() async throws {
        let scenarios: [MockFoundationModelsVehicleSpecClient?] = [
            nil,
            MockFoundationModelsVehicleSpecClient(availability: .appleIntelligenceNotEnabled) { _, _ in
                XCTFail("Should not call extractSpecification when unavailable")
                return VehicleSpecificationExtractionOutput()
            },
            MockFoundationModelsVehicleSpecClient(availability: .available, supportedLocales: ["en_US"]) { _, _ in
                XCTFail("Should not call extractSpecification for unsupported locale")
                return VehicleSpecificationExtractionOutput()
            },
            MockFoundationModelsVehicleSpecClient { _, _ in VehicleSpecificationExtractionOutput() },
            MockFoundationModelsVehicleSpecClient { _, _ in throw FoundationModelsVehicleSpecClientError.assetsUnavailable },
            MockFoundationModelsVehicleSpecClient { _, _ in throw FoundationModelsVehicleSpecClientError.generationFailed },
        ]

        let sourceURL = try XCTUnwrap(URL(string: "https://example.com/spec"))
        for (index, client) in scenarios.enumerated() {
            let sourceKind: VehicleSpecificationTextSourceKind = index.isMultiple(of: 2) ? .documentOCR : .webText
            let expectedURL = sourceKind == .webText ? sourceURL : nil
            let rawSuggestion = try await makeExtractor(client: client).extractSpecification(
                from: "メーカー: トヨタ\n車種名: GR86\n型式: 3BA-ZN8",
                sourceKind: sourceKind,
                sourceURL: expectedURL,
                locale: jaLocale
            )
            let suggestion = try XCTUnwrap(rawSuggestion)
            XCTAssertFalse(suggestion.isAIGenerated)
            XCTAssertTrue(suggestion.requiresConfirmation)
            XCTAssertEqual(suggestion.sourceKind, sourceKind == .documentOCR ? .documentOCRRules : .webTextRules)
            XCTAssertEqual(suggestion.sourceURL, expectedURL)
            XCTAssertEqual(suggestion.manufacturer, "Toyota")
            XCTAssertEqual(suggestion.modelCode, "3BA-ZN8")
        }
    }

    /// 決定論的ルールによる日本語表記・和暦換算・燃料種別の抽出を検証します。
    ///
    /// 責務: 令和・平成の年式換算、日本語燃料/タンク表記、メーカー正規化を確認します。
    func testDeterministicRulesJapaneseExtractionAndWarekiConversion() async throws {
        let reiwaText = """
        メーカー: スバル
        車種名: BRZ S
        型式: 3BA-ZD8
        原動機の型式: FA24
        初度登録年月: 令和 4 年
        燃料の種類: 無鉛プレミアムガソリン
        燃料タンク容量: 50.0 ℓ
        """
        let rawReiwa = try await makeExtractor(client: nil).extractSpecification(
            from: reiwaText, sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
        )
        let reiwaSuggestion = try XCTUnwrap(rawReiwa)
        XCTAssertEqual(reiwaSuggestion.manufacturer, "Subaru")
        XCTAssertEqual(reiwaSuggestion.name, "BRZ S")
        XCTAssertEqual(reiwaSuggestion.modelCode, "3BA-ZD8")
        XCTAssertEqual(reiwaSuggestion.engineModel, "FA24")
        XCTAssertEqual(reiwaSuggestion.modelYear, 2022)
        XCTAssertEqual(reiwaSuggestion.tankCapacityLiters, 50.0)
        XCTAssertEqual(reiwaSuggestion.energySources, [.gasolinePremium])
        XCTAssertEqual(reiwaSuggestion.powertrain, .combustion)

        let heiseiText = "トヨタ アクア 型式: DAA-NHP10 初度登録: 平成 28 年 ハイブリッド レギュラーガソリン"
        let rawHeisei = try await makeExtractor(client: nil).extractSpecification(
            from: heiseiText, sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
        )
        let heiseiSuggestion = try XCTUnwrap(rawHeisei)
        XCTAssertEqual(heiseiSuggestion.manufacturer, "Toyota")
        XCTAssertEqual(heiseiSuggestion.modelYear, 2016)
        XCTAssertEqual(heiseiSuggestion.powertrain, .hybrid)
        XCTAssertEqual(heiseiSuggestion.energySources, [.gasolineRegular])
    }

    /// 決定論的ルールによる英語表記・ガロン換算・多様な動力/燃料区分の抽出を検証します。
    ///
    /// 責務: `gal` からリットル換算および PHEV / BEV / FCEV / ディーゼル等の判定を確認します。
    func testDeterministicRulesEnglishExtractionGallonsAndPowertrains() async throws {
        let usText = """
        Make: Mazda
        Vehicle Name: MX-5 Miata
        Model Code: 5BA-ND5RC
        Engine Code: P5-VP
        Model Year: 2023
        Fuel Tank Capacity: 11.9 gal
        Plug-in Hybrid Gasoline
        """
        let rawUS = try await makeExtractor(client: nil).extractSpecification(
            from: usText, sourceKind: .webText, sourceURL: nil, locale: enLocale
        )
        let usSuggestion = try XCTUnwrap(rawUS)
        XCTAssertEqual(usSuggestion.manufacturer, "Mazda")
        XCTAssertEqual(usSuggestion.name, "MX-5 Miata")
        XCTAssertEqual(usSuggestion.modelCode, "5BA-ND5RC")
        XCTAssertEqual(usSuggestion.engineModel, "P5-VP")
        XCTAssertEqual(usSuggestion.modelYear, 2023)
        XCTAssertEqual(usSuggestion.tankCapacityLiters, 45.0)
        XCTAssertEqual(usSuggestion.powertrain, .plugInHybrid)
        XCTAssertEqual(usSuggestion.energySources, [.gasoline])

        let rawBEV = try await makeExtractor(client: nil).extractSpecification(
            from: "Nissan BEV Electricity", sourceKind: .webText, sourceURL: nil, locale: enLocale
        )
        let bev = try XCTUnwrap(rawBEV)
        XCTAssertEqual(bev.powertrain, .batteryElectric)
        XCTAssertEqual(bev.energySources, [.electricity])

        let rawFCEV = try await makeExtractor(client: nil).extractSpecification(
            from: "Honda Fuel Cell Hydrogen Diesel LPG CNG", sourceKind: .webText, sourceURL: nil, locale: enLocale
        )
        let fcev = try XCTUnwrap(rawFCEV)
        XCTAssertEqual(fcev.powertrain, .fuelCell)
        XCTAssertEqual(fcev.energySources, [.diesel, .hydrogen, .lpg, .cng])
    }

    /// 純数字型式誤認抑止・8 文字エンジン型式抽出・和暦元年変換を検証します。
    ///
    /// 責務: `100-200` / `ISO-9001` / `OBD-II` 除外、`VR30DDTT` 抽出、`令和元年`/`平成元年` 換算を確認します。
    func testDeterministicRulesRejectsNumericModelCodesSupports8CharEngineAndGannen() async throws {
        let text = """
        メーカー: 日産
        参照規格: 100-200 ISO-9001 OBD-II
        エンジン型式: VR30DDTT
        初度登録年月: 令和元年
        """
        let rawFirst = try await makeExtractor(client: nil).extractSpecification(
            from: text, sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
        )
        let first = try XCTUnwrap(rawFirst)
        XCTAssertEqual(first.manufacturer, "Nissan")
        XCTAssertNil(first.modelCode)
        XCTAssertEqual(first.engineModel, "VR30DDTT")
        XCTAssertEqual(first.modelYear, 2019)

        let rawHeiseiGannen = try await makeExtractor(client: nil).extractSpecification(
            from: "スバル 年式: 平成元年 電気", sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
        )
        let heiseiGannen = try XCTUnwrap(rawHeiseiGannen)
        XCTAssertEqual(heiseiGannen.modelYear, 1989)
        XCTAssertEqual(heiseiGannen.powertrain, .batteryElectric)
    }

    /// 空白のみ・諸元なしの入力で `nil` が返ることを検証します。
    ///
    /// 責務: 有効な諸元が 1 つもないテキストから候補を捏造しないことを確認します。
    func testEmptyOrUnextractableInputReturnsNil() async throws {
        let extractor = makeExtractor(client: nil)
        let emptyResult = try await extractor.extractSpecification(
            from: "  \u{200B}\n\t  ", sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
        )
        XCTAssertNil(emptyResult)

        let unrelatedResult = try await extractor.extractSpecification(
            from: "本日の天気は晴れです。ドライブ日和。", sourceKind: .webText, sourceURL: nil, locale: jaLocale
        )
        XCTAssertNil(unrelatedResult)
    }

    /// `CancellationError` およびキャンセル済み状態での非キャンセル例外がフォールバックされず再送出されることを検証します。
    ///
    /// 責務: 直接キャンセル・事前キャンセル・LLM 失敗直前キャンセルのすべてで `CancellationError` が伝播することを確認します。
    func testCancellationErrorPropagatesWithoutFallback() async {
        let cancellingClient = MockFoundationModelsVehicleSpecClient { _, _ in throw CancellationError() }
        do {
            _ = try await makeExtractor(client: cancellingClient).extractSpecification(
                from: "Subaru BRZ 3BA-ZD8", sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
            )
            XCTFail("Expected CancellationError")
        } catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }

        let startedFlag = OSAllocatedUnfairLock(initialState: false)
        let delayedFailClient = MockFoundationModelsVehicleSpecClient { _, _ in
            startedFlag.withLock { $0 = true }
            while !Task.isCancelled { await Task.yield() }
            throw FoundationModelsVehicleSpecClientError.generationFailed
        }
        let extractor = makeExtractor(client: delayedFailClient)
        let cancelledDuringCall = Task {
            try await extractor.extractSpecification(
                from: "Subaru BRZ 3BA-ZD8", sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
            )
        }
        while !startedFlag.withLock({ $0 }) { await Task.yield() }
        cancelledDuringCall.cancel()
        do {
            _ = try await cancelledDuringCall.value
            XCTFail("Expected CancellationError when cancelled before client failure")
        } catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }

        let defaultExtractor = FoundationModelsVehicleSpecExtractor { Self.fixedCurrentYear }
        let preCancelledTask = Task {
            try await withTaskCancellationHandler {
                try await defaultExtractor.extractSpecification(
                    from: "Subaru BRZ", sourceKind: .documentOCR, sourceURL: nil, locale: jaLocale
                )
            } onCancel: {}
        }
        preCancelledTask.cancel()
        do {
            _ = try await preCancelledTask.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
    }

    /// テスト用 `FoundationModelsVehicleSpecExtractor` を固定年式で生成します。
    ///
    /// 責務: 年式範囲検証が現在年次に左右されない決定論的インスタンスを返します。
    private func makeExtractor(
        client: (any FoundationModelsVehicleSpecClient)?
    ) -> FoundationModelsVehicleSpecExtractor {
        FoundationModelsVehicleSpecExtractor(client: client) {
            Self.fixedCurrentYear
        }
    }

    /// 指定のモック出力を返す抽出処理を 1 回実行して候補を返します。
    ///
    /// 責務: 例外を握りつぶさず呼び出し元へ伝播し、出力境界検証テストの重複を削減します。
    private func runWithLLMOutput(
        _ output: VehicleSpecificationExtractionOutput
    ) async throws -> VehicleSpecificationSuggestion? {
        let client = MockFoundationModelsVehicleSpecClient { _, _ in output }
        return try await makeExtractor(client: client).extractSpecification(
            from: "Sample Vehicle Spec",
            sourceKind: .documentOCR,
            sourceURL: nil,
            locale: jaLocale
        )
    }
}
