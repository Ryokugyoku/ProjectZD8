"""safe_paths.py のパス越境防止と識別子検証を検証する単体テスト。"""

import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tests_support  # noqa: E402, F401

from architecture_tests.safe_paths import (  # noqa: E402
    is_safe_feature_name,
    is_safe_module_name,
    list_swift_files,
    resolve_inside,
)


class TestSafePaths(unittest.TestCase):
    """ルート境界チェック・識別子正規表現・Swift ファイル探索を検証する。"""

    def test_resolve_inside_accepts_inner_and_rejects_outside_or_symlink(self) -> None:
        """責務: ルート配下パスを許可し、ルート外相対パス・シンボリックリンク・ValueError を拒否する。"""
        root = tests_support.make_temp_root(self)
        outside = tests_support.make_temp_root(self)
        inside_file = tests_support.write_text(root, "ProjectZD8/Domain/Item.swift", "")
        outside_file = tests_support.write_text(outside, "Secret.swift", "")

        self.assertEqual(resolve_inside(str(root), str(root)), str(root))
        self.assertEqual(resolve_inside(str(root), str(inside_file)), str(inside_file))
        self.assertIsNone(resolve_inside(str(root), str(outside_file)))
        self.assertIsNone(resolve_inside(str(root), str(root / ".." / outside.name)))

        symlink_path = root / "ProjectZD8" / "Domain" / "Escape.swift"
        symlink_path.symlink_to(outside_file)
        self.assertIsNone(resolve_inside(str(root), str(symlink_path)))

        # os.path.commonpath に空パス相当や混在で ValueError を起こさせるテスト（モック使用）
        with mock.patch(
            "architecture_tests.safe_paths.os.path.commonpath",
            side_effect=ValueError("different drives"),
        ):
            self.assertIsNone(resolve_inside(str(root), str(inside_file)))

    def test_identifier_validators(self) -> None:
        """責務: Feature 名とモジュール名の安全パターン判定を検証する。"""
        for valid in ("Authentication", "ZD8Domain", "Live_Telemetry2"):
            self.assertTrue(is_safe_feature_name(valid), valid)
            self.assertTrue(is_safe_module_name(valid), valid)

        for invalid in ("", "../Auth", "Auth/Sub", "123Auth", "_Auth", "Auth-Bar", "Auth Bar"):
            self.assertFalse(is_safe_feature_name(invalid), invalid)
            self.assertFalse(is_safe_module_name(invalid), invalid)

    def test_list_swift_files_excludes_dirs_non_swift_and_outside_symlinks(self) -> None:
        """責務: .build/.swiftpm/.git/DerivedData と非 .swift と越境 symlink を除外してソート返却する。"""
        root = tests_support.make_temp_root(self)
        outside = tests_support.make_temp_root(self)
        outside_swift = tests_support.write_text(outside, "Leak.swift", "import UIKit\n")

        tests_support.write_text(root, "ProjectZD8/Domain/B.swift", "")
        tests_support.write_text(root, "ProjectZD8/Domain/Sub/A.swift", "")
        tests_support.write_text(root, "ProjectZD8/Domain/README.md", "")
        tests_support.write_text(root, "ProjectZD8/Domain/.DS_Store", "")
        tests_support.write_text(root, "ProjectZD8/Domain/.build/Generated.swift", "")
        tests_support.write_text(root, "ProjectZD8/Domain/.swiftpm/Manifest.swift", "")
        tests_support.write_text(root, "ProjectZD8/Domain/.git/Hook.swift", "")
        tests_support.write_text(root, "ProjectZD8/Domain/DerivedData/Tmp.swift", "")

        symlink_file = root / "ProjectZD8" / "Domain" / "LinkLeak.swift"
        symlink_file.symlink_to(outside_swift)

        symlink_dir = root / "ProjectZD8" / "OutsideDir"
        symlink_dir.symlink_to(outside)

        self.assertEqual(
            list_swift_files(str(root), "ProjectZD8/Domain"),
            ["ProjectZD8/Domain/B.swift", "ProjectZD8/Domain/Sub/A.swift"],
        )
        self.assertEqual(list_swift_files(str(root), "ProjectZD8/Missing"), [])
        self.assertEqual(list_swift_files(str(root), "ProjectZD8/OutsideDir"), [])
        self.assertEqual(list_swift_files(str(root), "ProjectZD8/Domain/B.swift"), [])


if __name__ == "__main__":
    unittest.main()
