"""`coverage_options` と `measure_coverage` 引数エラー分岐の単体テスト。"""

import io
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path

RUNNER_ROOT = Path(__file__).resolve().parents[1]
if str(RUNNER_ROOT) not in sys.path:
    sys.path.insert(0, str(RUNNER_ROOT))

from xcode_test_runner.coverage_options import (  # noqa: E402
    DEFAULT_BUILD_LIMIT_SECONDS,
    DEFAULT_DESTINATION,
    DEFAULT_PROJECT,
    DEFAULT_SCHEME,
    DEFAULT_TEST_LIMIT_SECONDS,
    parse_coverage_arguments,
)
from xcode_test_runner.coverage_runner import CoverageDependencies, main  # noqa: E402
from xcode_test_runner.options import UsageError  # noqa: E402

SAMPLE_TARGET = "ProjectZD8Tests/HomeConnectionStatusTests"
SAMPLE_TARGET_OTHER = "ProjectZD8Tests/OtherTests"


class CoverageOptionsValidationTests(unittest.TestCase):
    """引数パースの正常系・境界値・不正引数の検証。"""

    def test_最小指定では既定値が補われる(self):
        """責務: `--only-testing` のみ指定した時の既定値と `HOME` 基準の DerivedData を検証する。"""
        with tempfile.TemporaryDirectory() as home_dir:
            options = parse_coverage_arguments(
                ["--only-testing", SAMPLE_TARGET],
                environ={"HOME": home_dir},
            )
        expected_dd = os.path.join(home_dir, "Library", "Caches", "ProjectZD8", "coverage-dd")
        self.assertEqual(options.only_testing, [SAMPLE_TARGET])
        self.assertEqual(options.files, [])
        self.assertEqual(options.destination, DEFAULT_DESTINATION)
        self.assertEqual(options.derived_data, expected_dd)
        self.assertIsNone(options.lcov_output)
        self.assertFalse(options.skip_build)
        self.assertEqual(options.build_limit, DEFAULT_BUILD_LIMIT_SECONDS)
        self.assertEqual(options.test_limit, DEFAULT_TEST_LIMIT_SECONDS)
        self.assertEqual(options.project, DEFAULT_PROJECT)
        self.assertEqual(options.scheme, DEFAULT_SCHEME)

    def test_全オプションと複数指定を解釈できる(self):
        """責務: 複数回の `--only-testing`・`--files` と各オプション指定が正しく格納されることを検証する。"""
        options = parse_coverage_arguments(
            [
                "--only-testing", SAMPLE_TARGET, SAMPLE_TARGET_OTHER,
                "--only-testing", "ProjectZD8Tests/ThirdTests",
                "--files", "ProjectZD8/A.swift", "ProjectZD8/B.swift",
                "--files", "ProjectZD8/C.swift",
                "--destination", "platform=iOS Simulator,name=iPhone 16",
                "--derived-data", "/tmp/custom-dd",
                "--lcov-output", "/tmp/out/lcov.info",
                "--skip-build",
                "--build-limit", "120",
                "--test-limit", "1",
                "--project", "Custom.xcodeproj",
                "--scheme", "CustomScheme",
            ],
            environ={"HOME": "/Users/dummy"},
        )
        self.assertEqual(
            options.only_testing,
            [SAMPLE_TARGET, SAMPLE_TARGET_OTHER, "ProjectZD8Tests/ThirdTests"],
        )
        self.assertEqual(
            options.files,
            ["ProjectZD8/A.swift", "ProjectZD8/B.swift", "ProjectZD8/C.swift"],
        )
        self.assertEqual(options.destination, "platform=iOS Simulator,name=iPhone 16")
        self.assertEqual(options.derived_data, "/tmp/custom-dd")
        self.assertEqual(options.lcov_output, "/tmp/out/lcov.info")
        self.assertTrue(options.skip_build)
        self.assertEqual(options.build_limit, 120)
        self.assertEqual(options.test_limit, 1)
        self.assertEqual(options.project, "Custom.xcodeproj")
        self.assertEqual(options.scheme, "CustomScheme")

    def test_不正な引数はすべてUsageErrorになる(self):
        """責務: 必須欠落・空白値・範囲外の秒数・未知引数が `UsageError` で拒否されることを検証する。"""
        invalid_cases = [
            ("only-testing 欠落", []),
            ("only-testing 空文字", ["--only-testing", "  "]),
            ("files 空文字", ["--only-testing", SAMPLE_TARGET, "--files", ""]),
            ("destination 空文字", ["--only-testing", SAMPLE_TARGET, "--destination", ""]),
            ("derived-data 空文字", ["--only-testing", SAMPLE_TARGET, "--derived-data", " "]),
            ("lcov-output 空文字", ["--only-testing", SAMPLE_TARGET, "--lcov-output", ""]),
            ("project 空文字", ["--only-testing", SAMPLE_TARGET, "--project", ""]),
            ("scheme 空文字", ["--only-testing", SAMPLE_TARGET, "--scheme", ""]),
            ("build-limit 0", ["--only-testing", SAMPLE_TARGET, "--build-limit", "0"]),
            ("build-limit 非整数", ["--only-testing", SAMPLE_TARGET, "--build-limit", "abc"]),
            ("test-limit 負", ["--only-testing", SAMPLE_TARGET, "--test-limit", "-5"]),
            ("未知オプション", ["--only-testing", SAMPLE_TARGET, "--unknown-flag"]),
        ]
        for label, argv in invalid_cases:
            with self.subTest(label):
                with self.assertRaises(UsageError):
                    parse_coverage_arguments(argv, environ={"HOME": "/Users/dummy"})


class CoverageCliErrorExitTests(unittest.TestCase):
    """`main` および CLI スクリプトでの終了コード 2 動作の検証。"""

    def test_不正引数や不正環境変数では実行せず終了コード2を返す(self):
        """責務: 引数や環境変数が不正な場合に終了コード 2 とエラー理由を返し、実行関数を呼ばない。"""
        called = []

        def fake_locked(*_args, **_kwargs):
            """責務: 呼ばれたことを記録して 0 を返すモック。"""
            called.append(True)
            return 0

        deps = CoverageDependencies(run_locked=fake_locked)
        stderr_buf = io.StringIO()
        with redirect_stderr(stderr_buf):
            code_bad_arg = main([], environ={"HOME": "/Users/dummy"}, deps=deps)
        self.assertEqual(code_bad_arg, 2)
        self.assertIn("引数が不正です", stderr_buf.getvalue())
        self.assertEqual(called, [])

        stderr_env = io.StringIO()
        with redirect_stderr(stderr_env):
            code_bad_env = main(
                ["--only-testing", SAMPLE_TARGET],
                environ={"HOME": "/Users/dummy", "XCODE_TEST_RUNNER_POLL_SECONDS": "0"},
                deps=deps,
            )
        self.assertEqual(code_bad_env, 2)
        self.assertIn("引数が不正です", stderr_env.getvalue())
        self.assertEqual(called, [])

    def test_CLIエントリの不正引数は終了コード2になる(self):
        """責務: `measure_coverage.py` を引数なしで起動すると終了コード 2 で終わることを検証する。"""
        script_path = RUNNER_ROOT / "measure_coverage.py"
        completed = subprocess.run(
            [sys.executable, str(script_path)],
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
        self.assertEqual(completed.returncode, 2)
        self.assertNotEqual(completed.stderr.strip(), "")
