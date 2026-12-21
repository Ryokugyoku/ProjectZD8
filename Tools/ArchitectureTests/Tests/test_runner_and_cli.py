"""runner.py, cli.py, check_architecture.py の統合検査・出力形式・終了コードを検証する単体テスト。"""

import io
import json
import os
import runpy
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tests_support  # noqa: E402, F401

import architecture_tests  # noqa: E402
from architecture_tests.cli import EXIT_FAILED, EXIT_OK, ROOT_ENV_VAR, main, resolve_root  # noqa: E402
from architecture_tests.layer_rules import RULE_A_FORBIDDEN_IMPORT, RULE_A_STALE_EXCEPTION  # noqa: E402
from architecture_tests.model import ArchitectureCheckResult, Violation  # noqa: E402
from architecture_tests.modularization_plan import RULE_B_DOMAIN_NOT_EMPTY  # noqa: E402
from architecture_tests.runner import (  # noqa: E402
    format_json_report,
    format_text_report,
    format_violation,
    run_architecture_checks,
)


class TestRunnerAndCli(unittest.TestCase):
    """ランナー・レポート整形・CLI 引数解析・サブプロセス実行を検証する。"""

    def test_package_exports_and_result_passed_property(self) -> None:
        """責務: パッケージ公開シンボルと ArchitectureCheckResult.passed プロパティを検証する。"""
        self.assertTrue(hasattr(architecture_tests, "run_architecture_checks"))
        self.assertTrue(ArchitectureCheckResult(checked_files=3, violations=()).passed)
        failed = ArchitectureCheckResult(
            checked_files=3,
            violations=(Violation(rule="R", path="a.swift", message="ng", line=1),),
        )
        self.assertFalse(failed.passed)

    def test_run_architecture_checks_integrates_and_sorts_violations(self) -> None:
        """責務: ルール A とルール B の違反を決定論的順序で統合することを検証する。"""
        root = tests_support.make_temp_root(self)
        tests_support.write_plan(root, domain_status="完了")
        tests_support.write_text(
            root,
            "ProjectZD8/Domain/Trip.swift",
            "import SwiftUI\n",
        )
        tests_support.write_text(
            root,
            "ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift",
            "import UIKit\n",
        )

        result = run_architecture_checks(str(root))
        self.assertFalse(result.passed)
        self.assertEqual(result.checked_files, 2)
        self.assertEqual(
            [(v.rule, v.path, v.line) for v in result.violations],
            [
                (RULE_A_FORBIDDEN_IMPORT, "ProjectZD8/Domain/Trip.swift", 1),
                (RULE_B_DOMAIN_NOT_EMPTY, "ProjectZD8/Domain/Trip.swift", None),
            ],
        )

    def test_formatters_text_verbose_and_json(self) -> None:
        """責務: 合格/不合格時の text/verbose/json フォーマットと行番号有無の表示を検証する。"""
        passed = ArchitectureCheckResult(checked_files=12, violations=())
        self.assertEqual(format_text_report(passed, verbose=False), ["OK: 0 architecture violations found."])
        self.assertEqual(
            format_text_report(passed, verbose=True),
            ["Architecture check passed (12 files checked, 0 violations)."],
        )

        v_with_line = Violation(
            rule=RULE_A_FORBIDDEN_IMPORT,
            path="ProjectZD8/Domain/A.swift",
            line=4,
            message="forbidden",
        )
        v_no_line = Violation(
            rule=RULE_A_STALE_EXCEPTION,
            path="ProjectZD8/Data/B.swift",
            message="stale",
        )
        self.assertEqual(
            format_violation(v_with_line),
            "[RULE_A_FORBIDDEN_IMPORT] ProjectZD8/Domain/A.swift:4: forbidden",
        )
        self.assertEqual(
            format_violation(v_no_line),
            "[RULE_A_STALE_EXCEPTION] ProjectZD8/Data/B.swift: stale",
        )

        failed = ArchitectureCheckResult(checked_files=5, violations=(v_with_line, v_no_line))
        self.assertEqual(
            format_text_report(failed),
            [
                "[RULE_A_FORBIDDEN_IMPORT] ProjectZD8/Domain/A.swift:4: forbidden",
                "[RULE_A_STALE_EXCEPTION] ProjectZD8/Data/B.swift: stale",
                "FAILED: 2 architecture violation(s) found (5 files checked).",
            ],
        )

        parsed = json.loads(format_json_report(failed))
        self.assertEqual(
            parsed,
            {
                "passed": False,
                "checked_files": 5,
                "violation_count": 2,
                "violations": [
                    {
                        "rule": RULE_A_FORBIDDEN_IMPORT,
                        "path": "ProjectZD8/Domain/A.swift",
                        "line": 4,
                        "message": "forbidden",
                    },
                    {
                        "rule": RULE_A_STALE_EXCEPTION,
                        "path": "ProjectZD8/Data/B.swift",
                        "line": None,
                        "message": "stale",
                    },
                ],
            },
        )

    def test_cli_main_success_verbose_json_and_failure_exit_codes(self) -> None:
        """責務: cli.main の text/verbose/json 出力、終了コード 0/1/2、環境変数エラー処理を検証する。"""
        # 1. 合格ルート
        ok_root = tests_support.make_temp_root(self)
        tests_support.write_plan(ok_root)
        tests_support.write_text(ok_root, "ProjectZD8/Domain/Item.swift", "import Foundation\n")
        tests_support.write_text(
            ok_root,
            "ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift",
            "import UIKit\n",
        )

        with mock.patch.dict(os.environ, {ROOT_ENV_VAR: str(ok_root)}):
            out = io.StringIO()
            err = io.StringIO()
            code = main(["--verbose"], stdout=out, stderr=err)
            self.assertEqual(code, EXIT_OK)
            self.assertEqual(err.getvalue(), "")
            self.assertIn("Architecture check passed (2 files checked, 0 violations).", out.getvalue())

            out_json = io.StringIO()
            code_json = main(["--format", "json"], stdout=out_json, stderr=io.StringIO())
            self.assertEqual(code_json, EXIT_OK)
            payload = json.loads(out_json.getvalue())
            self.assertTrue(payload["passed"])
            self.assertEqual(payload["checked_files"], 2)
            self.assertEqual(payload["violation_count"], 0)

        # 2. 違反ありルート -> 終了コード 1
        bad_root = tests_support.make_temp_root(self)
        tests_support.write_plan(bad_root)
        tests_support.write_text(bad_root, "ProjectZD8/Domain/Bad.swift", "import SwiftUI\n")
        with mock.patch.dict(os.environ, {ROOT_ENV_VAR: str(bad_root)}):
            out_bad = io.StringIO()
            code_bad = main([], stdout=out_bad, stderr=io.StringIO())
            self.assertEqual(code_bad, EXIT_FAILED)
            self.assertIn(RULE_A_FORBIDDEN_IMPORT, out_bad.getvalue())
            self.assertIn("FAILED:", out_bad.getvalue())

        # 3. 計画書不在 -> ERROR 出力 + 終了コード 1
        empty_root = tests_support.make_temp_root(self)
        with mock.patch.dict(os.environ, {ROOT_ENV_VAR: str(empty_root)}):
            err_missing = io.StringIO()
            code_missing = main([], stdout=io.StringIO(), stderr=err_missing)
            self.assertEqual(code_missing, EXIT_FAILED)
            self.assertTrue(err_missing.getvalue().startswith("ERROR: "))

        # 4. ARCHITECTURE_TESTS_ROOT に存在しないパス -> ERROR 出力 + 終了コード 1
        missing_dir = ok_root / "does_not_exist"
        with mock.patch.dict(os.environ, {ROOT_ENV_VAR: str(missing_dir)}):
            err_cfg = io.StringIO()
            code_cfg = main([], stdout=io.StringIO(), stderr=err_cfg)
            self.assertEqual(code_cfg, EXIT_FAILED)
            self.assertIn(ROOT_ENV_VAR, err_cfg.getvalue())

        # 5. 環境変数未設定時の resolve_root は実リポジトリルートを返す
        env_without_root = {k: v for k, v in os.environ.items() if k != ROOT_ENV_VAR}
        with mock.patch.dict(os.environ, env_without_root, clear=True):
            self.assertEqual(resolve_root(), os.path.realpath(str(tests_support.REPO_ROOT)))

        # 6. 不正オプションで argparse が終了コード 2 を出す
        argparse_err = io.StringIO()
        dummy_out = io.StringIO()
        dummy_err = io.StringIO()
        with mock.patch("sys.stderr", argparse_err):
            with self.assertRaises(SystemExit) as sys_exit:
                main(["--invalid-flag"], stdout=dummy_out, stderr=dummy_err)
        self.assertEqual(sys_exit.exception.code, 2)
        self.assertIn("--invalid-flag", argparse_err.getvalue())

        # 7. OSError 発生時は ERROR 出力 + 終了コード 1
        with mock.patch.dict(os.environ, {ROOT_ENV_VAR: str(ok_root)}), \
             mock.patch(
                 "architecture_tests.cli.run_architecture_checks",
                 side_effect=OSError("permission denied"),
             ):
            err_os = io.StringIO()
            code_os = main([], stdout=io.StringIO(), stderr=err_os)
            self.assertEqual(code_os, EXIT_FAILED)
            self.assertEqual(err_os.getvalue(), "ERROR: permission denied\n")

    def test_subprocess_check_architecture_smoke_on_real_repo_and_errors(self) -> None:
        """責務: check_architecture.py を実リポジトリおよび一時ルートでサブプロセス実行し終了コードを検証する。"""
        # 実リポジトリのスモークテスト（--format json）
        clean_env = {k: v for k, v in os.environ.items() if k != ROOT_ENV_VAR}
        proc_real = tests_support.run_cli_subprocess("--format", "json", env=clean_env)
        self.assertEqual(proc_real.returncode, 0, proc_real.stderr)
        real_payload = json.loads(proc_real.stdout)
        self.assertTrue(real_payload["passed"])
        self.assertEqual(real_payload["violation_count"], 0)
        self.assertGreater(real_payload["checked_files"], 1000)

        # 不正引数 -> 終了コード 2
        proc_arg = tests_support.run_cli_subprocess("--no-such-option", env=clean_env)
        self.assertEqual(proc_arg.returncode, 2)

        # 一時ルートで違反検知 -> 終了コード 1
        bad_root = tests_support.make_temp_root(self)
        tests_support.write_plan(bad_root)
        tests_support.write_text(bad_root, "ProjectZD8/Platform/DB.swift", "import GRDB\n")
        proc_fail = tests_support.run_cli_subprocess(root=bad_root)
        self.assertEqual(proc_fail.returncode, 1)
        self.assertIn("Platform 層では 'GRDB' の import が禁止されています", proc_fail.stdout)

    def test_entrypoint_script_runpy_main(self) -> None:
        """責務: check_architecture.py を __main__ として実行し SystemExit(0) で終了することを検証する。"""
        ok_root = tests_support.make_temp_root(self)
        tests_support.write_plan(ok_root)
        tests_support.write_text(ok_root, "ProjectZD8/Domain/Item.swift", "import Foundation\n")
        tests_support.write_text(
            ok_root,
            "ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift",
            "import UIKit\n",
        )

        out = io.StringIO()
        script_path = str(tests_support.CLI_SCRIPT)
        with mock.patch.dict(os.environ, {ROOT_ENV_VAR: str(ok_root)}), \
             mock.patch.object(sys, "argv", [script_path]), \
             mock.patch.object(sys, "path", list(sys.path)), \
             mock.patch("sys.stdout", out), \
             self.assertRaises(SystemExit) as sys_exit:
            runpy.run_path(script_path, run_name="__main__")
        self.assertEqual(sys_exit.exception.code, 0)
        self.assertEqual(out.getvalue().strip(), "OK: 0 architecture violations found.")


if __name__ == "__main__":
    unittest.main()
