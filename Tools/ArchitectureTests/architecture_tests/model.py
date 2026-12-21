"""アーキテクチャ検査で扱うデータ型を定義する。"""

from dataclasses import dataclass
from typing import Optional, Tuple


@dataclass(frozen=True)
class SwiftImport:
    """Swift ファイルから抽出した 1 件の import 宣言。"""

    module: str
    line: int


@dataclass(frozen=True)
class ImportException:
    """層ルールで明示的に許可された例外的な import。"""

    relative_path: str
    module: str
    reason: str


@dataclass(frozen=True)
class ContextRule:
    """モジュール化計画書に記載された 1 コンテキストの定義。"""

    order: str
    module: str
    features: Tuple[str, ...]
    status: str


@dataclass(frozen=True)
class ModularizationPlan:
    """MODULARIZATION_PLAN.md から読み取ったモジュール化状態。"""

    domain_preparation_status: str
    contexts: Tuple[ContextRule, ...]


@dataclass(frozen=True)
class Violation:
    """検査で検出された 1 件のアーキテクチャ違反。"""

    rule: str
    path: str
    message: str
    line: Optional[int] = None


@dataclass(frozen=True)
class ArchitectureCheckResult:
    """アーキテクチャ検査全体の実行結果。"""

    checked_files: int
    violations: Tuple[Violation, ...]

    @property
    def passed(self) -> bool:
        """責務: 違反が 0 件で検査に合格したかを返す。"""
        return not self.violations
