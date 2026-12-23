import XCTest
@testable import ProjectZD8

/// `HTMLVisibleTextExtractor` の非表示ブロック除去・コメント除去・エンティティ復元・空白正規化を検証します。
final class HTMLVisibleTextExtractorTests: XCTestCase {
    /// `<script>`, `<style>`, `<noscript>` ブロックが大文字小文字・属性・改行を含め除去されることを確認します。
    ///
    /// 責務: 可視本文以外の非表示タグ内部が抽出結果に一切混入しないことを検証します。
    func testRemovesScriptStyleAndNoscriptBlocks() {
        let html = """
        <html>
          <head>
            <STYLE type="text/css">
              body { color: red; }
            </style>
            <script async src="app.js">
              const secret = "do-not-show";
            </SCRIPT>
          </head>
          <body>
            <NOSCRIPT>Enable JS</noscript>
            <p>SUBARU BRZ ZD8</p>
          </body>
        </html>
        """
        let extracted = HTMLVisibleTextExtractor.extract(from: html)
        XCTAssertEqual(extracted, "SUBARU BRZ ZD8")
    }

    /// 未閉じの `<script>`, `<style>`, `<noscript>` および未閉じコメントが本文に漏れないことを確認します。
    ///
    /// 責務: 壊れた HTML でも非表示コンテンツが末尾まで除去されることを検証します。
    func testRemovesUnclosedHiddenBlocksAndUnclosedComments() {
        let unclosedScript = "<p>Visible</p><script>alert(1); rest of file"
        XCTAssertEqual(HTMLVisibleTextExtractor.extract(from: unclosedScript), "Visible")

        let unclosedStyle = "<p>Before</p><style>.a { color: #000;"
        XCTAssertEqual(HTMLVisibleTextExtractor.extract(from: unclosedStyle), "Before")

        let unclosedComment = "<p>Shown</p><!-- hidden tail"
        XCTAssertEqual(HTMLVisibleTextExtractor.extract(from: unclosedComment), "Shown")
    }

    /// コメント内の `<script>` 等が後続本文を誤削除しないことを確認します。
    ///
    /// 責務: `<!-- <script> -->` のようなコメント除去が後続の可視テキストを巻き込まないことを検証します。
    func testCommentContainingScriptTagDoesNotDeleteFollowingBody() {
        let html = """
        <div>Header</div>
        <!-- <script> commented out -->
        <p>FA24 Horizontal Opposed Engine</p>
        <!-- multi
             line <style> -->
        <p>2.4L NA</p>
        """
        let extracted = HTMLVisibleTextExtractor.extract(from: html)
        XCTAssertEqual(extracted, "Header\nFA24 Horizontal Opposed Engine\n2.4L NA")
    }

    /// 名前付き・10 進・16 進エンティティが 1 パスでデコードされ、二重デコードされないことを確認します。
    ///
    /// 責務: 主要エンティティ・数値文字参照・無効参照（`&#0;` 等）の境界動作を検証します。
    func testDecodesNamedAndNumericEntitiesWithoutDoubleDecoding() {
        let html = "<p>&amp; &lt;tag&gt; &quot;q&quot; &apos;a&apos; &nbsp; &#65; &#x42; &#X3042; &amp;lt; &#0; &#99999999;</p>"
        let extracted = HTMLVisibleTextExtractor.extract(from: html)
        XCTAssertEqual(extracted, "& <tag> \"q\" 'a' A B あ &lt; &#0; &#99999999;")
    }

    /// ブロックタグ改行変換・インラインタグ除去・空白正規化・空入力を確認します。
    ///
    /// 責務: NBSP・CRLF・連続空白・空行の圧縮と空入力時の空文字返却を検証します。
    func testTagStrippingAndWhitespaceNormalization() {
        XCTAssertEqual(HTMLVisibleTextExtractor.extract(from: ""), "")

        let html = "  <section>  <span>Toyota</span>   <b>GR86</b>\t\t\r\n"
            + "<br>\u{00A0}<p>  ZN8\u{00A0}\u{00A0}Spec </p>  </section>\r  "
        let extracted = HTMLVisibleTextExtractor.extract(from: html)
        XCTAssertEqual(extracted, "Toyota GR86\nZN8 Spec")

        let plain = "  line1\t\tword  \r\n\r\n  line2\u{00A0}end  \r"
        XCTAssertEqual(HTMLVisibleTextExtractor.normalizeWhitespace(in: plain), "line1 word\nline2 end")
    }
}
