import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehiclePIDSelectionContent` の絞り込み、検索、16 進表記整形を検証します。
@MainActor
final class VehiclePIDSelectionContentTests: XCTestCase {
    /// `FilterOption` の識別子・タイトルキー・一致判定と `enabledCount` を検証します。
    ///
    /// 責務: `all` / `enabled` / `disabled` の全分岐と有効件数カウントを確認します。
    func testFilterOptionAndEnabledCount() {
        let items = [
            VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x01, pid: 0x0C), nameKey: "pid.rpm", isEnabled: true, vehicleModelCode: nil),
            VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x01, pid: 0x0D), nameKey: "pid.speed", isEnabled: false, vehicleModelCode: nil),
            VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x21, pid: 0x02), nameKey: nil, isEnabled: true, vehicleModelCode: "ZD8")
        ]

        XCTAssertEqual(VehiclePIDSelectionContent.FilterOption.all.id, "all")
        XCTAssertEqual(VehiclePIDSelectionContent.FilterOption.enabled.titleKey, "garage.pid_settings.filter.enabled")
        XCTAssertEqual(VehiclePIDSelectionContent.FilterOption.disabled.titleKey, "garage.pid_settings.filter.disabled")
        XCTAssertEqual(VehiclePIDSelectionContent.FilterOption.all.titleKey, "garage.pid_settings.filter.all")
        XCTAssertEqual(VehiclePIDSelectionContent.enabledCount(in: items), 2)

        let enabledOnly = VehiclePIDSelectionContent.filteredItems(from: items, filter: .enabled, query: "") { $0 }
        XCTAssertEqual(enabledOnly.map(\.id.pid), [0x0C, 0x02])

        let disabledOnly = VehiclePIDSelectionContent.filteredItems(from: items, filter: .disabled, query: "") { $0 }
        XCTAssertEqual(disabledOnly.map(\.id.pid), [0x0D])
    }

    /// 名称・`MODE XX · PID YY`・16 進 PID 番号の各検索条件と `servicePIDText` を検証します。
    ///
    /// 責務: 大文字小文字無視の検索一致および `nameKey == nil` 項目の検索安全性を確認します。
    func testSearchQueryMatchingAndServicePIDText() {
        let rpm = VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x01, pid: 0x0C), nameKey: "pid.rpm", isEnabled: true, vehicleModelCode: nil)
        let custom = VehiclePIDSelectionItem(id: OBDPIDRequest(service: 0x21, pid: 0x0A), nameKey: nil, isEnabled: true, vehicleModelCode: "ZD8")
        let names = ["pid.rpm": "Engine RPM"]

        XCTAssertEqual(VehiclePIDSelectionContent.servicePIDText(rpm.id), "MODE 01 · PID 0C")
        XCTAssertEqual(VehiclePIDSelectionContent.servicePIDText(custom.id), "MODE 21 · PID 0A")

        let byName = VehiclePIDSelectionContent.filteredItems(from: [rpm, custom], filter: .all, query: " engine ", localizedName: { names[$0] ?? $0 })
        XCTAssertEqual(byName, [rpm])

        let byMode = VehiclePIDSelectionContent.filteredItems(from: [rpm, custom], filter: .all, query: "mode 21", localizedName: { names[$0] ?? $0 })
        XCTAssertEqual(byMode, [custom])

        let byHex = VehiclePIDSelectionContent.filteredItems(from: [rpm, custom], filter: .all, query: "0a", localizedName: { names[$0] ?? $0 })
        XCTAssertEqual(byHex, [custom])
    }

    /// 5 系統カテゴリ順（エンジン→熱マネジメント→駆動→走行→電装）と `showsExperimentalPIDs` フィルタを検証します。
    ///
    /// 責務: `showsExperimentalPIDs == false` 時は実験 PID を一覧から除外しつつ、負荷インジケータへは裏収集実数を反映することを確認します。
    func testCategorizedSectionsOrderAndExperimentalVisibilityBoundary() {
        let engine = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x0C), nameKey: "pid.rpm", isEnabled: true, vehicleModelCode: nil, category: .engine, pollingTier: .high
        )
        let thermal = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x05), nameKey: "pid.coolant", isEnabled: true, vehicleModelCode: nil, category: .thermalManagement
        )
        let drivetrain = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x0D), nameKey: "pid.speed", isEnabled: true, vehicleModelCode: nil, category: .drivetrain
        )
        let driving = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
            nameKey: "pid.steer", isEnabled: true, vehicleModelCode: "ZD8", category: .drivingBehavior
        )
        let experimental = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x9999, header: 0x7E0),
            nameKey: "pid.exp", isEnabled: true, vehicleModelCode: "ZD8", category: .electrical, verificationStatus: .experimental
        )
        let items = [experimental, driving, drivetrain, thermal, engine]

        let hiddenSections = VehiclePIDSelectionContent.categorizedSections(from: items, showsExperimentalPIDs: false) { $0 }
        XCTAssertEqual(
            hiddenSections.map(\.id),
            [.classified(.engine), .classified(.thermalManagement), .classified(.drivetrain), .classified(.drivingBehavior)]
        )

        let shownSections = VehiclePIDSelectionContent.categorizedSections(from: items, showsExperimentalPIDs: true) { $0 }
        XCTAssertEqual(
            shownSections.map(\.id),
            [.classified(.engine), .classified(.thermalManagement), .classified(.drivetrain), .classified(.drivingBehavior), .classified(.electrical)]
        )

        let loadExcluded = VehiclePIDSelectionContent.pollingLoadIndicator(from: items)
        XCTAssertEqual(loadExcluded.totalEnabledCount, 4)
        XCTAssertEqual(loadExcluded.highFrequencyEnabledCount, 1)
        XCTAssertEqual(loadExcluded.backgroundExperimentalEnabledCount, 0)
        XCTAssertFalse(loadExcluded.isElevatedLoad)

        let loadIncluded = VehiclePIDSelectionContent.pollingLoadIndicator(from: items, collectsExperimentalPIDs: true)
        XCTAssertEqual(loadIncluded.totalEnabledCount, 5)
        XCTAssertEqual(loadIncluded.highFrequencyEnabledCount, 1)
        XCTAssertEqual(loadIncluded.backgroundExperimentalEnabledCount, 1)
        XCTAssertFalse(loadIncluded.isElevatedLoad)
    }

    /// 同一 `canonicalMetricKey` 重複グループ化・推奨バッジ・セグメント/メニュー分岐・手動採用元切替を検証します。
    ///
    /// 責務: 2 候補でセグメント、3 候補以上でメニューピッカーが選ばれ、標準優先と手動選択が整合することを確認します。
    func testCanonicalGroupSelectionPresentationAndManualPreference() {
        let stdCoolant = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x05),
            nameKey: "pid.coolant.std",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .thermalManagement,
            canonicalMetricKey: "engine_coolant_temperature"
        )
        let extCoolant = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1005, header: 0x7E0),
            nameKey: "pid.coolant.ext",
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .thermalManagement,
            canonicalMetricKey: "engine_coolant_temperature"
        )
        let extCoolant2 = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1006, header: 0x7E0),
            nameKey: "pid.coolant.ext2",
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .thermalManagement,
            canonicalMetricKey: "engine_coolant_temperature"
        )

        let twoCandidateSections = VehiclePIDSelectionContent.categorizedSections(
            from: [extCoolant, stdCoolant],
            localizedName: { $0 }
        )
        guard case let .canonicalGroup(twoGroup)? = twoCandidateSections.first?.entries.first else {
            return XCTFail("重複グループが生成されませんでした")
        }
        XCTAssertEqual(twoGroup.category, .thermalManagement)
        XCTAssertEqual(twoGroup.selectedRequest, stdCoolant.id)
        XCTAssertTrue(twoGroup.usesSegmentedPicker)
        XCTAssertFalse(twoGroup.usesMenuPicker)
        XCTAssertEqual(twoGroup.candidates.map(\.isRecommended), [true, false])

        let threeCandidateSections = VehiclePIDSelectionContent.categorizedSections(
            from: [extCoolant, stdCoolant, extCoolant2],
            preferences: ["engine_coolant_temperature": extCoolant2.id],
            localizedName: { $0 }
        )
        guard case let .canonicalGroup(threeGroup)? = threeCandidateSections.first?.entries.first else {
            return XCTFail("3候補重複グループが生成されませんでした")
        }
        XCTAssertEqual(threeGroup.category, .thermalManagement)
        XCTAssertEqual(threeGroup.selectedRequest, extCoolant2.id)
        XCTAssertFalse(threeGroup.usesSegmentedPicker)
        XCTAssertTrue(threeGroup.usesMenuPicker)

        let load = VehiclePIDSelectionContent.pollingLoadIndicator(
            from: [extCoolant, stdCoolant, extCoolant2],
            preferences: ["engine_coolant_temperature": extCoolant2.id]
        )
        XCTAssertEqual(load.totalEnabledCount, 1)
    }

    /// 負荷インジケータのしきい値判定（`.high >= 8` または総有効 `>= 25`）を境界値で検証します。
    ///
    /// 責務: 未計測の推定 Hz を含まず実数しきい値だけで `isElevatedLoad` が切り替わることを確認します。
    func testPollingLoadIndicatorThresholds() {
        let makeItems: (Int, OBDPIDPollingTier, UInt16) -> [VehiclePIDSelectionItem] = { count, tier, basePID in
            (0..<count).map { idx in
                VehiclePIDSelectionItem(
                    id: OBDPIDRequest(service: 0x01, pid: basePID + UInt16(idx)),
                    nameKey: nil,
                    isEnabled: true,
                    vehicleModelCode: nil,
                    pollingTier: tier
                )
            }
        }
        let sevenHigh = makeItems(7, .high, 1)
        let eightHigh = sevenHigh + makeItems(1, .high, 0x20)
        XCTAssertFalse(VehiclePIDSelectionContent.pollingLoadIndicator(from: sevenHigh).isElevatedLoad)
        XCTAssertTrue(VehiclePIDSelectionContent.pollingLoadIndicator(from: eightHigh).isElevatedLoad)

        let twentyFourNormal = makeItems(24, .normal, 1)
        let twentyFiveNormal = twentyFourNormal + makeItems(1, .normal, 0x40)
        XCTAssertFalse(VehiclePIDSelectionContent.pollingLoadIndicator(from: twentyFourNormal).isElevatedLoad)
        XCTAssertTrue(VehiclePIDSelectionContent.pollingLoadIndicator(from: twentyFiveNormal).isElevatedLoad)
    }

    /// 重複グループ時の状態フィルタ・検索・空カテゴリ保持・各モデルの識別子プロパティを検証します。
    ///
    /// 責務: `VehiclePIDSelectionEntry.id`・`VehiclePIDCategorySection.titleKey`・グループフィルタ/検索分岐を確認します。
    func testCategorizedSectionsFilteringSearchAndEntryIdentifiers() {
        let stdCoolant = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x05),
            nameKey: "pid.coolant.std",
            isEnabled: false,
            vehicleModelCode: nil,
            category: .thermalManagement,
            canonicalMetricKey: "engine_coolant_temperature"
        )
        let extCoolant = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1005, header: 0x7E0),
            nameKey: "pid.coolant.ext",
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .thermalManagement,
            canonicalMetricKey: "engine_coolant_temperature"
        )
        let rpm = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x0C),
            nameKey: "pid.rpm",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .engine
        )
        let items = [stdCoolant, extCoolant, rpm]
        let names = [
            "pid.coolant.std": "Coolant Temp",
            "pid.coolant.ext": "Extended Coolant",
            "pid.rpm": "Engine Speed"
        ]

        let allWithEmpty = VehiclePIDSelectionContent.categorizedSections(
            from: items,
            filter: .all,
            query: "",
            includeEmptyCategories: true,
            localizedName: { names[$0] ?? $0 }
        )
        XCTAssertEqual(allWithEmpty.count, 6)
        XCTAssertEqual(allWithEmpty.map(\.id), VehiclePIDSettingsCategory.allCases)
        XCTAssertEqual(allWithEmpty[0].titleKey, "telemetry.category.engine")
        XCTAssertEqual(allWithEmpty[5].id, .other)
        XCTAssertEqual(allWithEmpty[5].titleKey, "telemetry.category.other")
        XCTAssertTrue(allWithEmpty[5].entries.isEmpty)
        XCTAssertEqual(allWithEmpty[0].entries.first?.id, "single:1-12-std")
        XCTAssertEqual(allWithEmpty[1].entries.first?.id, "group:engine_coolant_temperature")

        let disabledSections = VehiclePIDSelectionContent.categorizedSections(
            from: items,
            filter: .disabled,
            query: "7E0",
            localizedName: { names[$0] ?? $0 }
        )
        XCTAssertEqual(disabledSections.map(\.id), [.classified(.thermalManagement)])

        let enabledByTitle = VehiclePIDSelectionContent.categorizedSections(
            from: items,
            preferences: ["engine_coolant_temperature": extCoolant.id],
            filter: .enabled,
            query: "Extended",
            localizedName: { names[$0] ?? $0 }
        )
        guard case let .canonicalGroup(group)? = enabledByTitle.first?.entries.first else {
            return XCTFail("有効な重複グループが見つかりません")
        }
        XCTAssertTrue(group.isEnabled)
        XCTAssertEqual(group.id, "engine_coolant_temperature")
        XCTAssertEqual(group.selectedCandidate.id, extCoolant.id)
    }

    /// 候補ソート規則（検証状態・優先度・改訂番号）とグループ先頭フォールバックを検証します。
    ///
    /// 責務: `isHigherPriority` の全比較分岐および採用元一致不可時のフォールバックを確認します。
    func testCanonicalGroupPriorityTieBreakersAndFallbackSelection() {
        let verifiedLowPriority = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1010, header: 0x7E0),
            nameKey: nil, isEnabled: true, vehicleModelCode: "ZD8", category: .engine,
            canonicalMetricKey: "custom_metric", verificationStatus: .verified, priority: 1, revision: 1
        )
        let verifiedHighRev = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1011, header: 0x7E0),
            nameKey: "pid.high_rev", isEnabled: false, vehicleModelCode: "ZD8", category: .engine,
            canonicalMetricKey: "custom_metric", verificationStatus: .verified, priority: 1, revision: 3
        )
        let verifiedHighPriority = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1012, header: 0x7E0),
            nameKey: "pid.high_pri", isEnabled: true, vehicleModelCode: "ZD8", category: .engine,
            canonicalMetricKey: "custom_metric", verificationStatus: .verified, priority: 5, revision: 1
        )
        let experimentalItem = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1013, header: 0x7E0),
            nameKey: "pid.exp", isEnabled: true, vehicleModelCode: "ZD8", category: .engine,
            canonicalMetricKey: "custom_metric", verificationStatus: .experimental, priority: 10, revision: 10
        )

        let sections = VehiclePIDSelectionContent.categorizedSections(
            from: [experimentalItem, verifiedLowPriority, verifiedHighRev, verifiedHighPriority],
            showsExperimentalPIDs: true
        ) { $0 }
        guard case let .canonicalGroup(group)? = sections.first?.entries.first else {
            return XCTFail("重複グループが構築されるべきです")
        }
        XCTAssertEqual(
            group.candidates.map(\.id),
            [verifiedHighPriority.id, verifiedHighRev.id, verifiedLowPriority.id, experimentalItem.id]
        )
        XCTAssertEqual(group.selectedRequest, verifiedHighPriority.id)
        XCTAssertTrue(group.usesMenuPicker)
    }

    /// `pollingLoadIndicator` が `collectsExperimentalPIDs` に応じて実験的PIDを除外し、同義指標の `.verified` へフォールバックすることを検証します。
    ///
    /// 責務: `false` 時は重複解決前に `.experimental` が除外されて `.verified` が数えられ、`true` 時は手動選択された `.experimental` が数えられることを確認します。
    func testPollingLoadIndicatorExperimentalFlagAndCanonicalMetricFallback() {
        let stdVerified = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0xA6),
            nameKey: "pid.a6",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .drivetrain,
            canonicalMetricKey: "odometer",
            verificationStatus: .verified,
            pollingTier: .normal
        )
        let extExperimental = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2),
            nameKey: "pid.10e5",
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .drivetrain,
            canonicalMetricKey: "odometer",
            verificationStatus: .experimental,
            pollingTier: .high
        )
        let expStandalone = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x10CB, header: 0x7A3),
            nameKey: "pid.10cb",
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .electrical,
            verificationStatus: .experimental,
            pollingTier: .low
        )
        let items = [stdVerified, extExperimental, expStandalone]
        let prefs = ["odometer": extExperimental.id]

        let excluded = VehiclePIDSelectionContent.pollingLoadIndicator(
            from: items,
            preferences: prefs,
            collectsExperimentalPIDs: false
        )
        XCTAssertEqual(excluded.totalEnabledCount, 1)
        XCTAssertEqual(excluded.highFrequencyEnabledCount, 0)
        XCTAssertEqual(excluded.backgroundExperimentalEnabledCount, 0)

        let included = VehiclePIDSelectionContent.pollingLoadIndicator(
            from: items,
            preferences: prefs,
            collectsExperimentalPIDs: true
        )
        XCTAssertEqual(included.totalEnabledCount, 2)
        XCTAssertEqual(included.highFrequencyEnabledCount, 1)
        XCTAssertEqual(included.backgroundExperimentalEnabledCount, 2)
    }

    /// `pollingLoadIndicator` が `isDeprecated: true` の有効項目および重複グループ内廃止候補を除外することを検証します。
    ///
    /// 責務: 単独廃止項目・グループ内優先廃止項目・全候補廃止グループが負荷カウントに含まれないことを確認します。
    func testPollingLoadIndicatorExcludesDeprecatedItemsAndDeprecatedGroupCandidates() {
        let deprecatedStandalone = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x0C),
            nameKey: "pid.rpm.dep", isEnabled: true, vehicleModelCode: nil, pollingTier: .high, isDeprecated: true
        )
        let deprecatedPreferred = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x05), nameKey: "pid.coolant.dep", isEnabled: true, vehicleModelCode: nil,
            canonicalMetricKey: "coolant_temp", pollingTier: .high, priority: 10, isDeprecated: true
        )
        let activeFallback = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1005, header: 0x7E0), nameKey: "pid.coolant.act", isEnabled: true,
            vehicleModelCode: "ZD8", canonicalMetricKey: "coolant_temp", pollingTier: .normal, priority: 1, isDeprecated: false
        )
        let allDepA = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x11),
            nameKey: "pid.all_dep_a", isEnabled: true, vehicleModelCode: nil, canonicalMetricKey: "throttle", isDeprecated: true
        )
        let allDepB = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1011, header: 0x7E0),
            nameKey: "pid.all_dep_b", isEnabled: true, vehicleModelCode: "ZD8", canonicalMetricKey: "throttle", isDeprecated: true
        )

        let load = VehiclePIDSelectionContent.pollingLoadIndicator(
            from: [deprecatedStandalone, deprecatedPreferred, activeFallback, allDepA, allDepB],
            preferences: ["coolant_temp": deprecatedPreferred.id],
            collectsExperimentalPIDs: true
        )
        XCTAssertEqual(load.totalEnabledCount, 1)
        XCTAssertEqual(load.highFrequencyEnabledCount, 0)
        XCTAssertEqual(load.backgroundExperimentalEnabledCount, 0)
    }

    /// 未分類項目・未登録共通指標グループが `.other` セクション（6 番目）へ分類され、検索・状態フィルタが効くことを検証します。
    ///
    /// 責務: `includeEmptyCategories` 両条件・`.other` 内 `.canonicalGroup`/`.single` 構成・`.enabled`/`.disabled`・検索一致を確認します。
    func testOtherCategorySectionOrderCanonicalGroupAndFiltering() {
        let engine = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x0C), nameKey: "pid.rpm", isEnabled: true, vehicleModelCode: nil, category: .engine
        )
        let groupA = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1090, header: 0x7E0),
            nameKey: "pid.unreg.a", isEnabled: true, vehicleModelCode: "ZD8", canonicalMetricKey: "unregistered_custom_metric"
        )
        let groupB = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1091, header: 0x7B0),
            nameKey: "pid.unreg.b", isEnabled: false, vehicleModelCode: "ZD8", canonicalMetricKey: "unregistered_custom_metric", priority: 0
        )
        let otherSingle = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x10AA, header: 0x7E0),
            nameKey: "pid.other.single", isEnabled: false, vehicleModelCode: "ZD8"
        )
        let items = [engine, groupB, groupA, otherSingle]
        let names = ["pid.rpm": "Engine RPM", "pid.unreg.a": "Unregistered A", "pid.unreg.b": "Secondary Target", "pid.other.single": "Custom Single"]

        let sixSections = VehiclePIDSelectionContent.categorizedSections(from: items, includeEmptyCategories: true) { names[$0] ?? $0 }
        XCTAssertEqual(sixSections.map(\.id), VehiclePIDSettingsCategory.allCases)
        XCTAssertEqual(sixSections[5].id, .other)
        XCTAssertEqual(sixSections[5].entries.count, 2)

        let compact = VehiclePIDSelectionContent.categorizedSections(from: items, includeEmptyCategories: false) { names[$0] ?? $0 }
        XCTAssertEqual(compact.map(\.id), [.classified(.engine), .other])
        guard case let .canonicalGroup(otherGroup) = compact[1].entries[0],
              case let .single(singleItem) = compact[1].entries[1] else {
            return XCTFail("`.other` にグループと単独項目が並ぶべきです")
        }
        XCTAssertNil(otherGroup.category)
        XCTAssertEqual(otherGroup.canonicalMetricKey, "unregistered_custom_metric")
        XCTAssertEqual(otherGroup.candidates.map(\.id), [groupA.id, groupB.id])
        XCTAssertNil(singleItem.category)
        XCTAssertEqual(singleItem.id, otherSingle.id)

        let enabledOther = VehiclePIDSelectionContent.categorizedSections(from: items, filter: .enabled) { names[$0] ?? $0 }
        XCTAssertEqual(enabledOther.last?.id, .other)
        XCTAssertEqual(enabledOther.last?.entries.map(\.id), ["group:unregistered_custom_metric"])

        let disabledOther = VehiclePIDSelectionContent.categorizedSections(from: items, filter: .disabled) { names[$0] ?? $0 }
        XCTAssertEqual(disabledOther.map(\.id), [.other])
        XCTAssertEqual(disabledOther[0].entries.map(\.id), ["single:34-4266-2016"])

        let querySingle = VehiclePIDSelectionContent.categorizedSections(from: items, query: "10AA") { names[$0] ?? $0 }
        XCTAssertEqual(querySingle.map(\.id), [.other])
        XCTAssertEqual(querySingle[0].entries.map(\.id), ["single:34-4266-2016"])

        let queryGroup = VehiclePIDSelectionContent.categorizedSections(from: items, query: "Secondary") { names[$0] ?? $0 }
        XCTAssertEqual(queryGroup.map(\.id), [.other])
        XCTAssertEqual(queryGroup[0].entries.map(\.id), ["group:unregistered_custom_metric"])
    }

    /// 重複グループのカテゴリ解決優先順（カタログ優先および未登録キーでの `preferences` 切替追従）を検証します。
    ///
    /// 責務: カタログ登録キーが候補の明示カテゴリを上書きすること、未登録キーでは採用中候補のカテゴリへ切り替わることを確認します。
    func testCanonicalGroupCategoryResolutionPriorityAndPreferenceSwitch() {
        let catalogA = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x05), nameKey: "pid.coolant.a", isEnabled: true,
            vehicleModelCode: nil, category: .electrical, canonicalMetricKey: "engine_coolant_temperature"
        )
        let catalogB = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1005, header: 0x7E0), nameKey: "pid.coolant.b", isEnabled: true,
            vehicleModelCode: "ZD8", category: .electrical, canonicalMetricKey: "engine_coolant_temperature"
        )
        let catalogSections = VehiclePIDSelectionContent.categorizedSections(from: [catalogB, catalogA]) { $0 }
        XCTAssertEqual(catalogSections.map(\.id), [.classified(.thermalManagement)])
        guard case let .canonicalGroup(catalogGroup)? = catalogSections.first?.entries.first else {
            return XCTFail("カタログ優先重複グループが生成されるべきです")
        }
        XCTAssertEqual(catalogGroup.category, .thermalManagement)

        let unregEngine = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x10B0, header: 0x7E0), nameKey: "pid.unreg.eng", isEnabled: true,
            vehicleModelCode: "ZD8", category: .engine, canonicalMetricKey: "unregistered_shared_metric", priority: 2
        )
        let unregDrivetrain = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x10B1, header: 0x7B0), nameKey: "pid.unreg.drv", isEnabled: true,
            vehicleModelCode: "ZD8", category: .drivetrain, canonicalMetricKey: "unregistered_shared_metric", priority: 1
        )
        let defaultSections = VehiclePIDSelectionContent.categorizedSections(from: [unregDrivetrain, unregEngine]) { $0 }
        XCTAssertEqual(defaultSections.map(\.id), [.classified(.engine)])
        guard case let .canonicalGroup(defaultGroup)? = defaultSections.first?.entries.first else {
            return XCTFail("未登録キー既定グループが生成されるべきです")
        }
        XCTAssertEqual(defaultGroup.category, .engine)

        let switchedSections = VehiclePIDSelectionContent.categorizedSections(
            from: [unregDrivetrain, unregEngine],
            preferences: ["unregistered_shared_metric": unregDrivetrain.id]
        ) { $0 }
        XCTAssertEqual(switchedSections.map(\.id), [.classified(.drivetrain)])
        guard case let .canonicalGroup(switchedGroup)? = switchedSections.first?.entries.first else {
            return XCTFail("未登録キー切替グループが生成されるべきです")
        }
        XCTAssertEqual(switchedGroup.category, .drivetrain)
    }
}
