import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleSpecificationBrowserAssistSupport` のフォーム初期化・検索 URL 構築・HTTPS 検証を検証します。
final class VehicleSpecificationBrowserAssistSupportTests: XCTestCase {
    /// プロフィールからの検索キーワード生成時に VIN が絶対に含まれないことを検証します。
    ///
    /// 責務: メーカー・車種・型式・年式のみを連結し、VIN を除外することを確認します。
    func testDefaultSearchKeywordExcludesVIN() {
        let profile = VehicleProfile(
            vin: "JF1ZD8A10NG000001",
            name: "BRZ",
            manufacturer: "Subaru",
            modelYear: 2024,
            modelCode: "3BA-ZD8"
        )
        let keyword = VehicleSpecificationBrowserAssistSupport.defaultSearchKeyword(from: profile)
        XCTAssertEqual(keyword, "Subaru BRZ 3BA-ZD8 2024")
        XCTAssertFalse(keyword.contains("JF1ZD8A10NG000001"))

        let form = VehicleSpecificationBrowserAssistSupport.Form(from: profile)
        XCTAssertEqual(form.searchOrURLText, "Subaru BRZ 3BA-ZD8 2024")
        XCTAssertFalse(form.canExtractFromURL)
        XCTAssertFalse(form.canExtractFromPastedText)
    }

    /// フォームの抽出ボタン活性条件（空白トリム判定）を検証します。
    ///
    /// 責務: 空白・改行のみの入力では抽出ボタンが非活性になることを確認します。
    func testFormExtractionReadinessChecks() {
        var form = VehicleSpecificationBrowserAssistSupport.Form(from: nil)
        form.pageURLText = "  \n "
        form.pastedText = "\t "
        XCTAssertFalse(form.canExtractFromURL)
        XCTAssertFalse(form.canExtractFromPastedText)

        form.pageURLText = "https://example.com/specs"
        form.pastedText = "FA24 235 PS"
        XCTAssertTrue(form.canExtractFromURL)
        XCTAssertTrue(form.canExtractFromPastedText)
    }

    /// キーワード入力・プロフィールフォールバック・HTTPS 直接 URL・危険スキーム拒否を検証します。
    ///
    /// 責務: 安全な HTTPS URL のみを構築または許可し、非 HTTPS や空クエリを拒否することを確認します。
    func testResolveBrowserLaunchTargetAllBranches() {
        let profile = VehicleProfile(
            vin: "JF1ZD8A10NG000001",
            name: "BRZ",
            manufacturer: "Subaru",
            modelYear: 2024,
            modelCode: "3BA-ZD8"
        )

        if case let .url(searchURL) = VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
            input: "   ",
            fallbackProfile: profile
        ) {
            XCTAssertEqual(searchURL.scheme, "https")
            XCTAssertEqual(searchURL.host, "www.google.com")
            XCTAssertEqual(searchURL.path, "/search")
            let query = URLComponents(url: searchURL, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "q" })?.value
            XCTAssertEqual(query, "Subaru BRZ 3BA-ZD8 2024")
            XCTAssertFalse(searchURL.absoluteString.contains("JF1ZD8A10NG000001"))
        } else {
            XCTFail("プロフィールフォールバックで検索 URL が生成されるべきです")
        }

        if case let .url(customKeywordURL) = VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
            input: "Toyota GR86 specs",
            fallbackProfile: profile
        ) {
            let query = URLComponents(url: customKeywordURL, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "q" })?.value
            XCTAssertEqual(query, "Toyota GR86 specs")
        } else {
            XCTFail("カスタムキーワードで検索 URL が生成されるべきです")
        }

        let validDirectURL = URL(string: "https://www.subaru.jp/brz/brz/spec/")!
        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
                input: "  https://www.subaru.jp/brz/brz/spec/ ",
                fallbackProfile: profile
            ),
            .url(validDirectURL)
        )

        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
                input: "http://example.com/spec",
                fallbackProfile: profile
            ),
            .invalidURL
        )
        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
                input: "javascript:alert(1)",
                fallbackProfile: profile
            ),
            .invalidURL
        )
        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
                input: "https://user:pass@example.com/spec",
                fallbackProfile: profile
            ),
            .invalidURL
        )
        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
                input: "https://example.com:8443/spec",
                fallbackProfile: profile
            ),
            .invalidURL
        )
        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.resolveBrowserLaunchTarget(
                input: "   ",
                fallbackProfile: VehicleProfile(vin: "JF1ZD8A10NG000001", name: "")
            ),
            .emptyQuery
        )
    }

    /// URL 貼付文字列の正規化でトリム・先頭非空要素採用が行われることを検証します。
    ///
    /// 責務: 単一 URL のトリム、先頭空白スキップ、複数有効 URL 時の先頭採用を確認します。
    func testNormalizedPastedURLTrimsAndPicksFirstNonEmpty() {
        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.normalizedPastedURL(
                from: [" \n https://www.subaru.jp/brz/spec/ \t\n "]
            ),
            "https://www.subaru.jp/brz/spec/"
        )

        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.normalizedPastedURL(
                from: ["", "  \n\t ", " https://example.com/first ", "https://example.com/second"]
            ),
            "https://example.com/first"
        )

        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.normalizedPastedURL(
                from: [" https://example.com/one ", " https://example.com/two "]
            ),
            "https://example.com/one"
        )
    }

    /// URL 貼付文字列の正規化で空配列・空白のみ配列に対し `nil` が返ることを検証します。
    ///
    /// 責務: 無効な貼付入力時に既存入力を上書きしないための `nil` 返却を確認します。
    func testNormalizedPastedURLReturnsNilForEmptyOrWhitespace() {
        XCTAssertNil(VehicleSpecificationBrowserAssistSupport.normalizedPastedURL(from: []))
        XCTAssertNil(
            VehicleSpecificationBrowserAssistSupport.normalizedPastedURL(
                from: ["", " ", "\n\t\r "]
            )
        )
    }

    /// テキスト貼付文字列の正規化でトリム・空要素除外・改行結合が行われることを検証します。
    ///
    /// 責務: 単一文字列のトリムと、複数文字列から空要素を除いた `\n` 結合を確認します。
    func testNormalizedPastedTextTrimsAndJoinsNonEmptyLines() {
        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.normalizedPastedText(
                from: [" \n FA24 235 PS \t "]
            ),
            "FA24 235 PS"
        )

        XCTAssertEqual(
            VehicleSpecificationBrowserAssistSupport.normalizedPastedText(
                from: ["", "  FA24 2.4L  ", " \n\t ", "\n235 PS / 7000 rpm\n", "  "]
            ),
            "FA24 2.4L\n235 PS / 7000 rpm"
        )
    }

    /// テキスト貼付文字列の正規化で空配列・全要素空白時に `nil` が返ることを検証します。
    ///
    /// 責務: 有効テキストが存在しない場合に `nil` を返すことを確認します。
    func testNormalizedPastedTextReturnsNilForEmptyOrWhitespace() {
        XCTAssertNil(VehicleSpecificationBrowserAssistSupport.normalizedPastedText(from: []))
        XCTAssertNil(
            VehicleSpecificationBrowserAssistSupport.normalizedPastedText(
                from: ["", "   ", "\n\t "]
            )
        )
    }
}
