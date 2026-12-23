import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleProfileMergeFlow` の未紐づけ候補抽出と識別子衝突検証付きマージを検証します。
@MainActor
final class VehicleProfileMergeFlowTests: XCTestCase {
    /// `unlinkedCandidateVehicles` が未削除かつ VIN・OBD 識別子ともに空の車両だけを抽出することを検証します。
    ///
    /// 責務: 削除済み・VIN あり・OBD 識別子ありが除外され、空白のみの未紐づけ車両は抽出対象に含まれることを確認します。
    func testUnlinkedCandidateVehiclesFiltersLinkedAndDeletedVehicles() {
        let flow = VehicleProfileMergeFlow()
        let unlinked1 = VehicleProfile(vin: "", obdIdentifier: nil, name: "Manual 1", modelCode: "ZC6")
        let unlinked2 = VehicleProfile(vin: "  ", obdIdentifier: "\n", name: "Manual 2")
        let hasVIN = VehicleProfile(vin: "JF1ZD8A11P9000001", obdIdentifier: nil, name: "Has VIN")
        let hasOBD = VehicleProfile(vin: "", obdIdentifier: "OBD-1", name: "Has OBD")
        let deleted = VehicleProfile(vin: "", obdIdentifier: nil, name: "Deleted", deletedAt: Date())

        let candidates = flow.unlinkedCandidateVehicles(in: [unlinked1, hasVIN, deleted, hasOBD, unlinked2])
        XCTAssertEqual(candidates.map(\.id), [unlinked1.id, unlinked2.id])
    }

    /// `mergePendingIdentification` が ID・任意属性を維持したまま識別子を補完することを検証します。
    ///
    /// 責務: 削除済み別車両が同一 VIN を持っていても妨げにならず、対象車両へ正規化済み識別子が統合されることを確認します。
    func testMergePendingIdentificationSucceedsAndIgnoresDeletedVehicle() throws {
        let flow = VehicleProfileMergeFlow()
        let now = Date(timeIntervalSince1970: 5_000)
        let target = VehicleProfile(
            id: VehicleID(),
            vin: "",
            obdIdentifier: nil,
            name: "BRZ ZC6",
            manufacturer: "SUBARU",
            updatedAt: Date(timeIntervalSince1970: 1_000),
            modelCode: "ZC6"
        )
        let deletedWithSameVIN = VehicleProfile(
            vin: "JF1ZC6A11G9000001",
            name: "Deleted Same VIN",
            deletedAt: Date(timeIntervalSince1970: 900)
        )
        let snapshot = VehicleIdentificationSnapshot(
            vin: " jf1zc6a11g9000001 ",
            obdIdentifier: " obd-new ",
            fields: [],
            observedAt: now
        )

        let merged = try flow.mergePendingIdentification(
            snapshot,
            into: target.id,
            in: [target, deletedWithSameVIN],
            updatedAt: now
        )
        XCTAssertEqual(merged.id, target.id)
        XCTAssertEqual(merged.vin, "JF1ZC6A11G9000001")
        XCTAssertEqual(merged.obdIdentifier, "OBD-NEW")
        XCTAssertEqual(merged.modelCode, "ZC6")
        XCTAssertEqual(merged.updatedAt, now)
    }

    /// `mergePendingIdentification` の拒否条件（対象不在・削除済み・識別欠落・他車両重複）を検証します。
    ///
    /// 責務: 存在しない ID や削除済み対象、空スナップショット、別車両への既存 VIN / OBD 割当が拒否されることを確認します。
    func testMergePendingIdentificationRejectsMissingTargetEmptyInputAndDuplicateAssignments() {
        let flow = VehicleProfileMergeFlow()
        let now = Date(timeIntervalSince1970: 5_000)
        let target = VehicleProfile(vin: "", obdIdentifier: nil, name: "Manual")
        let existingVINVehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "Existing VIN")
        let existingOBDVehicle = VehicleProfile(vin: "", obdIdentifier: "OBD-TAKEN", name: "Existing OBD")
        let deletedTarget = VehicleProfile(vin: "", obdIdentifier: nil, name: "Deleted", deletedAt: now)
        let vehicles = [target, existingVINVehicle, existingOBDVehicle, deletedTarget]

        let validSnapshot = VehicleIdentificationSnapshot(vin: "JF1ZC6A11G9000001", fields: [], observedAt: now)
        XCTAssertThrowsError(
            try flow.mergePendingIdentification(validSnapshot, into: VehicleID(), in: vehicles, updatedAt: now)
        ) { error in
            XCTAssertEqual(error as? VehicleProfileMergeFlow.MergeError, .targetNotFound)
        }
        XCTAssertThrowsError(
            try flow.mergePendingIdentification(validSnapshot, into: deletedTarget.id, in: vehicles, updatedAt: now)
        ) { error in
            XCTAssertEqual(error as? VehicleProfileMergeFlow.MergeError, .targetNotFound)
        }

        let emptySnapshot = VehicleIdentificationSnapshot(vin: "  ", obdIdentifier: nil, fields: [], observedAt: now)
        XCTAssertThrowsError(
            try flow.mergePendingIdentification(emptySnapshot, into: target.id, in: vehicles, updatedAt: now)
        ) { error in
            XCTAssertEqual(error as? VehicleProfileMergeFlow.MergeError, .missingPendingIdentification)
        }

        let dupVIN = VehicleIdentificationSnapshot(vin: "jf1zd8a11p9000001", fields: [], observedAt: now)
        XCTAssertThrowsError(
            try flow.mergePendingIdentification(dupVIN, into: target.id, in: vehicles, updatedAt: now)
        ) { error in
            XCTAssertEqual(error as? VehicleProfileMergeFlow.MergeError, .duplicateIdentifierConflict)
        }

        let dupOBD = VehicleIdentificationSnapshot(vin: nil, obdIdentifier: " obd-taken ", fields: [], observedAt: now)
        XCTAssertThrowsError(
            try flow.mergePendingIdentification(dupOBD, into: target.id, in: vehicles, updatedAt: now)
        ) { error in
            XCTAssertEqual(error as? VehicleProfileMergeFlow.MergeError, .duplicateIdentifierConflict)
        }
    }

    /// 削除済み車両の同一 OBD 識別子は衝突と見なさず、非 VIN スナップショットでも既存属性と更新日時単調性を保つことを検証します。
    ///
    /// 責務: 削除済み車両の OBD 非衝突・`vin == ""` 維持・全付帯属性保持・古い `updatedAt` 非退行を確認します。
    func testMergePendingIdentificationNonVINPreservesAttributesAndIgnoresDeletedOBD() throws {
        let flow = VehicleProfileMergeFlow()
        let existingUpdatedAt = Date(timeIntervalSince1970: 10_000)
        let dueDate = Date(timeIntervalSince1970: 1_800_000_000)
        let prefs = VehicleAnalysisPreferences(oilThermalProfile: .preset(for: .lowViscosity))
        let target = VehicleProfile(
            id: VehicleID(),
            vin: "",
            obdIdentifier: nil,
            name: "Track BRZ",
            tankCapacityLiters: 50,
            modelYear: 2023,
            note: "Memo",
            photoData: Data([0xAA]),
            isDefault: true,
            updatedAt: existingUpdatedAt,
            analysisPreferences: prefs,
            modelCode: "ZD8",
            inspectionDueDate: dueDate
        )
        let deletedWithSameOBD = VehicleProfile(
            vin: "",
            obdIdentifier: "OBD-TRACK",
            name: "Deleted OBD",
            deletedAt: Date(timeIntervalSince1970: 1_000)
        )
        let snapshot = VehicleIdentificationSnapshot(
            vin: nil,
            obdIdentifier: " obd-track ",
            fields: [],
            observedAt: Date(timeIntervalSince1970: 5_000)
        )

        let merged = try flow.mergePendingIdentification(
            snapshot,
            into: target.id,
            in: [target, deletedWithSameOBD],
            updatedAt: Date(timeIntervalSince1970: 2_000)
        )

        XCTAssertEqual(merged.id, target.id)
        XCTAssertEqual(merged.vin, "")
        XCTAssertEqual(merged.obdIdentifier, "OBD-TRACK")
        XCTAssertEqual(merged.updatedAt, existingUpdatedAt)
        XCTAssertEqual(merged.inspectionDueDate, dueDate)
        XCTAssertEqual(merged.analysisPreferences, prefs)
        XCTAssertEqual(merged.photoData, Data([0xAA]))
        XCTAssertEqual(merged.modelCode, "ZD8")
        XCTAssertTrue(merged.isDefault)
    }
}
