"""アーキテクチャ検査ツールのコマンドライン入口を提供する。"""

import argparse
import os
import sys
from typing import List, Optional, TextIO

from .model import ArchitectureCheckResult
from .modularization_plan import PlanParseError
from .runner import format_json_report, format_text_report, run_architecture_checks

ROOT_ENV_VAR = "ARCHITECTURE_TESTS_ROOT"
EXIT_OK = 0
EXIT_FAILED = 1


class ArchitectureConfigError(Exception):
    """実行環境やルート指定の不正を表す例外。"""


def build_parser() -> argparse.ArgumentParser:
    """責務: CLI オプション定義を作成する。"""
    parser = argparse.ArgumentParser(
        description="ProjectZD8 の層境界およびモジュール化計画準拠を検査する"
    )
    parser.add_argument(
        "--verbose",
        "-v",
        action="store_true",
        help="合格時にも検査対象ファイル数などの詳細を出力する",
    )
    parser.add_argument(
        "--format",
        choices=("text", "json"),
        default="text",
        help="出力形式を指定する（既定: text）",
    )
    return parser


def resolve_root() -> str:
    """責務: ツールの配置位置または環境変数 ARCHITECTURE_TESTS_ROOT からルートを解決する。"""
    override = os.environ.get(ROOT_ENV_VAR)
    if override is not None:
        if not os.path.isdir(override):
            raise ArchitectureConfigError(
                f"{ROOT_ENV_VAR} が実在するディレクトリではありません: {override}"
            )
        return os.path.realpath(override)
    here = os.path.realpath(__file__)
    # cli.py -> architecture_tests -> ArchitectureTests -> Tools -> リポジトリルート
    return os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(here))))


def _write_output(
    result: ArchitectureCheckResult, fmt: str, verbose: bool, stdout: TextIO
) -> None:
    """責務: 指定フォーマットで検査結果を標準出力へ書き出す。"""
    if fmt == "json":
        stdout.write(format_json_report(result) + "\n")
        return
    lines = format_text_report(result, verbose=verbose)
    stdout.write("\n".join(lines) + "\n")


def main(
    argv: Optional[List[str]] = None,
    stdout: Optional[TextIO] = None,
    stderr: Optional[TextIO] = None,
) -> int:
    """責務: 引数解析と検査実行を行い、終了コード(0/1)を返す。"""
    args = build_parser().parse_args(argv)
    out = stdout if stdout is not None else sys.stdout
    err = stderr if stderr is not None else sys.stderr
    try:
        root = resolve_root()
        result = run_architecture_checks(root)
    except (ArchitectureConfigError, PlanParseError, OSError) as error:
        err.write(f"ERROR: {error}\n")
        return EXIT_FAILED

    _write_output(result, args.format, args.verbose, out)
    return EXIT_OK if result.passed else EXIT_FAILED
