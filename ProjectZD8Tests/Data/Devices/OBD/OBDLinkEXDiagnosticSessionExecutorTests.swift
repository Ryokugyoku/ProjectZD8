import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `OBDLinkEXDiagnosticSessionExecutor`・診断コマンド符号化・アダプター境界の調停とヘッダー復帰を検証します。
@MainActor
final class OBDLinkEXDiagnosticSessionExecutorTests: XCTestCase {
    private static let fixedDate = Date(timeIntervalSince1970: 1_735_000_000)
    private static let serialEndpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.fake", displayName: "OBDLink EX")
    private static let cleanHeaderState: ELM327ChannelHeaderState = {
        var state = ELM327ChannelHeaderState()
        state.activeTransmitHeader = 0x7DF
        state.isHeadersEnabled = false
        return state
    }()

    /// 残留ヘッダー/フィルタを `0x7DF`/`ATCRA` へ戻した上で CAN 診断＋Service 02＋`ATH0` 復帰まで完走することを検証します。
    ///
    /// 責務: 開始前の標準ルーティング初期化、`ATDPN` 判定、`ATH1` 切替、03/07/0A・02 収集、終了時 `ATH0` 復帰を確認します。
    func testExecutesCANSessionAndRestoresATH0() async throws {
        var initial = ELM327ChannelHeaderState()
        initial.activeTransmitHeader = 0x7A2
        initial.activeReceiveHeader = 0x7AA
        initial.receiveFilterState = .filtered(0x7AA)
        initial.hasAttemptedReceiveFilter = true
        initial.isHeadersEnabled = false

        var steps: [String: [TransportStepResult]] = [
            "ATDPN\r": [.response("A6\r>")],
            "03\r": [.response("7E8 04 43 01 03 01 AA AA AA\r>")],
            "07\r": [.response("7E8 02 47 00 AA AA AA AA AA\r>")],
            "0A\r": [.response("7E8 02 4A 00 AA AA AA AA AA\r>")],
            "020200\r": [.response("7E8 05 42 02 00 03 01 AA AA\r>")]
        ]
        for pid in ELM327DiagnosticCommand.defaultFreezeFramePIDs {
            steps[String(format: "02%02X00\r", pid)] = [.response(String(format: "7E8 04 42 %02X 00 7E AA AA AA\r>", pid))]
        }
        let transport = DynamicDiagnosticTransportStub(queuedSteps: steps)
        try await transport.open()
        let executor = OBDLinkEXDiagnosticSessionExecutor(clock: ContinuousMonotonicClock(), now: { Self.fixedDate })

        let result = await executor.execute(
            channel: SerializedELMCommandChannel(transport: transport), transport: transport, initialHeaderState: initial
        )
        let snapshot = try result.outcome.get()

        XCTAssertEqual(snapshot.scannedAt, Self.fixedDate)
        XCTAssertEqual(snapshot.protocolLabel, "CAN (A6)")
        XCTAssertEqual(snapshot.codes.map(\.code), ["P0301"])
        XCTAssertEqual(snapshot.rawFreezeFrame?.triggerDTCCode, "P0301")
        XCTAssertEqual(snapshot.rawFreezeFrame?.entries.count, 10)
        XCTAssertEqual(snapshot.rawFreezeFrame?.timedOutBudgetExceeded, false)
        XCTAssertEqual(result.headerState.isHeadersEnabled, false)
        XCTAssertEqual(result.headerState.activeTransmitHeader, 0x7DF)
        XCTAssertEqual(result.headerState.receiveFilterState, .cleared)
        XCTAssertFalse(result.headerState.requiresHeadersOffOnResync)
        guard case .keepActive = result.sessionDisposition else {
            return XCTFail("正常完了時は .keepActive を返すべきです")
        }
        XCTAssertEqual(Array(transport.commands.prefix(4)), ["ATSH7DF\r", "ATCRA\r", "ATDPN\r", "ATH1\r"])
        XCTAssertEqual(transport.commands.last, "ATH0\r")
    }

    /// 確定（03）・保留（07）が空で永続（0A）のみ検出された場合に Service 02 をスキップすることを検証します。
    ///
    /// 責務: `hasConfirmedOrPending == false` の場合に不要なフリーズフレーム通信を行わないことを確認します。
    func testSkipsFreezeFrameWhenOnlyPermanentDTCExists() async throws {
        let transport = ScriptedOBDCommandTransportFake(responses: [
            "A6\r>", "OK\r>",
            "7E8 02 43 00 AA AA AA AA AA\r>",
            "7E8 02 47 00 AA AA AA AA AA\r>",
            "7E8 04 4A 01 C1 00 AA AA AA\r>",
            "OK\r>"
        ])
        try await transport.open()
        let result = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: transport), transport: transport, initialHeaderState: Self.cleanHeaderState
        )
        let snapshot = try result.outcome.get()

        XCTAssertEqual(snapshot.codes.map(\.code), ["U0100"])
        XCTAssertNil(snapshot.rawFreezeFrame)
        XCTAssertFalse(transport.commands.contains { $0.hasPrefix("02") })
    }

    /// `ATH1` 拒否時のフォールバック、非 CAN プロトコル（`3`）、および不明プロトコル（`0`）の挙動を検証します。
    ///
    /// 責務: `ATH1` 拒否時に `ATH0` のまま継続し不要な再送を省くこと、非 CAN で `ATH1` 非送信、不明で `label == nil` を確認します。
    func testHandlesATH1RejectionNonCANAndUnknownProtocols() async throws {
        let cloneTransport = ScriptedOBDCommandTransportFake(responses: [
            "A6\r>", "?\r>", "43 00 00 00\r>", "47 00 00 00\r>", "4A 00 00 00\r>"
        ])
        try await cloneTransport.open()
        let cloneResult = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: cloneTransport), transport: cloneTransport, initialHeaderState: Self.cleanHeaderState
        )
        XCTAssertEqual(try cloneResult.outcome.get().protocolLabel, "CAN (A6)")
        XCTAssertFalse(cloneResult.headerState.requiresHeadersOffOnResync)
        XCTAssertFalse(cloneTransport.commands.contains("ATH0\r"))

        let nonCANTransport = ScriptedOBDCommandTransportFake(responses: [
            "3\r>", "BUS INIT: ... OK\r43 03 01\r>", "NO DATA\r>", "NO DATA\r>",
            "42 02 00 03 01\r>"
        ] + Array(repeating: "NO DATA\r>", count: 10))
        try await nonCANTransport.open()
        let nonCANResult = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: nonCANTransport), transport: nonCANTransport, initialHeaderState: Self.cleanHeaderState
        )
        let nonCANSnapshot = try nonCANResult.outcome.get()
        XCTAssertEqual(nonCANSnapshot.protocolLabel, "Non-CAN (3)")
        XCTAssertEqual(nonCANSnapshot.codes.map(\.code), ["P0301"])
        XCTAssertFalse(nonCANTransport.commands.contains("ATH1\r"))

        let unknownTransport = ScriptedOBDCommandTransportFake(responses: [
            "0\r>", "OK\r>", "NO DATA\r>", "NO DATA\r>", "NO DATA\r>", "OK\r>"
        ])
        try await unknownTransport.open()
        let unknownResult = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: unknownTransport), transport: unknownTransport, initialHeaderState: Self.cleanHeaderState
        )
        XCTAssertNil(try unknownResult.outcome.get().protocolLabel)
        XCTAssertTrue(unknownTransport.commands.contains("ATH1\r"))
    }

    /// 開始前ルーティング（`ATSH7DF`）で拒否・タイムアウト・物理切断が起きた場合のエラー分類と処遇を検証します。
    ///
    /// 責務: 拒否とタイムアウトは `.abandonChannel`、物理切断は `.closeSession` になることを確認します。
    func testPrepareStandardRoutingFailuresReturnExpectedErrorsAndDispositions() async throws {
        var unroutedState = ELM327ChannelHeaderState()
        unroutedState.isHeadersEnabled = false

        let rejectedTransport = ScriptedOBDCommandTransportFake(responses: ["?\r>"])
        try await rejectedTransport.open()
        let rejected = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: rejectedTransport), transport: rejectedTransport, initialHeaderState: unroutedState
        )
        XCTAssertThrowsError(try rejected.outcome.get()) {
            XCTAssertEqual($0 as? OBDPIDTelemetryError, .commandRejected)
        }
        guard case .abandonChannel = rejected.sessionDisposition else {
            return XCTFail("ATSH 拒否時は .abandonChannel を返すべきです")
        }

        let timedOutTransport = ScriptedOBDCommandTransportFake(responses: [])
        try await timedOutTransport.open()
        let timedOut = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: timedOutTransport), transport: timedOutTransport, initialHeaderState: unroutedState
        )
        XCTAssertThrowsError(try timedOut.outcome.get()) {
            XCTAssertEqual($0 as? OBDPIDTelemetryError, .noVehicleResponse)
        }
        guard case .abandonChannel = timedOut.sessionDisposition else {
            return XCTFail("ATSH タイムアウト時は .abandonChannel を返すべきです")
        }

        let lostTransport = DynamicDiagnosticTransportStub(defaultResult: .error(VehicleIdentificationError.connectionFailed))
        try await lostTransport.open()
        let lost = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: lostTransport), transport: lostTransport, initialHeaderState: unroutedState
        )
        XCTAssertThrowsError(try lost.outcome.get()) {
            XCTAssertEqual($0 as? OBDPIDTelemetryError, .connectionLost)
        }
        guard case .closeSession = lost.sessionDisposition else {
            return XCTFail("物理切断時は .closeSession を返すべきです")
        }
    }

    /// DTC サービス中のタイムアウトで `ATI` 再同期により物理トランスポートを維持し、再同期不能時は放棄することを検証します。
    ///
    /// 責務: タイムアウト後にトランスポートを閉じずに継続できることと、再同期失敗時に `.abandonChannel` になることを確認します。
    func testTimeoutResyncsWithoutClosingTransportAndAbandonsWhenResyncFails() async throws {
        let transport = DynamicDiagnosticTransportStub(queuedSteps: [
            "ATDPN\r": [.response("A6\r>")],
            "03\r": [.response("7E8 02 43 00 AA AA AA AA AA\r>")],
            "07\r": [.error(VehicleIdentificationError.responseTimedOut)],
            "ATI\r": [.response("ELM327 v1.4b\r>")],
            "0A\r": [.response("7E8 04 4A 01 C1 00 AA AA AA\r>")]
        ])
        try await transport.open()
        let result = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: transport), transport: transport, initialHeaderState: Self.cleanHeaderState
        )
        let snapshot = try result.outcome.get()

        XCTAssertEqual(snapshot.serviceOutcomes[.pending], .timedOut)
        XCTAssertEqual(snapshot.codes.map(\.code), ["U0100"])
        XCTAssertEqual(transport.closeCount, 0)
        guard case .keepActive = result.sessionDisposition else {
            return XCTFail("ATI 再同期と ATH0 復帰成功時は .keepActive を返すべきです")
        }

        let failedResyncTransport = DynamicDiagnosticTransportStub(queuedSteps: [
            "ATDPN\r": [.response("A6\r>")],
            "03\r": [.error(VehicleIdentificationError.responseTimedOut)],
            "ATI\r": [.error(VehicleIdentificationError.responseTimedOut)]
        ])
        try await failedResyncTransport.open()
        let failedResult = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: failedResyncTransport),
            transport: failedResyncTransport,
            initialHeaderState: Self.cleanHeaderState
        )
        let failedSnapshot = try failedResult.outcome.get()
        XCTAssertEqual(failedSnapshot.serviceOutcomes[.confirmed], .timedOut)
        XCTAssertEqual(failedSnapshot.serviceOutcomes[.pending], .timedOut)
        XCTAssertNil(failedResult.headerState.isHeadersEnabled)
        XCTAssertTrue(failedResult.headerState.requiresHeadersOffOnResync)
        guard case .abandonChannel = failedResult.sessionDisposition else {
            return XCTFail("ATI 再同期失敗時は .abandonChannel を返すべきです")
        }
    }

    /// Service 02 で途中成功により連続タイムアウト計数がリセットされ、連続 2 回タイムアウトで打ち切ることを検証します。
    ///
    /// 責務: 1 回タイムアウト → 成功（リセット）→ 連続 2 回タイムアウトで残余 PID を送信せず `timedOutBudgetExceeded` になることを確認します。
    func testFreezeFrameAbortsAfterTwoConsecutiveTimeoutsWithResetOnSuccess() async throws {
        let transport = DynamicDiagnosticTransportStub(queuedSteps: [
            "ATDPN\r": [.response("A6\r>")],
            "03\r": [.response("7E8 04 43 01 03 01 AA AA AA\r>")],
            "07\r": [.response("7E8 02 47 00 AA AA AA AA AA\r>")],
            "0A\r": [.response("7E8 02 4A 00 AA AA AA AA AA\r>")],
            "020200\r": [.error(VehicleIdentificationError.responseTimedOut)],
            "020400\r": [.response("7E8 04 42 04 00 7A AA AA AA\r>")],
            "020500\r": [.error(VehicleIdentificationError.responseTimedOut)],
            "020600\r": [.error(VehicleIdentificationError.responseTimedOut)],
            "ATI\r": [.response("ELM327 v1.4b\r>"), .response("ELM327 v1.4b\r>"), .response("ELM327 v1.4b\r>")]
        ])
        try await transport.open()
        let result = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: transport), transport: transport, initialHeaderState: Self.cleanHeaderState
        )
        let freezeFrame = try XCTUnwrap(try result.outcome.get().rawFreezeFrame)

        XCTAssertTrue(freezeFrame.timedOutBudgetExceeded)
        XCTAssertEqual(freezeFrame.entries.map(\.pid), [0x04, 0x05, 0x06])
        XCTAssertEqual(freezeFrame.entries[0].status, .rawPayload([0x7A]))
        XCTAssertEqual(freezeFrame.entries[1].status, .timedOut)
        XCTAssertEqual(freezeFrame.entries[2].status, .timedOut)
        XCTAssertFalse(transport.commands.contains("020700\r"))
    }

    /// Service 02 収集が 8 秒予算を超過した時点で残余 PID を打ち切ることを検証します。
    ///
    /// 責務: `SettableMonotonicClock` が 8 秒に到達したとき即座に打ち切り `timedOutBudgetExceeded = true` になることを確認します。
    func testFreezeFrameAbortsWhenEightSecondBudgetExceeded() async throws {
        let clock = SettableMonotonicClock(initialNanoseconds: 1_000_000_000)
        let transport = DynamicDiagnosticTransportStub(
            queuedSteps: [
                "ATDPN\r": [.response("A6\r>")],
                "03\r": [.response("7E8 04 43 01 03 01 AA AA AA\r>")],
                "07\r": [.response("7E8 02 47 00 AA AA AA AA AA\r>")],
                "0A\r": [.response("7E8 02 4A 00 AA AA AA AA AA\r>")],
                "020200\r": [.response("7E8 05 42 02 00 03 01 AA AA\r>")],
                "020400\r": [.response("7E8 04 42 04 00 7A AA AA AA\r>")]
            ],
            onCommand: { command in
                if command == "020400\r" {
                    clock.advance(byNanoseconds: OBDLinkEXDiagnosticSessionExecutor.freezeFrameBudgetNanoseconds)
                }
            }
        )
        try await transport.open()
        let executor = OBDLinkEXDiagnosticSessionExecutor(clock: clock, now: { Self.fixedDate })
        let result = await executor.execute(
            channel: SerializedELMCommandChannel(transport: transport),
            transport: transport,
            initialHeaderState: Self.cleanHeaderState
        )
        let freezeFrame = try XCTUnwrap(try result.outcome.get().rawFreezeFrame)

        XCTAssertTrue(freezeFrame.timedOutBudgetExceeded)
        XCTAssertEqual(freezeFrame.entries.map(\.pid), [0x04])
        XCTAssertFalse(transport.commands.contains("020500\r"))
    }

    /// 終了時 `ATH0` 復帰が拒否または物理切断で失敗した際に `.keepActive` を返さず放棄/切断することを検証します。
    ///
    /// 責務: `ATH1` 残留を防ぐため、復帰拒否時は `.abandonChannel`、物理切断時は `.closeSession` になることを確認します。
    func testFinalizeSessionNeverKeepsActiveWhenATH0RestoreFails() async throws {
        let rejectRestoreTransport = DynamicDiagnosticTransportStub(queuedSteps: [
            "ATDPN\r": [.response("A6\r>")],
            "03\r": [.response("NO DATA\r>")], "07\r": [.response("NO DATA\r>")], "0A\r": [.response("NO DATA\r>")],
            "ATH0\r": [.response("?\r>")]
        ])
        try await rejectRestoreTransport.open()
        let abandoned = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: rejectRestoreTransport),
            transport: rejectRestoreTransport,
            initialHeaderState: Self.cleanHeaderState
        )
        XCTAssertNil(abandoned.headerState.isHeadersEnabled)
        XCTAssertTrue(abandoned.headerState.requiresHeadersOffOnResync)
        guard case .abandonChannel = abandoned.sessionDisposition else {
            return XCTFail("ATH0 復帰拒否時は .abandonChannel を返すべきです")
        }

        let lostRestoreTransport = DynamicDiagnosticTransportStub(queuedSteps: [
            "ATDPN\r": [.response("A6\r>")],
            "03\r": [.response("NO DATA\r>")], "07\r": [.response("NO DATA\r>")], "0A\r": [.response("NO DATA\r>")],
            "ATH0\r": [.error(VehicleIdentificationError.connectionFailed)]
        ])
        try await lostRestoreTransport.open()
        let closed = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: lostRestoreTransport),
            transport: lostRestoreTransport,
            initialHeaderState: Self.cleanHeaderState
        )
        XCTAssertNil(closed.headerState.isHeadersEnabled)
        XCTAssertFalse(closed.headerState.requiresHeadersOffOnResync)
        guard case .closeSession = closed.sessionDisposition else {
            return XCTFail("ATH0 復帰時の物理切断は .closeSession を返すべきです")
        }
    }

    /// 実行中のタスクキャンセルで `CancellationError` と `.abandonChannel` が返ることを検証します。
    ///
    /// 責務: キャンセル発生時に後続コマンドを続けず安全に境界放棄することを確認します。
    func testCancellationAbandonsChannelAndThrowsCancellationError() async throws {
        let cancelTransport = DynamicDiagnosticTransportStub(queuedSteps: [
            "ATDPN\r": [.response("A6\r>")],
            "03\r": [.error(CancellationError())]
        ])
        try await cancelTransport.open()
        let result = await OBDLinkEXDiagnosticSessionExecutor().execute(
            channel: SerializedELMCommandChannel(transport: cancelTransport),
            transport: cancelTransport,
            initialHeaderState: Self.cleanHeaderState
        )
        guard case .abandonChannel = result.sessionDisposition else {
            return XCTFail("キャンセル時は .abandonChannel を返すべきです")
        }
        XCTAssertThrowsError(try result.outcome.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertFalse(cancelTransport.commands.contains("07\r"))
    }

    /// `ELM327DiagnosticCommand` が読取専用コマンドのみを符号化し Service 04 を拒否することを検証します。
    ///
    /// 責務: Service 03/07/0A/02 の `requestID` と `encodedData`、および変更系 Service 04 の `nil` 拒否を確認します。
    func testDiagnosticCommandRejectsService04AndEncodesReadOnlyCommands() {
        XCTAssertNil(ELM327DiagnosticCommand(service: 0x04))
        XCTAssertNil(ELM327DiagnosticCommand(service: 0x01))
        XCTAssertEqual(ELM327DiagnosticCommand(service: 0x03)?.requestID, "03")
        XCTAssertEqual(ELM327DiagnosticCommand(service: 0x03)?.encodedData, Data("03\r".utf8))
        XCTAssertEqual(ELM327DiagnosticCommand(service: 0x07)?.requestID, "07")
        XCTAssertEqual(ELM327DiagnosticCommand(service: 0x0A)?.requestID, "0A")
        XCTAssertEqual(ELM327DiagnosticCommand(service: 0x02, pid: 0x0C, frameNumber: 0x00)?.requestID, "020C00")
        XCTAssertEqual(ELM327DiagnosticCommand(service: 0x02, pid: 0x0C)?.encodedData, Data("020C00\r".utf8))
    }

    /// `OBDLinkEXPIDTelemetryAdapter` の診断境界・チャネル再利用・放棄後 `ATH0` 防衛復帰を検証します。
    ///
    /// 責務: 正常後に同チャネルで PID 取得を継続できること、復帰失敗放棄後の `promptResync` で `ATH0` が再送されることを確認します。
    func testAdapterReadDiagnosticAndRecoversHeadersAfterAbandon() async throws {
        let transport = DynamicDiagnosticTransportStub(queuedSteps: [
            "ATZ\r": [.response("ELM327 v1.4b\r>")],
            "ATDPN\r": [.response("A6\r>")],
            "03\r": [.response("NO DATA\r>")], "07\r": [.response("NO DATA\r>")], "0A\r": [.response("NO DATA\r>")],
            "010C\r": [.response("41 0C 1F 40\r>")]
        ])
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in transport })
        let snapshot = try await adapter.readDiagnosticRawSnapshot(using: Self.serialEndpoint)
        XCTAssertEqual(snapshot.protocolLabel, "CAN (A6)")
        let pidObs = try await adapter.readObservations([OBDPIDRequest(service: 0x01, pid: 0x0C)], using: Self.serialEndpoint)
        XCTAssertEqual(pidObs, [.init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), outcome: .responded([0x1F, 0x40]))])
        XCTAssertEqual(transport.openCount, 1)

        let recoveryTransport = DynamicDiagnosticTransportStub(queuedSteps: [
            "ATZ\r": [.response("ELM327 v1.4b\r>")],
            "ATH0\r": [.response("OK\r>"), .response("?\r>"), .response("OK\r>")],
            "ATDPN\r": [.response("A6\r>")],
            "03\r": [.response("NO DATA\r>")], "07\r": [.response("NO DATA\r>")], "0A\r": [.response("NO DATA\r>")],
            "ATI\r": [.response("ELM327 v1.4b\r>")]
        ])
        let recoveryAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in recoveryTransport })
        _ = try await recoveryAdapter.read([OBDPIDRequest(service: 0x01, pid: 0x05)], using: Self.serialEndpoint)
        _ = try await recoveryAdapter.readDiagnosticRawSnapshot(using: Self.serialEndpoint)
        try await recoveryAdapter.promptResync(using: Self.serialEndpoint)
        XCTAssertEqual(recoveryTransport.commands.filter { $0 == "ATH0\r" }.count, 3)
    }

    /// `DemoOBDPIDTelemetryAdapter` と `DemoAwareOBDPIDTelemetryAdapter` の診断応答および振分を検証します。
    ///
    /// 責務: デモ終端でサンプル DTC＋生フリーズフレームが返ることと、非対応実アダプターで `.unavailable` になることを確認します。
    func testDemoAndDemoAwareDiagnosticSnapshots() async throws {
        let demoEndpoint = OBDConnectionEndpoint(adapter: DemoOBDAdapter.candidate)
        let demoAdapter = DemoOBDPIDTelemetryAdapter()
        let demoSnapshot = try await demoAdapter.readDiagnosticRawSnapshot(using: demoEndpoint)

        XCTAssertEqual(demoSnapshot.protocolLabel, "CAN (A6)")
        XCTAssertEqual(demoSnapshot.codes.map(\.code), ["P0301", "P1123", "P0420", "U0100"])
        XCTAssertEqual(demoSnapshot.rawFreezeFrame?.triggerDTCCode, "P0301")
        XCTAssertEqual(demoSnapshot.rawFreezeFrame?.entries.count, 10)

        do {
            _ = try await demoAdapter.readDiagnosticRawSnapshot(using: Self.serialEndpoint)
            XCTFail("デモ以外の終端は .unavailable を送出すべきです")
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .unavailable)
        }

        let liveUnsupported = DemoAwareOBDPIDTelemetryAdapter(live: StubTelemetryOnlyAdapter(), demo: demoAdapter)
        let viaDemo = try await liveUnsupported.readDiagnosticRawSnapshot(using: demoEndpoint)
        XCTAssertEqual(viaDemo.codes.count, 4)
        do {
            _ = try await liveUnsupported.readDiagnosticRawSnapshot(using: Self.serialEndpoint)
            XCTFail("OBDDiagnosticTroubleCodePort 非準拠時は .unavailable を送出すべきです")
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .unavailable)
        }
    }
}

/// コマンド文字列ごとのキュー応答・エラーを返す診断テスト用 Transport スタブです。
@MainActor
private final class DynamicDiagnosticTransportStub: OBDCommandTransport {
    private var queuedSteps: [String: [TransportStepResult]]
    private let defaultResult: TransportStepResult
    private let onCommand: ((String) -> Void)?
    private var pendingResults: [TransportStepResult] = []
    private(set) var commands: [String] = []
    private(set) var openCount = 0
    private(set) var closeCount = 0

    /// コマンド別ステップ辞書を指定して初期化します。
    ///
    /// 責務: 送信コマンドに応じてキュー先頭または既定応答を返し、必要に応じて副作用コールバックを実行します。
    init(
        queuedSteps: [String: [TransportStepResult]] = [:],
        defaultResult: TransportStepResult = .response("OK\r>"),
        onCommand: ((String) -> Void)? = nil
    ) {
        self.queuedSteps = queuedSteps
        self.defaultResult = defaultResult
        self.onCommand = onCommand
    }

    func open() async throws { openCount += 1 }

    func write(_ data: Data) async throws {
        let command = String(decoding: data, as: UTF8.self)
        commands.append(command)
        onCommand?(command)
        var queue = queuedSteps[command] ?? []
        let next = queue.isEmpty ? defaultResult : queue.removeFirst()
        queuedSteps[command] = queue
        if case .error(let error as VehicleIdentificationError) = next, error == .connectionFailed {
            throw error
        }
        pendingResults.append(next)
    }

    func readUntilPrompt() async throws -> Data {
        guard !pendingResults.isEmpty else { throw VehicleIdentificationError.responseTimedOut }
        switch pendingResults.removeFirst() {
        case .response(let text): return Data(text.utf8)
        case .error(let error): throw error
        }
    }

    func close() async { closeCount += 1 }
}

private enum TransportStepResult {
    case response(String)
    case error(any Error)
}

/// `OBDDiagnosticTroubleCodePort` 非準拠の `OBDPIDTelemetryPort` ダミー実装です。
private struct StubTelemetryOnlyAdapter: OBDPIDTelemetryPort {
    func read(_ requests: [OBDPIDRequest], using endpoint: OBDConnectionEndpoint) async throws -> [OBDPIDRequest: [UInt8]] { [:] }
    func endSession() async {}
}
