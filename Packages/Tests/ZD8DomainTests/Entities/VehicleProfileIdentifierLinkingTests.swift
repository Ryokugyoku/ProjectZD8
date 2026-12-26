import Foundation
import XCTest
@testable import ZD8Domain

/// `VehicleProfile.linkingIdentifiers` の識別子補完・整合性検証・拒否条件を検証します。
final class VehicleProfileIdentifierLinkingTests: XCTestCase {
    /// 未紐づけ車両へ VIN・OBD 識別子を紐づけた際、ID と全プロフィール項目が維持されることを検証します。
    ///
    /// 責務: 識別子の大文字・前後空白正規化、`updatedAt` の単調増加、全付帯属性の保持を確認します。
    func testLinkingIdentifiersPreservesProfileFieldsAndNormalizesIdentifiers() throws {
        let baseDate = Date(timeIntervalSince1970: 1_000)
        let inspectionDate = Date(timeIntervalSince1970: 1_800_000_000)
        let prefs = VehicleAnalysisPreferences(oilThermalProfile: .standard)
        let unlinked = VehicleProfile(
            id: VehicleID(),
            vin: "   ",
            obdIdentifier: nil,
            name: "BRZ",
            manufacturer: "SUBARU",
            engineModel: "FA20",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50.0,
            modelYear: 2016,
            note: "Track",
            photoData: Data([0x01, 0x02]),
            isDefault: true,
            updatedAt: baseDate,
            deletedAt: nil,
            analysisPreferences: prefs,
            modelCode: "ZC6",
            inspectionDueDate: inspectionDate,
            collectsExperimentalPIDs: true
        )

        let linked = try unlinked.linkingIdentifiers(
            vin: " jf1zc6a11g9000001 \n",
            obdIdentifier: " obd-zc6 ",
            updatedAt: Date(timeIntervalSince1970: 500)
        )

        XCTAssertEqual(linked.id, unlinked.id)
        XCTAssertEqual(linked.vin, "JF1ZC6A11G9000001")
        XCTAssertEqual(linked.obdIdentifier, "OBD-ZC6")
        XCTAssertEqual(linked.name, "BRZ")
        XCTAssertEqual(linked.manufacturer, "SUBARU")
        XCTAssertEqual(linked.engineModel, "FA20")
        XCTAssertEqual(linked.tankCapacityLiters, 50.0)
        XCTAssertEqual(linked.modelYear, 2016)
        XCTAssertEqual(linked.note, "Track")
        XCTAssertEqual(linked.photoData, Data([0x01, 0x02]))
        XCTAssertTrue(linked.isDefault)
        XCTAssertEqual(linked.updatedAt, baseDate)
        XCTAssertEqual(linked.analysisPreferences, prefs)
        XCTAssertEqual(linked.modelCode, "ZC6")
        XCTAssertEqual(linked.inspectionDueDate, inspectionDate)
        XCTAssertTrue(linked.collectsExperimentalPIDs)

        let newerDate = Date(timeIntervalSince1970: 2_000)
        let linkedNewer = try unlinked.linkingIdentifiers(vin: nil, obdIdentifier: "obd-only", updatedAt: newerDate)
        XCTAssertEqual(linkedNewer.vin, "")
        XCTAssertEqual(linkedNewer.obdIdentifier, "OBD-ONLY")
        XCTAssertEqual(linkedNewer.updatedAt, newerDate)
    }

    /// 既存車両に同一正規化値の識別子がある場合は許容され、異なる非空識別子の場合は拒否されることを検証します。
    ///
    /// 責務: 一致時許容・片側補完・VIN 競合・OBD 競合・削除済み車両・空入力のエラー境界を確認します。
    func testLinkingIdentifiersValidationAndConflictErrors() throws {
        let vinOnly = VehicleProfile(vin: "JF1ZD8A11P9000001", obdIdentifier: nil, name: "BRZ")
        let sameVinAddedObd = try vinOnly.linkingIdentifiers(
            vin: " jf1zd8a11p9000001 ",
            obdIdentifier: "obd-new",
            updatedAt: Date()
        )
        XCTAssertEqual(sameVinAddedObd.vin, "JF1ZD8A11P9000001")
        XCTAssertEqual(sameVinAddedObd.obdIdentifier, "OBD-NEW")

        XCTAssertThrowsError(
            try vinOnly.linkingIdentifiers(vin: "OTHERVIN123", obdIdentifier: nil, updatedAt: Date())
        ) { error in
            XCTAssertEqual(error as? VehicleProfileIdentifierLinkingError, .conflictingVIN)
        }

        let obdOnly = VehicleProfile(vin: "", obdIdentifier: "OBD-1", name: "Track")
        XCTAssertThrowsError(
            try obdOnly.linkingIdentifiers(vin: "JF1ZD8A11P9000001", obdIdentifier: "OBD-2", updatedAt: Date())
        ) { error in
            XCTAssertEqual(error as? VehicleProfileIdentifierLinkingError, .conflictingOBDIdentifier)
        }

        let deleted = VehicleProfile(vin: "", obdIdentifier: nil, name: "Deleted", deletedAt: Date())
        XCTAssertThrowsError(
            try deleted.linkingIdentifiers(vin: "JF1ZD8A11P9000001", obdIdentifier: nil, updatedAt: Date())
        ) { error in
            XCTAssertEqual(error as? VehicleProfileIdentifierLinkingError, .deletedVehicle)
        }

        let unlinked = VehicleProfile(vin: "", obdIdentifier: nil, name: "Unlinked")
        XCTAssertEqual(unlinked.displayIdentifier, "")
        XCTAssertThrowsError(
            try unlinked.linkingIdentifiers(vin: "  ", obdIdentifier: "\n", updatedAt: Date())
        ) { error in
            XCTAssertEqual(error as? VehicleProfileIdentifierLinkingError, .missingIdentifiers)
        }
    }

    /// 片側のみ識別子を持つ既存車両へ他方を補完するとき、既存の識別子と正規化一致値が維持されることを検証します。
    ///
    /// 責務: VIN 保持車両への OBD 補完、OBD 保持車両への VIN 補完、および同一正規化済み OBD 識別子との同時補完を確認します。
    func testLinkingIdentifiersPreservesExistingSingleIdentifierAndMatchesSameOBDIdentifier() throws {
        let now = Date(timeIntervalSince1970: 3_000)

        let vinOnly = VehicleProfile(vin: "jf1zd8a11p9000010", obdIdentifier: nil, name: "VIN Only")
        let vinPreserved = try vinOnly.linkingIdentifiers(vin: nil, obdIdentifier: " obd-10 ", updatedAt: now)
        XCTAssertEqual(vinPreserved.vin, "JF1ZD8A11P9000010")
        XCTAssertEqual(vinPreserved.obdIdentifier, "OBD-10")

        let obdOnly = VehicleProfile(vin: "", obdIdentifier: "obd-20", name: "OBD Only")
        let obdPreserved = try obdOnly.linkingIdentifiers(vin: " jf1zc6a11g9000020 ", obdIdentifier: nil, updatedAt: now)
        XCTAssertEqual(obdPreserved.vin, "JF1ZC6A11G9000020")
        XCTAssertEqual(obdPreserved.obdIdentifier, "OBD-20")

        let sameOBDAddedVIN = try obdOnly.linkingIdentifiers(
            vin: "jf1zc6a11g9000021",
            obdIdentifier: " OBD-20 ",
            updatedAt: now
        )
        XCTAssertEqual(sameOBDAddedVIN.vin, "JF1ZC6A11G9000021")
        XCTAssertEqual(sameOBDAddedVIN.obdIdentifier, "OBD-20")
    }
}
