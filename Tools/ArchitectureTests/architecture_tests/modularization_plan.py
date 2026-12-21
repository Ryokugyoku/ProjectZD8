"""MODULARIZATION_PLAN.md の解析と移行済みコンテキスト配置禁止ルール(ルール B)を実装する。"""

import os
import re
from typing import Dict, FrozenSet, List, Optional, Sequence, Tuple

from .model import ContextRule, ModularizationPlan, Violation
from .safe_paths import (
    is_safe_feature_name,
    is_safe_module_name,
    list_swift_files,
    resolve_inside,
)

PLAN_RELATIVE_PATH = "Documentation/MODULARIZATION_PLAN.md"
RULE_B_DOMAIN_NOT_EMPTY = "RULE_B_DOMAIN_NOT_EMPTY"
RULE_B_MIGRATED_FEATURE_NOT_EMPTY = "RULE_B_MIGRATED_FEATURE_NOT_EMPTY"

_PREPARATION_SECTION = "## 準備(一度だけ)"
_CONTEXT_SECTION = "## コンテキストと移す順番"
_DOMAIN_PREPARATION_STEP = "0-3"

_PREPARATION_STATUSES: FrozenSet[str] = frozenset({"未着手", "完了"})
_CONTEXT_STATUSES: FrozenSet[str] = frozenset({"未着手", "移行中", "移行済み", "完了"})
_MIGRATED_STATUSES: FrozenSet[str] = frozenset({"移行済み", "完了"})

_SEPARATOR_CELL_PATTERN = re.compile(r"^:?-+:?$")


class PlanParseError(Exception):
    """MODULARIZATION_PLAN.md の不在または構造不正を表す例外。"""


def normalize_markdown_cell(raw: str) -> str:
    """責務: セル前後の空白と Markdown 装飾(**...**, __...__, `...`)を除去する。"""
    text = raw.strip()
    while len(text) >= 2:
        stripped = _strip_outer_markup(text)
        if stripped == text:
            break
        text = stripped.strip()
    return text


def _strip_outer_markup(text: str) -> str:
    """責務: 文字列外側の Markdown 装飾記号を 1 段階だけ剥がす。"""
    for marker in ("**", "__"):
        if len(text) >= len(marker) * 2 and text.startswith(marker) and text.endswith(marker):
            return text[len(marker) : -len(marker)]
    if len(text) >= 2 and text.startswith("`") and text.endswith("`"):
        return text[1:-1]
    return text


def _split_markdown_row(line: str) -> List[str]:
    """責務: Markdown テーブルの 1 行をセル配列へ分割する。"""
    stripped = line.strip()
    if stripped.startswith("|"):
        stripped = stripped[1:]
    if stripped.endswith("|"):
        stripped = stripped[:-1]
    return [cell.strip() for cell in stripped.split("|")]


def _is_separator_row(cells: Sequence[str]) -> bool:
    """責務: 行が Markdown テーブルの区切り行(| --- | ... |)かを判定する。"""
    if not cells:
        return False
    return all(bool(_SEPARATOR_CELL_PATTERN.match(cell.replace(" ", ""))) for cell in cells)


def _extract_section_lines(markdown: str, heading: str) -> List[str]:
    """責務: 指定の '##' 見出しから次の '##' 見出し手前までの行を返す。"""
    lines = markdown.splitlines()
    start_index: Optional[int] = None
    for idx, line in enumerate(lines):
        if line.strip() == heading:
            start_index = idx + 1
            break
    if start_index is None:
        raise PlanParseError(f"必須セクションが見つかりません: {heading}")

    section_lines: List[str] = []
    for line in lines[start_index:]:
        if line.strip().startswith("## "):
            break
        section_lines.append(line)
    return section_lines


def _extract_first_table(
    section_lines: Sequence[str], section_name: str
) -> Tuple[List[str], List[List[str]]]:
    """責務: セクション内の最初の Markdown テーブルからヘッダとデータ行を抽出する。"""
    table_lines: List[str] = []
    in_table = False
    for line in section_lines:
        stripped = line.strip()
        if stripped.startswith("|") and "|" in stripped[1:]:
            in_table = True
            table_lines.append(stripped)
        elif in_table:
            break

    if len(table_lines) < 3:
        raise PlanParseError(f"セクション '{section_name}' に有効なテーブルがありません")

    headers = [normalize_markdown_cell(c) for c in _split_markdown_row(table_lines[0])]
    separator = _split_markdown_row(table_lines[1])
    if len(separator) != len(headers) or not _is_separator_row(separator):
        raise PlanParseError(f"セクション '{section_name}' のテーブル区切り行が不正です")

    rows: List[List[str]] = []
    for row_line in table_lines[2:]:
        cells = [normalize_markdown_cell(c) for c in _split_markdown_row(row_line)]
        if len(cells) != len(headers):
            raise PlanParseError(
                f"セクション '{section_name}' の列数がヘッダと一致しません"
            )
        rows.append(cells)
    return headers, rows


def _rows_to_dicts(
    headers: Sequence[str],
    rows: Sequence[Sequence[str]],
    required_columns: Sequence[str],
    section_name: str,
) -> List[Dict[str, str]]:
    """責務: 必須列の存在を検証したうえで各行を辞書へ変換する。"""
    missing = [col for col in required_columns if col not in headers]
    if missing:
        raise PlanParseError(
            f"セクション '{section_name}' に必須列がありません: {', '.join(missing)}"
        )
    return [dict(zip(headers, row)) for row in rows]


def _parse_preparation_status(markdown: str) -> str:
    """責務: 準備テーブルから手順 0-3 の状態を取得・検証する。"""
    section = _extract_section_lines(markdown, _PREPARATION_SECTION)
    headers, rows = _extract_first_table(section, _PREPARATION_SECTION)
    records = _rows_to_dicts(headers, rows, ("手順", "状態"), _PREPARATION_SECTION)

    matched = [r["状態"] for r in records if r["手順"] == _DOMAIN_PREPARATION_STEP]
    if len(matched) != 1:
        raise PlanParseError(
            f"準備テーブルに手順 '{_DOMAIN_PREPARATION_STEP}' が一意に存在しません"
        )
    status = matched[0]
    if status not in _PREPARATION_STATUSES:
        raise PlanParseError(f"準備テーブルに未知の状態値があります: {status}")
    return status


def _parse_features_cell(raw_features: str, module_name: str) -> Tuple[str, ...]:
    """責務: '含む Feature' セルを分割・正規化し、安全な識別子かを検証する。"""
    features = [normalize_markdown_cell(item) for item in raw_features.split(",")]
    if any(not is_safe_feature_name(f) for f in features):
        raise PlanParseError(
            f"コンテキスト '{module_name}' の Feature 名が不正です: {raw_features}"
        )
    return tuple(features)


def _parse_contexts(markdown: str) -> Tuple[ContextRule, ...]:
    """責務: コンテキストテーブルを解析し、全行の妥当性を検証して返す。"""
    section = _extract_section_lines(markdown, _CONTEXT_SECTION)
    headers, rows = _extract_first_table(section, _CONTEXT_SECTION)
    records = _rows_to_dicts(
        headers, rows, ("順", "モジュール", "含む Feature", "状態"), _CONTEXT_SECTION
    )

    contexts: List[ContextRule] = []
    for record in records:
        module = record["モジュール"]
        if not is_safe_module_name(module):
            raise PlanParseError(f"コンテキストのモジュール名が不正です: {module}")
        status = record["状態"]
        if status not in _CONTEXT_STATUSES:
            raise PlanParseError(
                f"コンテキスト '{module}' に未知の状態値があります: {status}"
            )
        features = _parse_features_cell(record["含む Feature"], module)
        contexts.append(
            ContextRule(
                order=record["順"],
                module=module,
                features=features,
                status=status,
            )
        )
    return tuple(contexts)


def load_modularization_plan(root: str) -> ModularizationPlan:
    """責務: リポジトリ内の MODULARIZATION_PLAN.md を読み込み検証済みモデルを返す。"""
    plan_path = os.path.join(root, PLAN_RELATIVE_PATH)
    resolved = resolve_inside(root, plan_path)
    if resolved is None or not os.path.isfile(resolved):
        raise PlanParseError(f"計画書が見つかりません: {PLAN_RELATIVE_PATH}")
    with open(resolved, encoding="utf-8") as handle:
        markdown = handle.read()
    domain_status = _parse_preparation_status(markdown)
    contexts = _parse_contexts(markdown)
    return ModularizationPlan(
        domain_preparation_status=domain_status,
        contexts=contexts,
    )


def _collect_checked_swift_files(root: str, relative_dir: str) -> List[str]:
    """責務: 対象ディレクトリのルート内安全性を検証した上で .swift 一覧を返す。"""
    if resolve_inside(root, os.path.join(root, relative_dir)) is None:
        raise PlanParseError(f"対象パスがルート外を参照しています: {relative_dir}")
    return list_swift_files(root, relative_dir)


def check_modularization_plan(root: str, plan: ModularizationPlan) -> List[Violation]:
    """責務: 移行完了済みの Domain または Feature に残存する .swift ファイルを違反として返す。"""
    violations: List[Violation] = []
    if plan.domain_preparation_status == "完了":
        for rel_path in _collect_checked_swift_files(root, "ProjectZD8/Domain"):
            violations.append(
                Violation(
                    rule=RULE_B_DOMAIN_NOT_EMPTY,
                    path=rel_path,
                    message=(
                        "準備 0-3 が完了済みのため ProjectZD8/Domain/ に "
                        "Swift ファイルを配置できません（ZD8Domain モジュールへ配置してください）"
                    ),
                )
            )

    for ctx in plan.contexts:
        if ctx.status not in _MIGRATED_STATUSES:
            continue
        for feature in ctx.features:
            feature_dir = f"ProjectZD8/Application/Features/{feature}"
            for rel_path in _collect_checked_swift_files(root, feature_dir):
                violations.append(
                    Violation(
                        rule=RULE_B_MIGRATED_FEATURE_NOT_EMPTY,
                        path=rel_path,
                        message=(
                            f"コンテキスト {ctx.module}（状態: {ctx.status}）に属する "
                            f"Feature '{feature}' の Swift ファイルをアプリ本体に配置できません"
                        ),
                    )
                )
    return violations
