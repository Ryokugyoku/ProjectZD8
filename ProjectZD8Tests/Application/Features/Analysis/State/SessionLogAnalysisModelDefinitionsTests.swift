import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionLogAnalysisModel+Definitions` の車両属性解決・手動採用元設定読込・定義インスペクター生成を検証します。
@MainActor
final class SessionLogAnalysisModelDefinitionsTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_770_000_000)

    /// `makeAppliedInspectorPresentation` が空や `.experimental` のみの入力で `nil` を返すことを検証します。
    ///
    /// 責務: `verificationStatus == nil` 時に定義辞書へフォールバックして `.experimental` を除外することを確認します。
    func testMakeAppliedInspectorPresentationReturnsNilForEmptyOrExperimentalOnly() {
        XCTAssertNil(
            SessionLogAnalysisModel.makeAppliedInspectorPresentation(from: [], definitions: [:], metricPreferences: [:])
        )
        let expReq = OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7B0)
        let expDef = makeExperimentalDefinition(request: expReq)
        let nilStatusExpSample = SessionLogAnalysisState.TimelineSample(
            sequence: 1, observedAt: baseDate, service: expReq.service, pid: expReq.pid, header: expReq.header,
            nameKey: nil, value: 10, unit: "raw", payload: [0x0A], decodingFailure: nil,
            verificationStatus: nil
        )
        XCTAssertNil(
            SessionLogAnalysisModel.makeAppliedInspectorPresentation(
                from: [nilStatusExpSample],
                definitions: [expReq: expDef],
                metricPreferences: [:]
            )
        )
    }

    /// `makeAppliedInspectorPresentation` が `.experimental` 除外・重複排除・名称キーフォールバック・メタデータ補完を行うことを検証します。
    ///
    /// 責務: 2 桁および 4 桁 PID の `fallbackPIDNameKey` 生成、採用サンプル件数、定義リビジョン・採用ソースを確認します。
    func testMakeAppliedInspectorPresentationDeduplicatesAndBuildsMetadata() throws {
        let expReq = OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7B0)
        let extATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let rpmReq = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let definitions = makeInspectorTestDefinitions(expReq: expReq, extATF: extATF, legacyATF: legacyATF)
        let timeline = makeInspectorTimeline(expReq: expReq, extATF: extATF, legacyATF: legacyATF, rpmReq: rpmReq)

        let presentation = try XCTUnwrap(
            SessionLogAnalysisModel.makeAppliedInspectorPresentation(
                from: timeline,
                definitions: definitions,
                metricPreferences: [:]
            )
        )
        XCTAssertEqual(presentation.titleKey, "analysis.inspector.session_definitions.title")
        XCTAssertEqual(presentation.sampleCount, 2)
        XCTAssertEqual(presentation.pidItems.map(\.hexCode), ["01/0C", "7A3 / 22 10D2"])
        XCTAssertEqual(presentation.pidItems[0].labelKey, "obd.pid.01.0C.name")
        XCTAssertEqual(presentation.pidItems[0].revisionText, "rev.2")
        XCTAssertEqual(presentation.pidItems[0].masterSourceKey, "analysis.inspector.source.bundled")
        XCTAssertEqual(presentation.pidItems[1].labelKey, "obd.pid.22.10D2.name")
        XCTAssertEqual(presentation.pidItems[1].revisionText, "rev.4")
        XCTAssertEqual(presentation.pidItems[1].masterSourceKey, "analysis.inspector.source.cloudkit_public")
    }

    /// `resolveSessionDecodingContext` の車両プロフィール/設定解決とフォールバック、および `SessionLogAnalysisModel` のインスペクター反映を検証します。
    ///
    /// 責務: 非削除車両と採用元設定の適用、リポジトリ失敗時の `distanceSourceModelCode` フォールバックを確認します。
    func testResolveSessionDecodingContextAndModelLoadPopulateAppliedInspector() async throws {
        let vehicle = VehicleProfile(
            vin: "JF1ZD8AA1P9000111",
            name: "BRZ AT",
            modelYear: 2023,
            analysisPreferences: VehicleAnalysisPreferences(
                transmissionProfile: TransmissionAnalysisProfile(mode: .cvt)
            ),
            modelCode: "ZD8"
        )
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount["acc-1"] = [vehicle]
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let prefRepo = makePreferenceRepo(vehicleID: vehicle.id, preferred: legacyATF)
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(vehicle: vehicle)
        rawRepo.entriesBySession[session.id] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: baseDate, batchElapsedNanoseconds: 10,
                service: 0x21, pid: 0x17, payload: [0x78]
            ),
            ConnectionSessionRawLogEntry(
                sequence: 2, observedAt: baseDate.addingTimeInterval(1), batchElapsedNanoseconds: 20,
                service: 0x22, pid: 0x10D2, header: 0x7A3, payload: [0x8C]
            )
        ]
        let model = SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: rawRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: makeModelTestDefinitions())
            ),
            vehicleRepository: vehicleRepo,
            metricPreferenceRepository: prefRepo
        )
        model.send(.accountIdentifierChanged("acc-1"))
        let context = await model.resolveSessionDecodingContext(for: session)
        XCTAssertEqual(context.vehicleContext.vehicleModelCode, "ZD8")
        XCTAssertEqual(context.vehicleContext.transmissionType, .cvt)
        XCTAssertEqual(context.metricPreferences[CanonicalMetricKey.atFluidTemperature.rawValue], legacyATF)

        model.send(.sessionSelected(session))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.appliedInspectorPresentation?.pidItems.map(\.hexCode), ["21/17"])

        vehicleRepo.loadError = AnalysisWorkspaceVehicleRepositoryFake.StubError.loadFailed
        let fallbackContext = await model.resolveSessionDecodingContext(for: session)
        XCTAssertEqual(fallbackContext.vehicleContext.vehicleModelCode, "ZN8")
    }

    private func makeExperimentalDefinition(request: OBDPIDRequest) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: request.service, pid: request.pid, header: request.header, vehicleModelCode: "ZD8",
            nameKey: "pid.exp", requiredByteCount: 1, formula: "A", unit: "raw",
            minimumValue: nil, maximumValue: nil, verificationStatus: .experimental,
            masterSource: .cloudkitPublic, sourceURI: "t://exp", revision: 3
        )
    }

    private func makeInspectorTestDefinitions(
        expReq: OBDPIDRequest,
        extATF: OBDPIDRequest,
        legacyATF: OBDPIDRequest
    ) -> [OBDPIDRequest: OBDPIDDefinition] {
        [
            expReq: makeExperimentalDefinition(request: expReq),
            legacyATF: OBDPIDDefinition(
                service: 0x21, pid: 0x17, vehicleModelCode: "ZD8",
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                nameKey: "obd.pid.21.17.name", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, verificationStatus: .verified,
                masterSource: .bundled, sourceURI: "t://leg", revision: 1
            ),
            extATF: OBDPIDDefinition(
                service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                nameKey: "obd.pid.22.10D2.name", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, verificationStatus: .verified,
                masterSource: .cloudkitPublic, sourceURI: "t://ext", revision: 4
            )
        ]
    }

    private func makeInspectorTimeline(
        expReq: OBDPIDRequest,
        extATF: OBDPIDRequest,
        legacyATF: OBDPIDRequest,
        rpmReq: OBDPIDRequest
    ) -> [SessionLogAnalysisState.TimelineSample] {
        [
            SessionLogAnalysisState.TimelineSample(
                sequence: 1, observedAt: baseDate, service: expReq.service, pid: expReq.pid, header: expReq.header,
                nameKey: nil, value: 10, unit: "raw", payload: [0x0A], decodingFailure: nil, verificationStatus: nil
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 2, observedAt: baseDate.addingTimeInterval(1),
                service: rpmReq.service, pid: rpmReq.pid, nameKey: nil, value: 1_500, unit: "rpm",
                payload: [], decodingFailure: nil, appliedDefinitionRevision: 2, masterSource: .bundled
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 3, observedAt: baseDate.addingTimeInterval(2),
                service: legacyATF.service, pid: legacyATF.pid, nameKey: "obd.pid.21.17.name", value: 80, unit: "°C",
                payload: [], decodingFailure: nil, appliedDefinitionRevision: 1,
                verificationStatus: .verified, canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                masterSource: .bundled
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 4, observedAt: baseDate.addingTimeInterval(3),
                service: extATF.service, pid: extATF.pid, header: extATF.header, nameKey: nil, value: nil, unit: "°C",
                payload: [], decodingFailure: .invalidPayload, appliedDefinitionRevision: nil,
                verificationStatus: .verified, canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                masterSource: nil
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 5, observedAt: baseDate.addingTimeInterval(4),
                service: extATF.service, pid: extATF.pid, header: extATF.header, nameKey: nil, value: 92, unit: "°C",
                payload: [], decodingFailure: nil, appliedDefinitionRevision: nil,
                verificationStatus: .verified, canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                masterSource: nil
            )
        ]
    }

    private func makePreferenceRepo(vehicleID: VehicleID, preferred: OBDPIDRequest) -> ModelTestMetricPreferenceRepositoryFake {
        let prefRepo = ModelTestMetricPreferenceRepositoryFake()
        prefRepo.stored[vehicleID] = [
            CanonicalMetricPreference(
                vehicleID: vehicleID,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                preferredRequest: preferred,
                updatedAt: baseDate
            )
        ]
        return prefRepo
    }

    private func makeSession(vehicle: VehicleProfile) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "acc-1",
            startedAt: baseDate,
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.distanceSourceModelCode = "ZN8"
        session.endedAt = baseDate.addingTimeInterval(10)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 2, byteCount: 64, localState: .available, cloudState: .uploaded, manifestDigest: nil, macImportReceipt: nil
        )
        return session
    }

    private func makeModelTestDefinitions() -> [OBDPIDDefinition] {
        [
            OBDPIDDefinition(
                service: 0x21, pid: 0x17, vehicleModelCode: "ZD8",
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                nameKey: "obd.pid.21.17.name", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, masterSource: .bundled, sourceURI: "t://leg", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                transmissionType: .cvt, modelYearFrom: 2022, modelYearTo: 2025, vinPrefix: "JF1ZD8",
                nameKey: "obd.pid.22.10D2.name", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, masterSource: .cloudkitPublic, sourceURI: "t://ext", revision: 3
            )
        ]
    }
}

@MainActor
private final class ModelTestMetricPreferenceRepositoryFake: VehiclePIDMetricPreferenceRepository {
    var stored: [VehicleID: [CanonicalMetricPreference]] = [:]
    func preferences(for vehicleID: VehicleID) throws -> [CanonicalMetricPreference] { stored[vehicleID] ?? [] }
    func savePreference(_ preference: CanonicalMetricPreference) throws {}
    func deletePreference(for canonicalMetricKey: String, vehicleID: VehicleID) throws {}
    func deletePreferences(for vehicleID: VehicleID) throws {}
}
