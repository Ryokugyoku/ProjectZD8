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
}
