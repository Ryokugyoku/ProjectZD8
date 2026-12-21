"""modularization_plan.py の計画書パースとルール B 検査を検証する単体テスト。"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tests_support  # noqa: E402, F401

from architecture_tests.modularization_plan import (  # noqa: E402
    PLAN_RELATIVE_PATH,
    RULE_B_DOMAIN_NOT_EMPTY,
    RULE_B_MIGRATED_FEATURE_NOT_EMPTY,
    PlanParseError,
    _is_separator_row,
    check_modularization_plan,
    load_modularization_plan,
    normalize_markdown_cell,
)


class TestModularizationPlan(unittest.TestCase):
    """ルール B（MODULARIZATION_PLAN.md パース・配置違反検知・フェイルセーフ）を検証する。"""

    def test_normalize_markdown_cell_and_separator_row(self) -> None:
        """責務: セル前後空白・ネスト装飾除去と空区切り行判定を検証する。"""
        self.assertEqual(normalize_markdown_cell("  **完了**  "), "完了")
        self.assertEqual(normalize_markdown_cell("__移行済み__"), "移行済み")
        self.assertEqual(normalize_markdown_cell(" `ZD8Account` "), "ZD8Account")
        self.assertEqual(normalize_markdown_cell("**`完了`**"), "完了")
        self.assertEqual(normalize_markdown_cell("未着手"), "未着手")
        self.assertFalse(_is_separator_row([]))
        self.assertTrue(_is_separator_row([":---", "---:", ":---:"]))

    def test_load_and_check_passes_when_unmigrated_or_empty_migrated(self) -> None:
        """責務: 未着手・移行中での残存許容、および完了/移行済みで空または不在・非 Swift のみの正常系を検証する。"""
        # 1. 準備 0-3 未着手、コンテキスト 未着手/移行中 でファイル残存あり -> 0 違反
        root1 = tests_support.make_temp_root(self)
        tests_support.write_plan(
            root1,
            domain_status="未着手",
            account_status="未着手",
            vehicle_status="移行中",
        )
        tests_support.write_text(root1, "ProjectZD8/Domain/Entity.swift", "import Foundation\n")
        tests_support.write_text(
            root1, "ProjectZD8/Application/Features/Authentication/Auth.swift", "import Foundation\n"
        )
        tests_support.write_text(
            root1, "ProjectZD8/Application/Features/Maintenance/Maint.swift", "import Foundation\n"
        )
        plan1 = load_modularization_plan(str(root1))
        self.assertEqual(plan1.domain_preparation_status, "未着手")
        self.assertEqual(check_modularization_plan(str(root1), plan1), [])

        # 2. 準備 0-3 **完了**、コンテキスト 移行済み / **完了** でフォルダ不在・空・.DS_Store のみ -> 0 違反
        root2 = tests_support.make_temp_root(self)
        tests_support.write_plan(
            root2,
            domain_status="**完了**",
            account_status="移行済み",
            vehicle_status="**完了**",
        )
        # Domain は非 .swift のみ存在
        tests_support.write_text(root2, "ProjectZD8/Domain/.DS_Store", "")
        # Authentication は非 .swift のみ、Settings/VehicleManagement/Maintenance は不在
        tests_support.write_text(root2, "ProjectZD8/Application/Features/Authentication/README.md", "")
        plan2 = load_modularization_plan(str(root2))
        self.assertEqual(plan2.domain_preparation_status, "完了")
        self.assertEqual(plan2.contexts[0].status, "移行済み")
        self.assertEqual(plan2.contexts[1].status, "完了")
        self.assertEqual(check_modularization_plan(str(root2), plan2), [])

    def test_check_detects_domain_and_migrated_feature_violations(self) -> None:
        """責務: 0-3 完了時の Domain 残存と、複数 Feature コンテキスト移行済み時の残存を違反検出する。"""
        root = tests_support.make_temp_root(self)
        tests_support.write_plan(
            root,
            domain_status="完了",
            account_status="移行済み",
            vehicle_status="完了",
        )
        tests_support.write_text(root, "ProjectZD8/Domain/Trip.swift", "import Foundation\n")
        tests_support.write_text(
            root,
            "ProjectZD8/Application/Features/Settings/SettingsState.swift",
            "import Foundation\n",
        )
        tests_support.write_text(
            root,
            "ProjectZD8/Application/Features/Maintenance/MaintUseCase.swift",
            "import Foundation\n",
        )

        plan = load_modularization_plan(str(root))
        violations = check_modularization_plan(str(root), plan)
        self.assertEqual(
            [(v.rule, v.path) for v in violations],
            [
                (RULE_B_DOMAIN_NOT_EMPTY, "ProjectZD8/Domain/Trip.swift"),
                (
                    RULE_B_MIGRATED_FEATURE_NOT_EMPTY,
                    "ProjectZD8/Application/Features/Settings/SettingsState.swift",
                ),
                (
                    RULE_B_MIGRATED_FEATURE_NOT_EMPTY,
                    "ProjectZD8/Application/Features/Maintenance/MaintUseCase.swift",
                ),
            ],
        )
        self.assertIn("0-3 が完了済み", violations[0].message)
        self.assertIn("ZD8Account", violations[1].message)
        self.assertIn("Settings", violations[1].message)
        self.assertIn("ZD8Vehicle", violations[2].message)

    def test_fail_safe_errors_on_missing_or_malformed_plan(self) -> None:
        """責務: 計画書不在・セクション欠落・テーブル不正・列不足・未知状態・不正識別子を PlanParseError にする。"""
        # 1. 計画書不在
        missing_root_str = str(tests_support.make_temp_root(self))
        with self.assertRaises(PlanParseError) as ctx_missing:
            load_modularization_plan(missing_root_str)
        self.assertIn(PLAN_RELATIVE_PATH, str(ctx_missing.exception))

        # 2. 計画書シンボリックリンク越境
        outside = tests_support.make_temp_root(self)
        outside_plan = tests_support.write_text(outside, "PLAN.md", "# fake")
        symlink_root = tests_support.make_temp_root(self)
        (symlink_root / "Documentation").mkdir(parents=True)
        (symlink_root / PLAN_RELATIVE_PATH).symlink_to(outside_plan)
        symlink_root_str = str(symlink_root)
        with self.assertRaises(PlanParseError):
            load_modularization_plan(symlink_root_str)

        invalid_markdowns = {
            "missing_prep_section": """
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 未着手 |
""",
            "missing_context_section": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain | 未着手 |
""",
            "zero_rows_table": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 未着手 |
""",
            "bad_separator_row": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| xxx | yyy | zzz |
| 0-3 | Domain | 未着手 |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 未着手 |
""",
            "mismatched_column_count": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 未着手 |
""",
            "missing_required_column": """
## 準備(一度だけ)
| ステップ | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain | 未着手 |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 未着手 |
""",
            "missing_0_3_step": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-2 | Arch | 完了 |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 未着手 |
""",
            "duplicate_0_3_step": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain A | 未着手 |
| 0-3 | Domain B | 完了 |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 未着手 |
""",
            "trailing_comma_feature": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain | 未着手 |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication,  | 未着手 |
""",
            "unknown_prep_status": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain | 進行中 |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 未着手 |
""",
            "invalid_module_name": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain | 未着手 |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ../ZD8Account | Authentication | 未着手 |
""",
            "unknown_context_status": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain | 未着手 |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 進行中 |
""",
            "feature_path_traversal": """
## 準備(一度だけ)
| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain | 未着手 |
## コンテキストと移す順番
| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | ../Secret | 移行済み |
""",
        }

        for case_name, md in invalid_markdowns.items():
            with self.subTest(case=case_name):
                root = tests_support.make_temp_root(self)
                tests_support.write_plan(root, raw_markdown=md)
                root_str = str(root)
                with self.assertRaises(PlanParseError):
                    load_modularization_plan(root_str)

    def test_ignores_second_table_in_same_section(self) -> None:
        """責務: 各セクション内の解説文および 2 つ目以降のテーブルが無視されることを検証する。"""
        md = """
## 準備(一度だけ)

準備テーブルの前の解説文。

| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | Domain | 未着手 |

補足メモ（ここに 2 つ目のテーブルを置く）:

| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-3 | 重複扱いされない | 完了 |

## コンテキストと移す順番

| 順 | モジュール | 含む Feature | 状態 |
| --- | --- | --- | --- |
| 1 | ZD8Account | Authentication | 未着手 |

第 2 テーブル（無視対象）:

| ダミー列1 | ダミー列2 |
| --- | --- |
| x | y |
"""
        root = tests_support.make_temp_root(self)
        tests_support.write_plan(root, raw_markdown=md)
        plan = load_modularization_plan(str(root))
        self.assertEqual(plan.domain_preparation_status, "未着手")
        self.assertEqual(len(plan.contexts), 1)
        self.assertEqual(plan.contexts[0].module, "ZD8Account")

    def test_symlink_escape_in_checked_directory_raises_plan_parse_error(self) -> None:
        """責務: Domain や移行済み Feature ディレクトリがルート外 symlink の場合に PlanParseError となることを検証する。"""
        outside = tests_support.make_temp_root(self)
        tests_support.write_text(outside, "Leak.swift", "import Foundation\n")

        root1 = tests_support.make_temp_root(self)
        tests_support.write_plan(root1, domain_status="完了")
        (root1 / "ProjectZD8").mkdir(parents=True)
        (root1 / "ProjectZD8" / "Domain").symlink_to(outside)
        root1_str = str(root1)
        plan1 = load_modularization_plan(root1_str)
        with self.assertRaises(PlanParseError):
            check_modularization_plan(root1_str, plan1)

        root2 = tests_support.make_temp_root(self)
        tests_support.write_plan(root2, account_status="移行済み")
        (root2 / "ProjectZD8" / "Application" / "Features").mkdir(parents=True)
        (root2 / "ProjectZD8" / "Application" / "Features" / "Authentication").symlink_to(outside)
        root2_str = str(root2)
        plan2 = load_modularization_plan(root2_str)
        with self.assertRaises(PlanParseError):
            check_modularization_plan(root2_str, plan2)


if __name__ == "__main__":
    unittest.main()
