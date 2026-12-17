"""`coverage_runner` の 2 段階実行フロー・バイナリ探索・エラー処理の単体テスト。"""

import io
import stat
import sys
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from typing import List, Mapping, Optional, Sequence, Tuple

RUNNER_ROOT = Path(__file__).resolve().parents[1]
if str(RUNNER_ROOT) not in sys.path:
    sys.path.insert(0, str(RUNNER_ROOT))

from xcode_test_runner.coverage_runner import (  # noqa: E402
    COVERAGE_NOTE_PREFIX,
    CoverageDependencies,
    DEFAULT_APP_DEBUG_DYLIB,
    DEFAULT_APP_NAME,
    PREVIEW_DYLIB_NAME,
    TEST_HOST_KILL_PATTERN,
    collect_profraw_files,
    find_app_binary,
    main,
    reset_profraw_dir,
    run_external_tool,
)
from xcode_test_runner.options import RunOptions  # noqa: E402
from xcode_test_runner.timing_settings import TimingSettings  # noqa: E402

TARGET_TEST = "ProjectZD8Tests/HomeConnectionStatusTests"
SOURCE_FILE = "ProjectZD8/Application/Sample.swift"


def _make_executable(path: Path) -> Path:
    """責務: テスト用のダミーファイルを作成し、実行権限を付与して返す。"""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"binary")
    path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return path


class _StepRecorder:
    """モック実行されたロックつきコマンドと外部ツールコマンドを記録する。"""

    def __init__(
        self,
        lock_codes: Optional[List[int]] = None,
        tool_codes: Optional[List[int]] = None,
        profraws: Optional[List[Path]] = None,
        binary: Optional[Path] = None,
    ) -> None:
        """責務: 各ステップの戻り値と記録用リストを初期化する。"""
        self.locked_calls: List[Tuple[RunOptions, TimingSettings, Optional[Mapping[str, str]]]] = []
        self.tool_calls: List[Tuple[List[str], Optional[Path]]] = []
        self.lock_codes = list(lock_codes or [0, 0])
        self.tool_codes = list(tool_codes or [0, 0, 0])
        self.profraws = profraws
        self.binary = binary

    def run_locked(
        self,
        options: RunOptions,
        settings: TimingSettings,
        env: Optional[Mapping[str, str]],
    ) -> int:
        """責務: ロック経由の xcodebuild 呼び出しを記録し、指定終了コードを返す。"""
        self.locked_calls.append((options, settings, env))
        return self.lock_codes.pop(0) if self.lock_codes else 0

    def run_tool(self, command: Sequence[str], output_path: Optional[Path]) -> int:
        """責務: `xcrun` 等の外部ツール呼び出しを記録し、指定終了コードを返す。"""
        self.tool_calls.append((list(command), output_path))
        return self.tool_codes.pop(0) if self.tool_codes else 0

    def make_deps(self, derived_data: Path) -> CoverageDependencies:
        """責務: このレコーダーを接続した `CoverageDependencies` を生成する。"""
        profraw_dir = derived_data / "profraw"

        def fake_prepare(dd_path: Path) -> Path:
            """責務: テスト用の一時 profraw ディレクトリを初期化する。"""
            return reset_profraw_dir(dd_path)

        def fake_list(_dir: Path) -> List[Path]:
            """責務: テスト用に指定または既定の profraw パス一覧を返す。"""
            if self.profraws is not None:
                return list(self.profraws)
            return [profraw_dir / "pzd8-100.profraw"]

        def fake_find(_dd: Path, _scheme: str) -> Optional[Path]:
            """責務: テスト用に指定されたバイナリパスを返す。"""
            return self.binary

        return CoverageDependencies(
            run_locked=self.run_locked,
            run_tool=self.run_tool,
            prepare_profraw_dir=fake_prepare,
            list_profraw_files=fake_list,
            find_binary=fake_find,
        )


class BinaryAndProfrawHelperTests(unittest.TestCase):
    """`profraw` ディレクトリ管理とアプリバイナリ探索ヘルパーの検証。"""

    def test_profrawディレクトリは既存ファイルを消して初期化される(self):
        """責務: `reset_profraw_dir` が古い `.profraw` を削除して空ディレクトリを作ることを検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            dd_path = Path(tmp_dir)
            stale = dd_path / "profraw" / "old.profraw"
            stale.parent.mkdir(parents=True)
            stale.write_text("stale")
            initialized = reset_profraw_dir(dd_path)
            self.assertEqual(initialized, dd_path / "profraw")
            self.assertTrue(initialized.is_dir())
            self.assertEqual(list(initialized.iterdir()), [])

    def test_profraw収集は拡張子profrawだけをソートして返す(self):
        """責務: `collect_profraw_files` が不在パスで空になり、`.profraw` のみ昇順で返すことを検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            root = Path(tmp_dir)
            self.assertEqual(collect_profraw_files(root / "missing"), [])
            (root / "b.profraw").write_text("b")
            (root / "a.profraw").write_text("a")
            (root / "ignore.txt").write_text("x")
            (root / "sub.profraw").mkdir()
            collected = collect_profraw_files(root)
            self.assertEqual([p.name for p in collected], ["a.profraw", "b.profraw"])

    def test_既定のdebug_dylibパスを最優先で返す(self):
        """責務: `RevTorque Insight.debug.dylib` が存在すれば実行ファイルより優先して選ばれることを検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            dd_path = Path(tmp_dir)
            macos_dir = dd_path / "Build" / "Products" / "Debug" / DEFAULT_APP_NAME / "Contents" / "MacOS"
            _make_executable(macos_dir / "RevTorque Insight")
            dylib = _make_executable(macos_dir / DEFAULT_APP_DEBUG_DYLIB)
            self.assertEqual(find_app_binary(dd_path, "ProjectZD8"), dylib)

    def test_previewを除外してdebug_dylibや実行ファイルを探索する(self):
        """責務: `__preview.dylib` を避け、`.debug.dylib` 不在時は通常実行ファイルを返すことを検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            dd_path = Path(tmp_dir)
            macos_dir = dd_path / "Build" / "Products" / "Debug" / "Custom.app" / "Contents" / "MacOS"
            _make_executable(macos_dir / PREVIEW_DYLIB_NAME)
            exe = _make_executable(macos_dir / "Custom")
            self.assertEqual(find_app_binary(dd_path, "Custom"), exe)
            custom_dylib = _make_executable(macos_dir / "Custom.debug.dylib")
            self.assertEqual(find_app_binary(dd_path, "Custom"), custom_dylib)

    def test_iOS形式バンドルや未ビルド時は適切に探索またはNoneを返す(self):
        """責務: `Contents/MacOS` が無い `.app` の探索と、未ビルド時の `None` 返却を検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            dd_path = Path(tmp_dir)
            self.assertIsNone(find_app_binary(dd_path, "ProjectZD8"))
            ios_app = dd_path / "Build" / "Products" / "Debug-iphonesimulator" / "ProjectZD8.app"
            ios_dylib = _make_executable(ios_app / "ProjectZD8.debug.dylib")
            self.assertEqual(find_app_binary(dd_path, "ProjectZD8"), ios_dylib)


class CoverageWorkflowTests(unittest.TestCase):
    """2 段階カバレッジ計測ワークフローの全ステップとエラー分岐の検証。"""

    def _base_args(self, dd_path: Path, extra: Optional[List[str]] = None) -> List[str]:
        """責務: テスト共通の最小 CLI 引数列を組み立てる。"""
        args = ["--only-testing", TARGET_TEST, "--derived-data", str(dd_path)]
        if extra:
            args.extend(extra)
        return args

    def test_全5ステップの順序と引数と環境変数を検証する(self):
        """責務: ビルド・テスト・結合・レポート・LCOV 書き出しの引数と環境変数が仕様どおりであることを検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            root = Path(tmp_dir)
            dd_path = root / "dd"
            lcov_path = root / "out" / "lcov.info"
            binary_path = dd_path / "Build" / "Products" / "Debug" / "App.debug.dylib"
            recorder = _StepRecorder(binary=binary_path)
            args = self._base_args(
                dd_path,
                [
                    "--files", SOURCE_FILE,
                    "--lcov-output", str(lcov_path),
                    "--build-limit", "300",
                    "--test-limit", "450",
                ],
            )
            env = {"HOME": str(root), "XCODE_TEST_RUNNER_LOCK_DIR": str(root / "lock")}
            with redirect_stderr(io.StringIO()):
                code = main(args, environ=env, deps=recorder.make_deps(dd_path))
            self.assertEqual(code, 0)
            self.assertEqual(len(recorder.locked_calls), 2)
            build_opts, _, build_env = recorder.locked_calls[0]
            self.assertEqual(build_opts.limit_seconds, 300)
            self.assertIsNone(build_env)
            self.assertIn("-enableCodeCoverage", build_opts.command)
            self.assertIn("build-for-testing", build_opts.command)

            test_opts, _, test_env = recorder.locked_calls[1]
            self.assertEqual(test_opts.limit_seconds, 450)
            self.assertEqual([p.pattern for p in test_opts.kill_patterns], [TEST_HOST_KILL_PATTERN])
            self.assertIn("test-without-building", test_opts.command)
            self.assertIn("-only-testing:" + TARGET_TEST, test_opts.command)
            self.assertIsNotNone(test_env)
            assert test_env is not None
            self.assertEqual(
                test_env["TEST_RUNNER_LLVM_PROFILE_FILE"],
                str(dd_path / "profraw" / "pzd8-%p.profraw"),
            )

            self.assertEqual(len(recorder.tool_calls), 3)
            merge_cmd, merge_out = recorder.tool_calls[0]
            self.assertEqual(merge_cmd[:4], ["xcrun", "llvm-profdata", "merge", "-sparse"])
            self.assertIsNone(merge_out)

            report_cmd, report_out = recorder.tool_calls[1]
            self.assertEqual(report_cmd[:3], ["xcrun", "llvm-cov", "report"])
            self.assertEqual(report_cmd[-2:], [str(binary_path), SOURCE_FILE])
            self.assertIsNone(report_out)

            export_cmd, export_out = recorder.tool_calls[2]
            self.assertEqual(export_cmd[:4], ["xcrun", "llvm-cov", "export", "-format=lcov"])
            self.assertEqual(export_cmd[-2:], [str(binary_path), SOURCE_FILE])
            self.assertEqual(export_out, lcov_path)

    def test_skip_buildおよびlcov未指定の分岐を検証する(self):
        """責務: `--skip-build` でビルド省略、`--lcov-output` 未指定で export 省略になることを検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            dd_path = Path(tmp_dir)
            recorder = _StepRecorder(binary=dd_path / "App.debug.dylib")
            args = self._base_args(dd_path, ["--skip-build"])
            with redirect_stderr(io.StringIO()):
                code = main(args, environ={"HOME": tmp_dir}, deps=recorder.make_deps(dd_path))
            self.assertEqual(code, 0)
            self.assertEqual(len(recorder.locked_calls), 1)
            self.assertIn("test-without-building", recorder.locked_calls[0][0].command)
            self.assertEqual(len(recorder.tool_calls), 2)

    def test_ビルドまたはテスト失敗時はその終了コードで後続を中断する(self):
        """責務: ビルド失敗(65)およびテスト時間上限(124)で後続ステップを実行せず終了コードを返すことを検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            dd_path = Path(tmp_dir)
            build_fail = _StepRecorder(lock_codes=[65])
            code1 = main(self._base_args(dd_path), environ={"HOME": tmp_dir}, deps=build_fail.make_deps(dd_path))
            self.assertEqual(code1, 65)
            self.assertEqual(len(build_fail.locked_calls), 1)
            self.assertEqual(build_fail.tool_calls, [])

            test_timeout = _StepRecorder(lock_codes=[0, 124])
            code2 = main(self._base_args(dd_path), environ={"HOME": tmp_dir}, deps=test_timeout.make_deps(dd_path))
            self.assertEqual(code2, 124)
            self.assertEqual(len(test_timeout.locked_calls), 2)
            self.assertEqual(test_timeout.tool_calls, [])

    def test_profrawが0件なら非0で中断しmergeを呼ばない(self):
        """責務: `.profraw` が生成されない場合に終了コード 1 とエラーメッセージを出して停止することを検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            dd_path = Path(tmp_dir)
            recorder = _StepRecorder(profraws=[], binary=dd_path / "App.debug.dylib")
            stderr_buf = io.StringIO()
            with redirect_stderr(stderr_buf):
                code = main(
                    self._base_args(dd_path, ["--skip-build"]),
                    environ={"HOME": tmp_dir},
                    deps=recorder.make_deps(dd_path),
                )
            self.assertEqual(code, 1)
            self.assertIn(COVERAGE_NOTE_PREFIX, stderr_buf.getvalue())
            self.assertEqual(recorder.tool_calls, [])

    def test_merge_バイナリ不在_report_exportの各失敗分岐を検証する(self):
        """責務: `llvm-profdata` 失敗、バイナリ不在、`llvm-cov report` 失敗、`export` 失敗で終了することを検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            dd_path = Path(tmp_dir)
            lcov_arg = ["--skip-build", "--lcov-output", str(dd_path / "out.lcov")]
            cases = [
                ("merge 失敗", [3], dd_path / "App", 3, 1),
                ("バイナリ不在", [0], None, 1, 1),
                ("report 失敗", [0, 4], dd_path / "App", 4, 2),
                ("export 失敗", [0, 0, 5], dd_path / "App", 5, 3),
            ]
            for label, tool_codes, binary, expected_code, expected_calls in cases:
                with self.subTest(label):
                    recorder = _StepRecorder(tool_codes=tool_codes, binary=binary)
                    with redirect_stderr(io.StringIO()):
                        code = main(
                            self._base_args(dd_path, lcov_arg),
                            environ={"HOME": tmp_dir},
                            deps=recorder.make_deps(dd_path),
                        )
                    self.assertEqual(code, expected_code)
                    self.assertEqual(len(recorder.tool_calls), expected_calls)


class ExternalToolRunnerTests(unittest.TestCase):
    """`run_external_tool` の実コマンド実行分岐の検証。"""

    def test_ファイル書き出しと存在しないコマンドの127を検証する(self):
        """責務: 出力先指定時のファイル作成と、起動不能コマンドの終了コード 127 を検証する。"""
        with tempfile.TemporaryDirectory() as tmp_dir:
            out_file = Path(tmp_dir) / "nested" / "report.txt"
            code = run_external_tool(
                [sys.executable, "-c", "print('ok-lcov')"],
                output_path=out_file,
            )
            self.assertEqual(code, 0)
            self.assertEqual(out_file.read_text().strip(), "ok-lcov")

            with redirect_stderr(io.StringIO()):
                missing_code = run_external_tool([str(Path(tmp_dir) / "no-such-tool")])
            self.assertEqual(missing_code, 127)
