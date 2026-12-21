"""アーキテクチャ検査の統合実行とレポート整形を担う。"""

import json
from typing import List, Sequence

from .layer_rules import DEFAULT_IMPORT_EXCEPTIONS, check_layer_imports
from .model import ArchitectureCheckResult, ImportException, Violation
from .modularization_plan import check_modularization_plan, load_modularization_plan


def _violation_sort_key(violation: Violation) -> tuple:
    """責務: 違反一覧の決定論的なソートキーを返す。"""
    return (
        violation.rule,
        violation.path,
        violation.line if violation.line is not None else 0,
        violation.message,
    )


def run_architecture_checks(
    root: str,
    exceptions: Sequence[ImportException] = DEFAULT_IMPORT_EXCEPTIONS,
) -> ArchitectureCheckResult:
    """責務: ルール A とルール B を順次実行し、検査結果モデルを返す。"""
    plan = load_modularization_plan(root)
    layer_violations, checked_files = check_layer_imports(
        root=root,
        plan=plan,
        exceptions=exceptions,
    )
    plan_violations = check_modularization_plan(root=root, plan=plan)
    all_violations = sorted(
        layer_violations + plan_violations,
        key=_violation_sort_key,
    )
    return ArchitectureCheckResult(
        checked_files=checked_files,
        violations=tuple(all_violations),
    )


def format_violation(violation: Violation) -> str:
    """責務: 1 件の違反を人間が読みやすい 1 行テキストへ整形する。"""
    location = (
        f"{violation.path}:{violation.line}"
        if violation.line is not None
        else violation.path
    )
    return f"[{violation.rule}] {location}: {violation.message}"


def format_text_report(
    result: ArchitectureCheckResult, verbose: bool = False
) -> List[str]:
    """責務: 検査結果全体を表示用の行リストへ整形する。"""
    lines: List[str] = []
    if result.passed:
        if verbose:
            lines.append(
                f"Architecture check passed ({result.checked_files} files checked, 0 violations)."
            )
        else:
            lines.append("OK: 0 architecture violations found.")
        return lines

    for violation in result.violations:
        lines.append(format_violation(violation))
    lines.append(
        f"FAILED: {len(result.violations)} architecture violation(s) found "
        f"({result.checked_files} files checked)."
    )
    return lines


def format_json_report(result: ArchitectureCheckResult) -> str:
    """責務: 検査結果を JSON 文字列へシリアライズする。"""
    payload = {
        "passed": result.passed,
        "checked_files": result.checked_files,
        "violation_count": len(result.violations),
        "violations": [
            {
                "rule": v.rule,
                "path": v.path,
                "line": v.line,
                "message": v.message,
            }
            for v in result.violations
        ],
    }
    return json.dumps(payload, ensure_ascii=False, indent=2)
