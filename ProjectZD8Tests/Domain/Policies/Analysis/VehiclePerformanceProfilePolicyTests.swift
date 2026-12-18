import Foundation
import XCTest
@testable import ProjectZD8

/// `VehiclePerformanceProfilePolicy` の環境フィルタ別統計・安全整備抽出・車両一般分類・注記生成を検証します。
final class VehiclePerformanceProfilePolicyTests: XCTestCase {
    private let policy = VehiclePerformanceProfilePolicy()
    private let obsPolicy = SessionTelemetryObservationPolicy()
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 車両一般分類のみ保持し、他車両セッション除外と5系統蓄積統計が構築されることを検証します。
    ///
    /// 責務: VIN・車両名・エンジン型式・メモを遮断し、動力種別・エネルギー源・年式のみがプロファイルへ反映されることを確認します。
    func testBuildsGeneralVehicleClassificationAndAccumulatedSystemMetrics() {
        let vehicle = VehicleProfile(
            vin: "JF1ZD8PRIVATE99999",
            obdIdentifier: "ZD8-PRIVATE",
            name: "My Secret BRZ",
            manufacturer: "SUBARU",
            engineModel: "FA24-SECRET",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            modelYear: 2024,
            note: "Owner Private Note"
        )
        let otherVehicle = VehicleProfile(vin: "OTHER123", name: "Other Car")

        let entries = [
            makeEntry(vehicle: vehicle, offsetDays: 0, coolantValues: [86, 88, 90]),
            makeEntry(vehicle: vehicle, offsetDays: 1, coolantValues: [88, 90, 92]),
            makeEntry(vehicle: vehicle, offsetDays: 2, coolantValues: [90, 92, 94]),
            makeEntry(vehicle: vehicle, offsetDays: 3, coolantValues: [92, 96, 100]),
            makeEntry(vehicle: otherVehicle, offsetDays: 4, coolantValues: [120, 125, 130])
        ]

        let profile = policy.build(vehicle: vehicle, entries: entries, environmentFilter: .all)

        XCTAssertEqual(profile.vehicleID, vehicle.id)
        XCTAssertEqual(profile.powertrain, .combustion)
        XCTAssertEqual(profile.energySources, [.gasolinePremium])
        XCTAssertEqual(profile.modelYear, 2024)
        let profileLabels = Mirror(reflecting: profile).children.compactMap(\.label)
        XCTAssertFalse(profileLabels.contains("vin"))
        XCTAssertFalse(profileLabels.contains("name"))
        XCTAssertFalse(profileLabels.contains("engineModel"))
        XCTAssertFalse(profileLabels.contains("note"))
        XCTAssertEqual(profile.totalSessionCount, 4)
        XCTAssertEqual(profile.analyzedSessionCount, 4)
        XCTAssertEqual(profile.systemProfiles.count, 5)

        let thermal = profile.systemProfiles.first { $0.system == .thermalManagement }
        let coolant = thermal?.allMetrics.first { $0.request == OBDPIDRequest(service: 0x01, pid: 0x05) }
        XCTAssertEqual(coolant?.isPrimary, true)
        XCTAssertEqual(coolant?.observedSessionCount, 4)
        XCTAssertEqual(coolant?.totalSampleCount, 12)
        XCTAssertEqual(coolant?.accumulatedMedian ?? 0, 91.0, accuracy: 1e-9)
        XCTAssertEqual(coolant?.minimumValue, 86.0)
        XCTAssertEqual(coolant?.maximumValue, 100.0)
        XCTAssertEqual(coolant?.latestSessionMedian, 96.0)
        XCTAssertNotNil(coolant?.trendComparison)
        XCTAssertEqual(profile.trendComparison.status, .compared)
    }

    /// 環境条件フィルタ3種（`.all`, `.dryAndCalm`, `.rainOrStrongWind`）別の集計と1〜2行要約メタを検証します。
    ///
    /// 責務: フィルタ切替で分析対象セッションと統計が絞り込まれ、環境集計メタが正確に算出されることを確認します。
    func testEnvironmentFiltersAndEnvironmentAggregateMeta() {
        XCTAssertEqual(EnvironmentConditionFilter.all.localizationKey, "analysis.environment_filter.all")
        XCTAssertEqual(EnvironmentConditionFilter.dryAndCalm.localizationKey, "analysis.environment_filter.dryAndCalm")
        XCTAssertEqual(EnvironmentConditionFilter.rainOrStrongWind.localizationKey, "analysis.environment_filter.rainOrStrongWind")

        let vehicle = VehicleProfile(vin: "JF1ZD8ENV0001", name: "Env Car")
        let drySummary1 = SessionTelemetryEnvironmentSummary(averageTemperatureCelsius: 20, hasRain: false, maxWindSpeedMetersPerSecond: 3.0)
        let drySummary2 = SessionTelemetryEnvironmentSummary(averageTemperatureCelsius: 24, hasRain: false, maxWindSpeedMetersPerSecond: 5.0)
        let rainySummary = SessionTelemetryEnvironmentSummary(averageTemperatureCelsius: 14, hasRain: true, maxWindSpeedMetersPerSecond: 12.0)

        let entries = [
            makeEntry(vehicle: vehicle, offsetDays: 0, coolantValues: [88], env: drySummary1),
            makeEntry(vehicle: vehicle, offsetDays: 1, coolantValues: [90], env: drySummary2),
            makeEntry(vehicle: vehicle, offsetDays: 2, coolantValues: [78], env: rainySummary),
            makeEntry(vehicle: vehicle, offsetDays: 3, coolantValues: [99], env: nil)
        ]

        let allProfile = policy.build(vehicle: vehicle, entries: entries, environmentFilter: .all)
        let dryProfile = policy.build(vehicle: vehicle, entries: entries, environmentFilter: .dryAndCalm)
        let rainProfile = policy.build(vehicle: vehicle, entries: entries, environmentFilter: .rainOrStrongWind)

        XCTAssertEqual(allProfile.analyzedSessionCount, 4)
        XCTAssertEqual(dryProfile.analyzedSessionCount, 2)
        XCTAssertEqual(rainProfile.analyzedSessionCount, 1)

        XCTAssertEqual(
            dryProfile.systemProfiles.first { $0.system == .thermalManagement }?.allMetrics.first?.accumulatedMedian ?? 0,
            89.0,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            rainProfile.systemProfiles.first { $0.system == .thermalManagement }?.allMetrics.first?.accumulatedMedian ?? 0,
            78.0,
            accuracy: 1e-9
        )

        let agg = dryProfile.environmentAggregate
        XCTAssertEqual(agg.availableSnapshotSessionCount, 3)
        XCTAssertEqual(agg.dryAndCalmSessionCount, 2)
        XCTAssertEqual(agg.rainOrStrongWindSessionCount, 1)
        XCTAssertEqual(agg.rainySessionCount, 1)
        XCTAssertEqual(agg.maxWindSpeedMetersPerSecond, 12.0)
        XCTAssertEqual(agg.averageTemperatureCelsius ?? 0, (20.0 + 24.0 + 14.0) / 3.0, accuracy: 1e-9)
    }

    /// 整備記録から自由記述・実施者情報を遮断して安全な構造化項目のみ（最大3件）を抽出することを検証します。
    ///
    /// 責務: 削除済み・他車両記録を除外し、直近3件・重複除外済み作業種別・経過日数・重整備注記のみが抽出されることを確認します。
    func testExtractsSafeStructuredMaintenanceWithoutFreeTextOrPerformer() {
        let vehicle = VehicleProfile(vin: "JF1ZD8MAINT01", name: "Maint Car")
        let referenceDate = baseDate.addingTimeInterval(10 * 86_400)

        let deletedRecord = MaintenanceRecord(
            vehicleID: vehicle.id,
            title: "Deleted Secret Title",
            performedAt: referenceDate.addingTimeInterval(-1 * 86_400),
            workItems: [MaintenanceWorkItem(workType: .overhaul)],
            deletedAt: referenceDate
        )
        let otherCarRecord = MaintenanceRecord(
            vehicleID: VehicleID(),
            title: "Other Car Secret",
            performedAt: referenceDate.addingTimeInterval(-1 * 86_400),
            workItems: [MaintenanceWorkItem(workType: .unitSwap)]
        )
        let oldestLight = MaintenanceRecord(
            vehicleID: vehicle.id,
            title: "Oldest Secret",
            performedAt: referenceDate.addingTimeInterval(-20 * 86_400),
            workItems: [MaintenanceWorkItem(workType: .inspection)]
        )
        let light1 = MaintenanceRecord(
            vehicleID: vehicle.id,
            title: "Secret Shop Oil Change",
            performedAt: referenceDate.addingTimeInterval(-8 * 86_400),
            odometerKilometers: 12_000,
            performer: .shop(name: "Secret Dealer Tokyo"),
            notes: "Private mechanic phone 090-0000-0000",
            workItems: [
                MaintenanceWorkItem(workType: .periodicReplacement, notes: "Item secret"),
                MaintenanceWorkItem(workType: .periodicReplacement),
                MaintenanceWorkItem(workType: .inspection)
            ]
        )
        let heavyRecent = MaintenanceRecord(
            vehicleID: vehicle.id,
            title: "Private Overhaul",
            performedAt: referenceDate.addingTimeInterval(-3 * 86_400),
            odometerKilometers: 12_500,
            performer: .shop(name: "Confidential Garage"),
            notes: "Customer secret address",
            workItems: [MaintenanceWorkItem(workType: .overhaul)],
            damage: MaintenanceDamageReport()
        )
        let lightNewest = MaintenanceRecord(
            vehicleID: vehicle.id,
            title: "Future Check",
            performedAt: referenceDate.addingTimeInterval(2 * 86_400),
            workItems: [MaintenanceWorkItem(workType: .partReplacement)]
        )

        let profile = policy.build(
            vehicle: vehicle,
            entries: [],
            maintenanceRecords: [deletedRecord, otherCarRecord, oldestLight, light1, heavyRecent, lightNewest],
            referenceDate: referenceDate
        )

        XCTAssertEqual(profile.recentMaintenanceEvents.count, 3)
        XCTAssertEqual(profile.recentMaintenanceEvents[0].daysSincePerformed, 0)
        XCTAssertEqual(profile.recentMaintenanceEvents[0].kind, .light)
        XCTAssertEqual(profile.recentMaintenanceEvents[1].daysSincePerformed, 3)
        XCTAssertEqual(profile.recentMaintenanceEvents[1].kind, .heavy)
        XCTAssertTrue(profile.recentMaintenanceEvents[1].isDamageReport)
        XCTAssertEqual(profile.recentMaintenanceEvents[2].workTypes, [.periodicReplacement, .inspection])
        XCTAssertEqual(profile.recentMaintenanceEvents[2].odometerKilometers, 12_000)

        let mirroredLabels = Mirror(reflecting: profile.recentMaintenanceEvents[1]).children.compactMap(\.label)
        XCTAssertFalse(mirroredLabels.contains("title"))
        XCTAssertFalse(mirroredLabels.contains("notes"))
        XCTAssertFalse(mirroredLabels.contains("performer"))
        XCTAssertTrue(profile.referenceNotes.contains(.recentHeavyMaintenanceRecorded(daysAgo: 3)))
    }

    /// 除外件数・中断セッション・参照不足・軽整備のみに関する `ReferenceNote` 生成を検証します。
    ///
    /// 責務: 未終了・Raw未保持・中断・参照不足の各注記が透明に出力され、軽整備のみでは重整備注記が付かないことを確認します。
    func testReferenceNotesReflectExclusionsInterruptionsAndInsufficientReferences() {
        let vehicle = VehicleProfile(vin: "JF1ZD8NOTES01", name: "Notes Car")
        let incomplete = makeEntry(vehicle: vehicle, offsetDays: 0, ended: false, coolantValues: [85])
        let removed = makeEntry(vehicle: vehicle, offsetDays: 1, localState: .removed, coolantValues: [86])
        let interrupted = makeEntry(vehicle: vehicle, offsetDays: 2, endReason: .connectionLost, coolantValues: [88])
        let valid = makeEntry(vehicle: vehicle, offsetDays: 3, coolantValues: [90])

        let lightOnly = MaintenanceRecord(
            vehicleID: vehicle.id,
            title: "Light Maintenance",
            performedAt: baseDate,
            workItems: [MaintenanceWorkItem(workType: .periodicReplacement)]
        )

        let profile = policy.build(
            vehicle: vehicle,
            entries: [incomplete, removed, interrupted, valid],
            maintenanceRecords: [lightOnly],
            referenceDate: baseDate.addingTimeInterval(4 * 86_400)
        )

        XCTAssertEqual(profile.excludedIncompleteSessionCount, 1)
        XCTAssertEqual(profile.excludedRemovedRawSessionCount, 1)
        XCTAssertEqual(profile.interruptedIncludedSessionCount, 1)
        XCTAssertEqual(profile.analyzedSessionCount, 2)
        XCTAssertEqual(profile.referenceNotes, [
            .incompleteSessionsExcluded(1),
            .removedRawSessionsExcluded(1),
            .interruptedSessionsIncluded(1),
            .insufficientReferenceSessions(current: 1, required: 3)
        ])
    }

    /// テスト用の `VehicleTelemetrySessionEntry` を生成します。
    ///
    /// 責務: 指定条件の車両セッションと観察結果を簡潔に組み立てます。
    private func makeEntry(
        vehicle: VehicleProfile,
        offsetDays: Double,
        ended: Bool = true,
        endReason: ConnectionSessionEndReason = .userDisconnected,
        localState: ConnectionSessionLocalRawState = .available,
        coolantValues: [Double],
        env: SessionTelemetryEnvironmentSummary? = nil
    ) -> VehicleTelemetrySessionEntry {
        let startedAt = baseDate.addingTimeInterval(offsetDays * 86_400)
        var session = ConnectionSession(
            accountIdentifier: "acc-1",
            startedAt: startedAt,
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        if ended {
            session.endedAt = startedAt.addingTimeInterval(600)
            session.endReason = endReason
        }
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: Int64(coolantValues.count),
            byteCount: Int64(coolantValues.count * 16),
            localState: localState,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        let samples = coolantValues.enumerated().map { idx, val in
            SessionTelemetrySampleInput(
                sequence: Int64(idx),
                observedAt: startedAt.addingTimeInterval(Double(idx) * 10),
                request: OBDPIDRequest(service: 0x01, pid: 0x05),
                value: val,
                unit: "°C"
            )
        }
        let obs = obsPolicy.observe(
            samples: samples,
            sessionID: session.id,
            startedAt: startedAt,
            endedAt: session.endedAt,
            isInterrupted: session.status == .interrupted,
            environmentSummary: env
        )
        return VehicleTelemetrySessionEntry(session: session, observation: obs)
    }
}
