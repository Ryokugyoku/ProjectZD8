"""2 段階分離方式でローカル実測カバレッジを計測・集計する実行エンジン。"""

import os
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, List, Mapping, Optional, Pattern, Sequence, Tuple

from .cli import EXIT_LAUNCH_FAILED, EXIT_UNEXPECTED, EXIT_USAGE, run_with_lock
from .coverage_options import CoverageOptions, parse_coverage_arguments
from .diagnostics import report_line
from .options import DEFAULT_LOCK_WAIT_SECONDS, RunOptions, UsageError
from .timing_settings import TimingSettings, load_timing_settings

COVERAGE_NOTE_PREFIX = "measure_coverage: "
TEST_HOST_KILL_PATTERN = r"Build/Products/.*/RevTorque Insight"
DEFAULT_LCOV_IGNORE_REGEX = "/(DerivedData|SourcePackages|ProjectZD8Tests)/"
DEFAULT_APP_NAME = "RevTorque Insight.app"
DEFAULT_APP_DEBUG_DYLIB = "RevTorque Insight.debug.dylib"
PROFRAW_DIR_NAME = "profraw"
PROFRAW_FILE_PATTERN = "pzd8-%p.profraw"
PROFDATA_FILE_NAME = "coverage.profdata"
PREVIEW_DYLIB_NAME = "__preview.dylib"
DEBUG_DYLIB_SUFFIX = ".debug.dylib"
XCRUN_EXECUTABLE = "xcrun"
BUILD_PRODUCTS_PARTS = ("Build", "Products")


def report_coverage_note(message: str) -> None:
    """責務: `measure_coverage` 固有の診断メッセージを標準エラーへ出力する。"""
    report_line(COVERAGE_NOTE_PREFIX + message)


def build_xcodebuild_base_args(options: CoverageOptions, enable_coverage: str) -> List[str]:
    """責務: ビルドとテストで共通する `xcodebuild` の基本引数リストを組み立てる。"""
    return [
        "xcodebuild",
        "-project", options.project,
        "-scheme", options.scheme,
        "-destination", options.destination,
        "-derivedDataPath", options.derived_data,
        "-enableCodeCoverage", enable_coverage,
        "CODE_SIGNING_ALLOWED=NO",
    ]


def build_build_command(options: CoverageOptions) -> List[str]:
    """責務: ステップ 1（計装あり `build-for-testing`）のコマンド列を返す。"""
    return build_xcodebuild_base_args(options, "YES") + ["build-for-testing"]


def build_test_command(options: CoverageOptions) -> List[str]:
    """責務: ステップ 2（計装収集あり `test-without-building`）のコマンド列を返す。"""
    command = build_xcodebuild_base_args(options, "NO") + ["test-without-building"]
    for target in options.only_testing:
        command.append("-only-testing:" + target)
    return command


def build_merge_command(profraw_files: Sequence[Path], profdata_path: Path) -> List[str]:
    """責務: `llvm-profdata merge` のコマンド列を組み立てる。"""
    return [
        XCRUN_EXECUTABLE, "llvm-profdata", "merge", "-sparse",
        *[str(path) for path in profraw_files],
        "-o", str(profdata_path),
    ]


def build_cov_report_command(
    profdata_path: Path,
    binary_path: Path,
    files: Sequence[str],
) -> List[str]:
    """責務: `llvm-cov report` のコマンド列を組み立てる。"""
    return [
        XCRUN_EXECUTABLE, "llvm-cov", "report",
        f"-instr-profile={profdata_path}",
        str(binary_path),
        *files,
    ]


def build_cov_export_command(
    profdata_path: Path,
    binary_path: Path,
    files: Sequence[str],
) -> List[str]:
    """責務: LCOV 形式の `llvm-cov export` コマンド列を組み立てる。"""
    return [
        XCRUN_EXECUTABLE, "llvm-cov", "export",
        "-format=lcov",
        f"-instr-profile={profdata_path}",
        f"-ignore-filename-regex={DEFAULT_LCOV_IGNORE_REGEX}",
        str(binary_path),
        *files,
    ]


def reset_profraw_dir(derived_data: Path) -> Path:
    """責務: 前回実行の `.profraw` を破棄し、空の `profraw` ディレクトリを用意する。"""
    profraw_dir = derived_data / PROFRAW_DIR_NAME
    if profraw_dir.exists():
        shutil.rmtree(profraw_dir)
    profraw_dir.mkdir(parents=True, exist_ok=True)
    return profraw_dir


def collect_profraw_files(profraw_dir: Path) -> List[Path]:
    """責務: `profraw_dir` 直下の `.profraw` ファイルをソート済みで返す。"""
    if not profraw_dir.is_dir():
        return []
    return sorted(path for path in profraw_dir.glob("*.profraw") if path.is_file())


def _binary_dir_for_app(app_bundle: Path) -> Path:
    """責務: `.app` バンドル内の実行ファイル格納ディレクトリを返す。"""
    macos_dir = app_bundle / "Contents" / "MacOS"
    if macos_dir.is_dir():
        return macos_dir
    return app_bundle


def _pick_preferred_candidate(
    entries: List[Path],
    preferred_path: Path,
    predicate: Callable[[Path], bool],
) -> Optional[Path]:
    """責務: 条件に合うファイル一覧から優先パスを優先して 1 件選ぶ。"""
    candidates = [path for path in entries if predicate(path)]
    if preferred_path in candidates:
        return preferred_path
    return candidates[0] if candidates else None


def _pick_binary_in_dir(binary_dir: Path, app_stem: str) -> Optional[Path]:
    """責務: ディレクトリ内から `.debug.dylib` 優先でカバレッジ対象バイナリを選ぶ。"""
    if not binary_dir.is_dir():
        return None
    entries = [path for path in sorted(binary_dir.iterdir()) if path.is_file()]
    dylib = _pick_preferred_candidate(
        entries,
        binary_dir / (app_stem + DEBUG_DYLIB_SUFFIX),
        lambda p: p.name.endswith(DEBUG_DYLIB_SUFFIX) and p.name != PREVIEW_DYLIB_NAME,
    )
    if dylib is not None:
        return dylib
    return _pick_preferred_candidate(
        entries,
        binary_dir / app_stem,
        lambda p: not p.name.endswith(".dylib") and os.access(p, os.X_OK),
    )


def _app_sort_key(app_bundle: Path, scheme: str) -> Tuple[int, int, str]:
    """責務: `Debug` 構成や対象スキーム名に一致する `.app` を優先するためのソートキーを返す。"""
    config_name = app_bundle.parent.name
    is_not_debug = 0 if config_name == "Debug" else 1
    is_not_target = 0 if app_bundle.name in (DEFAULT_APP_NAME, f"{scheme}.app") else 1
    return (is_not_debug, is_not_target, str(app_bundle))


def find_app_binary(derived_data: Path, scheme: str) -> Optional[Path]:
    """責務: DerivedData 配下から `.debug.dylib` 優先でアプリ本体バイナリを探索する。"""
    products_dir = derived_data.joinpath(*BUILD_PRODUCTS_PARTS)
    preferred = products_dir / "Debug" / DEFAULT_APP_NAME / "Contents" / "MacOS" / DEFAULT_APP_DEBUG_DYLIB
    if preferred.is_file():
        return preferred
    if not products_dir.is_dir():
        return None
    app_bundles = sorted(
        (path for path in products_dir.glob("*/*.app") if path.is_dir()),
        key=lambda path: _app_sort_key(path, scheme),
    )
    for app_bundle in app_bundles:
        candidate = _pick_binary_in_dir(_binary_dir_for_app(app_bundle), app_bundle.stem)
        if candidate is not None:
            return candidate
    return None


def run_external_tool(command: Sequence[str], output_path: Optional[Path] = None) -> int:
    """責務: 外部コマンドを実行し、必要なら標準出力を指定ファイルへ書き出す。"""
    try:
        if output_path is None:
            completed = subprocess.run(list(command), check=False)
            return completed.returncode
        output_path.parent.mkdir(parents=True, exist_ok=True)
        with open(output_path, "wb") as handle:
            completed = subprocess.run(list(command), stdout=handle, check=False)
        return completed.returncode
    except OSError as error:
        report_coverage_note("コマンドを実行できません: {!r} ({})".format(command[0], error))
        return EXIT_LAUNCH_FAILED


@dataclass(frozen=True)
class CoverageDependencies:
    """外部コマンド実行やファイル探索をテスト時に差し替えるための依存オブジェクト。"""

    run_locked: Callable[[RunOptions, TimingSettings, Optional[Mapping[str, str]]], int] = run_with_lock
    run_tool: Callable[[Sequence[str], Optional[Path]], int] = run_external_tool
    prepare_profraw_dir: Callable[[Path], Path] = reset_profraw_dir
    list_profraw_files: Callable[[Path], List[Path]] = collect_profraw_files
    find_binary: Callable[[Path, str], Optional[Path]] = find_app_binary


def _run_xcodebuild_step(
    command: List[str],
    limit_seconds: int,
    kill_patterns: List[Pattern[str]],
    settings: TimingSettings,
    deps: CoverageDependencies,
    env: Optional[Mapping[str, str]] = None,
) -> int:
    """責務: 既存の直列ロック＋時間上限つき実行機構を使って xcodebuild ステップを実行する。"""
    run_options = RunOptions(
        limit_seconds=limit_seconds,
        lock_wait_seconds=DEFAULT_LOCK_WAIT_SECONDS,
        kill_patterns=kill_patterns,
        command=command,
    )
    return deps.run_locked(run_options, settings, env)


def _export_lcov_if_requested(
    options: CoverageOptions,
    profdata_path: Path,
    binary_path: Path,
    deps: CoverageDependencies,
) -> int:
    """責務: `--lcov-output` 指定時に LCOV ファイルを書き出す。未指定なら 0 を返す。"""
    if options.lcov_output is None:
        return 0
    lcov_path = Path(options.lcov_output)
    export_cmd = build_cov_export_command(profdata_path, binary_path, options.files)
    exit_code = deps.run_tool(export_cmd, lcov_path)
    if exit_code != 0:
        report_coverage_note("lcov エクスポートに失敗しました (終了コード {})".format(exit_code))
        return exit_code
    report_coverage_note("LCOV を書き出しました: {}".format(lcov_path))
    return 0


def _merge_and_report(
    options: CoverageOptions,
    profraw_dir: Path,
    derived_data: Path,
    deps: CoverageDependencies,
) -> int:
    """責務: `.profraw` を結合してレポート表示および必要に応じた LCOV 書き出しを行う。"""
    profraw_files = deps.list_profraw_files(profraw_dir)
    if not profraw_files:
        report_coverage_note(".profraw ファイルが生成されませんでした: {}".format(profraw_dir))
        return EXIT_UNEXPECTED
    profdata_path = derived_data / PROFDATA_FILE_NAME
    merge_code = deps.run_tool(build_merge_command(profraw_files, profdata_path), None)
    if merge_code != 0:
        report_coverage_note("llvm-profdata merge に失敗しました (終了コード {})".format(merge_code))
        return merge_code
    binary_path = deps.find_binary(derived_data, options.scheme)
    if binary_path is None:
        report_coverage_note("対象アプリバイナリが見つかりません: {}".format(derived_data.joinpath(*BUILD_PRODUCTS_PARTS)))
        return EXIT_UNEXPECTED
    report_code = deps.run_tool(build_cov_report_command(profdata_path, binary_path, options.files), None)
    if report_code != 0:
        report_coverage_note("llvm-cov report に失敗しました (終了コード {})".format(report_code))
        return report_code
    return _export_lcov_if_requested(options, profdata_path, binary_path, deps)


def run_coverage(
    options: CoverageOptions,
    settings: TimingSettings,
    base_env: Mapping[str, str],
    deps: Optional[CoverageDependencies] = None,
) -> int:
    """責務: ビルド・テスト実行・プロファイル結合・レポート出力を順に実行し、終了コードを返す。"""
    active_deps = CoverageDependencies() if deps is None else deps
    derived_data = Path(options.derived_data)
    if not options.skip_build:
        build_code = _run_xcodebuild_step(
            build_build_command(options), options.build_limit, [], settings, active_deps,
        )
        if build_code != 0:
            return build_code
    profraw_dir = active_deps.prepare_profraw_dir(derived_data)
    test_env = dict(base_env)
    test_env["TEST_RUNNER_LLVM_PROFILE_FILE"] = str(profraw_dir / PROFRAW_FILE_PATTERN)
    kill_patterns = [re.compile(TEST_HOST_KILL_PATTERN)]
    test_code = _run_xcodebuild_step(
        build_test_command(options), options.test_limit, kill_patterns, settings, active_deps, env=test_env,
    )
    if test_code != 0:
        return test_code
    return _merge_and_report(options, profraw_dir, derived_data, active_deps)


def main(
    argv: Optional[Sequence[str]] = None,
    environ: Optional[Mapping[str, str]] = None,
    deps: Optional[CoverageDependencies] = None,
) -> int:
    """責務: 引数・環境変数を検証し、不正なら 2 を返し、正しければカバレッジ計測を実行する。"""
    env_map = os.environ if environ is None else environ
    arguments = sys.argv[1:] if argv is None else list(argv)
    try:
        options = parse_coverage_arguments(arguments, environ=env_map)
        settings = load_timing_settings(env_map)
    except UsageError as error:
        report_coverage_note("引数が不正です: {}".format(error))
        return EXIT_USAGE
    return run_coverage(options, settings, env_map, deps=deps)
