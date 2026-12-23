import Foundation
import XCTest
@testable import ProjectZD8

/// `VehicleDocumentPIIFilter` の各種 PII 除去・車両諸元保持・単一フィールドサニタイズを検証します。
final class VehicleDocumentPIIFilterTests: XCTestCase {
    private let filter = VehicleDocumentPIIFilter()

    /// 日本車台番号のシリアル部のみマスクし、車両型式コードは保持することを検証します。
    ///
    /// 責務: `ZD8-012345` 等の車台番号と `3BA-ZD8` / `DBA-ZN6` / `ZAA-ZE1` 等の型式を正しく区別します。
    func testChassisSerialMaskingPreservesModelCodes() {
        let input = """
        車台番号: ZD8-012345
        旧型式車台: DBA-ZN6-012345 / ZN6-123456
        型式: 3BA-ZD8
        比較型式: DBA-ZN6, ZAA-ZE1, 5BA-ND5RC, 6BA-FL5
        原動機の型式: FA24
        """

        let result = filter.sanitize(input)

        XCTAssertTrue(result.contains("ZD8-[REDACTED_SERIAL]"))
        XCTAssertTrue(result.contains("DBA-ZN6-[REDACTED_SERIAL]"))
        XCTAssertTrue(result.contains("ZN6-[REDACTED_SERIAL]"))
        XCTAssertFalse(result.contains("012345"))
        XCTAssertFalse(result.contains("123456"))
        XCTAssertTrue(result.contains("3BA-ZD8"))
        XCTAssertTrue(result.contains("DBA-ZN6"))
        XCTAssertTrue(result.contains("ZAA-ZE1"))
        XCTAssertTrue(result.contains("5BA-ND5RC"))
        XCTAssertTrue(result.contains("6BA-FL5"))
        XCTAssertTrue(result.contains("FA24"))
    }

    /// 17 桁 VIN のマスクと `I`/`O`/`Q` を含む非 VIN 文字列の誤爆回避を検証します。
    ///
    /// 責務: 有効形式の 17 桁 VIN を除去し、URL パス隣接や非 VIN 英数字列を誤マスクしないことを確認します。
    func testVINMaskingAndBoundaryRules() {
        let input = """
        VIN: JF1ZD8A10N9001234
        VIN2: 1HGCM82633A004352
        SlashHyphenVIN: VIN/1FA6P8CF5H5300001-OK
        NonVINWithO: ABCDEFGHIJKLMNOPQ
        AlphaOnly17: MANUFACTURERSPECS
        URLPathVIN: https://example.com/vehicles/JM1NDAD70H0123456
        """

        let result = filter.sanitize(input)

        XCTAssertFalse(result.contains("JF1ZD8A10N9001234"))
        XCTAssertFalse(result.contains("1HGCM82633A004352"))
        XCTAssertFalse(result.contains("1FA6P8CF5H5300001"))
        XCTAssertFalse(result.contains("JM1NDAD70H0123456"))
        XCTAssertTrue(result.contains("[REDACTED_VIN]"))
        XCTAssertTrue(result.contains("ABCDEFGHIJKLMNOPQ"))
        XCTAssertTrue(result.contains("MANUFACTURERSPECS"))
        XCTAssertTrue(result.contains("https://example.com/vehicles/[REDACTED_VIN]"))
    }

    /// 日本・米国・英国の郵便番号、電話番号、メールアドレスが除去されることを検証します。
    ///
    /// 責務: 各国の郵便番号書式・国際電話・国内固定/携帯・メールアドレスの網羅的マスクを確認します。
    func testPostalPhoneAndEmailMasking() {
        let input = """
        〒150-0001 / 160-0023
        US: CA 90210 / ZIP 90210-1234
        UK: SW1A 1AA / EC1A 1BB
        TelJP: 03-1234-5678 / 045(123)4567 / 09012345678
        TelIntl: +81-90-1234-5678 / +44 20 7946 0958 / (415) 555-0199
        Contact: driver.test+zd8@example.co.jp
        """

        let result = filter.sanitize(input)

        XCTAssertFalse(result.contains("150-0001"))
        XCTAssertFalse(result.contains("160-0023"))
        XCTAssertFalse(result.contains("90210"))
        XCTAssertFalse(result.contains("90210-1234"))
        XCTAssertFalse(result.contains("SW1A 1AA"))
        XCTAssertFalse(result.contains("EC1A 1BB"))
        XCTAssertFalse(result.contains("03-1234-5678"))
        XCTAssertFalse(result.contains("045(123)4567"))
        XCTAssertFalse(result.contains("09012345678"))
        XCTAssertFalse(result.contains("+81-90-1234-5678"))
        XCTAssertFalse(result.contains("7946 0958"))
        XCTAssertFalse(result.contains("555-0199"))
        XCTAssertFalse(result.contains("driver.test+zd8@example.co.jp"))
        XCTAssertTrue(result.contains("[REDACTED_POSTAL]"))
        XCTAssertTrue(result.contains("[REDACTED_PHONE]"))
        XCTAssertTrue(result.contains("[REDACTED_EMAIL]"))
    }

    /// 日本・英国・仏伊・ドイツ形式のナンバープレートが除去されることを検証します。
    ///
    /// 責務: 複数国の車両登録番号パターンをマスクしつつ諸元数値は維持します。
    func testLicensePlateMaskingAcrossCountries() {
        let input = """
        JP1: 品川 300 あ 12-34
        JP2: 横浜 330 さ ・123
        JP3: 練馬 500 ま 1234
        UK: AB12 CDE
        FR: AB-123-CD
        DE: M-AB 1234 / B-XY 123E
        燃料タンク容量: 50.0 L
        """

        let result = filter.sanitize(input)

        XCTAssertFalse(result.contains("12-34"))
        XCTAssertFalse(result.contains("・123"))
        XCTAssertFalse(result.contains("1234"))
        XCTAssertFalse(result.contains("AB12 CDE"))
        XCTAssertFalse(result.contains("AB-123-CD"))
        XCTAssertFalse(result.contains("M-AB 1234"))
        XCTAssertFalse(result.contains("B-XY 123E"))
        XCTAssertTrue(result.contains("[REDACTED_PLATE]"))
        XCTAssertTrue(result.contains("50.0 L"))
    }

    /// 日本車検証フィクスチャで所有者・使用者・住所が除去され、諸元情報が保持されることを検証します。
    ///
    /// 責務: 実書式に近い日本語ラベル行を含む書類 OCR から PII を排除し諸元を残します。
    func testJapaneseShakenFixture() {
        let fixture = """
        自動車検査証
        自動車登録番号又は車両番号: 品川 330 つ 56-78
        初度登録年月: 令和 4 年 5 月
        車名: スバル
        型式: 3BA-ZD8
        車台番号: ZD8-004321
        原動機の型式: FA24
        総排気量: 2.38L
        燃料の種類: ガソリン
        所有者の氏名又は名称: 山田 太郎
        所有者の住所: 東京都渋谷区道玄坂1-2-3
        使用者の氏名: 佐藤 花子
        使用の本拠の位置: 神奈川県横浜市西区1-1
        タンク容量: 50 L
        """

        let result = filter.sanitize(fixture)

        XCTAssertFalse(result.contains("山田"))
        XCTAssertFalse(result.contains("道玄坂"))
        XCTAssertFalse(result.contains("佐藤"))
        XCTAssertFalse(result.contains("横浜市"))
        XCTAssertFalse(result.contains("56-78"))
        XCTAssertFalse(result.contains("004321"))
        XCTAssertTrue(result.contains("スバル"))
        XCTAssertTrue(result.contains("3BA-ZD8"))
        XCTAssertTrue(result.contains("FA24"))
        XCTAssertTrue(result.contains("2.38L"))
        XCTAssertTrue(result.contains("50 L"))
    }

    /// 北米・欧州の登録証フィクスチャで個人情報ラベル行と識別子が除去され諸元が残ることを検証します。
    ///
    /// 責務: 英語系ラベル（Owner/Holder/Address/Plate/VRM）および多国書式への耐性を確認します。
    func testNorthAmericanAndEuropeanRegistrationFixtures() {
        let usFixture = """
        STATE VEHICLE REGISTRATION
        Registered Owner: John Doe
        Mailing Address: 742 Evergreen Terrace, CA 90210
        License Plate No.: 8ABC123
        VIN: JF1ZD8A10N9001234
        Make: Subaru
        Model: BRZ
        Year: 2022
        Fuel: Gasoline
        Fuel Tank Capacity: 13.2 gal
        """
        let euFixture = """
        V5C REGISTRATION CERTIFICATE
        Registered Keeper: Jane Smith
        Address: 10 Downing Street, London SW1A 2AA
        VRM: YC23 ABC
        Engine Number: FA24
        Cylinder Capacity: 2387 cc
        """

        let usSanitized = filter.sanitize(usFixture)
        let euSanitized = filter.sanitize(euFixture)

        XCTAssertFalse(usSanitized.contains("John Doe"))
        XCTAssertFalse(usSanitized.contains("Evergreen"))
        XCTAssertFalse(usSanitized.contains("8ABC123"))
        XCTAssertFalse(usSanitized.contains("JF1ZD8A10N9001234"))
        XCTAssertTrue(usSanitized.contains("Make: Subaru"))
        XCTAssertTrue(usSanitized.contains("Model: BRZ"))
        XCTAssertTrue(usSanitized.contains("13.2 gal"))

        XCTAssertFalse(euSanitized.contains("Jane Smith"))
        XCTAssertFalse(euSanitized.contains("Downing"))
        XCTAssertFalse(euSanitized.contains("YC23 ABC"))
        XCTAssertTrue(euSanitized.contains("Engine Number: FA24"))
        XCTAssertTrue(euSanitized.contains("2387 cc"))
    }

    /// `sanitizeField(_:)` が改行・タブ・連続空白を正規化しつつ PII をマスクすることを検証します。
    ///
    /// 責務: LLM 出力等の単一文字列フィールドに対する後段サニタイズ動作を確認します。
    func testSanitizeFieldNormalizesWhitespaceAndMasksPII() {
        let raw = "  Subaru\t\nBRZ   owner@example.com  \r\n  "
        let sanitized = filter.sanitizeField(raw)
        XCTAssertEqual(sanitized, "Subaru BRZ [REDACTED_EMAIL]")
    }

    /// 改行分離 PII ラベル直後行・車台番号表記（空白混入含む）・拡張分類番号プレートの除去を検証します。
    ///
    /// 責務: 値なしラベル単独行の次行置換、車検証スペック行の保護、車台番号と型式の識別を確認します。
    func testStandaloneMultilinePIILabelsAndChassisVariants() {
        let multilineInput = """
        所有者の氏名
        山田 花子
        住所:
        東京都港区芝公園1-2-3
        Owner:
        型式: 3BA-ZD8
        Address
        10 Downing Street
        所有者

        型式: 3BA-ZD8
        所有者の氏名
        住所:
        東京都港区六本木1-2-3
        車台番号
        ZD8 012345
        車台番号: ZN6 - 654321
        Chassis No.: ABC-9876543
        ナンバー1: 品川 3AA あ 12-34
        ナンバー2: 練馬 5C0 ま ・123
        """

        let result = filter.sanitize(multilineInput)

        XCTAssertFalse(result.contains("山田 花子"))
        XCTAssertFalse(result.contains("芝公園"))
        XCTAssertFalse(result.contains("10 Downing Street"))
        XCTAssertFalse(result.contains("六本木"))
        XCTAssertFalse(result.contains("012345"))
        XCTAssertFalse(result.contains("654321"))
        XCTAssertFalse(result.contains("9876543"))
        XCTAssertFalse(result.contains("3AA"))
        XCTAssertFalse(result.contains("5C0"))
        XCTAssertTrue(result.contains("型式: 3BA-ZD8"))
        XCTAssertTrue(result.contains("[REDACTED_PII]"))
        XCTAssertTrue(result.contains("[REDACTED_SERIAL]"))
        XCTAssertTrue(result.contains("[REDACTED_PLATE]"))
    }

    /// フィルタ単体での不可視文字除去と全角英数字・全角ハイフン正規化による PII 除去・型式保持を検証します。
    ///
    /// 責務: ゼロ幅文字・Soft Hyphen・Unicode Tags・全角表記を用いた検出回避を防ぎ、カタカナ・長音記号・全角型式を保持します。
    func testInvisibleAndFullwidthPIINormalization() {
        let invisiblePII = "dri\u{200B}ver\u{00AD}@ex\u{E0041}ample.com "
            + "JF1\u{200C}ZD8A10\u{00AD}N9001234 090\u{200D}1234\u{FEFF}5678"
        let invisibleSanitized = filter.sanitize(invisiblePII)
        XCTAssertFalse(invisibleSanitized.contains("driver"))
        XCTAssertFalse(invisibleSanitized.contains("JF1ZD8A10N9001234"))
        XCTAssertFalse(invisibleSanitized.contains("09012345678"))
        XCTAssertTrue(invisibleSanitized.contains("[REDACTED_EMAIL]"))
        XCTAssertTrue(invisibleSanitized.contains("[REDACTED_VIN]"))
        XCTAssertTrue(invisibleSanitized.contains("[REDACTED_PHONE]"))

        let fullwidth = """
        メーカー：スバル／スーパー
        型式：３ＢＡ－ＺＤ８
        ＶＩＮ：ＪＦ１ＺＤ８Ａ１０Ｎ９００１２３４
        車台番号：ＺＤ８－０１２３４５
        郵便：〒１５０－０００１
        電話：０９０－１２３４－５６７８
        """
        let fullwidthSanitized = filter.sanitize(fullwidth)
        XCTAssertTrue(fullwidthSanitized.contains("スバル/スーパー"))
        XCTAssertTrue(fullwidthSanitized.contains("3BA-ZD8"))
        XCTAssertFalse(fullwidthSanitized.contains("JF1ZD8A10N9001234"))
        XCTAssertFalse(fullwidthSanitized.contains("012345"))
        XCTAssertFalse(fullwidthSanitized.contains("150-0001"))
        XCTAssertFalse(fullwidthSanitized.contains("090-1234-5678"))
        XCTAssertTrue(fullwidthSanitized.contains("[REDACTED_VIN]"))
        XCTAssertTrue(fullwidthSanitized.contains("[REDACTED_SERIAL]"))
        XCTAssertTrue(fullwidthSanitized.contains("[REDACTED_POSTAL]"))
        XCTAssertTrue(fullwidthSanitized.contains("[REDACTED_PHONE]"))
    }

    /// 複数行住所（最大 4 行）と区切り欠落・純数字車台番号のマスクを検証します。
    ///
    /// 責務: 4 行住所の完全除去と 5 行目以降の非破壊、および区切り欠落・純数字シリアルの除去を確認します。
    func testMultilineAddressAndConcatenatedChassisMasking() {
        let input = """
        住所:
        東京都港区
        芝公園1-2-3
        パークビル5F
        501号室
        残存一般行
        型式: 3BA-ZD8
        車台番号: ZD8012345
        車台番号: 3BA-ZD8012345
        車台番号: 1234567
        """

        let result = filter.sanitize(input)

        XCTAssertFalse(result.contains("東京都港区"))
        XCTAssertFalse(result.contains("芝公園"))
        XCTAssertFalse(result.contains("パークビル"))
        XCTAssertFalse(result.contains("501号室"))
        XCTAssertTrue(result.contains("残存一般行"))
        XCTAssertTrue(result.contains("型式: 3BA-ZD8"))
        XCTAssertFalse(result.contains("012345"))
        XCTAssertFalse(result.contains("1234567"))
        XCTAssertTrue(result.contains("3BA-ZD8-[REDACTED_SERIAL]"))
    }

    /// Unicode 行区切り（`U+2028`）および段落区切り（`U+2029`）が改行へ正規化され PII 除去と型式保持が両立することを検証します。
    ///
    /// 責務: 非 ASCII 改行文字を用いた単独ラベル後続行や行境界のすり抜けを防ぎ、型式行を非破壊で残すことを確認します。
    func testLineSeparatorAndParagraphSeparatorNormalization() {
        let standaloneLabelInput = "所有者の氏名:\u{2028}山田 太郎\u{2029}型式: 3BA-ZD8"
        let standaloneResult = filter.sanitize(standaloneLabelInput)
        XCTAssertFalse(standaloneResult.contains("山田 太郎"))
        XCTAssertFalse(standaloneResult.contains("\u{2028}"))
        XCTAssertFalse(standaloneResult.contains("\u{2029}"))
        XCTAssertTrue(standaloneResult.contains("[REDACTED_PII]"))
        XCTAssertTrue(standaloneResult.contains("型式: 3BA-ZD8"))

        let inlineLabelInput = "所有者の氏名: 山田 太郎\u{2028}住所: 東京都港区\u{2029}車名: スバル BRZ"
        let inlineResult = filter.sanitize(inlineLabelInput)
        XCTAssertEqual(
            inlineResult,
            "所有者の氏名: [REDACTED_PII]\n住所: [REDACTED_PII]\n車名: スバル BRZ"
        )
    }
}
