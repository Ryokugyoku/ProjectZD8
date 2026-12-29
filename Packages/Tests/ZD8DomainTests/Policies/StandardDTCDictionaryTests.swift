import Foundation
import XCTest
@testable import ZD8Domain

/// `StandardDTCDictionary` のバンドル読込・フォールバック・安全表現準拠を検証します。
final class StandardDTCDictionaryTests: XCTestCase {
    private let safetyValidator = SessionAnalysisSafetyValidator()

    /// `Bundle.module` から標準 DTC 辞書 210 件がロードされ、すべて有効かつ昇順であることを検証します。
    ///
    /// 責務: 実リソースのロード成功、210 件収録、標準領域整合、および空文言の不在を確認します。
    func testLoadsBundledDictionaryEntries() {
        let dictionary = StandardDTCDictionary.shared

        XCTAssertTrue(dictionary.isDictionaryLoaded)
        XCTAssertEqual(dictionary.entryCount, 210)
        XCTAssertEqual(dictionary.allEntries.count, 210)

        let codes = dictionary.allEntries.map(\.code)
        XCTAssertEqual(codes, codes.sorted())

        for entry in dictionary.allEntries {
            XCTAssertTrue(
                DiagnosticTroubleCodeDecoderPolicy.isStandardSAEJ2012(code: entry.code),
                "非標準コードが辞書に混入しています: \(entry.code)"
            )
            XCTAssertEqual(DiagnosticTroubleCodeDecoderPolicy.system(of: entry.code), entry.system)
            XCTAssertFalse(entry.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(entry.inspectionHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    /// 登録済み標準コード（空白・小文字含む）に対して辞書解説が引当されることを検証します。
    ///
    /// 責務: 代表コードの検索結果と `DiagnosticTroubleCode` オーバーロードの一致を確認します。
    func testResolvesRegisteredStandardCodeExplanations() throws {
        let dictionary = StandardDTCDictionary()

        let entry = try XCTUnwrap(dictionary.entry(for: "  p0301 \n"))
        XCTAssertEqual(entry.code, "P0301")
        XCTAssertEqual(entry.system, .powertrain)

        let explanation = dictionary.explanation(for: "p0301")
        XCTAssertEqual(explanation.code, "P0301")
        XCTAssertEqual(explanation.system, .powertrain)
        XCTAssertFalse(explanation.isManufacturerSpecific)
        XCTAssertEqual(explanation.summaryText, entry.summary)
        XCTAssertEqual(explanation.inspectionHintText, entry.inspectionHint)

        let dtc = try XCTUnwrap(
            DiagnosticTroubleCodeDecoderPolicy.decode(highByte: 0x03, lowByte: 0x01, kind: .confirmed)
        )
        XCTAssertEqual(dictionary.explanation(for: dtc), explanation)
    }

    /// メーカー固有・予約領域コードでは辞書引当や推測を行わず、専門確認推奨案内を返すことを検証します。
    ///
    /// 責務: `P1`/`P30-33`/`P3A-3F`/`C1`/`B1`/`U1` で `isManufacturerSpecific == true` が返ることを確認します。
    func testReturnsManufacturerSpecificFallbackWithoutGuessing() throws {
        let dictionary = StandardDTCDictionary.shared
        let nonStandardCodes = ["P1123", "P3000", "P3A00", "C1234", "B1001", "U1100"]

        for code in nonStandardCodes {
            XCTAssertNil(dictionary.entry(for: code), "メーカー固有コード \(code) は辞書引当しないこと")
            let explanation = dictionary.explanation(for: code)
            XCTAssertEqual(explanation.code, code)
            XCTAssertTrue(explanation.isManufacturerSpecific)
            XCTAssertTrue(explanation.summaryText.contains("メーカー固有"))
            XCTAssertTrue(explanation.inspectionHintText.contains("ディーラー・整備工場"))
        }

        let dtc = try XCTUnwrap(
            DiagnosticTroubleCodeDecoderPolicy.decode(highByte: 0x11, lowByte: 0x23, kind: .confirmed)
        )
        let dtcExplanation = dictionary.explanation(for: dtc)
        XCTAssertTrue(dtcExplanation.isManufacturerSpecific)
        XCTAssertEqual(dtcExplanation.system, .powertrain)
    }

    /// 未収録の標準汎用コードに対して系統区分付きフォールバック解説を返すことを検証します。
    ///
    /// 責務: 標準汎用領域だが辞書未登録のコードで `isManufacturerSpecific == false` かつ系統名称が含まれることを確認します。
    func testReturnsUnlistedStandardFallbackWithSystemName() {
        let dictionary = StandardDTCDictionary.shared

        let cases: [(code: String, expectedSystem: DiagnosticTroubleCodeSystem, expectedLabel: String)] = [
            ("P0FEE", .powertrain, "パワートレイン系（P）"),
            ("P3500", .powertrain, "パワートレイン系（P）"),
            ("C0FEE", .chassis, "シャシー系（C）"),
            ("B0FEE", .body, "ボディ系（B）"),
            ("U0FEE", .network, "ネットワーク通信系（U）")
        ]

        for item in cases {
            XCTAssertNil(dictionary.entry(for: item.code))
            let explanation = dictionary.explanation(for: item.code)
            XCTAssertEqual(explanation.code, item.code)
            XCTAssertEqual(explanation.system, item.expectedSystem)
            XCTAssertFalse(explanation.isManufacturerSpecific)
            XCTAssertTrue(explanation.summaryText.contains(item.expectedLabel))
            XCTAssertTrue(explanation.summaryText.contains("辞書未収録"))
        }
    }

    /// リソース欠損・不正 JSON・非標準混入データでもクラッシュせず安全にフォールバックすることを検証します。
    ///
    /// 責務: バンドル未検出・壊れた JSON 時の `isDictionaryLoaded == false` と、登録時の非標準/系統不一致除外を確認します。
    func testHandlesMissingResourceMalformedJSONAndInvalidEntriesSafely() {
        let missing = StandardDTCDictionary(
            bundle: .main,
            resourceName: "NonExistentDTCDictionaryResource",
            resourceExtension: "json"
        )
        XCTAssertFalse(missing.isDictionaryLoaded)
        XCTAssertEqual(missing.entryCount, 0)
        XCTAssertFalse(missing.explanation(for: "P0301").isManufacturerSpecific)

        let brokenJSON = StandardDTCDictionary(jsonData: Data("{\"broken\":".utf8))
        XCTAssertFalse(brokenJSON.isDictionaryLoaded)
        XCTAssertEqual(brokenJSON.entryCount, 0)

        let mixed = StandardDTCDictionary(entries: [
            StandardDTCDictionary.Entry(
                code: "p0301",
                system: .powertrain,
                summary: "シリンダ1失火の検知",
                inspectionHint: "点火系・燃料系および圧縮状態の確認目安となるコードです。"
            ),
            StandardDTCDictionary.Entry(
                code: "P1123",
                system: .powertrain,
                summary: "メーカー固有コード",
                inspectionHint: "除外されるべき"
            ),
            StandardDTCDictionary.Entry(
                code: "C0035",
                system: .powertrain,
                summary: "系統不一致",
                inspectionHint: "除外されるべき"
            )
        ])
        XCTAssertTrue(mixed.isDictionaryLoaded)
        XCTAssertEqual(mixed.entryCount, 1)
        XCTAssertNotNil(mixed.entry(for: "P0301"))
        XCTAssertNil(mixed.entry(for: "P1123"))
        XCTAssertNil(mixed.entry(for: "C0035"))
    }

    /// 辞書全 210 件・フォールバック表現・DTC 定型文言が `SessionAnalysisSafetyValidator` を違反 0 件で通過することを検証します。
    ///
    /// 責務: 禁止表現（断定故障診断・修理処方・残存寿命・ヘルス割合・健全ベースライン）が含まれないことを全量保証します。
    func testAllDictionaryEntriesAndDiagnosticTemplatesPassSafetyValidator() {
        let dictionary = StandardDTCDictionary.shared
        let entryTexts = dictionary.allEntries.flatMap { [$0.summary, $0.inspectionHint] }
        let entryValidation = safetyValidator.validateAll(entryTexts)
        XCTAssertEqual(entryValidation, .valid, "辞書エントリに禁止表現が含まれています: \(entryValidation)")

        let fallbackSamples = [
            dictionary.explanation(for: "P1123"),
            dictionary.explanation(for: "P0FEE"),
            dictionary.explanation(for: "C0FEE"),
            dictionary.explanation(for: "B0FEE"),
            dictionary.explanation(for: "U0FEE")
        ]
        let fallbackTexts = fallbackSamples.flatMap { [$0.summaryText, $0.inspectionHintText] }
        XCTAssertEqual(safetyValidator.validateAll(fallbackTexts), .valid)

        let diagnosticUITemplates = [
            "故障コードは返されませんでした（確定 0 件応答）",
            "No diagnostic trouble codes were returned (confirmed 0 codes).",
            "本機能は ECU が応答した故障コードおよびフリーズフレームの参考表示です。運転や整備の最終判断は車両取扱説明書・整備工場・ディーラーの確認を優先してください。",
            "This screen displays diagnostic trouble codes and freeze frame values reported by the ECU for reference. " +
                "Consult qualified service documentation or a dealer before taking action.",
            "ECU から応答が返されませんでした（NO DATA）",
            "車両メーカー固有のコードです。車両メーカー資料やディーラー・整備工場での確認が推奨されます。"
        ]
        XCTAssertEqual(safetyValidator.validateAll(diagnosticUITemplates), .valid)
    }
}
