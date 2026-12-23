import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleSpecificationLookupPresentation` のフォーム初期化・検索可否・表示整形・URL 種別判定を検証します。
final class VehicleSpecificationLookupPresentationTests: XCTestCase {
    /// `LookupTab` の全ケース・ID・ローカライズキーを検証します。
    ///
    /// 責務: タブ順序と翻訳キーの対応を固定します。
    func testLookupTabCasesAndKeys() {
        let tabs = VehicleSpecificationLookupPresentation.LookupTab.allCases
        XCTAssertEqual(tabs, [.catalog, .documentOCR, .browserAssist])
        XCTAssertEqual(tabs.map(\.id), ["catalog", "documentOCR", "browserAssist"])
        XCTAssertEqual(VehicleSpecificationLookupPresentation.LookupTab.catalog.labelKey, "garage.spec_lookup.tab.catalog")
        XCTAssertEqual(VehicleSpecificationLookupPresentation.LookupTab.documentOCR.labelKey, "garage.spec_lookup.tab.ocr")
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.LookupTab.browserAssist.labelKey,
            "garage.spec_lookup.tab.browser_assist"
        )
    }

    /// `CatalogSearchForm` の初期値引き継ぎ・検索可否境界・年式パース・安全クエリ生成を検証します。
    ///
    /// 責務: ドラフト引き継ぎ、空白のみの検索抑止、無効年式の `nil` 化、`allowVINTransmission == false` 強制を確認します。
    func testCatalogSearchFormInitializationValidationAndQueryConstruction() {
        let emptyForm = VehicleSpecificationLookupPresentation.CatalogSearchForm(from: nil)
        XCTAssertEqual(emptyForm.manufacturer, "")
        XCTAssertEqual(emptyForm.name, "")
        XCTAssertEqual(emptyForm.modelCode, "")
        XCTAssertEqual(emptyForm.modelYearText, "")
        XCTAssertEqual(emptyForm.vin, "")
        XCTAssertFalse(emptyForm.canSearch)

        var whitespaceForm = emptyForm
        whitespaceForm.manufacturer = "   \n  "
        whitespaceForm.name = "\t"
        XCTAssertFalse(whitespaceForm.canSearch)

        let profile = VehicleProfile(
            vin: "JF1ZD8A0000000001",
            name: "BRZ",
            manufacturer: "Subaru",
            modelYear: 2024,
            modelCode: "3BA-ZD8"
        )
        var filledForm = VehicleSpecificationLookupPresentation.CatalogSearchForm(from: profile)
        XCTAssertEqual(filledForm.manufacturer, "Subaru")
        XCTAssertEqual(filledForm.name, "BRZ")
        XCTAssertEqual(filledForm.modelCode, "3BA-ZD8")
        XCTAssertEqual(filledForm.modelYearText, "2024")
        XCTAssertEqual(filledForm.vin, "JF1ZD8A0000000001")
        XCTAssertTrue(filledForm.canSearch)

        filledForm.manufacturer = "  Subaru  "
        filledForm.name = "   "
        filledForm.modelCode = " ZD8 "
        filledForm.modelYearText = " 2023 "
        filledForm.vin = "  JF1ZD8A0000000001  "
        let locale = Locale(identifier: "ja_JP")
        let query = filledForm.makeQuery(locale: locale)
        XCTAssertEqual(query.manufacturer, "Subaru")
        XCTAssertNil(query.name)
        XCTAssertEqual(query.modelCode, "ZD8")
        XCTAssertEqual(query.modelYear, 2023)
        XCTAssertEqual(query.vin, "JF1ZD8A0000000001")
        XCTAssertEqual(query.locale, locale)
        XCTAssertFalse(query.allowVINTransmission)

        filledForm.modelYearText = "　２０２４　"
        XCTAssertEqual(filledForm.makeQuery(locale: locale).modelYear, 2024)

        filledForm.modelYearText = "not-a-year"
        XCTAssertNil(filledForm.makeQuery(locale: locale).modelYear)

        let yearOnlyProfile = VehicleProfile(vin: "", name: "", modelYear: nil, modelCode: nil)
        var yearOnlyForm = VehicleSpecificationLookupPresentation.CatalogSearchForm(from: yearOnlyProfile)
        XCTAssertFalse(yearOnlyForm.canSearch)
        yearOnlyForm.modelYearText = "2025"
        XCTAssertTrue(yearOnlyForm.canSearch)
    }

    /// 信頼度ラベルキーと進行中フェーズステータスキーの全分岐を検証します。
    ///
    /// 責務: `.idle` が `nil` を返し、他の各ケースが対応する翻訳キーへ変換されることを確認します。
    func testConfidenceAndPhaseStatusKeys() {
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.confidenceLabelKey(for: .high),
            "garage.spec_lookup.confidence.high"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.confidenceLabelKey(for: .medium),
            "garage.spec_lookup.confidence.medium"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.confidenceLabelKey(for: .low),
            "garage.spec_lookup.confidence.low"
        )

        XCTAssertNil(VehicleSpecificationLookupPresentation.phaseStatusKey(for: .idle))
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.phaseStatusKey(for: .searchingCatalog),
            "garage.spec_lookup.status.searching_catalog"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.phaseStatusKey(for: .searchingNHTSAVIN),
            "garage.spec_lookup.status.searching_nhtsa"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.phaseStatusKey(for: .fetchingWebPage),
            "garage.spec_lookup.status.fetching_web"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.phaseStatusKey(for: .runningOCR),
            "garage.spec_lookup.status.running_ocr"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.phaseStatusKey(for: .extractingSpecification),
            "garage.spec_lookup.status.extracting"
        )
    }

    /// 候補見出し・候補概要・採用件数集計のフォーマット規則を検証します。
    ///
    /// 責務: 空値フォールバック、型式括弧付与、補足項目の中点区切り、空項目時 `nil`、整数/小数タンク表示を確認します。
    func testSuggestionHeadlineSummaryAndAdoptedCount() {
        let locale = Locale(identifier: "en_US")
        let full = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            name: "BRZ",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            powertrain: .combustion,
            tankCapacityLiters: 50.0,
            modelYear: 2024,
            sourceKind: .offlineCatalog,
            confidence: .high
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.suggestionHeadline(for: full, locale: locale),
            "Subaru BRZ (3BA-ZD8)"
        )
        let fullSummary = VehicleSpecificationLookupPresentation.suggestionSummary(for: full, locale: locale)
        XCTAssertNotNil(fullSummary)
        XCTAssertTrue(fullSummary?.contains("FA24 • 2024 • ") == true)
        XCTAssertTrue(fullSummary?.hasSuffix(" • 50 L") == true)

        let codeOnly = VehicleSpecificationSuggestion(modelCode: "ZN8", sourceKind: .offlineCatalog, confidence: .medium)
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.suggestionHeadline(for: codeOnly, locale: locale),
            "ZN8"
        )
        XCTAssertNil(VehicleSpecificationLookupPresentation.suggestionSummary(for: codeOnly, locale: locale))

        let empty = VehicleSpecificationSuggestion(
            manufacturer: "   ",
            name: "",
            modelCode: " ",
            tankCapacityLiters: 45.5,
            sourceKind: .vinDecoded,
            confidence: .low
        )
        let untitled = VehicleSpecificationLookupPresentation.suggestionHeadline(for: empty, locale: locale)
        XCTAssertFalse(untitled.isEmpty)
        XCTAssertNotEqual(untitled, " ")
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.suggestionSummary(for: empty, locale: locale),
            "45.5 L"
        )

        let preview = VehicleSpecificationDiffPreview(
            currentProfile: VehicleProfile(vin: "", name: "BRZ", modelYear: 2023),
            suggestion: full
        )
        XCTAssertEqual(VehicleSpecificationLookupPresentation.adoptedCount(in: preview), 4)
        XCTAssertEqual(VehicleSpecificationLookupPresentation.adoptedCount(in: preview.deselectingAll()), 0)
        XCTAssertEqual(VehicleSpecificationLookupPresentation.adoptedCount(in: preview.selectingAll()), 5)
    }

    /// 差分プレビュー項目の型別フォーマット結果を検証します。
    ///
    /// 責務: 任意文字列の `verbatim` 返却、エネルギー源空配列時の `"—"`、小数タンク容量整形、年式変換を確認します。
    func testFormattedFieldValueForAllFieldValueCases() {
        let locale = Locale(identifier: "ja_JP")

        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.formattedFieldValue(.text("garage.raw_key"), locale: locale),
            "garage.raw_key"
        )
        let powertrainText = VehicleSpecificationLookupPresentation.formattedFieldValue(
            .powertrain(.batteryElectric),
            locale: locale
        )
        XCTAssertFalse(powertrainText.isEmpty)

        let multiEnergy = VehicleSpecificationLookupPresentation.formattedFieldValue(
            .energySources([.gasolinePremium, .electricity]),
            locale: locale
        )
        XCTAssertTrue(multiEnergy.contains(" / "))

        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.formattedFieldValue(.energySources([]), locale: locale),
            "—"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.formattedFieldValue(.tankCapacityLiters(50.0), locale: locale),
            "50 L"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.formattedFieldValue(.tankCapacityLiters(45.56), locale: locale),
            "45.6 L"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.formattedFieldValue(
                .tankCapacityLiters(45.56),
                locale: Locale(identifier: "es_ES")
            ),
            "45,6 L"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.formattedFieldValue(.modelYear(2025), locale: locale),
            "2025"
        )
    }

    /// 書類 URL の種別判定が実ファイルの `UTType` と拡張子フォールバックの両方を正しく識別することを検証します。
    ///
    /// 責務: PDF・各種画像拡張子が対応種別へ判定され、非対応ファイルと拡張子なし URL が `nil` になることを確認します。
    func testDocumentKindResolvesRealFilesAndExtensionFallbacks() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfURL = tempDir.appendingPathComponent("cert.pdf")
        let pngURL = tempDir.appendingPathComponent("photo.png")
        let txtURL = tempDir.appendingPathComponent("notes.txt")
        try Data("%PDF-1.4".utf8).write(to: pdfURL)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: pngURL)
        try Data("hello".utf8).write(to: txtURL)

        XCTAssertEqual(VehicleSpecificationLookupPresentation.documentKind(for: pdfURL), .pdf)
        XCTAssertEqual(VehicleSpecificationLookupPresentation.documentKind(for: pngURL), .image)
        XCTAssertNil(VehicleSpecificationLookupPresentation.documentKind(for: txtURL))

        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.documentKind(for: URL(fileURLWithPath: "/nonexistent/doc.PDF")),
            .pdf
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.documentKind(for: URL(fileURLWithPath: "/nonexistent/scan.heic")),
            .image
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.documentKind(for: URL(fileURLWithPath: "/nonexistent/scan.jpg")),
            .image
        )
        XCTAssertNil(
            VehicleSpecificationLookupPresentation.documentKind(for: URL(fileURLWithPath: "/nonexistent/archive.zip"))
        )
        XCTAssertNil(
            VehicleSpecificationLookupPresentation.documentKind(for: URL(fileURLWithPath: "/nonexistent/noext"))
        )
    }

    /// 出典ラベルキー 6 種別と HTTPS ガード URL 検証を網羅します。
    ///
    /// 責務: `sourceLabelKey(for:)` と `validatedSourceURL(_:)` の全境界値を確認します。
    func testSourceLabelKeysAndValidatedSourceURL() {
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.sourceLabelKey(for: .offlineCatalog),
            "garage.spec_lookup.source.offline_catalog"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.sourceLabelKey(for: .vinDecoded),
            "garage.spec_lookup.source.vin_decoded"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.sourceLabelKey(for: .documentOCRLLM),
            "garage.spec_lookup.source.document_ocr_llm"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.sourceLabelKey(for: .documentOCRRules),
            "garage.spec_lookup.source.document_ocr_rules"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.sourceLabelKey(for: .webTextLLM),
            "garage.spec_lookup.source.web_text_llm"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.sourceLabelKey(for: .webTextRules),
            "garage.spec_lookup.source.web_text_rules"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.sourceLabelKey(for: .nhtsaVPIC),
            "garage.spec_lookup.source.nhtsa_vpic"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.sourceLabelKey(for: .wikidata),
            "garage.spec_lookup.source.wikidata"
        )
        XCTAssertEqual(
            VehicleSpecificationLookupPresentation.sourceLabelKey(for: .wikipedia),
            "garage.spec_lookup.source.wikipedia"
        )

        let httpsURL = URL(string: "https://example.com/spec")
        let explicit443URL = URL(string: "https://example.com:443/spec")
        XCTAssertEqual(VehicleSpecificationLookupPresentation.validatedSourceURL(httpsURL), httpsURL)
        XCTAssertEqual(VehicleSpecificationLookupPresentation.validatedSourceURL(explicit443URL), explicit443URL)
        XCTAssertNil(VehicleSpecificationLookupPresentation.validatedSourceURL(URL(string: "http://example.com/spec")))
        XCTAssertNil(VehicleSpecificationLookupPresentation.validatedSourceURL(URL(string: "https://user:pass@example.com/spec")))
        XCTAssertNil(VehicleSpecificationLookupPresentation.validatedSourceURL(URL(string: "https://user@example.com/spec")))
        XCTAssertNil(VehicleSpecificationLookupPresentation.validatedSourceURL(URL(string: "https://example.com:8443/spec")))
        XCTAssertNil(VehicleSpecificationLookupPresentation.validatedSourceURL(URL(string: "javascript:alert(1)")))
        XCTAssertNil(VehicleSpecificationLookupPresentation.validatedSourceURL(URL(string: "https://")))
        XCTAssertNil(VehicleSpecificationLookupPresentation.validatedSourceURL(nil))
    }
}
