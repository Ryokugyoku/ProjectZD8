import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ELM327ChannelConfigurator`・クローン `ATCRA` 拒否・解除失敗回復・拡張観測アダプターを検証します。
@MainActor
final class ELM327ChannelConfiguratorAndExtendedAdapterTests: XCTestCase {
    private let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.test", displayName: "OBDLink EX")

    /// クローンELMの `ATCRA` 設定拒否時にフォールバック継続し、解除拒否時は偽装せずセッションを閉じて回復することを検証します。
    ///
    /// 責務: `isReceiveFilterUnsupported` 継続動作と、`.filtered`/`.unknown` からの `ATCRA` 解除拒否時に `commandRejected` + `closeActiveSession()` が実行されることを確認します。
    func testCloneReceiveFilterFallbackAndClearRejectionClosesSession() async throws {
        let cloneTransport = ScriptedOBDCommandTransportFake(responses: [
            "ELM327 v1.5\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>",
            "OK\r>", "?\r>", "62 10 29 00 10\r>",
            "OK\r>", "62 10 D2 78\r>",
            "OK\r>", "41 0C 1A F8\r>"
        ])
        let cloneAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in cloneTransport })
        let obs = try await cloneAdapter.readVehicleSpecificObservations([steeringDef, atfDef], using: endpoint)
        let std = try await cloneAdapter.readObservations([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: endpoint)

        XCTAssertEqual(obs.map(\.outcome), [.responded([0x00, 0x10]), .responded([0x78])])
        XCTAssertEqual(std.map(\.outcome), [.responded([0x1A, 0xF8])])
        XCTAssertEqual(cloneTransport.commands.filter { $0 == "ATCRA7B8\r" }.count, 1)
        XCTAssertFalse(cloneTransport.commands.contains("ATCRA7AB\r"))

        // H-2 / L-1 再発防止: .filtered から ATCRA 解除が拒否された場合、.cleared へ偽装せずセッションを閉じること
        let first = ScriptedOBDCommandTransportFake(responses: [
            "ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>",
            "OK\r>", "OK\r>", "62 10 29 00 10\r>",
            "OK\r>", "?\r>"
        ])
        let second = ScriptedOBDCommandTransportFake(responses: [
            "ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>",
            "OK\r>", "41 0C 1F 40\r>"
        ])
        let queue = OBDCommandTransportQueue([first, second])
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in try queue.next() })

        let specific = try await adapter.readVehicleSpecificObservations([steeringDef], using: endpoint)
        XCTAssertEqual(specific.map(\.outcome), [.responded([0x00, 0x10])])

        do {
            _ = try await adapter.readObservations([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: endpoint)
            XCTFail("ATCRA 解除拒否時は commandRejected を送出すべきです")
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .commandRejected)
        }
        XCTAssertEqual(first.closeCount, 1)

        // 次回要求では ATZ 再初期化された新トランスポートへ接続されること
        let recovered = try await adapter.readObservations([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: endpoint)
        XCTAssertEqual(recovered.map(\.outcome), [.responded([0x1F, 0x40])])
        XCTAssertEqual(queue.makeCount, 2)
    }

    /// `readVehicleSpecificObservations` の NRC・NO DATA・タイムアウト・キャンセル・通信切断・ATCRA後タイムアウト再同期を検証します。
    ///
    /// 責務: タイムアウト時チャネル放棄＋中断、通信切断時セッションクローズ、および `promptResync` 後の `ATCRA` 再同期を確認します。
    func testVehicleSpecificObservationsOutcomesAndTimeoutResync() async throws {
        let transport = ScriptedOBDCommandTransportFake(responses: [
            "ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>",
            "OK\r>", "OK\r>", "7F 22 31\r>",
            "OK\r>", "OK\r>", "NO DATA\r>"
            // 3件目 (odometerDef) には応答を入れず timeout させる
        ])
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in transport })
        let obs = try await adapter.readVehicleSpecificObservations(
            [steeringDef, atfDef, odometerDef],
            using: endpoint
        )

        XCTAssertEqual(obs.count, 3)
        XCTAssertEqual(obs[0].outcome, .negativeResponse(.requestOutOfRange))
        XCTAssertEqual(obs[1].outcome, .noData)
        XCTAssertEqual(obs[2].outcome, .timedOut)
        XCTAssertEqual(transport.closeCount, 0)

        // タイムアウト後に promptResync し、標準 0x01 を呼ぶと ATCRA 解除が必ず再送信されること
        transport.append(["ELM327 v1.4b\r>", "OK\r>", "OK\r>", "41 0C 0F A0\r>"])
        try await adapter.promptResync(using: endpoint)
        let std = try await adapter.readObservations([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: endpoint)
        XCTAssertEqual(std.map(\.outcome), [.responded([0x0F, 0xA0])])
        XCTAssertEqual(Array(transport.commands.suffix(3)), ["ATSH7DF\r", "ATCRA\r", "010C\r"])

        // promptResync 後の .unknown 状態で標準 0x01 呼出時に ATCRA 解除が拒否された場合は .commandRejected となりセッションを閉じること
        let resyncRejectTransport = ScriptedOBDCommandTransportFake(responses: [
            "ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "62 10 29 00 10\r>"
        ])
        let resyncRejectAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in resyncRejectTransport })
        _ = try await resyncRejectAdapter.readVehicleSpecificObservations([steeringDef], using: endpoint)
        resyncRejectTransport.append(["ELM327 v1.4b\r>", "OK\r>", "?\r>"])
        try await resyncRejectAdapter.promptResync(using: endpoint)
        do {
            _ = try await resyncRejectAdapter.readObservations([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: endpoint)
            XCTFail("promptResync 後の ATCRA 解除拒否時は commandRejected を送出すべきです")
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .commandRejected)
            XCTAssertEqual(resyncRejectTransport.closeCount, 1)
        }

        // ATSH が拒否された場合はセッションを維持しつつ .rejected を返し、後続要求へ進めること
        let atshRejectTransport = ScriptedOBDCommandTransportFake(
            responses: ["ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "62 10 29 00 10\r>"]
        )
        let atshRejectAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in atshRejectTransport })
        _ = try await atshRejectAdapter.readVehicleSpecificObservations([steeringDef], using: endpoint)
        atshRejectTransport.append(["?\r>"])
        let atshRejected = try await atshRejectAdapter.readVehicleSpecificObservations([atfDef], using: endpoint)
        XCTAssertEqual(atshRejected.map(\.outcome), [OBDPIDSpecificTransportOutcome.rejected])
        XCTAssertEqual(atshRejectTransport.closeCount, 0)

        // ATCRA 設定と解除の双方が拒否された場合はセッションを閉じ、後続要求を停止すること
        let failingTransport = ScriptedOBDCommandTransportFake(
            responses: ["ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "62 10 29 00 10\r>"]
        )
        let failingAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in failingTransport })
        _ = try await failingAdapter.readVehicleSpecificObservations([steeringDef], using: endpoint)
        failingTransport.append(["OK\r>", "?\r>", "?\r>"])
        let rejectedStep = try await failingAdapter.readVehicleSpecificObservations([atfDef, odometerDef], using: endpoint)
        XCTAssertEqual(rejectedStep.map(\.outcome), [OBDPIDSpecificTransportOutcome.rejected])
        XCTAssertEqual(failingTransport.closeCount, 1)
    }

    /// `DemoAwareOBDPIDTelemetryAdapter` の拡張PID観測振分けと非対応デモ応答を検証します。
    ///
    /// 責務: デモ終端では `.unsupportedPID` となり、実終端は注入先 `live` の `readVehicleSpecificObservations` へ委譲することを確認します。
    func testDemoAwareAdapterRoutesVehicleSpecificObservations() async throws {
        let demoAdapter = DemoAwareOBDPIDTelemetryAdapter(
            live: OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in ScriptedOBDCommandTransportFake(responses: []) }),
            demo: DemoOBDPIDTelemetryAdapter()
        )
        let demoEndpoint = OBDConnectionEndpoint(adapter: DemoOBDAdapter.candidate)
        do {
            _ = try await demoAdapter.readVehicleSpecificObservations([steeringDef], using: demoEndpoint)
            XCTFail("デモ終端は拡張PID観測を拒否すべきです")
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .unsupportedPID)
        }

        let liveTransport = ScriptedOBDCommandTransportFake(responses: [
            "ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>",
            "OK\r>", "OK\r>", "62 10 29 01 00\r>",
            "OK\r>", "OK\r>", "41 0C 0F A0\r>",
            "41 0C 0F A0\r>",
            "OK\r>", "OK\r>", "62 10 29 02 00\r>"
        ])
        let liveAware = DemoAwareOBDPIDTelemetryAdapter(
            live: OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in liveTransport }),
            demo: DemoOBDPIDTelemetryAdapter()
        )
        let obsSpecific = try await liveAware.readVehicleSpecificObservations([steeringDef], using: endpoint)
        XCTAssertEqual(obsSpecific.map(\.outcome), [.responded([0x01, 0x00])])
        let obsStd = try await liveAware.readObservations([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: endpoint)
        XCTAssertEqual(obsStd.map(\.outcome), [.responded([0x0F, 0xA0])])
        let readStd = try await liveAware.read([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: endpoint)
        XCTAssertEqual(readStd, [OBDPIDRequest(service: 0x01, pid: 0x0C): [0x0F, 0xA0]])
        let readSpec = try await liveAware.readVehicleSpecific([steeringDef], using: endpoint)
        XCTAssertEqual(readSpec, [steeringDef.request: [0x02, 0x00]])

        let demoStd = try await demoAdapter.read([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: demoEndpoint)
        XCTAssertFalse(demoStd.isEmpty)
        let demoObs = try await demoAdapter.readObservations([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: demoEndpoint)
        XCTAssertEqual(demoObs.count, 1)
        do {
            _ = try await demoAdapter.readVehicleSpecific([steeringDef], using: demoEndpoint)
            XCTFail("デモ終端は拡張PID読み取りを拒否すべきです")
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .unsupportedPID)
        }
        await demoAdapter.endSession()
        await liveAware.endSession()
    }

    /// 拡張PID送信前の定義検証エラーおよび通信断・取消・タイムアウト経路を検証します。
    ///
    /// 責務: ヘッダー未指定定義の事前拒否と、`connectionFailed`/`CancellationError`/`responseTimedOut` の写像を確認します。
    func testVehicleSpecificObservationsFailurePathsAndValidation() async throws {
        let noHeaderDef = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: nil, vehicleModelCode: "ZD8",
            nameKey: "test.noheader", requiredByteCount: 2, formula: "A", unit: "u",
            minimumValue: nil, maximumValue: nil, sourceURI: "projectzd8://test", revision: 1
        )
        let validAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in ScriptedOBDCommandTransportFake(responses: []) })
        do {
            _ = try await validAdapter.readVehicleSpecificObservations([noHeaderDef], using: endpoint)
            XCTFail("ヘッダー欠落定義は送信前に拒否されるべきです")
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .unsupportedPID)
        }

        let connFailTransport = FaultingAfterInitTransportFake(
            initResponses: ["ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>"],
            faultError: VehicleIdentificationError.connectionFailed
        )
        let connFailAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in connFailTransport })
        let obsConnFail = try await connFailAdapter.readVehicleSpecificObservations([steeringDef], using: endpoint)
        XCTAssertEqual(obsConnFail.map(\.outcome), [.transportFailure])
        XCTAssertEqual(connFailTransport.closeCount, 1)

        let cancelTransport = FaultingAfterInitTransportFake(
            initResponses: ["ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>"],
            faultError: CancellationError()
        )
        let cancelAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in cancelTransport })
        let obsCancelled = try await cancelAdapter.readVehicleSpecificObservations([steeringDef], using: endpoint)
        XCTAssertEqual(obsCancelled.map(\.outcome), [.cancelled])
        XCTAssertEqual(cancelTransport.closeCount, 1)

        let timeoutTransport = FaultingAfterInitTransportFake(
            initResponses: ["ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>"],
            faultError: VehicleIdentificationError.responseTimedOut
        )
        let timeoutAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in timeoutTransport })
        do {
            _ = try await timeoutAdapter.readVehicleSpecific([steeringDef], using: endpoint)
            XCTFail("タイムアウト時は noVehicleResponse を送出すべきです")
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .noVehicleResponse)
            XCTAssertEqual(timeoutTransport.closeCount, 1)
        }
    }

    private var steeringDef: OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8,
            vehicleModelCode: "ZD8", nameKey: "test.steering",
            requiredByteCount: 2, formula: "s16(A, B)", unit: "°",
            minimumValue: -720, maximumValue: 720, sourceURI: "projectzd8://test", revision: 2
        )
    }

    private var atfDef: OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3, responseHeader: 0x7AB,
            vehicleModelCode: "ZD8", nameKey: "test.atf",
            requiredByteCount: 1, formula: "A - 40", unit: "°C",
            minimumValue: -40, maximumValue: 215, sourceURI: "projectzd8://test", revision: 2
        )
    }

    private var odometerDef: OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22, pid: 0x10E5, header: 0x7A2, responseHeader: 0x7AA,
            vehicleModelCode: "ZD8", nameKey: "test.odo",
            requiredByteCount: 2, formula: "(A * 256 + B) * 2", unit: "km",
            minimumValue: 0, maximumValue: 131_070, sourceURI: "projectzd8://test", revision: 2
        )
    }
}

/// 初期化応答群を返した後に指定エラーを送出するテスト用 ELM トランスポートです。
private final class FaultingAfterInitTransportFake: OBDCommandTransport, @unchecked Sendable {
    private var initResponses: [String]
    private let faultError: any Error
    private(set) var closeCount = 0

    /// 初期化応答列と送出エラーを指定して生成します。
    ///
    /// 責務: 初期化成功後の要求処理での失敗経路を再現します。
    init(initResponses: [String], faultError: any Error) {
        self.initResponses = initResponses
        self.faultError = faultError
    }

    /// トランスポートを開きます。
    ///
    /// 責務: `OBDCommandTransport` 契約を満たす空実装です。
    func open() async throws {}

    /// トランスポートを閉じ、呼出回数を記録します。
    ///
    /// 責務: エラー時の後処理によるクローズ呼び出しを検証可能にします。
    func close() async { closeCount += 1 }

    /// コマンドを書き出します。
    ///
    /// 責務: テスト用途の無操作書込です。
    func write(_ data: Data) async throws {}

    /// 初期化応答消費後に指定エラーを送出します。
    ///
    /// 責務: 指定タイミングで通信失敗・タイムアウト・取消を発生させます。
    func readUntilPrompt() async throws -> Data {
        if !initResponses.isEmpty {
            return Data(initResponses.removeFirst().utf8)
        }
        throw faultError
    }
}
