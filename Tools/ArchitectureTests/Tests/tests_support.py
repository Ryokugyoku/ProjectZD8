"""ArchitectureTests 単体テスト共通の補助機能を提供する。"""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Dict, Optional

TESTS_DIR = Path(__file__).resolve().parent
TOOL_DIR = TESTS_DIR.parent
REPO_ROOT = TOOL_DIR.parent.parent
CLI_SCRIPT = TOOL_DIR / "check_architecture.py"

if str(TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(TOOL_DIR))

DEFAULT_PLAN_MARKDOWN = """# 段階的なモジュール化 計画

## 状態の意味

| 状態 | 意味 |
| --- | --- |
| 未着手 | 型を移さない |
| 移行中 | 一部移動 |
| 移行済み | アプリ本体に作らない |

## 準備(一度だけ)

| 手順 | 内容 | 状態 |
| --- | --- | --- |
| 0-1 | パッケージ作成 | 完了 |
| 0-2 | アーキテクチャテスト | 完了 |
| 0-3 | Domain を ZD8Domain へ移す | {domain_status} |

## コンテキストと移す順番

| 順 | モジュール | 含む Feature | 状態 | 移す前の条件 |
| --- | --- | --- | --- | --- |
| 1 | `ZD8Account` | Authentication, Settings | {account_status} | 準備の完了 |
| 2 | `ZD8Vehicle` | VehicleManagement, Maintenance | {vehicle_status} | 準備の完了 |
"""


def make_temp_root(case: unittest.TestCase) -> Path:
    """責務: テスト終了時に自動削除される一時リポジトリルートを作成する。"""
    tmp = tempfile.TemporaryDirectory()
    case.addCleanup(tmp.cleanup)
    return Path(os.path.realpath(tmp.name))


def write_text(root: Path, relative_path: str, content: str) -> Path:
    """責務: 指定ルート配下に UTF-8 ファイルを書き出し、作成パスを返す。"""
    target = root / relative_path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content, encoding="utf-8")
    return target


def write_plan(
    root: Path,
    domain_status: str = "未着手",
    account_status: str = "未着手",
    vehicle_status: str = "未着手",
    raw_markdown: str = "",
) -> Path:
    """責務: Documentation/MODULARIZATION_PLAN.md を指定状態で作成する。"""
    content = (
        raw_markdown
        if raw_markdown
        else DEFAULT_PLAN_MARKDOWN.format(
            domain_status=domain_status,
            account_status=account_status,
            vehicle_status=vehicle_status,
        )
    )
    return write_text(root, "Documentation/MODULARIZATION_PLAN.md", content)


def run_cli_subprocess(
    *args: str,
    root: Optional[Path] = None,
    env: Optional[Dict[str, str]] = None,
) -> subprocess.CompletedProcess:
    """責務: check_architecture.py をサブプロセスで実行し結果を返す。"""
    merged_env = dict(os.environ if env is None else env)
    if root is not None:
        merged_env["ARCHITECTURE_TESTS_ROOT"] = str(root)
    return subprocess.run(
        [sys.executable, str(CLI_SCRIPT), *args],
        capture_output=True,
        text=True,
        timeout=30,
        env=merged_env,
    )
