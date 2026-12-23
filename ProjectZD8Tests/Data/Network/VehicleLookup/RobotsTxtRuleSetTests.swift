import XCTest
@testable import ProjectZD8

/// `RobotsTxtRuleSet` の RFC 9309 解析・UA グループ選択・最長一致・ワイルドカード・パーセント正規化を検証します。
final class RobotsTxtRuleSetTests: XCTestCase {
    /// 明示 User-Agent グループが `*` グループより優先され、複数一致グループが結合されることを確認します。
    ///
    /// 責務: `*` より明示 UA（製品トークン単位・`/version` 除去・大小非区別）が優先されることを検証します。
    func testSpecificUserAgentOverridesWildcardAndMergesMatchingGroups() throws {
        let content = """
        User-agent: *
        Disallow: /

        User-agent: RevTorqueInsight
        Disallow: /private/

        User-agent: revtorqueinsight
        Allow: /private/public-note
        """
        let rules = RobotsTxtRuleSet(content: content)

        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/vehicles"), userAgent: "RevTorqueInsight/1.0"))
        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/private/secret"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/private/public-note"), userAgent: "RevTorqueInsight/2.0"))
        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/vehicles"), userAgent: "OtherBot"))
    }

    /// 連続する `User-agent:` 行が単一グループにまとまり、グループ間のコメント・空行・他ディレクティブを正しく扱うことを確認します。
    ///
    /// 責務: 複数 UA の共有ルール・BOM・CRLF・CR・コメント除去・ディレクティブ大小非区別・`Sitemap:` の扱いを検証します。
    func testConsecutiveUserAgentsCommentsWhitespaceAndCaseInsensitivity() throws {
        let content = "\u{FEFF}# leading comment\r\n"
            + "uSeR-aGeNt: FirstBot # inline comment\r"
            + "User-agent: RevTorqueInsight\n"
            + "Sitemap: https://example.com/sitemap.xml\n"
            + "dIsAlLoW: /admin/ # comment\n"
            + "aLlOw: /admin/help\n"
            + "Crawl-delay: 5\n"
            + "User-agent: *\n"
            + "Disallow: /all\n"
            + "InvalidLineWithoutColon\n"
            + ": emptyDirective\n"

        let rules = RobotsTxtRuleSet(content: content)

        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/admin/panel"), userAgent: "FirstBot"))
        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/admin/panel"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/admin/help"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/all"), userAgent: "RevTorqueInsight"))
        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/all"), userAgent: "UnknownBot"))
    }

    /// `Allow` と `Disallow` の最長一致・同長時 `Allow` 優先・空 `Disallow:`・空 UA フォールバックを検証します。
    ///
    /// 責務: 同長ルールが記載順序に依存せず `Allow` 優先となること、空 UA の `*` 適用、明示 UA の空 `Disallow:` 全許可を確認します。
    func testLongestMatchAllowWinsTieAndEmptyDisallow() throws {
        let content = """
        User-agent: *
        Disallow: /docs/
        Allow: /docs/public/
        Disallow: /docs/public/secret
        Disallow: /exact
        Allow: /exact
        Allow: /tie
        Disallow: /tie
        """
        let rules = RobotsTxtRuleSet(content: content)

        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/docs/intro"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/docs/public/guide"), userAgent: "RevTorqueInsight"))
        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/docs/public/secret/1"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/exact"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/tie"), userAgent: "RevTorqueInsight"))

        let wildcardRules = RobotsTxtRuleSet(content: "User-agent: *\nDisallow: /blocked\n")
        XCTAssertFalse(wildcardRules.isAllowed(url: try makeURL("https://example.com/blocked"), userAgent: ""))
        XCTAssertTrue(wildcardRules.isAllowed(url: try makeURL("https://example.com/allowed"), userAgent: ""))

        let overrideContent = """
        User-agent: *
        Disallow: /

        User-agent: RevTorqueInsight
        Disallow:
        """
        let overrideRules = RobotsTxtRuleSet(content: overrideContent)
        XCTAssertTrue(overrideRules.isAllowed(url: try makeURL("https://example.com/anything"), userAgent: "RevTorqueInsight"))
        XCTAssertFalse(overrideRules.isAllowed(url: try makeURL("https://example.com/anything"), userAgent: "OtherBot"))
    }

    /// `*` ワイルドカード・`$` 末尾アンカー・クエリ一致・空パスの `/` 正規化を検証します。
    ///
    /// 責務: 多重ワイルドカード（バックトラッキング爆発なし）と `$` 末尾一致の境界を確認します。
    func testWildcardsEndAnchorAndQueryMatching() throws {
        let content = """
        User-agent: *
        Disallow: /*.json$
        Disallow: /search?*session=
        Allow: /api/*.json$
        Disallow: /a*b*c*d
        """
        let rules = RobotsTxtRuleSet(content: content)

        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/data/spec.json"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/data/spec.json?v=1"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/api/v1.json"), userAgent: "RevTorqueInsight"))
        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/search?q=brz&session=123"), userAgent: "RevTorqueInsight"))
        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/axxbyyyczzzd"), userAgent: "RevTorqueInsight"))

        let rootDisallow = RobotsTxtRuleSet(content: "User-agent: *\nDisallow: /$\n")
        XCTAssertFalse(rootDisallow.isAllowed(url: try makeURL("https://example.com"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rootDisallow.isAllowed(url: try makeURL("https://example.com/sub"), userAgent: "RevTorqueInsight"))
    }

    /// パーセントエンコード正規化（未予約文字デコード・予約および非 ASCII の大文字 `%XX` 化）を検証します。
    ///
    /// 責務: `%7E` と `~`、`%2f` と `%2F`、日本語 UTF-8 バイトが一致して評価されることを確認します。
    func testPercentEncodingNormalization() throws {
        XCTAssertEqual(RobotsTxtRuleSet.normalizePercentEncoding("/~user/%7eprofile/%2f%3a/%ZZ"), "/~user/~profile/%2F%3A/%ZZ")
        XCTAssertEqual(RobotsTxtRuleSet.normalizePercentEncoding("/車"), "/%E8%BB%8A")

        let content = """
        User-agent: *
        Disallow: /%7eprivate/%2fpath
        Disallow: /車
        """
        let rules = RobotsTxtRuleSet(content: content)

        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/~private/%2Fpath/info"), userAgent: "RevTorqueInsight"))
        XCTAssertFalse(rules.isAllowed(url: try makeURL("https://example.com/%E8%BB%8A"), userAgent: "RevTorqueInsight"))
        XCTAssertTrue(rules.isAllowed(url: try makeURL("https://example.com/~public/info"), userAgent: "RevTorqueInsight"))
    }

    /// テスト用 URL を安全に生成します。
    private func makeURL(_ raw: String) throws -> URL {
        try XCTUnwrap(URL(string: raw))
    }
}
