import XCTest
@testable import ProjectZD8

/// 標準整備カタログの共通の項目と作業の型の項目(§4.3)を検証します。
final class MaintenanceStandardCatalogCommonFieldTests: XCTestCase {
    private let catalog = MaintenanceStandardCatalog.catalog

    /// 項目の一覧を `ID -> 種類の文字列` の辞書にします。ID の重複は別途検出します。
    private func describe(_ fields: [MaintenanceFieldDefinition]) -> [String: String] {
        Dictionary(fields.map { ($0.id.rawValue, $0.kind.testDescription) }, uniquingKeysWith: { first, _ in first })
    }

    /// 共通の項目は manufacturer・product_name・part_number の text 3件で、すべて任意です。
    ///
    /// 責務: `commonFields` の ID・種類・必須でないことを確認します。
    func testCommonFieldsAreManufacturerProductNamePartNumber() {
        let fields = catalog.commonFields

        XCTAssertEqual(fields.count, 3)
        XCTAssertEqual(describe(fields), ["manufacturer": "text", "product_name": "text", "part_number": "text"])
        XCTAssertTrue(fields.allSatisfy { !$0.isRequired })
    }

    /// 部品交換・修理の項目は 理由・出どころ・外した部品の扱い です。
    ///
    /// 責務: partReplacement の項目 ID と選択肢 ID を確認します。
    func testPartReplacementFields() {
        XCTAssertEqual(describe(catalog.workTypeFields(for: .partReplacement)), [
            "replacement_reason": "choice:failure,preventive,upgrade",
            "part_source": "choice:aftermarket_new,genuine_new,handmade,rebuilt,used",
            "removed_part_disposition": "choice:core_returned,discarded,kept,sold"
        ])
    }

    /// ユニット載せ替えの項目が §4.3 どおりです。
    ///
    /// 責務: unitSwap の項目 ID と種類(km の単位を含む)を確認します。
    func testUnitSwapFields() {
        XCTAssertEqual(describe(catalog.workTypeFields(for: .unitSwap)), [
            "part_source": "choice:aftermarket_new,genuine_new,handmade,rebuilt,used",
            "unit_model_code": "text", "serial_number": "text", "unit_mileage": "number:km",
            "core_returned": "flag", "transplanted_parts": "text", "break_in_distance": "number:km"
        ])
    }

    /// 点検・取付・不具合対応の項目が §4.3 どおりです。
    ///
    /// 責務: inspection・installation・troubleshooting の項目を確認します。
    func testInspectionInstallationTroubleshootingFields() {
        XCTAssertEqual(describe(catalog.workTypeFields(for: .inspection)),
                       ["inspection_verdict": "choice:caution,good,replace"])
        XCTAssertEqual(describe(catalog.workTypeFields(for: .installation)),
                       ["mount_position": "text", "settings": "text", "original_part_note": "text"])
        XCTAssertEqual(describe(catalog.workTypeFields(for: .troubleshooting)),
                       ["symptom": "text", "occurrence_condition": "text", "suspected_cause": "text"])
    }

    /// 定期交換とオーバーホールの項目は空です。
    ///
    /// 責務: 項目を足さない型が空配列を返すことを確認します。
    func testPeriodicReplacementAndOverhaulHaveNoFields() {
        XCTAssertEqual(catalog.workTypeFields(for: .periodicReplacement), [])
        XCTAssertEqual(catalog.workTypeFields(for: .overhaul), [])
    }

    /// 作業の型の項目はすべて任意で、項目 ID が型の中で重ならず、複数の型で使う ID は同じ定義です。
    ///
    /// 責務: 必須でないこと、型内の ID 一意、共有 ID の定義の一致を確認します。
    func testWorkTypeFieldsAreOptionalUniqueAndShareDefinitions() {
        var definitions: [String: MaintenanceFieldDefinition] = [:]
        for type in MaintenanceWorkType.allCases {
            let fields = catalog.workTypeFields(for: type)
            XCTAssertEqual(Set(fields.map(\.id)).count, fields.count, "\(type) 内で項目 ID が重複")
            for field in fields {
                XCTAssertFalse(field.isRequired, "\(type) の \(field.id.rawValue) が必須")
                if let known = definitions[field.id.rawValue] {
                    XCTAssertEqual(known, field, "\(field.id.rawValue) の定義が型ごとに異なる")
                }
                definitions[field.id.rawValue] = field
            }
        }
    }
}
