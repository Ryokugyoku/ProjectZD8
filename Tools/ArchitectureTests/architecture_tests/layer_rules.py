"""各アーキテクチャ層の import 禁止ルールと例外・陳腐化検知(ルール A)を実装する。"""

import os
from typing import Dict, FrozenSet, List, Optional, Sequence, Set, Tuple

from .model import ImportException, ModularizationPlan, SwiftImport, Violation
from .safe_paths import list_swift_files, resolve_inside
from .swift_imports import extract_swift_imports

RULE_A_FORBIDDEN_IMPORT = "RULE_A_FORBIDDEN_IMPORT"
RULE_A_STALE_EXCEPTION = "RULE_A_STALE_EXCEPTION"

SCAN_ROOTS: Tuple[str, ...] = (
    "ProjectZD8/Domain",
    "ProjectZD8/Application",
    "ProjectZD8/Data",
    "ProjectZD8/Platform",
    "RecordingSessionLiveActivity",
    "Packages/Sources",
)

DOMAIN_FORBIDDEN_FRAMEWORKS: FrozenSet[str] = frozenset(
    {
        "SwiftUI",
        "GRDB",
        "SwiftData",
        "SQLite3",
        "UIKit",
        "AppKit",
        "CloudKit",
        "CoreBluetooth",
        "ActivityKit",
        "BackgroundTasks",
        "Charts",
        "PhotosUI",
        "Combine",
        "WeatherKit",
        "FoundationModels",
        "IOBluetooth",
        "IOKit",
        "Security",
        "AuthenticationServices",
        "UserNotifications",
        "CoreLocation",
        "ImageIO",
        "CryptoKit",
    }
)

APPLICATION_FORBIDDEN_MODULES: FrozenSet[str] = frozenset(
    {
        "SwiftUI",
        "GRDB",
        "SwiftData",
        "SQLite3",
        "UIKit",
        "AppKit",
        "CloudKit",
        "CoreBluetooth",
        "ActivityKit",
        "BackgroundTasks",
        "Charts",
        "PhotosUI",
        "IOBluetooth",
        "IOKit",
        "AuthenticationServices",
        "UserNotifications",
        "WeatherKit",
        "FoundationModels",
        "CoreLocation",
        "ImageIO",
    }
)

DATA_FORBIDDEN_MODULES: FrozenSet[str] = frozenset(
    {"SwiftUI", "AppKit", "UIKit", "Charts", "PhotosUI"}
)

PLATFORM_FORBIDDEN_MODULES: FrozenSet[str] = frozenset(
    {"GRDB", "SwiftData", "SQLite3"}
)

DEFAULT_IMPORT_EXCEPTIONS: Tuple[ImportException, ...] = (
    ImportException(
        relative_path="ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift",
        module="UIKit",
        reason="#if os(iOS) で UIApplication.shared.isIdleTimerDisabled を制御するデバイス境界アダプタのため",
    ),
)


def classify_layer(relative_path: str) -> Optional[str]:
    """責務: リポジトリ相対パスから所属アーキテクチャ層(Domain/Application/Data/Platform)を判定する。"""
    parts = relative_path.split("/")
    if len(parts) >= 2 and parts[0] == "ProjectZD8":
        if parts[1] in {"Domain", "Application", "Data", "Platform"}:
            return parts[1]
        return None
    if parts[0] == "RecordingSessionLiveActivity":
        return "Platform"
    if len(parts) >= 3 and parts[0] == "Packages" and parts[1] == "Sources":
        module_dir = parts[2]
        if module_dir == "ZD8Domain":
            return "Domain"
        if module_dir.startswith("ZD8"):
            return "Application"
    return None


def build_forbidden_sets(plan: ModularizationPlan) -> Dict[str, FrozenSet[str]]:
    """責務: 計画書のコンテキスト定義と連動した層別禁止モジュール集合を構築する。"""
    plan_context_modules = frozenset(
        ctx.module for ctx in plan.contexts if ctx.module != "ZD8Domain"
    )
    return {
        "Domain": DOMAIN_FORBIDDEN_FRAMEWORKS | plan_context_modules,
        "Application": APPLICATION_FORBIDDEN_MODULES,
        "Data": DATA_FORBIDDEN_MODULES,
        "Platform": PLATFORM_FORBIDDEN_MODULES,
    }


def is_forbidden_module(
    layer: str, module: str, forbidden_sets: Dict[str, FrozenSet[str]]
) -> bool:
    """責務: 指定層において該当モジュールの import が禁止されているかを判定する。"""
    if module in forbidden_sets.get(layer, frozenset()):
        return True
    return layer == "Domain" and module.startswith("ZD8") and module != "ZD8Domain"


def _collect_target_files(root: str) -> List[str]:
    """責務: ルール A の対象となる全 Swift ファイルの相対パスを重複なく返す。"""
    seen: Set[str] = set()
    ordered: List[str] = []
    for scan_dir in SCAN_ROOTS:
        for rel_path in list_swift_files(root, scan_dir):
            if rel_path not in seen:
                seen.add(rel_path)
                ordered.append(rel_path)
    return sorted(ordered)


def _inspect_file_imports(
    root: str,
    rel_path: str,
    layer: str,
    forbidden_sets: Dict[str, FrozenSet[str]],
    exception_keys: Set[Tuple[str, str]],
    used_exceptions: Set[Tuple[str, str]],
) -> List[Violation]:
    """責務: 1 ファイル内の import 宣言を検査し、許可例外以外の禁止違反を返す。"""
    resolved = resolve_inside(root, os.path.join(root, rel_path))
    if resolved is None or not os.path.isfile(resolved):
        return []
    with open(resolved, encoding="utf-8", errors="replace") as handle:
        source = handle.read()
    return _evaluate_imports(
        rel_path=rel_path,
        layer=layer,
        imports=extract_swift_imports(source),
        forbidden_sets=forbidden_sets,
        exception_keys=exception_keys,
        used_exceptions=used_exceptions,
    )


def _evaluate_imports(
    rel_path: str,
    layer: str,
    imports: Sequence[SwiftImport],
    forbidden_sets: Dict[str, FrozenSet[str]],
    exception_keys: Set[Tuple[str, str]],
    used_exceptions: Set[Tuple[str, str]],
) -> List[Violation]:
    """責務: 抽出済み import 列と層ルール・例外リストを照合する。"""
    violations: List[Violation] = []
    for imp in imports:
        if not is_forbidden_module(layer, imp.module, forbidden_sets):
            continue
        key = (rel_path, imp.module)
        if key in exception_keys:
            used_exceptions.add(key)
            continue
        violations.append(
            Violation(
                rule=RULE_A_FORBIDDEN_IMPORT,
                path=rel_path,
                line=imp.line,
                message=f"{layer} 層では '{imp.module}' の import が禁止されています",
            )
        )
    return violations


def _detect_stale_exceptions(
    root: str,
    exceptions: Sequence[ImportException],
    used_exceptions: Set[Tuple[str, str]],
) -> List[Violation]:
    """責務: ファイル消失や import 削除により不要となった許可例外を検出する。"""
    violations: List[Violation] = []
    for exc in exceptions:
        key = (exc.relative_path, exc.module)
        if key in used_exceptions:
            continue
        resolved = resolve_inside(root, os.path.join(root, exc.relative_path))
        if resolved is None or not os.path.isfile(resolved):
            detail = "対象ファイルが存在しないため許可例外が陳腐化しています"
        else:
            detail = (
                f"対象ファイル内に禁止モジュール '{exc.module}' の import が存在しないため"
                "許可例外が陳腐化しています"
            )
        violations.append(
            Violation(
                rule=RULE_A_STALE_EXCEPTION,
                path=exc.relative_path,
                message=f"{detail}（理由: {exc.reason}）",
            )
        )
    return violations


def check_layer_imports(
    root: str,
    plan: ModularizationPlan,
    exceptions: Sequence[ImportException] = DEFAULT_IMPORT_EXCEPTIONS,
) -> Tuple[List[Violation], int]:
    """責務: 対象層配下の全 Swift ファイルを検査し、違反リストと検査ファイル数を返す。"""
    forbidden_sets = build_forbidden_sets(plan)
    exception_keys = {(exc.relative_path, exc.module) for exc in exceptions}
    used_exceptions: Set[Tuple[str, str]] = set()
    violations: List[Violation] = []
    checked_files = 0

    for rel_path in _collect_target_files(root):
        layer = classify_layer(rel_path)
        if layer is None:
            continue
        checked_files += 1
        violations.extend(
            _inspect_file_imports(
                root=root,
                rel_path=rel_path,
                layer=layer,
                forbidden_sets=forbidden_sets,
                exception_keys=exception_keys,
                used_exceptions=used_exceptions,
            )
        )

    violations.extend(_detect_stale_exceptions(root, exceptions, used_exceptions))
    return violations, checked_files
