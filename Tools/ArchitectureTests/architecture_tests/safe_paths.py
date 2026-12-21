"""ルート境界と安全なパス走査・識別子検証を提供する。"""

import os
import re
from typing import List, Optional

EXCLUDED_DIRS = frozenset({".build", ".swiftpm", ".git", "DerivedData"})
_FEATURE_NAME_PATTERN = re.compile(r"^[A-Za-z]\w*$", re.ASCII)
_MODULE_NAME_PATTERN = re.compile(r"^[A-Za-z]\w*$", re.ASCII)


def resolve_inside(root: str, path: str) -> Optional[str]:
    """責務: path の実パスが root の実パス配下なら実パスを、外なら None を返す。"""
    real_root = os.path.realpath(root)
    real_path = os.path.realpath(path)
    try:
        common = os.path.commonpath([real_root, real_path])
    except ValueError:
        return None
    return real_path if common == real_root else None


def is_safe_feature_name(name: str) -> bool:
    """責務: Feature 名が安全な単一ディレクトリ識別子かを検証する。"""
    return bool(_FEATURE_NAME_PATTERN.match(name))


def is_safe_module_name(name: str) -> bool:
    """責務: モジュール名が安全な Swift モジュール識別子かを検証する。"""
    return bool(_MODULE_NAME_PATTERN.match(name))


def list_swift_files(root: str, relative_dir: str) -> List[str]:
    """責務: relative_dir 配下の安全な .swift ファイル一覧を POSIX 相対パスで返す。"""
    target_path = os.path.join(root, relative_dir)
    resolved_dir = resolve_inside(root, target_path)
    if resolved_dir is None or not os.path.isdir(resolved_dir):
        return []

    found: List[str] = []
    for dirpath, dirnames, filenames in os.walk(resolved_dir, followlinks=False):
        dirnames[:] = sorted(d for d in dirnames if d not in EXCLUDED_DIRS)
        for filename in sorted(filenames):
            if not filename.endswith(".swift"):
                continue
            candidate = os.path.join(dirpath, filename)
            if resolve_inside(root, candidate) is None:
                continue
            rel = os.path.relpath(candidate, resolved_dir)
            joined = os.path.join(relative_dir, rel) if rel != "." else relative_dir
            found.append(joined.replace(os.sep, "/"))
    return sorted(found)
