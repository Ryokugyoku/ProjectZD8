import XCTest
@testable import ProjectZD8

/// `VehicleLookupQueryPIIFilter` による PII 除去と車種・型式トークン保持を検証します。
final class VehicleLookupQueryPIIFilterTests: XCTestCase {
    /// 17 桁 VIN・メールアドレス・各種電話番号が除去されることを確認します。
    ///
    /// 責務: 欧米・国内電話番号、メール、17 桁 VIN（大小文字・混在）を取り除くことを検証します。
    func testRemovesVINEmailAndPhoneNumbers() {
        let cases: [(input: String, expected: String)] = [
            ("JF1ZD8A10N9000123 SUBARU BRZ", "SUBARU BRZ"),
            ("subaru brz 1hgcm82633a004352", "subaru brz"),
            ("owner.test+zd8@example.co.jp GR86", "GR86"),
            ("+81-90-1234-5678 Toyota GR86", "Toyota GR86"),
            ("090-1234-5678 FA24", "FA24"),
            ("03 1234 5678 SUBARU", "SUBARU"),
            ("09012345678 3BA-ZD8", "3BA-ZD8"),
            ("(555) 123-4567 BRZ", "BRZ")
        ]
        for item in cases {
            XCTAssertEqual(
                VehicleLookupQueryPIIFilter.sanitize(item.input),
                item.expected,
                "入力: \(item.input)"
            )
        }
    }

    /// 日本ナンバープレートおよび日本車台番号が除去されることを確認します。
    ///
    /// 責務: 全角空白・中黒・分類番号アルファベット付きナンバーと `型式-連番` 車台番号を除去することを検証します。
    func testRemovesJapaneseLicensePlatesAndChassisNumbers() {
        let cases: [(input: String, expected: String)] = [
            ("品川 300 あ 12-34 SUBARU BRZ", "SUBARU BRZ"),
            ("横浜 500 わ ・・12 Toyota GR86", "Toyota GR86"),
            ("名古屋330あ1234 ZN8", "ZN8"),
            ("大阪　500A　ほ　12-34 BRZ", "BRZ"),
            ("ZD8-012345 SUBARU BRZ", "SUBARU BRZ"),
            ("E-BNR32-012345 Skyline GT-R", "Skyline GT-R"),
            ("3BA-ZD8-012345 FA24", "FA24")
        ]
        for item in cases {
            XCTAssertEqual(
                VehicleLookupQueryPIIFilter.sanitize(item.input),
                item.expected,
                "入力: \(item.input)"
            )
        }
    }

    /// 通常の車名・型式・エンジン型式が誤削除されずに保持されることを確認します。
    ///
    /// 責務: `3BA-ZD8`, `DBA-ZN6`, `ZN8`, `E-BNR32` 等の車両型式がそのまま残ることを検証します。
    func testPreservesVehicleNamesAndModelCodes() {
        let preservedQueries = [
            "SUBARU BRZ 3BA-ZD8",
            "DBA-ZN6",
            "Toyota GR86 ZN8",
            "E-BNR32",
            "4BA-VAB FA24",
            "NISSAN SKYLINE BNR32"
        ]
        for query in preservedQueries {
            XCTAssertEqual(
                VehicleLookupQueryPIIFilter.sanitize(query),
                query,
                "車両型式が保持されるべき: \(query)"
            )
        }

        let onlyPII = "JF1ZD8A10N9000123 品川 300 あ 12-34 ZD8-012345 user@example.com 090-1234-5678"
        XCTAssertEqual(VehicleLookupQueryPIIFilter.sanitize(onlyPII), "")
    }
}
