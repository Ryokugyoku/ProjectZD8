import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenancePresentationContent` の全表示判定・集計・検索・境界値を検証します。
@MainActor
final class MaintenancePresentationContentTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    /// `summaryMetrics` が選択車両別の記録件数・未修理傷数・要注意交換期限数を集計することを検証します。
    ///
    /// 責務: 車両フィルタ、未選択時(`nil`)、交換期限レベル別集計(`overdue`/`soon`/`ok`)を確認します。
    func testSummaryMetricsAggregatesRecordsUnrepairedDamageAndDueCounts() {
        let damageOpen = MaintenanceDamageReport(locations: [.frontBumper], status: .unrepaired)
        let damageFixed = MaintenanceDamageReport(locations: [.hood], status: .repaired)
        let r1 = F.record(vehicle: F.vehicleA, at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let r2 = MaintenanceRecord(vehicleID: F.vehicleA, title: "Scratch", damage: damageOpen)
        let r3 = MaintenanceRecord(vehicleID: F.vehicleA, title: "Fixed", damage: damageFixed)
        let rOther = F.record(vehicle: F.vehicleB, at: F.date(2025, 1, 2), items: [F.item(F.pads)])

        let statuses = [
            makeDueStatus(partID: F.oil, level: .overdue),
            makeDueStatus(partID: F.pads, level: .soon),
            makeDueStatus(partID: F.tires, level: .ok)
        ]

        let selectedMetrics = MaintenancePresentationContent.summaryMetrics(
            records: [r1, r2, r3, rOther],
            selectedVehicleID: F.vehicleA,
            dueStatuses: statuses
        )
        XCTAssertEqual(selectedMetrics.recordCount, 3)
        XCTAssertEqual(selectedMetrics.unrepairedDamageCount, 1)
        XCTAssertEqual(selectedMetrics.overdueCount, 1)
        XCTAssertEqual(selectedMetrics.soonCount, 1)
        XCTAssertEqual(selectedMetrics.attentionDueCount, 2)

        let unselectedMetrics = MaintenancePresentationContent.summaryMetrics(
            records: [r1, r2, r3, rOther],
            selectedVehicleID: nil,
            dueStatuses: []
        )
        XCTAssertEqual(unselectedMetrics.recordCount, 4)
        XCTAssertEqual(unselectedMetrics.unrepairedDamageCount, 0)
        XCTAssertEqual(unselectedMetrics.attentionDueCount, 0)
    }

    /// `statusBanner` の優先順位（エラー > 同期中 > 同期完了 > nil）と `isSyncing` 判定を検証します。
    ///
    /// 責務: `isSyncing` と `phase == .syncing` の統合判定およびバナー優先順を確認します。
    func testStatusBannerPriorityAndIsSyncing() {
        var state = MaintenanceState()
        XCTAssertNil(MaintenancePresentationContent.statusBanner(for: state))
        XCTAssertFalse(MaintenancePresentationContent.isSyncing(state))

        let syncedAt = F.date(2025, 6, 1)
        state.lastSynchronizedAt = syncedAt
        XCTAssertEqual(MaintenancePresentationContent.statusBanner(for: state), .synced(syncedAt))

        state.phase = .syncing
        XCTAssertTrue(MaintenancePresentationContent.isSyncing(state))
        XCTAssertEqual(MaintenancePresentationContent.statusBanner(for: state), .syncing)

        state.phase = .idle
        state.isSyncing = true
        XCTAssertTrue(MaintenancePresentationContent.isSyncing(state))
        XCTAssertEqual(MaintenancePresentationContent.statusBanner(for: state), .syncing)

        state.failureKey = "maintenance.error.sync"
        XCTAssertEqual(
            MaintenancePresentationContent.statusBanner(for: state),
            .error(key: "maintenance.error.sync")
        )
    }

    /// `canSave` と `editorTitleKey` と `displayVehicleName` の境界値を検証します。
    ///
    /// 責務: バリデーションエラー・保存中ガード、新規/編集タイトル、車両名フォールバックを確認します。
    func testCanSaveEditorTitleKeyAndDisplayVehicleName() {
        var validDraft = MaintenanceEditorDraft(vehicleID: F.vehicleA)
        validDraft.workItems = [F.item(F.oil)]
        XCTAssertTrue(MaintenancePresentationContent.canSave(draft: validDraft, phase: .editing))
        XCTAssertFalse(MaintenancePresentationContent.canSave(draft: validDraft, phase: .saving))
        XCTAssertEqual(MaintenancePresentationContent.editorTitleKey(for: validDraft), "maintenance.editor.title.new")

        var existingDraft = MaintenanceEditorDraft(
            record: F.record(vehicle: F.vehicleA, at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        )
        XCTAssertEqual(MaintenancePresentationContent.editorTitleKey(for: existingDraft), "maintenance.editor.title.edit")

        existingDraft.workItems = [F.item(nil)]
        XCTAssertFalse(MaintenancePresentationContent.canSave(draft: existingDraft, phase: .editing))

        let named = VehicleProfile(vin: "JF1ZD8", name: "  BRZ  ")
        let vinOnly = VehicleProfile(vin: "  JF1ZD8  ", name: "   ")
        let unnamed = VehicleProfile(vin: "   ", obdIdentifier: nil, name: "")
        XCTAssertEqual(MaintenancePresentationContent.displayVehicleName(for: named), "BRZ")
        XCTAssertEqual(MaintenancePresentationContent.displayVehicleName(for: vinOnly), "JF1ZD8")
        XCTAssertNil(MaintenancePresentationContent.displayVehicleName(for: unnamed))
    }

    /// `urgentDueStatus` と `dueProgressFraction` の優先順・計算式・上下限クランプを検証します。
    ///
    /// 責務: 超過/間近優先・フォールバック、距離/月数進捗率（0.05〜1.0 クランプ・算出不能 nil）を確認します。
    func testUrgentDueStatusAndDueProgressFractionBoundaries() {
        let catalog = F.catalog()
        let okOil = makeDueStatus(partID: F.oil, level: .ok, remainingKm: 5_000, remainingDays: 200)
        let soonPlug = makeDueStatus(partID: F.plug, level: .soon, remainingKm: 1_500, remainingDays: nil)
        let overdueTires = makeDueStatus(partID: F.tires, level: .overdue, remainingKm: nil, remainingDays: -10)

        XCTAssertNil(MaintenancePresentationContent.urgentDueStatus(in: []))
        XCTAssertEqual(MaintenancePresentationContent.urgentDueStatus(in: [okOil]), okOil)
        XCTAssertEqual(MaintenancePresentationContent.urgentDueStatus(in: [okOil, soonPlug]), soonPlug)
        XCTAssertEqual(MaintenancePresentationContent.urgentDueStatus(in: [soonPlug, overdueTires]), soonPlug)

        // 距離ベース（10_000 km 規定: 残り 5_000 → 0.5、残り 12_000 → 下限 0.05、残り -500 → 上限 1.0）
        XCTAssertEqual(
            try XCTUnwrap(MaintenancePresentationContent.dueProgressFraction(for: okOil, catalog: catalog)),
            0.5,
            accuracy: 0.0001
        )
        let freshOil = makeDueStatus(partID: F.oil, level: .ok, remainingKm: 12_000, remainingDays: nil)
        XCTAssertEqual(
            try XCTUnwrap(MaintenancePresentationContent.dueProgressFraction(for: freshOil, catalog: catalog)),
            0.05,
            accuracy: 0.0001
        )
        let expiredOil = makeDueStatus(partID: F.oil, level: .overdue, remainingKm: -500, remainingDays: nil)
        XCTAssertEqual(
            try XCTUnwrap(MaintenancePresentationContent.dueProgressFraction(for: expiredOil, catalog: catalog)),
            1.0,
            accuracy: 0.0001
        )

        // 月数ベース（タイヤ 6 か月 = 180 日規定: 残り 90 日 → 0.5、残り -10 日 → 1.0、残り 300 日 → 0.05）
        let halfTires = makeDueStatus(partID: F.tires, level: .ok, remainingKm: nil, remainingDays: 90)
        XCTAssertEqual(
            try XCTUnwrap(MaintenancePresentationContent.dueProgressFraction(for: halfTires, catalog: catalog)),
            0.5,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            try XCTUnwrap(MaintenancePresentationContent.dueProgressFraction(for: overdueTires, catalog: catalog)),
            1.0,
            accuracy: 0.0001
        )
        let freshTires = makeDueStatus(partID: F.tires, level: .ok, remainingKm: nil, remainingDays: 300)
        XCTAssertEqual(
            try XCTUnwrap(MaintenancePresentationContent.dueProgressFraction(for: freshTires, catalog: catalog)),
            0.05,
            accuracy: 0.0001
        )

        // 規定なし（filter）または残り双方 nil → nil
        let noInterval = makeDueStatus(partID: F.filter, level: .ok, remainingKm: 1_000, remainingDays: 10)
        XCTAssertNil(MaintenancePresentationContent.dueProgressFraction(for: noInterval, catalog: catalog))
        let noRemaining = makeDueStatus(partID: F.oil, level: .ok, remainingKm: nil, remainingDays: nil)
        XCTAssertNil(MaintenancePresentationContent.dueProgressFraction(for: noRemaining, catalog: catalog))
    }

    /// `primaryAreaLocalizationKey` と `torqueSummary` の全分岐を検証します。
    ///
    /// 責務: 損傷記録の body キー・フォールバック、明細有無・未知領域、締結完了集計を確認します。
    func testPrimaryAreaLocalizationKeyAndTorqueSummary() {
        let baseCatalog = F.catalog()
        let damageRecord = MaintenanceRecord(
            vehicleID: F.vehicleA,
            title: "Dent",
            damage: MaintenanceDamageReport(locations: [.hood])
        )
        XCTAssertEqual(
            MaintenancePresentationContent.primaryAreaLocalizationKey(for: damageRecord, catalog: baseCatalog),
            "maintenance.catalog.area.body"
        )

        let bodyArea = MaintenanceCatalogArea(id: "body", localizationKey: "custom.body.key", sections: [])
        let catalogWithBody = MaintenanceCatalog(areas: [bodyArea], commonFields: [], workTypeFields: [:])
        XCTAssertEqual(
            MaintenancePresentationContent.primaryAreaLocalizationKey(for: damageRecord, catalog: catalogWithBody),
            "custom.body.key"
        )

        let oilRecord = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        XCTAssertEqual(
            MaintenancePresentationContent.primaryAreaLocalizationKey(for: oilRecord, catalog: baseCatalog),
            "area.engine"
        )

        let customOnlyRecord = F.record(at: F.date(2025, 1, 1), items: [F.item(nil, customPartName: "Custom")])
        XCTAssertNil(MaintenancePresentationContent.primaryAreaLocalizationKey(for: customOnlyRecord, catalog: baseCatalog))

        let emptyTorque = MaintenancePresentationContent.torqueSummary(for: oilRecord)
        XCTAssertEqual(emptyTorque, .init(checkedCount: 0, totalCount: 0))
        XCTAssertFalse(emptyTorque.isAllChecked)

        let partialGroup = MaintenanceFastenerGroup(
            name: "Cover",
            installations: [
                FastenerInstallationEvidence(position: "1", tightenedAt: F.date(2025, 1, 1)),
                FastenerInstallationEvidence(position: "2", tightenedAt: nil)
            ]
        )
        let partialRecord = MaintenanceRecord(vehicleID: F.vehicleA, title: "Partial", fastenerGroups: [partialGroup])
        let partialSummary = MaintenancePresentationContent.torqueSummary(for: partialRecord)
        XCTAssertEqual(partialSummary, .init(checkedCount: 1, totalCount: 2))
        XCTAssertFalse(partialSummary.isAllChecked)

        let fullGroup = MaintenanceFastenerGroup(
            name: "Drain",
            installations: [FastenerInstallationEvidence(position: "1", tightenedAt: F.date(2025, 1, 1))]
        )
        let fullRecord = MaintenanceRecord(vehicleID: F.vehicleA, title: "Full", fastenerGroups: [fullGroup])
        let fullSummary = MaintenancePresentationContent.torqueSummary(for: fullRecord)
        XCTAssertEqual(fullSummary, .init(checkedCount: 1, totalCount: 1))
        XCTAssertTrue(fullSummary.isAllChecked)
    }

    /// `filteredRecords` が空白全返却・全対象テキスト（表題/メモ/店名/発見場所/明細/締結）・大文字小文字非区別で一致判定することを検証します。
    ///
    /// 責務: 検索対象フィールドの全分岐（`text`/`choice`/`choices`/`number`/`flag` 含む）を確認します。
    func testFilteredRecordsMatchesAllSearchableFieldsCaseInsensitively() {
        let rTitle = MaintenanceRecord(vehicleID: F.vehicleA, title: "Spark Plug Change", notes: "Smooth")
        let rShop = MaintenanceRecord(vehicleID: F.vehicleA, title: "Service", performer: .shop(name: "Tokyo Garage"))
        let rDamage = MaintenanceRecord(
            vehicleID: F.vehicleA,
            title: "Chip",
            damage: MaintenanceDamageReport(discoveredPlace: "Fuji Speedway")
        )
        let rItems = MaintenanceRecord(
            vehicleID: F.vehicleA,
            title: "Fluid",
            workItems: [
                F.item(
                    F.oil,
                    fieldValues: [
                        MaintenanceFieldID(rawValue: "visc"): .text("0W-20"),
                        MaintenanceFieldID(rawValue: "brand"): .choice("Motul"),
                        MaintenanceFieldID(rawValue: "tags"): .choices(["Track", "Winter"]),
                        MaintenanceFieldID(rawValue: "liters"): .number(5.4),
                        MaintenanceFieldID(rawValue: "flush"): .flag(true)
                    ],
                    customPartName: "Racing Blend"
                )
            ]
        )
        let rFastener = MaintenanceRecord(
            vehicleID: F.vehicleA,
            title: "Head",
            fastenerGroups: [MaintenanceFastenerGroup(name: "Cam Cap", removalNotes: "Order A-B")]
        )
        let all = [rTitle, rShop, rDamage, rItems, rFastener]

        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "  \n "), all)
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "spark"), [rTitle])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "smooth"), [rTitle])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "tokyo garage"), [rShop])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "speedway"), [rDamage])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "racing blend"), [rItems])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "engine_oil"), [rItems])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "0w-20"), [rItems])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "motul"), [rItems])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "winter"), [rItems])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "cam cap"), [rFastener])
        XCTAssertEqual(MaintenancePresentationContent.filteredRecords(all, query: "order a-b"), [rFastener])
        XCTAssertTrue(MaintenancePresentationContent.filteredRecords(all, query: "nonexistent-xyz").isEmpty)
    }

    private func makeDueStatus(
        partID: MaintenanceCatalogPartID,
        level: MaintenanceDueLevel,
        remainingKm: Double? = nil,
        remainingDays: Int? = nil
    ) -> MaintenanceDueStatus {
        MaintenanceDueStatus(
            partID: partID,
            lastPerformedAt: F.date(2025, 1, 1),
            lastOdometerKilometers: 10_000,
            dueDate: nil,
            dueOdometerKilometers: nil,
            remainingKilometers: remainingKm,
            remainingDays: remainingDays,
            level: level
        )
    }
}
