import Foundation
import Synchronization
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ReadDiagnosticTroubleCodesUseCase` の生バイト数値化・優先定義選択・異常非隠蔽・オフライン辞書解説・安全表現全量検証を確認します。
@MainActor
final class ReadDiagnosticTroubleCodesUseCaseTests: XCTestCase {
    /// スレッドセーフに固定応答またはエラーを返す診断ポートのスタブです。
    private final class StubDiagnosticPort: OBDDiagnosticTroubleCodePort, Sendable {
        /// スタブの振る舞いを保持する状態です。
        private let result: Mutex<Result<DiagnosticTroubleCodeRawSnapshot, any Error>>

        /// 指定結果でスタブを初期化します。
        ///
        /// 責務: 返却する生スナップショットまたはエラーを固定します。
        init(result: Result<DiagnosticTroubleCodeRawSnapshot, any Error>) {
            self.result = Mutex(result)
        }

        /// 固定された生スナップショットを返すかエラーを送出します。
        ///
        /// 責務: ユースケースが受け取る通信境界結果を決定的に返します。
        func readDiagnosticRawSnapshot(
            using endpoint: OBDConnectionEndpoint
        ) async throws -> DiagnosticTroubleCodeRawSnapshot {
            try result.withLock { try $0.get() }
        }
    }

    private let scannedAt = Date(timeIntervalSince1970: 1_700_000_000)

    /// Service 02 生バイトを標準 Service 01 定義と `OBDPIDPayloadDecoder` で数値化し、各サービス異常状態を隠蔽せず保持することを検証します。
    ///
    /// 責務: 数値化成功と未取得・デコード失敗・全異常ステータスおよび `NO DATA` / 負応答の非隠蔽を確かめます。
    func testExecuteDecodesFreezeFrameRawBytesAndPreservesServiceAnomalies() async throws {
        let codes = [
            DiagnosticTroubleCode(
                code: "P0301", kind: .confirmed, system: .powertrain,
                isStandardSAEJ2012: true, rawBytes: [0x03, 0x01], ecuCanID: 0x7E8
            )
        ]
        let rawEntries: [FreezeFrameRawReading] = [
            FreezeFrameRawReading(pid: 0x04, status: .rawPayload([0x80])),
            FreezeFrameRawReading(pid: 0x05, status: .rawPayload([0x82])),
            FreezeFrameRawReading(pid: 0x0C, status: .rawPayload([0x1F, 0x40])),
            FreezeFrameRawReading(pid: 0x0D, status: .rawPayload([0x3C])),
            FreezeFrameRawReading(pid: 0x0E, status: .rawPayload([])),
            FreezeFrameRawReading(pid: 0x99, status: .rawPayload([0x01])),
            FreezeFrameRawReading(pid: 0x06, status: .noData),
            FreezeFrameRawReading(pid: 0x07, status: .negativeResponse(.requestOutOfRange)),
            FreezeFrameRawReading(pid: 0x0B, status: .timedOut),
            FreezeFrameRawReading(pid: 0x0F, status: .rejected),
            FreezeFrameRawReading(pid: 0x11, status: .malformed)
        ]
        let rawSnapshot = DiagnosticTroubleCodeRawSnapshot(
            scannedAt: scannedAt,
            protocolLabel: "ISO 15765-4 (CAN 11/500)",
            serviceOutcomes: [
                .confirmed: .responded(codes: codes, partialFailures: []),
                .pending: .noData,
                .permanent: .negativeResponse(.serviceNotSupported)
            ],
            codes: codes,
            rawFreezeFrame: FreezeFrameRawSnapshot(
                frameNumber: 0x00,
                triggerDTCCode: "P0301",
                entries: rawEntries,
                timedOutBudgetExceeded: true,
                hadTransportError: true
            )
        )
        let useCase = makeUseCase(
            port: StubDiagnosticPort(result: .success(rawSnapshot)),
            definitions: StandardOBDPIDSeed.definitions
        )

        let snapshot = try await useCase.execute(using: LiveTelemetryTestDefinitions.endpoint)

        XCTAssertEqual(snapshot.scannedAt, scannedAt)
        XCTAssertEqual(snapshot.protocolLabel, "ISO 15765-4 (CAN 11/500)")
        XCTAssertEqual(snapshot.codes, codes)
        XCTAssertEqual(snapshot.serviceOutcomes[.confirmed], .responded(codes: codes, partialFailures: []))
        XCTAssertEqual(snapshot.serviceOutcomes[.pending], .noData)
        XCTAssertEqual(snapshot.serviceOutcomes[.permanent], .negativeResponse(.serviceNotSupported))

        let freezeFrame = try XCTUnwrap(snapshot.freezeFrame)
        XCTAssertEqual(freezeFrame.frameNumber, 0x00)
        XCTAssertEqual(freezeFrame.triggerDTCCode, "P0301")
        XCTAssertTrue(freezeFrame.timedOutBudgetExceeded)
        XCTAssertTrue(freezeFrame.hadTransportError)
        XCTAssertEqual(freezeFrame.unreceivedCount, 7)
        XCTAssertEqual(freezeFrame.readings.count, 4)

        let load = try XCTUnwrap(freezeFrame.statusByPID[0x04]?.decodedReading)
        XCTAssertEqual(load.value, 128.0 * 100.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(load.unit, "%")
        XCTAssertEqual(load.rawPayload, [0x80])
        XCTAssertEqual(try XCTUnwrap(freezeFrame.statusByPID[0x05]?.decodedReading).value, 90.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(freezeFrame.statusByPID[0x0C]?.decodedReading).value, 2_000.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(freezeFrame.statusByPID[0x0D]?.decodedReading).value, 60.0, accuracy: 0.01)
        XCTAssertEqual(freezeFrame.statusByPID[0x0E], .decodeFailure)
        XCTAssertEqual(freezeFrame.statusByPID[0x99], .decodeFailure)
        XCTAssertEqual(freezeFrame.statusByPID[0x06], .noData)
        XCTAssertEqual(freezeFrame.statusByPID[0x07], .negativeResponse(.requestOutOfRange))
        XCTAssertEqual(freezeFrame.statusByPID[0x0B], .timedOut)
        XCTAssertEqual(freezeFrame.statusByPID[0x0F], .rejected)
        XCTAssertEqual(freezeFrame.statusByPID[0x11], .malformed)
    }

    /// ポートのエラー送出・定義リポジトリ失敗・フリーズフレーム未取得時を隠蔽せず正しく扱うことを検証します。
    ///
    /// 責務: 通信エラーの伝播、リポジトリ失敗時の `.decodeFailure` フォールバック、フリーズフレーム `nil` 保持を確認します。
    func testExecutePropagatesErrorsAndHandlesRepositoryFailureWithoutHiding() async throws {
        let failingUseCase = makeUseCase(
            port: StubDiagnosticPort(result: .failure(OBDPIDTelemetryError.connectionLost)),
            definitions: StandardOBDPIDSeed.definitions
        )
        do {
            _ = try await failingUseCase.execute(using: LiveTelemetryTestDefinitions.endpoint)
            XCTFail("通信失敗が伝播すべき")
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .connectionLost)
        }

        let rawWithPayload = DiagnosticTroubleCodeRawSnapshot(
            scannedAt: scannedAt,
            serviceOutcomes: [.confirmed: .noData, .pending: .noData, .permanent: .noData],
            codes: [],
            rawFreezeFrame: FreezeFrameRawSnapshot(
                entries: [FreezeFrameRawReading(pid: 0x05, status: .rawPayload([0x82]))]
            )
        )
        let repoFailUseCase = makeUseCase(
            port: StubDiagnosticPort(result: .success(rawWithPayload)),
            definitions: [],
            failsDefinitionRead: true
        )
        let repoFailSnapshot = try await repoFailUseCase.execute(using: LiveTelemetryTestDefinitions.endpoint)
        XCTAssertEqual(repoFailSnapshot.freezeFrame?.statusByPID[0x05], .decodeFailure)
        XCTAssertEqual(repoFailSnapshot.freezeFrame?.unreceivedCount, 1)
        XCTAssertTrue(repoFailSnapshot.freezeFrame?.readings.isEmpty == true)

        let noFreezeFrameRaw = DiagnosticTroubleCodeRawSnapshot(
            scannedAt: scannedAt,
            serviceOutcomes: [.confirmed: .responded(codes: [], partialFailures: [])],
            codes: [],
            rawFreezeFrame: nil
        )
        let noFFUseCase = makeUseCase(
            port: StubDiagnosticPort(result: .success(noFreezeFrameRaw)),
            definitions: StandardOBDPIDSeed.definitions
        )
        let noFFSnapshot = try await noFFUseCase.execute(using: LiveTelemetryTestDefinitions.endpoint)
        XCTAssertNil(noFFSnapshot.freezeFrame)
    }

    /// Service 01 標準定義の選別（廃止・車種専用・他 Service・非数式・2 バイト PID 除外）と優先順位付けを検証します。
    ///
    /// 責務: `verificationStatus`・`priority`・`revision`・`definitionKey` による決定的な定義選択を確かめます。
    func testExecuteSelectsHighestPriorityStandardService01Definition() async throws {
        let excludedAndCandidates: [OBDPIDDefinition] = [
            makeDefinition(pid: 0x05, formula: "A", verification: .verified, priority: 99, revision: 9, isDeprecated: true, keySuffix: "dep"),
            makeDefinition(
                pid: 0x05, header: 0x7E0, formula: "A", vehicleModelCode: "ZD8",
                verification: .verified, priority: 99, revision: 9, keySuffix: "veh"
            ),
            makeDefinition(service: 0x22, pid: 0x05, formula: "A", verification: .verified, priority: 99, keySuffix: "svc22"),
            makeDefinition(pid: 0x05, formula: nil, verification: .verified, priority: 99, keySuffix: "nodec"),
            makeDefinition(pid: 0x0100, formula: "A", verification: .verified, priority: 99, keySuffix: "wide"),
            makeDefinition(pid: 0x05, formula: "A + 100", verification: .experimental, priority: 50, revision: 5, keySuffix: "exp"),
            makeDefinition(pid: 0x05, formula: "A - 10", verification: .verified, priority: 1, revision: 1, keySuffix: "z_low_pri"),
            makeDefinition(pid: 0x05, formula: "A - 20", verification: .verified, priority: 10, revision: 1, keySuffix: "z_low_rev"),
            makeDefinition(pid: 0x05, formula: "A - 30", vinPrefix: "B", verification: .verified, priority: 10, revision: 2, keySuffix: "b_later_key"),
            makeDefinition(pid: 0x05, formula: "A - 40", vinPrefix: "A", verification: .verified, priority: 10, revision: 2, keySuffix: "a_winner"),
            makeDefinition(pid: 0x05, formula: "A - 99", verification: .verified, priority: 5, revision: 9, keySuffix: "lower_kept_out")
        ]
        let raw = DiagnosticTroubleCodeRawSnapshot(
            scannedAt: scannedAt,
            serviceOutcomes: [.confirmed: .noData],
            codes: [],
            rawFreezeFrame: FreezeFrameRawSnapshot(entries: [
                FreezeFrameRawReading(pid: 0x05, status: .rawPayload([130]))
            ])
        )
        let useCase = makeUseCase(
            port: StubDiagnosticPort(result: .success(raw)),
            definitions: excludedAndCandidates
        )

        let snapshot = try await useCase.execute(using: LiveTelemetryTestDefinitions.endpoint)
        let coolant = try XCTUnwrap(snapshot.freezeFrame?.statusByPID[0x05]?.decodedReading)
        XCTAssertEqual(coolant.value, 90.0, accuracy: 0.01)
    }

    /// `DemoOBDPIDTelemetryAdapter` の実経路でデモ DTC（03 / 07 / 0A / メーカー固有）とフリーズフレームが数値化されることを検証します。
    ///
    /// 責務: デモ終端時に実車と同一の `ReadDiagnosticTroubleCodesUseCase` 経路で数値化が行われることを確かめます。
    func testExecuteWithDemoAdapterDecodesDemoSnapshotAndFreezeFrame() async throws {
        let demoAdapter = DemoOBDPIDTelemetryAdapter()
        let demoEndpoint = OBDConnectionEndpoint(
            transport: .serial,
            systemIdentifier: DemoOBDAdapter.usbCandidates[0].systemIdentifier,
            displayName: "DEMO USB"
        )
        let useCase = makeUseCase(
            port: demoAdapter,
            definitions: StandardOBDPIDSeed.definitions
        )

        let snapshot = try await useCase.execute(using: demoEndpoint)

        XCTAssertEqual(snapshot.codes.map(\.code), ["P0301", "P1123", "P0420", "U0100"])
        let freezeFrame = try XCTUnwrap(snapshot.freezeFrame)
        XCTAssertEqual(freezeFrame.triggerDTCCode, "P0301")
        XCTAssertEqual(freezeFrame.readings.count, 10)
        XCTAssertEqual(freezeFrame.unreceivedCount, 0)
        let rpm = try XCTUnwrap(freezeFrame.statusByPID[0x0C]?.decodedReading)
        XCTAssertEqual(rpm.value, 2_450.0, accuracy: 0.01)
    }

    /// `explanation(for:)` と `explanations(for:)` が標準辞書・メーカー固有非推測・未収録標準・重複コードを正しく解決することを検証します。
    ///
    /// 責務: 推測解説を行わない境界と、コード重複時の先着保持を確認します。
    func testExplanationsResolveStandardManufacturerSpecificAndUnlistedCodes() {
        let useCase = makeUseCase(
            port: StubDiagnosticPort(
                result: .success(DiagnosticTroubleCodeRawSnapshot(scannedAt: scannedAt, serviceOutcomes: [:], codes: []))
            ),
            definitions: []
        )
        let p0301 = DiagnosticTroubleCode(
            code: "P0301", kind: .confirmed, system: .powertrain, isStandardSAEJ2012: true, rawBytes: [0x03, 0x01]
        )
        let p0301Pending = DiagnosticTroubleCode(
            code: "P0301", kind: .pending, system: .powertrain, isStandardSAEJ2012: true, rawBytes: [0x03, 0x01]
        )
        let p1123 = DiagnosticTroubleCode(
            code: "P1123", kind: .confirmed, system: .powertrain, isStandardSAEJ2012: false, rawBytes: [0x11, 0x23]
        )
        let p0999 = DiagnosticTroubleCode(
            code: "P0999", kind: .confirmed, system: .powertrain, isStandardSAEJ2012: true, rawBytes: [0x09, 0x99]
        )

        let stdExp = useCase.explanation(for: p0301)
        XCTAssertFalse(stdExp.isManufacturerSpecific)
        XCTAssertEqual(stdExp.code, "P0301")
        XCTAssertFalse(stdExp.summaryText.isEmpty)
        XCTAssertFalse(stdExp.inspectionHintText.isEmpty)

        let mfgExp = useCase.explanation(for: p1123)
        XCTAssertTrue(mfgExp.isManufacturerSpecific)
        XCTAssertTrue(mfgExp.summaryText.contains("メーカー固有"))

        let unlistedExp = useCase.explanation(for: p0999)
        XCTAssertFalse(unlistedExp.isManufacturerSpecific)
        XCTAssertTrue(unlistedExp.summaryText.contains("辞書未収録"))

        let map = useCase.explanations(for: [p0301, p0301Pending, p1123, p0999])
        XCTAssertEqual(map.count, 3)
        XCTAssertEqual(map["P0301"], stdExp)
        XCTAssertEqual(map["P1123"], mfgExp)
        XCTAssertEqual(map["P0999"], unlistedExp)
    }

    /// `StandardDTCDictionary` 全 210 件と `Localizable.xcstrings` の `telemetry.dtc.*` 全 50 キーが `SessionAnalysisSafetyValidator` を通過することを検証します。
    ///
    /// 責務: 禁止表現（故障断定・修理処方・残存寿命・ヘルス%・健全ベースライン）の混入を全量検査で防ぎます。
    func testStandardDTCDictionary210EntriesAndAllLocalizationKeysPassSafetyValidator() throws {
        let dictionary = StandardDTCDictionary.shared
        XCTAssertTrue(dictionary.isDictionaryLoaded)
        XCTAssertEqual(dictionary.entryCount, 210)

        let validator = SessionAnalysisSafetyValidator()
        let dictionaryTexts = dictionary.allEntries.flatMap { [$0.summary, $0.inspectionHint] }
        XCTAssertEqual(validator.validateAll(dictionaryTexts), .valid, "辞書 210 件内に禁止表現があります")

        for systemCode in ["P1123", "C1234", "B1234", "U1234", "P0999", "C0999", "B0999", "U0999"] {
            let exp = dictionary.explanation(for: systemCode)
            XCTAssertEqual(validator.validateAll([exp.summaryText, exp.inspectionHintText]), .valid, "\(systemCode)")
        }

        let catalog = try LocalizableCatalogChecker()
        let dtcKeys = catalog.catalogKeys(prefix: "telemetry.dtc.")
        XCTAssertEqual(dtcKeys.count, 50)
        catalog.assertAll(dtcKeys)

        for key in dtcKeys {
            for language in ["ja", "en"] {
                let text = try XCTUnwrap(catalog.translation(key, language: language), "\(key) [\(language)]")
                XCTAssertEqual(
                    validator.validate(text),
                    .valid,
                    "安全表現違反: \(key) [\(language)] -> \(text)"
                )
            }
        }
    }

    /// テスト対象の `ReadDiagnosticTroubleCodesUseCase` を組み立てます。
    ///
    /// 責務: 指定した診断ポートと PID 定義群を注入したユースケースを返します。
    private func makeUseCase(
        port: any OBDDiagnosticTroubleCodePort,
        definitions: [OBDPIDDefinition],
        failsDefinitionRead: Bool = false
    ) -> ReadDiagnosticTroubleCodesUseCase {
        let loop = LiveTelemetryAcquisitionLoop(
            telemetry: GatedOBDPIDTelemetryFake(),
            recorder: nil,
            clock: ManualMonotonicClock(),
            linkRecovery: LinkRecoveryPortFake(),
            deadlineWaiter: ControlledDeadlineWaiterFake()
        )
        return ReadDiagnosticTroubleCodesUseCase(
            diagnosticPort: port,
            acquisitionLoop: loop,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: definitions, failsRead: failsDefinitionRead)
        )
    }

    /// 優先順位・フィルタ検証用の PID 定義を生成します。
    ///
    /// 責務: 指定した属性を持つ検証用 `OBDPIDDefinition` を返します。
    private func makeDefinition(
        service: UInt8 = 0x01,
        pid: UInt16,
        header: UInt16? = nil,
        formula: String?,
        vehicleModelCode: String? = nil,
        vinPrefix: String? = nil,
        verification: OBDPIDVerificationStatus,
        priority: Int = 0,
        revision: Int = 1,
        isDeprecated: Bool = false,
        keySuffix: String
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            vehicleModelCode: vehicleModelCode,
            vinPrefix: vinPrefix,
            nameKey: "test.pid.\(keySuffix)",
            requiredByteCount: formula == nil ? nil : 1,
            formula: formula,
            unit: "°C",
            minimumValue: -100,
            maximumValue: 300,
            priority: priority,
            verificationStatus: verification,
            isDeprecated: isDeprecated,
            sourceURI: "test://\(keySuffix)",
            revision: revision
        )
    }
}
