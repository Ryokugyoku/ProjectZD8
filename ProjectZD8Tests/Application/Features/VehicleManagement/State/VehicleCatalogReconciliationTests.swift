import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 端末側の車両一覧と読込結果が、更新日時で正しく突き合わされることを検証します。
@MainActor
final class VehicleCatalogReconciliationTests: XCTestCase {
    /// 基準になる日時です。
    private let base = Date(timeIntervalSince1970: 1_000)

    /// 指定IDと更新日時の車両を生成します。
    ///
    /// 責務: 基準日時からの秒差で更新日時を決めた車両を1台作ります。
    /// - Parameters:
    ///   - id: 車両ID。
    ///   - name: 車両名(どちらの側の値か区別するため)。
    ///   - offset: 基準日時からの秒差。
    /// - Returns: 生成した車両。
    private func vehicle(_ id: VehicleID, _ name: String, at offset: TimeInterval) -> VehicleProfile {
        VehicleProfile(id: id, vin: "VIN-\(name)", name: name, updatedAt: base.addingTimeInterval(offset))
    }

    /// 両方が空なら、突き合わせ結果も空です。
    ///
    /// 責務: 空の一覧同士で、反映先とアップロード対象がともに空になることを確認します。
    func testEmptyLocalAndRemoteProducesEmptyResult() {
        let result = VehicleCatalogReconciliation(local: [], remote: [])
        XCTAssertEqual(result.merged, [])
        XCTAssertEqual(result.uploadTargets, [])
    }

    /// ローカルが空なら、読込結果が新しい順で採用され、アップロード対象はありません。
    ///
    /// 責務: 読込結果だけがある場合に、更新日時の新しい順の反映先になり、アップロードが不要であることを確認します。
    func testEmptyLocalAdoptsRemoteNewestFirstWithoutUpload() {
        let older = vehicle(VehicleID(), "older", at: 10)
        let newer = vehicle(VehicleID(), "newer", at: 20)
        let result = VehicleCatalogReconciliation(local: [], remote: [older, newer])
        XCTAssertEqual(result.merged.map(\.name), ["newer", "older"])
        XCTAssertEqual(result.uploadTargets, [])
    }

    /// 読込結果が空なら、ローカルの全車両が新しい順で残り、全てアップロード対象になります。
    ///
    /// 責務: 読込結果にない車両がすべて反映先に残り、アップロード対象になることを確認します。
    func testEmptyRemoteKeepsAllLocalAndUploadsAll() {
        let first = vehicle(VehicleID(), "first", at: 10)
        let second = vehicle(VehicleID(), "second", at: 20)
        let result = VehicleCatalogReconciliation(local: [first, second], remote: [])
        XCTAssertEqual(result.merged.map(\.name), ["second", "first"])
        XCTAssertEqual(result.uploadTargets.map(\.name), ["first", "second"])
    }

    /// 同じIDでローカルの更新日時が新しいなら、ローカルを採用してアップロードします。
    ///
    /// 責務: ローカルが新しい境界で、ローカルの内容が反映先とアップロード対象になることを確認します。
    func testNewerLocalWinsAndIsUploaded() {
        let id = VehicleID()
        let result = VehicleCatalogReconciliation(
            local: [vehicle(id, "local", at: 11)],
            remote: [vehicle(id, "remote", at: 10)]
        )
        XCTAssertEqual(result.merged.map(\.name), ["local"])
        XCTAssertEqual(result.uploadTargets.map(\.name), ["local"])
    }

    /// 同じIDで更新日時が同じなら、読込結果を採用し、アップロードしません。
    ///
    /// 責務: 更新日時が等しい境界で、読込結果が優先されアップロード対象にならないことを確認します。
    func testEqualTimestampPrefersRemoteWithoutUpload() {
        let id = VehicleID()
        let result = VehicleCatalogReconciliation(
            local: [vehicle(id, "local", at: 10)],
            remote: [vehicle(id, "remote", at: 10)]
        )
        XCTAssertEqual(result.merged.map(\.name), ["remote"])
        XCTAssertEqual(result.uploadTargets, [])
    }

    /// 同じIDでローカルの更新日時が古いなら、読込結果を採用し、アップロードしません。
    ///
    /// 責務: ローカルが古い場合に、読込結果の内容が反映先になることを確認します。
    func testOlderLocalLosesToRemoteWithoutUpload() {
        let id = VehicleID()
        let result = VehicleCatalogReconciliation(
            local: [vehicle(id, "local", at: 9)],
            remote: [vehicle(id, "remote", at: 10)]
        )
        XCTAssertEqual(result.merged.map(\.name), ["remote"])
        XCTAssertEqual(result.uploadTargets, [])
    }

    /// 読込結果にない車両は反映先に残りアップロードされ、ローカルにない車両は反映先へ加わるだけです。
    ///
    /// 責務: ローカルだけ・読込結果だけ・両方にある車両が混在する場合の反映先とアップロード対象を確認します。
    func testMixedVehiclesMergeAndUploadOnlyLocalWinners() {
        let sharedID = VehicleID()
        let localOnly = vehicle(VehicleID(), "localOnly", at: 30)
        let remoteOnly = vehicle(VehicleID(), "remoteOnly", at: 40)
        let result = VehicleCatalogReconciliation(
            local: [vehicle(sharedID, "sharedLocal", at: 20), localOnly],
            remote: [vehicle(sharedID, "sharedRemote", at: 10), remoteOnly]
        )
        XCTAssertEqual(result.merged.map(\.name), ["remoteOnly", "localOnly", "sharedLocal"])
        XCTAssertEqual(result.uploadTargets.map(\.name), ["sharedLocal", "localOnly"])
    }

    /// 反映先は、採用元にかかわらず更新日時の新しい順に並びます。
    ///
    /// 責務: ローカル採用と読込結果採用が混在しても、全体が更新日時の降順になることを確認します。
    func testMergedIsSortedByUpdatedAtDescendingAcrossSources() {
        let idA = VehicleID()
        let idB = VehicleID()
        let result = VehicleCatalogReconciliation(
            local: [vehicle(idA, "A", at: 5), vehicle(idB, "B", at: 50)],
            remote: [vehicle(idA, "A", at: 5), vehicle(idB, "B", at: 40), vehicle(VehicleID(), "C", at: 25)]
        )
        XCTAssertEqual(result.merged.map(\.name), ["B", "C", "A"])
    }

    /// `merge(local:remote:)` が同刻時に削除墓石を優先し、墓石の写真を除去し、同刻同士を UUID 昇順で並べることを検証します。
    ///
    /// 責務: 墓石優先の決定論的マージ、写真データ除去、UUID タイブレークを確認します。
    func testStaticMergePrefersTombstoneOnEqualTimestampAndClearsPhotoData() {
        let tombID = VehicleID()
        let liveID = VehicleID()
        let liveAtSameTime = VehicleProfile(
            id: tombID,
            vin: "VIN-T",
            name: "Live",
            photoData: Data([0x01]),
            updatedAt: base.addingTimeInterval(10),
            deletedAt: nil
        )
        let deletedAtSameTime = VehicleProfile(
            id: tombID,
            vin: "VIN-T",
            name: "Tomb",
            photoData: Data([0x02]),
            updatedAt: base.addingTimeInterval(10),
            deletedAt: base.addingTimeInterval(10)
        )
        let second = VehicleProfile(id: liveID, vin: "VIN-L", name: "Other", updatedAt: base.addingTimeInterval(10))

        let merged = VehicleCatalogReconciliation.merge(
            local: [liveAtSameTime, second],
            remote: [deletedAtSameTime]
        )

        let resolvedTomb = merged.first { $0.id == tombID }
        XCTAssertNotNil(resolvedTomb?.deletedAt)
        XCTAssertNil(resolvedTomb?.photoData)
        let expectedFirstID = min(tombID.rawValue.uuidString, liveID.rawValue.uuidString)
        XCTAssertEqual(merged.first?.id.rawValue.uuidString, expectedFirstID)

        // local が墓石・remote が同刻生存の場合も墓石が優先され写真が消去される
        let localTombMerged = VehicleCatalogReconciliation.merge(
            local: [deletedAtSameTime],
            remote: [liveAtSameTime]
        )
        let resolvedLocalTomb = localTombMerged.first { $0.id == tombID }
        XCTAssertEqual(resolvedLocalTomb?.deletedAt, deletedAtSameTime.deletedAt)
        XCTAssertNil(resolvedLocalTomb?.photoData)
    }

    /// `merge(local:remote:)` が削除墓石で `photoData` と `analysisPreferences` を確実に消去し、生存採用時は保持することを検証します。
    ///
    /// 責務: 墓石優先マージおよび単独墓石サニタイズで解析専用設定が残留せず、未削除勝者の設定は保持されることを確認します。
    func testStaticMergeClearsAnalysisPreferencesOnTombstoneAndPreservesOnActiveWinner() {
        let prefs = VehicleAnalysisPreferences(
            oilThermalProfile: OilThermalThresholdProfile.preset(for: .heavyDuty),
            transmissionProfile: TransmissionAnalysisProfile(
                mode: .stepped,
                finalDriveRatio: 4.3,
                gearRatios: [3.626, 2.188, 1.541, 1.213, 1.0, 0.767],
                tireCircumferenceMeters: 1.97,
                presetCode: "ZN8-MT"
            )
        )
        let tombID = VehicleID()
        let activeID = VehicleID()
        let sameTime = base.addingTimeInterval(20)

        let liveCandidate = VehicleProfile(
            id: tombID,
            vin: "VIN-TOMB",
            name: "Live",
            photoData: Data([0x01]),
            updatedAt: sameTime,
            deletedAt: nil,
            analysisPreferences: prefs
        )
        let tombstoneCandidate = VehicleProfile(
            id: tombID,
            vin: "VIN-TOMB",
            name: "Tomb",
            photoData: Data([0x02]),
            updatedAt: sameTime,
            deletedAt: sameTime,
            analysisPreferences: prefs
        )
        let activeWinner = VehicleProfile(
            id: activeID,
            vin: "VIN-ACTIVE",
            name: "Active",
            updatedAt: base.addingTimeInterval(30),
            deletedAt: nil,
            analysisPreferences: prefs
        )
        let activeOlder = VehicleProfile(
            id: activeID,
            vin: "VIN-ACTIVE",
            name: "Older",
            updatedAt: base.addingTimeInterval(10),
            deletedAt: nil,
            analysisPreferences: nil
        )

        let remoteTombMerged = VehicleCatalogReconciliation.merge(
            local: [liveCandidate, activeWinner],
            remote: [tombstoneCandidate, activeOlder]
        )
        let resolvedRemoteTomb = remoteTombMerged.first { $0.id == tombID }
        XCTAssertNotNil(resolvedRemoteTomb?.deletedAt)
        XCTAssertNil(resolvedRemoteTomb?.photoData)
        XCTAssertNil(resolvedRemoteTomb?.analysisPreferences)

        let resolvedActive = remoteTombMerged.first { $0.id == activeID }
        XCTAssertNil(resolvedActive?.deletedAt)
        XCTAssertEqual(resolvedActive?.analysisPreferences, prefs)

        let localTombMerged = VehicleCatalogReconciliation.merge(
            local: [tombstoneCandidate],
            remote: [liveCandidate]
        )
        let resolvedLocalTomb = localTombMerged.first { $0.id == tombID }
        XCTAssertNotNil(resolvedLocalTomb?.deletedAt)
        XCTAssertNil(resolvedLocalTomb?.photoData)
        XCTAssertNil(resolvedLocalTomb?.analysisPreferences)
    }

    /// 単独墓石のサニタイズと、設定を `nil` へクリアして更新日時を進めた場合に古い設定で復活しないことを検証します。
    ///
    /// 責務: 競合なしの単独墓石から `analysisPreferences` が除去され、また有効車両の `nil` リセットが勝つことを確認します。
    func testStaticMergeSanitizesStandaloneTombstoneAndPreservesNilResetWinner() {
        let prefs = VehicleAnalysisPreferences(
            oilThermalProfile: OilThermalThresholdProfile.preset(for: .lowViscosity),
            transmissionProfile: TransmissionAnalysisProfile(
                mode: .cvt,
                tireCircumferenceMeters: 2.01,
                presetCode: "VN5-CVT"
            )
        )
        let standaloneID = VehicleID()
        let standaloneTomb = VehicleProfile(
            id: standaloneID,
            vin: "VIN-ALONE",
            name: "Standalone",
            photoData: Data([0xAA]),
            updatedAt: base.addingTimeInterval(15),
            deletedAt: base.addingTimeInterval(15),
            analysisPreferences: prefs
        )

        let localOnly = VehicleCatalogReconciliation.merge(local: [standaloneTomb], remote: [])
        XCTAssertEqual(localOnly.count, 1)
        XCTAssertNotNil(localOnly.first?.deletedAt)
        XCTAssertNil(localOnly.first?.photoData)
        XCTAssertNil(localOnly.first?.analysisPreferences)

        let remoteOnly = VehicleCatalogReconciliation.merge(local: [], remote: [standaloneTomb])
        XCTAssertEqual(remoteOnly.count, 1)
        XCTAssertNotNil(remoteOnly.first?.deletedAt)
        XCTAssertNil(remoteOnly.first?.photoData)
        XCTAssertNil(remoteOnly.first?.analysisPreferences)

        let resetID = VehicleID()
        let olderWithPrefs = VehicleProfile(
            id: resetID,
            vin: "VIN-RESET",
            name: "ResetVehicle",
            updatedAt: base.addingTimeInterval(10),
            analysisPreferences: prefs
        )
        let newerCleared = VehicleProfile(
            id: resetID,
            vin: "VIN-RESET",
            name: "ResetVehicle",
            updatedAt: base.addingTimeInterval(50),
            analysisPreferences: nil
        )

        let localResetWins = VehicleCatalogReconciliation.merge(local: [newerCleared], remote: [olderWithPrefs])
        XCTAssertEqual(localResetWins.count, 1)
        XCTAssertEqual(localResetWins.first?.updatedAt, newerCleared.updatedAt)
        XCTAssertNil(localResetWins.first?.analysisPreferences)

        let remoteResetWins = VehicleCatalogReconciliation.merge(local: [olderWithPrefs], remote: [newerCleared])
        XCTAssertEqual(remoteResetWins.count, 1)
        XCTAssertEqual(remoteResetWins.first?.updatedAt, newerCleared.updatedAt)
        XCTAssertNil(remoteResetWins.first?.analysisPreferences)
    }

    /// 削除済み墓石が `modelCode` と `inspectionDueDate` を保持していた場合も統合結果でクリアされることを検証します。
    ///
    /// 責務: `clearingTombstonePayloadsIfDeleted` が画像・解析設定だけでなく型式コードと検査期限も除去することを確認します。
    func testMergeClearsModelCodeAndInspectionDueDateOnTombstones() {
        let base = Date(timeIntervalSince1970: 2_000)
        let tombstone = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A11P9000999",
            name: "Deleted BRZ",
            updatedAt: base,
            deletedAt: base,
            modelCode: "ZD8",
            inspectionDueDate: base.addingTimeInterval(86_400 * 30)
        )

        let merged = VehicleCatalogReconciliation.merge(local: [tombstone], remote: [])
        XCTAssertEqual(merged.count, 1)
        XCTAssertNotNil(merged.first?.deletedAt)
        XCTAssertNil(merged.first?.modelCode)
        XCTAssertNil(merged.first?.inspectionDueDate)
    }
}
