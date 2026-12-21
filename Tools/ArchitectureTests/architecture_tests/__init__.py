"""ProjectZD8 向けの静的アーキテクチャ検査パッケージ。"""

from .cli import main
from .model import (
    ArchitectureCheckResult,
    ContextRule,
    ImportException,
    ModularizationPlan,
    SwiftImport,
    Violation,
)
from .runner import run_architecture_checks

__all__ = [
    "ArchitectureCheckResult",
    "ContextRule",
    "ImportException",
    "ModularizationPlan",
    "SwiftImport",
    "Violation",
    "main",
    "run_architecture_checks",
]
