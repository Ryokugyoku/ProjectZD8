"""swift_imports.py の字句解析および import 抽出ロジックを検証する単体テスト。"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tests_support  # noqa: E402, F401

from architecture_tests.model import SwiftImport  # noqa: E402
from architecture_tests.swift_imports import extract_swift_imports  # noqa: E402


class TestSwiftImports(unittest.TestCase):
    """Swift import パーサーの正常系・偽陽性回避・境界値を検証する。"""

    def test_basic_submodule_and_kind_imports(self) -> None:
        """責務: 基本 import、サブモジュール、各種別キーワード付き import のモジュール名と行番号を検証する。"""
        source = "\n".join(
            [
                "import Foundation",
                "import Foo.Bar.Baz",
                "import typealias ModA.Alias",
                "import struct ModB.MyStruct",
                "import class ModC.MyClass",
                "import enum ModD.MyEnum",
                "import protocol ModE.MyProto",
                "import let ModF.constant",
                "import var ModG.variable",
                "import func ModH.helper",
                "import operator ModI.+",
                "import `SwiftUI`",
            ]
        )
        expected = [
            SwiftImport("Foundation", 1),
            SwiftImport("Foo", 2),
            SwiftImport("ModA", 3),
            SwiftImport("ModB", 4),
            SwiftImport("ModC", 5),
            SwiftImport("ModD", 6),
            SwiftImport("ModE", 7),
            SwiftImport("ModF", 8),
            SwiftImport("ModG", 9),
            SwiftImport("ModH", 10),
            SwiftImport("ModI", 11),
            SwiftImport("SwiftUI", 12),
        ]
        self.assertEqual(extract_swift_imports(source), expected)

    def test_modifiers_attributes_and_multiline_declarations(self) -> None:
        """責務: 修飾子・引数付き属性・改行挟み・セミコロン区切りからの import 抽出を検証する。"""
        source = "\n".join(
            [
                "@testable import ZD8Domain",
                "@_exported import Combine",
                "@preconcurrency import CoreBluetooth",
                "@_implementationOnly import SQLite3",
                "@_spi(Internal) public import GRDB",
                "internal import Foundation",
                "private import SwiftData",
                "fileprivate import UIKit",
                "package import AppKit",
                "@available(*, deprecated)",
                "import Charts",
                "let x = 1; import PhotosUI // trailing comment",
                "import Foundation; import SwiftUI",
            ]
        )
        expected = [
            SwiftImport("ZD8Domain", 1),
            SwiftImport("Combine", 2),
            SwiftImport("CoreBluetooth", 3),
            SwiftImport("SQLite3", 4),
            SwiftImport("GRDB", 5),
            SwiftImport("Foundation", 6),
            SwiftImport("SwiftData", 7),
            SwiftImport("UIKit", 8),
            SwiftImport("AppKit", 9),
            SwiftImport("Charts", 11),
            SwiftImport("PhotosUI", 12),
            SwiftImport("Foundation", 13),
            SwiftImport("SwiftUI", 13),
        ]
        self.assertEqual(extract_swift_imports(source), expected)

    def test_comments_and_nested_block_comments(self) -> None:
        """責務: 単一行コメント・ネストしたブロックコメント・直後の同一行 import を検証する。"""
        source = "\n".join(
            [
                "// import SwiftUI",
                "/* import GRDB */",
                "/* outer /* import SwiftData */ import CloudKit */",
                "/* note */ import Foundation",
                "/*",
                "  import UIKit",
                "*/",
                "import Observation",
            ]
        )
        expected = [
            SwiftImport("Foundation", 4),
            SwiftImport("Observation", 8),
        ]
        self.assertEqual(extract_swift_imports(source), expected)

    def test_strings_multiline_raw_and_interpolations(self) -> None:
        """責務: 通常文字列・複数行文字列・Raw 文字列・補間式内の import 誤抽出防止を検証する。"""
        source = "\n".join(
            [
                'let s1 = "import SwiftUI"',
                'let s2 = "escaped \\" import GRDB"',
                'let s3 = """',
                "import SwiftData",
                "\\",
                '""',
                'import CloudKit',
                '"""',
                'let s4 = #"import UIKit and "quotes" and \\(fake)"#',
                'let s5 = ##"import AppKit \\#(notInterp) \\##(realInterp(")") /* ) */ // )\n) import Charts"##',
                'let s6 = "\\(1 + (2 * 3)) import PhotosUI"',
                'let s7 = "\\(`)` + /* comment */ 1) import Security"',
                'let s8 = #"""',
                'import CryptoKit',
                '\\',
                'import WeatherKit',
                '"""#',
                'let s9 = "\\(#"a) import CoreLocation"#)"',
                r'let s10 = #"escaped quote \#"# import WatchKit"#',
                "import Foundation // eof comment without newline",
            ]
        )
        expected = [SwiftImport("Foundation", 21)]
        self.assertEqual(extract_swift_imports(source), expected)

    def test_preprocessor_directives_and_multiline_comment_across_directive(self) -> None:
        """責務: #if ディレクティブ行のスキップと、行跨ぎブロックコメント直後の import 抽出を検証する。"""
        source = "\n".join(
            [
                "#if os(iOS)",
                "import UIKit",
                "#elseif os(macOS)",
                "import AppKit",
                "#else",
                "import Foundation",
                "#endif",
                '#warning("import SwiftUI")',
                "#if DEBUG /* spanning",
                "comment */ import Charts",
                "#endif",
                '#if true && "import Combine" != ""',
                "import Observation",
                "#endif",
                "#available(iOS 26, *)",
                "@available(*, deprecated)",
                "import SwiftUI",
            ]
        )
        expected = [
            SwiftImport("UIKit", 2),
            SwiftImport("AppKit", 4),
            SwiftImport("Foundation", 6),
            SwiftImport("Charts", 10),
            SwiftImport("Observation", 13),
            SwiftImport("SwiftUI", 17),
        ]
        self.assertEqual(extract_swift_imports(source), expected)

    def test_non_import_identifiers_and_attribute_non_import(self) -> None:
        """責務: import に似た識別子・ラベル・メンバアクセス・非 import 宣言前の属性を除外する。"""
        source = "\n".join(
            [
                "func importData() {}",
                "func _underscoreHelper() {}",
                "let `import` = 1",
                "let value = obj.import",
                "call(import: true)",
                "@MainActor",
                "struct ViewModel { var count = 0 }",
                "#selector(ViewModel.self)",
                "import struct",
                "import Foundation",
            ]
        )
        expected = [
            SwiftImport("struct", 9),
            SwiftImport("Foundation", 10),
        ]
        self.assertEqual(extract_swift_imports(source), expected)

    def test_unterminated_constructs_terminate_safely(self) -> None:
        """責務: 未閉鎖コメント・未閉鎖文字列・末尾属性・不完全 import でも無限ループせず終了する。"""
        cases = [
            ("/* unclosed comment\nimport SwiftUI", []),
            ('"unclosed string\nimport Foundation', [SwiftImport("Foundation", 2)]),
            ('"""unclosed multiline\nimport SwiftUI', []),
            ('"unclosed escape\\', []),
            ('"unclosed interp \\(a + (b', []),
            ("`unclosedBacktick\nimport Foundation", [SwiftImport("Foundation", 2)]),
            ("@available(*, deprecated)\npublic", []),
            ("import", []),
            ("import ;", []),
            ("import 123", []),
        ]
        for idx, (source, expected) in enumerate(cases):
            with self.subTest(case=idx):
                self.assertEqual(extract_swift_imports(source), expected)


if __name__ == "__main__":
    unittest.main()
