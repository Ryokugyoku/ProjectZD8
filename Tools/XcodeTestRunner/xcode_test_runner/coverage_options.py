"""カバレッジ計測コマンドの引数を解釈し、`CoverageOptions` へまとめる。"""

import argparse
import os
from dataclasses import dataclass
from typing import List, Mapping, Optional, Sequence

from .options import RaisingParser, parse_limit_seconds
from .timing_settings import LOCK_PARENT_SEGMENTS, home_directory

DEFAULT_DESTINATION = "platform=macOS"
DEFAULT_DERIVED_DATA_DIR_NAME = "coverage-dd"
DEFAULT_BUILD_LIMIT_SECONDS = 600
DEFAULT_TEST_LIMIT_SECONDS = 600
DEFAULT_PROJECT = "ProjectZD8.xcodeproj"
DEFAULT_SCHEME = "ProjectZD8"


@dataclass(frozen=True)
class CoverageOptions:
    """2 段階カバレッジ計測の実行指定を保持する。"""

    only_testing: List[str]
    files: List[str]
    destination: str
    derived_data: str
    lcov_output: Optional[str]
    skip_build: bool
    build_limit: int
    test_limit: int
    project: str
    scheme: str


def default_derived_data_path(environ: Mapping[str, str]) -> str:
    """責務: ユーザー専用キャッシュ配下の既定 DerivedData パスを返す。"""
    return os.path.join(home_directory(environ), *LOCK_PARENT_SEGMENTS, DEFAULT_DERIVED_DATA_DIR_NAME)


def _non_empty_text(text: str) -> str:
    """責務: 空または空白のみの文字列を拒否し、前後の余分な状態を保った値を返す。"""
    if not text.strip():
        raise argparse.ArgumentTypeError("空でない文字列が必要です: {!r}".format(text))
    return text


def build_coverage_parser(default_derived_data: str) -> argparse.ArgumentParser:
    """責務: カバレッジ計測用 CLI オプションのパーサーを構築する。"""
    parser = RaisingParser(
        prog="measure_coverage.py",
        description="2 段階分離方式で xcodebuild の実測カバレッジを計測する",
        allow_abbrev=False,
    )
    parser.add_argument(
        "--only-testing",
        type=_non_empty_text,
        action="extend",
        nargs="+",
        required=True,
        metavar="TARGET",
    )
    parser.add_argument(
        "--files",
        type=_non_empty_text,
        action="extend",
        nargs="+",
        default=[],
        metavar="FILE",
    )
    parser.add_argument("--destination", type=_non_empty_text, default=DEFAULT_DESTINATION, metavar="DEST")
    parser.add_argument("--derived-data", type=_non_empty_text, default=default_derived_data, metavar="PATH")
    parser.add_argument("--lcov-output", type=_non_empty_text, default=None, metavar="PATH")
    parser.add_argument("--skip-build", action="store_true")
    parser.add_argument(
        "--build-limit",
        type=parse_limit_seconds,
        default=DEFAULT_BUILD_LIMIT_SECONDS,
        metavar="SECONDS",
    )
    parser.add_argument(
        "--test-limit",
        type=parse_limit_seconds,
        default=DEFAULT_TEST_LIMIT_SECONDS,
        metavar="SECONDS",
    )
    parser.add_argument("--project", type=_non_empty_text, default=DEFAULT_PROJECT, metavar="PATH")
    parser.add_argument("--scheme", type=_non_empty_text, default=DEFAULT_SCHEME, metavar="NAME")
    return parser


def parse_coverage_arguments(
    argv: Sequence[str],
    environ: Optional[Mapping[str, str]] = None,
) -> CoverageOptions:
    """責務: 引数列を検証して `CoverageOptions` を返す。不正時は `UsageError` を送出する。"""
    env_map = os.environ if environ is None else environ
    default_dd = default_derived_data_path(env_map)
    namespace = build_coverage_parser(default_dd).parse_args(list(argv))
    return CoverageOptions(
        only_testing=list(namespace.only_testing),
        files=list(namespace.files),
        destination=namespace.destination,
        derived_data=namespace.derived_data,
        lcov_output=namespace.lcov_output,
        skip_build=bool(namespace.skip_build),
        build_limit=namespace.build_limit,
        test_limit=namespace.test_limit,
        project=namespace.project,
        scheme=namespace.scheme,
    )
