"""layer_rules.py の層判定・禁止 import 検知・例外許可・陳腐化検知を検証する単体テスト。"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tests_support  # noqa: E402, F401

from architecture_tests.layer_rules import (  # noqa: E402
    DEFAULT_IMPORT_EXCEPTIONS,
    RULE_A_FORBIDDEN_IMPORT,
    RULE_A_STALE_EXCEPTION,
    _inspect_file_imports,
    build_forbidden_sets,
    check_layer_imports,
    classify_layer,
    is_forbidden_module,
)
from architecture_tests.model import ContextRule, ImportException, ModularizationPlan  # noqa: E402


class TestLayerRules(unittest.TestCase):
    """ルール A（層の import 禁止・例外リスト・陳腐化検知）を検証する。"""

    def _sample_plan(self) -> ModularizationPlan:
        return ModularizationPlan(
            domain_preparation_status="未着手",
            contexts=(
                ContextRule("1", "ZD8Account", ("Authentication", "Settings"), "未着手"),
                ContextRule("2", "ZD8Vehicle", ("VehicleManagement",), "移行中"),
            ),
        )

    def test_classify_layer_all_patterns(self) -> None:
        """責務: アプリ本体・LiveActivity・Packages/Sources（ZD8Domain 優先）の層判定を検証する。"""
        self.assertEqual(classify_layer("ProjectZD8/Domain/Entity.swift"), "Domain")
        self.assertEqual(classify_layer("ProjectZD8/Application/UseCase.swift"), "Application")
        self.assertEqual(classify_layer("ProjectZD8/Data/Repo.swift"), "Data")
        self.assertEqual(classify_layer("ProjectZD8/Platform/iOS/RootView.swift"), "Platform")
        self.assertEqual(classify_layer("RecordingSessionLiveActivity/Widget.swift"), "Platform")
        self.assertEqual(classify_layer("Packages/Sources/ZD8Domain/Value.swift"), "Domain")
        self.assertEqual(classify_layer("Packages/Sources/ZD8Account/SignIn.swift"), "Application")

        self.assertIsNone(classify_layer("ProjectZD8/App/Main.swift"))
        self.assertIsNone(classify_layer("ProjectZD8/App.swift"))
        self.assertIsNone(classify_layer("Packages/Sources/ThirdParty/Helper.swift"))
        self.assertIsNone(classify_layer("Packages/Tests/ZD8AccountTests/SignInTests.swift"))
        self.assertIsNone(classify_layer("Tools/ArchitectureTests/check_architecture.py"))

    def test_is_forbidden_module_domain_and_other_layers(self) -> None:
        """責務: Domain のフレームワーク/他 ZD8* 禁止と Application/Data/Platform 境界を検証する。"""
        forbidden = build_forbidden_sets(self._sample_plan())

        # Domain: Foundation と ZD8Domain のみ許可、他 ZD8* や Combine/CryptoKit 等は禁止
        self.assertFalse(is_forbidden_module("Domain", "Foundation", forbidden))
        self.assertFalse(is_forbidden_module("Domain", "ZD8Domain", forbidden))
        self.assertTrue(is_forbidden_module("Domain", "SwiftUI", forbidden))
        self.assertTrue(is_forbidden_module("Domain", "Combine", forbidden))
        self.assertTrue(is_forbidden_module("Domain", "CryptoKit", forbidden))
        self.assertTrue(is_forbidden_module("Domain", "ZD8Account", forbidden))
        self.assertTrue(is_forbidden_module("Domain", "ZD8UnlistedContext", forbidden))

        # Application: Observation/Combine/CryptoKit/ZD8Domain は許可、SwiftUI/GRDB は禁止
        self.assertFalse(is_forbidden_module("Application", "Foundation", forbidden))
        self.assertFalse(is_forbidden_module("Application", "Observation", forbidden))
        self.assertFalse(is_forbidden_module("Application", "Combine", forbidden))
        self.assertFalse(is_forbidden_module("Application", "CryptoKit", forbidden))
        self.assertFalse(is_forbidden_module("Application", "ZD8Domain", forbidden))
        self.assertTrue(is_forbidden_module("Application", "SwiftUI", forbidden))
        self.assertTrue(is_forbidden_module("Application", "GRDB", forbidden))

        # Data: GRDB/CloudKit は許可、UI 系は禁止
        self.assertFalse(is_forbidden_module("Data", "GRDB", forbidden))
        self.assertFalse(is_forbidden_module("Data", "CloudKit", forbidden))
        self.assertTrue(is_forbidden_module("Data", "SwiftUI", forbidden))
        self.assertTrue(is_forbidden_module("Data", "UIKit", forbidden))

        # Platform: SwiftUI/Charts は許可、DB 系は禁止
        self.assertFalse(is_forbidden_module("Platform", "SwiftUI", forbidden))
        self.assertFalse(is_forbidden_module("Platform", "Charts", forbidden))
        self.assertTrue(is_forbidden_module("Platform", "GRDB", forbidden))
        self.assertTrue(is_forbidden_module("Platform", "SwiftData", forbidden))
        self.assertTrue(is_forbidden_module("Platform", "SQLite3", forbidden))

        # 未知層は禁止集合が空のため False
        self.assertFalse(is_forbidden_module("Unknown", "SwiftUI", forbidden))

    def test_check_layer_imports_passes_with_allowed_imports_and_valid_exception(self) -> None:
        """責務: 正常系ファイルと構造化例外リスト一致ファイルで違反 0 件となることを検証する。"""
        root = tests_support.make_temp_root(self)
        tests_support.write_text(root, "ProjectZD8/Domain/Trip.swift", "import Foundation\n")
        tests_support.write_text(root, "Packages/Sources/ZD8Domain/Core.swift", "import Foundation\n")
        tests_support.write_text(
            root,
            "ProjectZD8/Application/TripUseCase.swift",
            "import Foundation\nimport Observation\nimport Synchronization\nimport ZD8Domain\n",
        )
        tests_support.write_text(
            root,
            "Packages/Sources/ZD8Account/AuthUseCase.swift",
            "import Foundation\nimport ZD8Domain\n",
        )
        tests_support.write_text(
            root,
            "ProjectZD8/Data/GRDBTripRepository.swift",
            "import Foundation\nimport GRDB\nimport CloudKit\n",
        )
        tests_support.write_text(
            root,
            "ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift",
            "#if os(iOS)\nimport UIKit\n#endif\n",
        )
        tests_support.write_text(
            root,
            "ProjectZD8/Platform/iOS/HomeView.swift",
            "import SwiftUI\nimport Charts\n",
        )
        tests_support.write_text(
            root,
            "RecordingSessionLiveActivity/LiveWidget.swift",
            "import SwiftUI\nimport ActivityKit\n",
        )
        # Packages/Sources/OtherLib は classify_layer が None を返し checked_files から除外される
        tests_support.write_text(
            root,
            "Packages/Sources/OtherLib/Misc.swift",
            "import SwiftUI\nimport GRDB\n",
        )

        violations, checked_files = check_layer_imports(
            root=str(root),
            plan=self._sample_plan(),
            exceptions=DEFAULT_IMPORT_EXCEPTIONS,
        )
        self.assertEqual(violations, [])
        self.assertEqual(checked_files, 8)

    def test_check_layer_imports_detects_forbidden_imports_across_all_layers(self) -> None:
        """責務: 各層および例外対象外の禁止 import を正確な rule/path/line/message で検出する。"""
        root = tests_support.make_temp_root(self)
        tests_support.write_text(
            root,
            "ProjectZD8/Domain/BadDomain.swift",
            "import Foundation\nimport SwiftUI\nimport ZD8Account\n",
        )
        tests_support.write_text(
            root,
            "Packages/Sources/ZD8Domain/BadPkgDomain.swift",
            "import GRDB\n",
        )
        tests_support.write_text(
            root,
            "ProjectZD8/Application/BadApp.swift",
            "import GRDB\n",
        )
        tests_support.write_text(
            root,
            "Packages/Sources/ZD8Account/BadPkgApp.swift",
            "import SwiftUI\n",
        )
        tests_support.write_text(
            root,
            "ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift",
            "import UIKit\nimport SwiftUI\n",
        )
        tests_support.write_text(
            root,
            "ProjectZD8/Data/OtherData.swift",
            "#if os(iOS)\nimport UIKit\n#endif\n",
        )
        tests_support.write_text(
            root,
            "ProjectZD8/Platform/MacView.swift",
            "import GRDB\n",
        )
        tests_support.write_text(
            root,
            "RecordingSessionLiveActivity/BadWidget.swift",
            "import SwiftData\n",
        )

        violations, checked_files = check_layer_imports(
            root=str(root),
            plan=self._sample_plan(),
            exceptions=DEFAULT_IMPORT_EXCEPTIONS,
        )
        self.assertEqual(checked_files, 8)
        observed = [(v.rule, v.path, v.line, v.message) for v in violations]
        self.assertEqual(
            observed,
            [
                (
                    RULE_A_FORBIDDEN_IMPORT,
                    "Packages/Sources/ZD8Account/BadPkgApp.swift",
                    1,
                    "Application 層では 'SwiftUI' の import が禁止されています",
                ),
                (
                    RULE_A_FORBIDDEN_IMPORT,
                    "Packages/Sources/ZD8Domain/BadPkgDomain.swift",
                    1,
                    "Domain 層では 'GRDB' の import が禁止されています",
                ),
                (
                    RULE_A_FORBIDDEN_IMPORT,
                    "ProjectZD8/Application/BadApp.swift",
                    1,
                    "Application 層では 'GRDB' の import が禁止されています",
                ),
                (
                    RULE_A_FORBIDDEN_IMPORT,
                    "ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift",
                    2,
                    "Data 層では 'SwiftUI' の import が禁止されています",
                ),
                (
                    RULE_A_FORBIDDEN_IMPORT,
                    "ProjectZD8/Data/OtherData.swift",
                    2,
                    "Data 層では 'UIKit' の import が禁止されています",
                ),
                (
                    RULE_A_FORBIDDEN_IMPORT,
                    "ProjectZD8/Domain/BadDomain.swift",
                    2,
                    "Domain 層では 'SwiftUI' の import が禁止されています",
                ),
                (
                    RULE_A_FORBIDDEN_IMPORT,
                    "ProjectZD8/Domain/BadDomain.swift",
                    3,
                    "Domain 層では 'ZD8Account' の import が禁止されています",
                ),
                (
                    RULE_A_FORBIDDEN_IMPORT,
                    "ProjectZD8/Platform/MacView.swift",
                    1,
                    "Platform 層では 'GRDB' の import が禁止されています",
                ),
                (
                    RULE_A_FORBIDDEN_IMPORT,
                    "RecordingSessionLiveActivity/BadWidget.swift",
                    1,
                    "Platform 層では 'SwiftData' の import が禁止されています",
                ),
            ],
        )

    def test_detect_stale_exceptions_when_file_missing_or_import_removed(self) -> None:
        """責務: 例外対象ファイルの消失および許可 import 削除の両方で RULE_A_STALE_EXCEPTION を検出する。"""
        root = tests_support.make_temp_root(self)
        # ケース1: ファイルが存在しない
        violations_missing, _ = check_layer_imports(
            root=str(root),
            plan=self._sample_plan(),
            exceptions=(
                ImportException(
                    relative_path="ProjectZD8/Data/Missing.swift",
                    module="UIKit",
                    reason="missing file test",
                ),
            ),
        )
        self.assertEqual(len(violations_missing), 1)
        self.assertEqual(violations_missing[0].rule, RULE_A_STALE_EXCEPTION)
        self.assertEqual(violations_missing[0].path, "ProjectZD8/Data/Missing.swift")
        self.assertIsNone(violations_missing[0].line)
        self.assertIn("対象ファイルが存在しないため許可例外が陳腐化しています", violations_missing[0].message)
        self.assertIn("missing file test", violations_missing[0].message)

        # ケース2: ファイルは存在するが UIKit の import が削除された
        tests_support.write_text(
            root,
            "ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift",
            "import Foundation\n",
        )
        violations_removed, _ = check_layer_imports(
            root=str(root),
            plan=self._sample_plan(),
            exceptions=DEFAULT_IMPORT_EXCEPTIONS,
        )
        self.assertEqual(len(violations_removed), 1)
        self.assertEqual(violations_removed[0].rule, RULE_A_STALE_EXCEPTION)
        self.assertEqual(
            violations_removed[0].path,
            "ProjectZD8/Data/Devices/IOSVehicleConnectionScreenSleepInhibitor.swift",
        )
        self.assertIsNone(violations_removed[0].line)
        self.assertIn("禁止モジュール 'UIKit' の import が存在しないため", violations_removed[0].message)

    def test_inspect_file_imports_missing_or_outside_returns_empty(self) -> None:
        """責務: _inspect_file_imports が存在しないファイルに対し空リストを返すことを検証する。"""
        root = tests_support.make_temp_root(self)
        forbidden = build_forbidden_sets(self._sample_plan())
        result = _inspect_file_imports(
            root=str(root),
            rel_path="ProjectZD8/Domain/NonExistent.swift",
            layer="Domain",
            forbidden_sets=forbidden,
            exception_keys=set(),
            used_exceptions=set(),
        )
        self.assertEqual(result, [])


if __name__ == "__main__":
    unittest.main()
