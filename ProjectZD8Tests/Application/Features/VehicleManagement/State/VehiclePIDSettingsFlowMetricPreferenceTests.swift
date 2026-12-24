import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehiclePIDSettingsFlow` の同義指標手動採用元選択・グループ一括切替・エラー処理を検証します。
@MainActor
final class VehiclePIDSettingsFlowMetricPreferenceTests: XCTestCase {
    private let vehicleID = VehicleID()
    private let standardAT = OBDPIDRequest(service: 0x01, pid: 0x5C)
    private let extendedAT = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)

    /// `metricPreferenceRepository` から採用元を読み込み、切替時に保存と収集有効化を同期することを検証します。
    ///
    /// 責務: 無効状態だった拡張候補を採用元へ選択した際、有効グループなら `isEnabled` も `true` へ揃うことを確認します。
    func testSelectMetricPreferencePersistsAndEnablesCandidateWhenGroupIsActive() {
        let capRepo = makeCapabilityRepository(standardEnabled: true, extendedEnabled: false)
        let prefRepo = InMemoryVehiclePIDMetricPreferenceRepository()
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let flow = makeFlow(capRepo: capRepo, prefRepo: prefRepo, now: fixedNow)

        var state = VehicleManagementState()
        state.vehicles = [VehicleProfile(id: vehicleID, vin: "JF1ZD8A0000000001", name: "BRZ", modelCode: "ZD8")]
        flow.apply(.pidSettingsRequested(vehicleID), to: &state)
        XCTAssertTrue(state.metricPreferences.isEmpty)

        flow.apply(
            .selectPIDMetricPreference(
                vehicleID: vehicleID,
                canonicalMetricKey: "at_fluid_temperature",
                request: extendedAT
            ),
            to: &state
        )

        XCTAssertEqual(state.metricPreferenceMap["at_fluid_temperature"], extendedAT)
        XCTAssertEqual(prefRepo.saved.last?.preferredRequest, extendedAT)
        XCTAssertEqual(prefRepo.saved.last?.updatedAt, fixedNow)
        XCTAssertTrue(state.pidSelectionItems.first(where: { $0.id == extendedAT })?.isEnabled == true)
        XCTAssertEqual(capRepo.changes.last, .init(isEnabled: true, request: extendedAT, vehicleID: vehicleID))

        flow.apply(
            .pidMetricGroupCollectionChanged(canonicalMetricKey: "at_fluid_temperature", isEnabled: false),
            to: &state
        )
        XCTAssertTrue(state.pidSelectionItems.allSatisfy { !$0.isEnabled })

        flow.apply(
            .pidMetricGroupCollectionChanged(canonicalMetricKey: "at_fluid_temperature", isEnabled: true),
            to: &state
        )
        XCTAssertEqual(state.pidSelectionItems.first(where: { $0.id == extendedAT })?.isEnabled, true)
        XCTAssertEqual(state.pidSelectionItems.first(where: { $0.id == standardAT })?.isEnabled, false)
    }

    /// `UnavailableVehiclePIDMetricPreferenceRepository` 等で読込・保存が失敗したときのエラー伝播を検証します。
    ///
    /// 責務: 失敗を空配列へ潰さず `failureKey` を設定することを確認します。
    func testUnavailablePreferenceRepositoryReportsErrorWithoutSwallowing() {
        let capRepo = ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [vehicleID: []])
        let defRepo = StubOBDPIDDefinitionRepository(definitions: [])
        let flow = VehiclePIDSettingsFlow(
            pidCapabilityRepository: capRepo,
            pidDefinitionRepository: defRepo,
            metricPreferenceRepository: UnavailableVehiclePIDMetricPreferenceRepository()
        )
        var state = VehicleManagementState()
        flow.apply(.pidSettingsRequested(vehicleID), to: &state)
        XCTAssertEqual(state.failureKey, "garage.pid_settings.error")
        XCTAssertNil(state.pidSettingsVehicleID)
    }

    /// 同一 `OBDPIDRequest` に複数定義があるとき対象車両型式・非廃止・高改訂番号が優先されることを検証します。
    ///
    /// 責務: `definitionLookup` と `isPreferred` の優先順位分岐をすべて検証します。
    func testDefinitionLookupPrefersTargetModelNonDeprecatedAndHigherRevision() {
        let sharedRequest = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        let capRepo = ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [
            vehicleID: [
                VehiclePIDCapability(vehicleID: vehicleID, request: sharedRequest, isCollectionEnabled: true, discoveredAt: Date(timeIntervalSince1970: 1))
            ]
        ])
        let otherModelDeprecatedOld = makeDefinition(request: sharedRequest, modelCode: "VBH", nameKey: "pid.other", revision: 5, isDeprecated: false)
        let zd8Deprecated = makeDefinition(request: sharedRequest, modelCode: "ZD8", nameKey: "pid.zd8.dep", revision: 10, isDeprecated: true)
        let zd8Rev1 = makeDefinition(request: sharedRequest, modelCode: "ZD8", nameKey: "pid.zd8.v1", revision: 1, isDeprecated: false)
        let zd8Rev3 = makeDefinition(request: sharedRequest, modelCode: "ZD8", nameKey: "pid.zd8.v3", revision: 3, isDeprecated: false)
        let defRepo = StubOBDPIDDefinitionRepository(definitions: [otherModelDeprecatedOld, zd8Deprecated, zd8Rev1, zd8Rev3])
        let flow = VehiclePIDSettingsFlow(pidCapabilityRepository: capRepo, pidDefinitionRepository: defRepo)

        var state = VehicleManagementState()
        state.vehicles = [VehicleProfile(id: vehicleID, vin: "JF1ZD8A0000000001", name: "BRZ", modelCode: "ZD8")]
        flow.apply(.pidSettingsRequested(vehicleID), to: &state)

        XCTAssertEqual(state.pidSelectionItems.first?.nameKey, "pid.zd8.v3")
        XCTAssertEqual(state.pidSelectionItems.first?.revision, 3)
    }

    /// グループ切替・採用元選択・再プローブ反映における境界値と失敗パスを検証します。
    ///
    /// 責務: 空キー・対象外車両・保存失敗・`applyReprobedCapabilities` の対象外無視と正常更新を確認します。
    func testGroupAndPreferenceGuardAndErrorPathsAndReprobeApplication() {
        let capRepo = makeCapabilityRepository(standardEnabled: false, extendedEnabled: false)
        let prefRepo = InMemoryVehiclePIDMetricPreferenceRepository()
        let flow = makeFlow(capRepo: capRepo, prefRepo: prefRepo, now: Date(timeIntervalSince1970: 2_000))
        var state = VehicleManagementState()
        state.vehicles = [VehicleProfile(id: vehicleID, vin: "JF1ZD8A0000000001", name: "BRZ", modelCode: "ZD8")]
        flow.apply(.pidSettingsRequested(vehicleID), to: &state)

        // 空キー・未登録キーは無操作
        flow.apply(.pidMetricGroupCollectionChanged(canonicalMetricKey: "  ", isEnabled: true), to: &state)
        flow.apply(.pidMetricGroupCollectionChanged(canonicalMetricKey: "unknown_key", isEnabled: true), to: &state)
        flow.apply(.selectPIDMetricPreference(vehicleID: vehicleID, canonicalMetricKey: "  ", request: extendedAT), to: &state)
        XCTAssertTrue(capRepo.changes.isEmpty)

        // グループON保存失敗時は failureKey を設定
        capRepo.failsSave = true
        flow.apply(.pidMetricGroupCollectionChanged(canonicalMetricKey: "at_fluid_temperature", isEnabled: true), to: &state)
        XCTAssertEqual(state.failureKey, "garage.pid_settings.error")
        capRepo.failsSave = false
        state.failureKey = nil

        // 採用元リポジトリ未注入または保存失敗時は failureKey を設定
        let noPrefFlow = VehiclePIDSettingsFlow(pidCapabilityRepository: capRepo, pidDefinitionRepository: StubOBDPIDDefinitionRepository(definitions: []))
        noPrefFlow.apply(.selectPIDMetricPreference(vehicleID: vehicleID, canonicalMetricKey: "at_fluid_temperature", request: extendedAT), to: &state)
        XCTAssertEqual(state.failureKey, "garage.pid_settings.error")

        prefRepo.failsSave = true
        flow.apply(.selectPIDMetricPreference(vehicleID: vehicleID, canonicalMetricKey: "at_fluid_temperature", request: extendedAT), to: &state)
        XCTAssertEqual(state.failureKey, "garage.pid_settings.error")
        prefRepo.failsSave = false
        state.failureKey = nil

        // applyReprobedCapabilities は他車両では無操作、対象車両では items と preferences を最新化
        let newCap = VehiclePIDCapability(vehicleID: vehicleID, request: extendedAT, isCollectionEnabled: true, discoveredAt: Date(timeIntervalSince1970: 10))
        flow.applyReprobedCapabilities([newCap], vehicleID: VehicleID(), into: &state)
        XCTAssertEqual(state.pidSelectionItems.count, 2)

        flow.applyReprobedCapabilities([newCap], vehicleID: vehicleID, into: &state)
        XCTAssertEqual(state.pidSelectionItems.map(\.id), [extendedAT])
    }

    private func makeDefinition(
        request: OBDPIDRequest,
        modelCode: String?,
        nameKey: String,
        revision: Int,
        isDeprecated: Bool
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: request.service,
            pid: request.pid,
            header: request.header,
            vehicleModelCode: modelCode,
            canonicalMetricKey: "steering_angle",
            nameKey: nameKey,
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: nil,
            maximumValue: nil,
            isDeprecated: isDeprecated,
            sourceURI: "test://def",
            revision: revision
        )
    }

    private func makeCapabilityRepository(
        standardEnabled: Bool,
        extendedEnabled: Bool
    ) -> ScriptedVehiclePIDCapabilityRepository {
        ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [
            vehicleID: [
                VehiclePIDCapability(
                    vehicleID: vehicleID,
                    request: standardAT,
                    isCollectionEnabled: standardEnabled,
                    discoveredAt: Date(timeIntervalSince1970: 1)
                ),
                VehiclePIDCapability(
                    vehicleID: vehicleID,
                    request: extendedAT,
                    isCollectionEnabled: extendedEnabled,
                    discoveredAt: Date(timeIntervalSince1970: 1)
                )
            ]
        ])
    }

    private func makeFlow(
        capRepo: ScriptedVehiclePIDCapabilityRepository,
        prefRepo: InMemoryVehiclePIDMetricPreferenceRepository,
        now: Date
    ) -> VehiclePIDSettingsFlow {
        let defRepo = StubOBDPIDDefinitionRepository(definitions: [
            OBDPIDDefinition(
                service: standardAT.service,
                pid: standardAT.pid,
                canonicalMetricKey: "at_fluid_temperature",
                nameKey: "pid.at.std",
                requiredByteCount: 1,
                formula: "A - 40",
                unit: "°C",
                minimumValue: -40,
                maximumValue: 215,
                pollingTier: .low,
                sourceURI: "test://std",
                revision: 1
            ),
            OBDPIDDefinition(
                service: extendedAT.service,
                pid: extendedAT.pid,
                header: extendedAT.header,
                vehicleModelCode: "ZD8",
                canonicalMetricKey: "at_fluid_temperature",
                nameKey: "pid.at.ext",
                requiredByteCount: 1,
                formula: "A - 40",
                unit: "°C",
                minimumValue: -40,
                maximumValue: 215,
                pollingTier: .normal,
                sourceURI: "test://ext",
                revision: 2
            )
        ])
        return VehiclePIDSettingsFlow(
            pidCapabilityRepository: capRepo,
            pidDefinitionRepository: defRepo,
            metricPreferenceRepository: prefRepo,
            now: { now }
        )
    }
}

@MainActor
private final class InMemoryVehiclePIDMetricPreferenceRepository: VehiclePIDMetricPreferenceRepository {
    var saved: [CanonicalMetricPreference] = []

    var failsSave = false

    func preferences(for vehicleID: VehicleID) throws -> [CanonicalMetricPreference] {
        saved.filter { $0.typedVehicleID == vehicleID }
    }

    func savePreference(_ preference: CanonicalMetricPreference) throws {
        if failsSave { throw ScriptedVehiclePIDCapabilityRepository.Failure() }
        saved.removeAll {
            $0.vehicleID == preference.vehicleID && $0.canonicalMetricKey == preference.canonicalMetricKey
        }
        saved.append(preference)
    }

    func deletePreference(for canonicalMetricKey: String, vehicleID: VehicleID) throws {
        saved.removeAll { $0.typedVehicleID == vehicleID && $0.canonicalMetricKey == canonicalMetricKey }
    }

    func deletePreferences(for vehicleID: VehicleID) throws {
        saved.removeAll { $0.typedVehicleID == vehicleID }
    }
}
