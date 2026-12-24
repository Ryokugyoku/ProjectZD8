import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehiclePIDReprobeAdapter` のガード・エラー正規化・キャンセル伝播・セッション終了保証を検証します。
@MainActor
final class VehiclePIDReprobeAdapterTests: XCTestCase {
    private let endpoint = OBDConnectionEndpoint(
        transport: .serial,
        systemIdentifier: "/dev/cu.usbserial-test",
        displayName: "OBDLink EX"
    )

    /// 記録・接続進行中は終端解決・プローブ・セッション終了を実行せず `.recordingActive` を送出することを検証します。
    ///
    /// 責務: `isConnectionActive() == true` 時に即座に `.recordingActive` で失敗し、通信境界を一切呼ばないことを確認します。
    func testReprobeThrowsRecordingActiveWhenConnectionIsActive() async throws {
        let context = try makeAdapterContext(
            resolveEndpoint: {
                XCTFail("記録中は終端解決を実行してはいけません")
                return self.endpoint
            },
            isConnectionActive: { true }
        )

        do {
            _ = try await context.adapter.reprobe(for: makeVehicle())
            XCTFail("recordingActive が送出されるべきです")
        } catch let error as VehiclePIDReprobeError {
            XCTAssertEqual(error, .recordingActive)
        }
        XCTAssertEqual(context.telemetry.readCalls, 0)
        XCTAssertEqual(context.telemetry.specificReadCalls, 0)
        XCTAssertEqual(context.endSessionTracker.count, 0)
    }

    /// 接続終端を解決できない場合はプローブやセッション終了を実行せず `.notConnected` を送出することを検証します。
    ///
    /// 責務: `resolveEndpoint() == nil` 時に `.notConnected` で失敗し、通信および後処理を実行しないことを確認します。
    func testReprobeThrowsNotConnectedWhenEndpointCannotBeResolved() async throws {
        let context = try makeAdapterContext(
            resolveEndpoint: { nil },
            isConnectionActive: { false }
        )

        do {
            _ = try await context.adapter.reprobe(for: makeVehicle())
            XCTFail("notConnected が送出されるべきです")
        } catch let error as VehiclePIDReprobeError {
            XCTAssertEqual(error, .notConnected)
        }
        XCTAssertEqual(context.telemetry.readCalls, 0)
        XCTAssertEqual(context.telemetry.specificReadCalls, 0)
        XCTAssertEqual(context.endSessionTracker.count, 0)
    }

    /// 正常再プローブで型式コード・VIN接頭辞をユースケースへ渡し、結果返却前に `endSession()` が実行されることを検証します。
    ///
    /// 責務: 成功経路での標準・車種専用 PID 統合結果返却と `endSession()` の 1 回実行を確認します。
    func testReprobeSucceedsAndCallsEndSessionOnce() async throws {
        let context = try makeAdapterContext(resolveEndpoint: { self.endpoint })
        let zd8Def = OBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            responseHeader: 0x7B8,
            vehicleModelCode: "ZD8",
            nameKey: "pid.steering",
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "deg",
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "projectzd8://test",
            revision: 1
        )
        try context.definitionRepository.upsertAll([zd8Def])
        context.telemetry.bitmap00Bytes = [0x00, 0x10, 0x00, 0x00] // 0x0C
        context.telemetry.specificOutcomes = [zd8Def.request: .responded([0x00, 0x10])]

        let vehicle = makeVehicle(vin: "JF1ZD8A11P9000001", modelCode: " zd8 ", modelYear: 2024)
        let capabilities = try await context.adapter.reprobe(for: vehicle)

        XCTAssertEqual(context.endSessionTracker.count, 1)
        let requests = Set(capabilities.map(\.id.request))
        XCTAssertTrue(requests.contains(OBDPIDRequest(service: 0x01, pid: 0x0C)))
        XCTAssertTrue(requests.contains(zd8Def.request))
    }

    /// 空 VIN かつモデルコード未設定車両でも標準 PID のみの再プローブが成功し `endSession()` が呼ばれることを検証します。
    ///
    /// 責務: `vin.isEmpty` 分岐で `vinPrefix == nil` となり、標準 PID 再プローブが正常完了することを確認します。
    func testReprobeWithEmptyVINAndNoModelCodeCompletesAndEndsSession() async throws {
        let context = try makeAdapterContext(resolveEndpoint: { self.endpoint })
        context.telemetry.bitmap00Bytes = [0x00, 0x10, 0x00, 0x00] // 0x0C

        let capabilities = try await context.adapter.reprobe(
            for: makeVehicle(vin: "", modelCode: nil, modelYear: nil)
        )

        XCTAssertEqual(context.endSessionTracker.count, 1)
        XCTAssertEqual(capabilities.map(\.id.request), [OBDPIDRequest(service: 0x01, pid: 0x0C)])
    }

    /// 既定引数（`isConnectionActive` および `endSession` 省略）の初期化でも再プローブが正常実行されることを検証します。
    ///
    /// 責務: 既定クロージャ使用時にガード誤発火せず標準 PID 再プローブが完了することを確認します。
    func testReprobeWithDefaultClosuresSucceeds() async throws {
        let queue = try DatabaseQueue()
        let capabilityRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let definitionRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeStateRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = ReprobeAdapterTelemetryFake()
        telemetry.bitmap00Bytes = [0x00, 0x10, 0x00, 0x00]
        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capabilityRepo,
            telemetry: telemetry,
            definitionRepository: definitionRepo,
            probeStateRepository: probeStateRepo
        )
        let adapter = VehiclePIDReprobeAdapter(
            loadVehicleCapabilities: useCase,
            resolveEndpoint: { self.endpoint }
        )

        let capabilities = try await adapter.reprobe(for: makeVehicle())
        XCTAssertEqual(capabilities.map(\.id.request), [OBDPIDRequest(service: 0x01, pid: 0x0C)])
    }

    /// 下位から `CancellationError` が送出された場合は加工せず伝播し、かつ `endSession()` を確実に呼ぶことを検証します。
    ///
    /// 責務: キャンセル時の `endSession()` 実行と `CancellationError` の非変換伝播を確認します。
    func testReprobePropagatesCancellationErrorAndCallsEndSession() async throws {
        let context = try makeAdapterContext(resolveEndpoint: { self.endpoint })
        context.telemetry.readError = CancellationError()

        do {
            _ = try await context.adapter.reprobe(for: makeVehicle())
            XCTFail("CancellationError が伝播されるべきです")
        } catch is CancellationError {
            // 期待通り
        } catch {
            XCTFail("CancellationError 以外のエラーが送出されました: \(error)")
        }
        XCTAssertEqual(context.endSessionTracker.count, 1)
    }

    /// 各種通信・識別エラーが仕様どおり `VehiclePIDReprobeError` へ正規化され、全失敗経路で `endSession()` が呼ばれることを検証します。
    ///
    /// 責務: `notConnected` / `adapterUnavailable` / `failed` / 既存 `VehiclePIDReprobeError` の変換と資源解放を網羅します。
    func testReprobeNormalizesErrorsAndCallsEndSessionOnEveryFailure() async throws {
        let cases: [(error: any Error, expected: VehiclePIDReprobeError)] = [
            (OBDPIDTelemetryError.connectionLost, .notConnected),
            (VehicleIdentificationError.connectionFailed, .notConnected),
            (VehicleIdentificationError.responseTimedOut, .notConnected),
            (OBDPIDTelemetryError.unavailable, .adapterUnavailable),
            (VehicleIdentificationError.unavailable, .adapterUnavailable),
            (VehicleIdentificationError.transportUnsupported, .adapterUnavailable),
            (VehiclePIDReprobeError.failed("already-typed"), .failed("already-typed")),
            (
                CustomLocalizedReprobeFailure(message: "transport-boom"),
                .failed("transport-boom")
            )
        ]

        for (index, testCase) in cases.enumerated() {
            let context = try makeAdapterContext(resolveEndpoint: { self.endpoint })
            context.telemetry.readError = testCase.error

            do {
                _ = try await context.adapter.reprobe(for: makeVehicle())
                XCTFail("エラーケース #\(index) が成功してしまいました")
            } catch let actual as VehiclePIDReprobeError {
                XCTAssertEqual(actual, testCase.expected, "ケース #\(index)")
            } catch {
                XCTFail("型違いエラーケース #\(index): \(error)")
            }
            XCTAssertEqual(context.endSessionTracker.count, 1, "endSession 呼び出し回数 ケース #\(index)")
        }
    }

    private func makeVehicle(
        vin: String = "JF1ZD8A11P9000001",
        modelCode: String? = "ZD8",
        modelYear: Int? = 2024
    ) -> VehicleProfile {
        VehicleProfile(
            vin: vin,
            name: "BRZ",
            modelYear: modelYear,
            modelCode: modelCode
        )
    }

    private func makeAdapterContext(
        resolveEndpoint: @escaping @Sendable () async -> OBDConnectionEndpoint?,
        isConnectionActive: @escaping @Sendable () async -> Bool = { false }
    ) throws -> AdapterTestContext {
        let queue = try DatabaseQueue()
        let capabilityRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let definitionRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeStateRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = ReprobeAdapterTelemetryFake()
        let tracker = EndSessionTracker()
        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capabilityRepo,
            telemetry: telemetry,
            definitionRepository: definitionRepo,
            probeStateRepository: probeStateRepo
        )
        let adapter = VehiclePIDReprobeAdapter(
            loadVehicleCapabilities: useCase,
            resolveEndpoint: resolveEndpoint,
            isConnectionActive: isConnectionActive,
            endSession: { tracker.increment() }
        )
        return AdapterTestContext(
            adapter: adapter,
            definitionRepository: definitionRepo,
            telemetry: telemetry,
            endSessionTracker: tracker
        )
    }
}

private struct AdapterTestContext {
    let adapter: VehiclePIDReprobeAdapter
    let definitionRepository: GRDBOBDPIDDefinitionRepository
    let telemetry: ReprobeAdapterTelemetryFake
    let endSessionTracker: EndSessionTracker
}

private final class EndSessionTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.withLock { value }
    }

    func increment() {
        lock.withLock { value += 1 }
    }
}

private struct CustomLocalizedReprobeFailure: LocalizedError {
    let message: String

    var errorDescription: String? {
        message
    }
}

private final class ReprobeAdapterTelemetryFake: OBDPIDTelemetryPort, @unchecked Sendable {
    var bitmap00Bytes: [UInt8] = [0x00, 0x00, 0x00, 0x00]
    var specificOutcomes: [OBDPIDRequest: OBDPIDSpecificTransportOutcome] = [:]
    var readError: (any Error)?
    private(set) var readCalls = 0
    private(set) var specificReadCalls = 0

    func read(
        _ requests: [OBDPIDRequest],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: [UInt8]] {
        readCalls += 1
        if let readError {
            throw readError
        }
        let pid00 = OBDPIDRequest(service: 0x01, pid: 0x00)
        if requests.contains(pid00) {
            return [pid00: bitmap00Bytes]
        }
        return [:]
    }

    func readVehicleSpecificObservations(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDSpecificTransportObservation] {
        specificReadCalls += 1
        return definitions.map { definition in
            OBDPIDSpecificTransportObservation(
                request: definition.request,
                outcome: specificOutcomes[definition.request] ?? .noData
            )
        }
    }
}
