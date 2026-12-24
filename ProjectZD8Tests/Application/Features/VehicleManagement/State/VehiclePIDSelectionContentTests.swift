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
            id: OBDPIDRequest(service: 0x01, pid: 0x0C),
            nameKey: "pid.rpm",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .engine,
            pollingTier: .high
        )
        let thermal = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x05),
            nameKey: "pid.coolant",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .thermalManagement
        )
        let drivetrain = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x01, pid: 0x0D),
            nameKey: "pid.speed",
            isEnabled: true,
            vehicleModelCode: nil,
            category: .drivetrain
        )
        let driving = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
            nameKey: "pid.steer",
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .drivingBehavior
        )
        let experimental = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x9999, header: 0x7E0),
            nameKey: "pid.exp",
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .electrical,
            verificationStatus: .experimental
        )
        let items = [experimental, driving, drivetrain, thermal, engine]

        let hiddenSections = VehiclePIDSelectionContent.categorizedSections(
            from: items,
            showsExperimentalPIDs: false,
            localizedName: { $0 }
        )
        XCTAssertEqual(hiddenSections.map(\.id), [.engine, .thermalManagement, .drivetrain, .drivingBehavior])

        let shownSections = VehiclePIDSelectionContent.categorizedSections(
            from: items,
            showsExperimentalPIDs: true,
            localizedName: { $0 }
        )
        XCTAssertEqual(
            shownSections.map(\.id),
            [.engine, .thermalManagement, .drivetrain, .drivingBehavior, .electrical]
        )

        let load = VehiclePIDSelectionContent.pollingLoadIndicator(from: items)
        XCTAssertEqual(load.totalEnabledCount, 5)
        XCTAssertEqual(load.highFrequencyEnabledCount, 1)
        XCTAssertEqual(load.backgroundExperimentalEnabledCount, 1)
        XCTAssertFalse(load.isElevatedLoad)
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
        let sevenHigh = (0..<7).map { idx in
            VehiclePIDSelectionItem(
                id: OBDPIDRequest(service: 0x01, pid: UInt16(idx + 1)),
                nameKey: nil,
                isEnabled: true,
                vehicleModelCode: nil,
                pollingTier: .high
            )
        }
        XCTAssertFalse(VehiclePIDSelectionContent.pollingLoadIndicator(from: sevenHigh).isElevatedLoad)

        let eightHigh = sevenHigh + [
            VehiclePIDSelectionItem(
                id: OBDPIDRequest(service: 0x01, pid: 0x20),
                nameKey: nil,
                isEnabled: true,
                vehicleModelCode: nil,
                pollingTier: .high
            )
        ]
        XCTAssertTrue(VehiclePIDSelectionContent.pollingLoadIndicator(from: eightHigh).isElevatedLoad)

        let twentyFourNormal = (0..<24).map { idx in
            VehiclePIDSelectionItem(
                id: OBDPIDRequest(service: 0x01, pid: UInt16(idx + 1)),
                nameKey: nil,
                isEnabled: true,
                vehicleModelCode: nil,
                pollingTier: .normal
            )
        }
        XCTAssertFalse(VehiclePIDSelectionContent.pollingLoadIndicator(from: twentyFourNormal).isElevatedLoad)

        let twentyFiveNormal = twentyFourNormal + [
            VehiclePIDSelectionItem(
                id: OBDPIDRequest(service: 0x01, pid: 0x40),
                nameKey: nil,
                isEnabled: true,
                vehicleModelCode: nil,
                pollingTier: .normal
            )
        ]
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
        XCTAssertEqual(allWithEmpty.count, 5)
        XCTAssertEqual(allWithEmpty[0].titleKey, "telemetry.category.engine")
        XCTAssertEqual(allWithEmpty[0].entries.first?.id, "single:1-12-std")
        XCTAssertEqual(allWithEmpty[1].entries.first?.id, "group:engine_coolant_temperature")

        let disabledSections = VehiclePIDSelectionContent.categorizedSections(
            from: items,
            filter: .disabled,
            query: "7E0",
            localizedName: { names[$0] ?? $0 }
        )
        XCTAssertEqual(disabledSections.map(\.id), [.thermalManagement])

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
            nameKey: nil,
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .engine,
            canonicalMetricKey: "custom_metric",
            verificationStatus: .verified,
            priority: 1,
            revision: 1
        )
        let verifiedHighRev = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1011, header: 0x7E0),
            nameKey: "pid.high_rev",
            isEnabled: false,
            vehicleModelCode: "ZD8",
            category: .engine,
            canonicalMetricKey: "custom_metric",
            verificationStatus: .verified,
            priority: 1,
            revision: 3
        )
        let verifiedHighPriority = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1012, header: 0x7E0),
            nameKey: "pid.high_pri",
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .engine,
            canonicalMetricKey: "custom_metric",
            verificationStatus: .verified,
            priority: 5,
            revision: 1
        )
        let experimentalItem = VehiclePIDSelectionItem(
            id: OBDPIDRequest(service: 0x22, pid: 0x1013, header: 0x7E0),
            nameKey: "pid.exp",
            isEnabled: true,
            vehicleModelCode: "ZD8",
            category: .engine,
            canonicalMetricKey: "custom_metric",
            verificationStatus: .experimental,
            priority: 10,
            revision: 10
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
}
