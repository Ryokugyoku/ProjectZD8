import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `OBDLinkEXPIDTelemetryAdapter.sample(_:using:)` の経路分岐（`0x01`/`0x21`/`0x22`）・拒否・停止・ドレイン動作を検証します。
@MainActor
final class OBDLinkEXPIDTelemetryAdapterDiscoverySamplingTests: XCTestCase {
    private let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.sampling", displayName: "OBDLink EX")
    private let initResponses = ["ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>"]

    /// `0x01`（`pid <= 0xFF`）が `0x7DF` かつ受信フィルタ未設定で `ELM327CurrentDataCommand` へ分岐することを検証します。
    ///
    /// 責務: `0x01` 境界値 `0xFF` を含む標準要求が `ATSH7DF`・`ATCRA` なし・`01xx` で送信され正応答を得られることを確認します。
    func testSampleRoutesService01ToCurrentDataAnd7DFWithoutReceiveFilter() async throws {
        let transport = ScriptedOBDCommandTransportFake(
            responses: initResponses + ["OK\r>", "41 0C 1F 40\r>", "41 FF 42\r>"]
        )
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in transport })
        let targets = [
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C),
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0xFF)
        ]

        let observations = try await adapter.sample(PIDDiscoverySamplingPlan(targets: targets), using: endpoint)
        await adapter.endSession()

        XCTAssertEqual(observations, [
            .init(target: targets[0], outcome: .responded([0x1F, 0x40])),
            .init(target: targets[1], outcome: .responded([0x42]))
        ])
        XCTAssertEqual(
            transport.commands,
            ["ATZ\r", "ATE0\r", "ATL0\r", "ATS1\r", "ATH0\r", "ATSP0\r", "ATSH7DF\r", "010C\r", "01FF\r"]
        )
        XCTAssertFalse(transport.commands.contains(where: { $0.hasPrefix("ATCRA") }))
    }

    /// `0x22`/`0x21` が 11bit ヘッダー・任意受信フィルタ経路へ分岐し、後続の `0x01` が `0x7DF` 復帰と `ATCRA` 解除を行うことを検証します。
    ///
    /// 責務: 混在計画における送信ヘッダー切替・受信フィルタ設定/解除・1バイト/2バイトPID符号化が仕様通り動作することを確認します。
    func testSampleRoutesService21And22WithHeadersAndClearsFilterOnFollowing01() async throws {
        let transport = ScriptedOBDCommandTransportFake(
            responses: initResponses + [
                "OK\r>", "OK\r>", "62 10 29 FF F0\r>",
                "OK\r>", "OK\r>", "61 FF 12 34\r>",
                "OK\r>", "61 12 AB\r>",
                "OK\r>", "OK\r>", "41 05 85\r>"
            ]
        )
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in transport })
        let target22 = PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)
        let target21NoFilter = PIDDiscoverySamplingTarget(service: 0x21, pid: 0xFF, header: 0x7E0, responseHeader: nil)
        let target21Filtered = PIDDiscoverySamplingTarget(service: 0x21, pid: 0x12, header: 0x7E0, responseHeader: 0x7E8)
        let target01 = PIDDiscoverySamplingTarget(service: 0x01, pid: 0x05)

        let observations = try await adapter.sample(
            PIDDiscoverySamplingPlan(targets: [target22, target21NoFilter, target21Filtered, target01]),
            using: endpoint
        )
        await adapter.endSession()

        XCTAssertEqual(observations, [
            .init(target: target22, outcome: .responded([0xFF, 0xF0])),
            .init(target: target21NoFilter, outcome: .responded([0x12, 0x34])),
            .init(target: target21Filtered, outcome: .responded([0xAB])),
            .init(target: target01, outcome: .responded([0x85]))
        ])
        XCTAssertEqual(
            Array(transport.commands.dropFirst(6)),
            [
                "ATSH7B0\r", "ATCRA7B8\r", "221029\r",
                "ATSH7E0\r", "ATCRA\r", "21FF\r",
                "ATCRA7E8\r", "2112\r",
                "ATSH7DF\r", "ATCRA\r", "0105\r"
            ]
        )
    }

    /// 空の選択サンプリング計画では物理 Transport を開かず空配列を返すことを検証します。
    ///
    /// 責務: 空入力でアダプター初期化や物理接続を行わないことを確認します。
    func testSampleReturnsEmptyWithoutOpeningTransportWhenPlanIsEmpty() async throws {
        let queue = OBDCommandTransportQueue([])
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in try queue.next() })

        let observations = try await adapter.sample(PIDDiscoverySamplingPlan(targets: []), using: endpoint)

        XCTAssertTrue(observations.isEmpty)
        XCTAssertEqual(queue.makeCount, 0)
    }

    /// `0x01` で `pid > 0xFF` またはヘッダー指定がある対象を送信前に拒否することを検証します。
    ///
    /// 責務: `0x01` の 1 バイト PID 制約および機能アドレス専用制約違反時に接続を開かず `.unsupportedPID` を送出することを確認します。
    func testSampleRejectsInvalidService01TargetsBeforeOpeningTransport() async {
        let invalidTargets = [
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0100),
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C, header: 0x7E0),
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C, responseHeader: 0x7E8)
        ]
        for target in invalidTargets {
            await assertUnsupported(target)
        }
    }

    /// `0x21` の `pid > 0xFF`、拡張系ヘッダー不正、および `0x2E` 等の書込み系 Service を送信前に拒否することを検証します。
    ///
    /// 責務: 読取り専用許可リスト外の Service や不正ヘッダー・PID 範囲が物理通信へ到達しないことを確認します。
    func testSampleRejectsInvalid21And22AndWriteServicesBeforeOpeningTransport() async {
        let invalidTargets = [
            PIDDiscoverySamplingTarget(service: 0x21, pid: 0x0100, header: 0x7E0),
            PIDDiscoverySamplingTarget(service: 0x21, pid: 0x10, header: nil),
            PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: nil),
            PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x800),
            PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x800),
            PIDDiscoverySamplingTarget(service: 0x2E, pid: 0x1029, header: 0x7B0),
            PIDDiscoverySamplingTarget(service: 0x10, pid: 0x03, header: 0x7E0),
            PIDDiscoverySamplingTarget(service: 0x27, pid: 0x01, header: 0x7E0),
            PIDDiscoverySamplingTarget(service: 0x2F, pid: 0x0100, header: 0x7E0),
            PIDDiscoverySamplingTarget(service: 0x31, pid: 0x0100, header: 0x7E0),
            PIDDiscoverySamplingTarget(service: 0x34, pid: 0x00, header: 0x7E0),
            PIDDiscoverySamplingTarget(service: 0x3D, pid: 0x00, header: 0x7E0),
            PIDDiscoverySamplingTarget(service: 0x02, pid: 0x0C)
        ]
        for target in invalidTargets {
            await assertUnsupported(target)
        }
    }

    /// 否定応答・`NO DATA`・形式不正・`ATSH` 拒否が構造化観測へ写像され継続することを検証します。
    ///
    /// 責務: 通信途絶に至らない各エラー応答が推測や例外化されず後続対象を妨げないことを確認します。
    func testSampleMapsNegativeResponseNoDataMalformedAndRejectedOutcomes() async throws {
        let transport = ScriptedOBDCommandTransportFake(
            responses: initResponses + [
                "OK\r>", "OK\r>", "7F 22 31\r>",
                "OK\r>", "OK\r>", "NO DATA\r>",
                "OK\r>", "OK\r>", "GARBAGE\r>",
                "?\r>",
                "OK\r>", "OK\r>", "41 0C 0F A0\r>"
            ]
        )
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in transport })
        let targets = [
            PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8),
            PIDDiscoverySamplingTarget(service: 0x22, pid: 0x10D2, header: 0x7A3, responseHeader: 0x7AB),
            PIDDiscoverySamplingTarget(service: 0x21, pid: 0x20, header: 0x7E0, responseHeader: 0x7E8),
            PIDDiscoverySamplingTarget(service: 0x22, pid: 0x2000, header: 0x7C0),
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C)
        ]

        let observations = try await adapter.sample(PIDDiscoverySamplingPlan(targets: targets), using: endpoint)

        XCTAssertEqual(observations, [
            .init(target: targets[0], outcome: .negativeResponse(.requestOutOfRange)),
            .init(target: targets[1], outcome: .noData),
            .init(target: targets[2], outcome: .malformed),
            .init(target: targets[3], outcome: .rejected),
            .init(target: targets[4], outcome: .responded([0x0F, 0xA0]))
        ])
        XCTAssertEqual(transport.closeCount, 0)
    }

    /// 応答タイムアウト時に `.timedOut` を返して残り対象を中断し、回復用に Transport を保持することを検証します。
    ///
    /// 責務: タイムアウト後にチャネル放棄のみ行い `close()` せず、`promptResync` 経由で再開できることを確認します。
    func testSampleStopsOnTimeoutAndKeepsTransportOpenForRecovery() async throws {
        let transport = ScriptedOBDCommandTransportFake(responses: initResponses + ["OK\r>", "OK\r>"])
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in transport })
        let targets = [
            PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8),
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C)
        ]

        let observations = try await adapter.sample(PIDDiscoverySamplingPlan(targets: targets), using: endpoint)
        XCTAssertEqual(observations, [.init(target: targets[0], outcome: .timedOut)])
        XCTAssertEqual(transport.closeCount, 0)

        transport.append(["ELM327 v1.4b\r>", "OK\r>", "OK\r>", "41 0C 1F 40\r>"])
        try await adapter.promptResync(using: endpoint)
        let resumed = try await adapter.sample(PIDDiscoverySamplingPlan(targets: [targets[1]]), using: endpoint)
        XCTAssertEqual(resumed, [.init(target: targets[1], outcome: .responded([0x1F, 0x40]))])
    }

    /// 通信切断発生時に `.transportFailure` で中断し、セッションと Transport を閉じることを検証します。
    ///
    /// 責務: 物理接続エラー時に後続要求を送らず保持 Transport を確実に閉じることを確認します。
    func testSampleStopsOnTransportFailureAndClosesSession() async throws {
        let transport = SamplingFaultTransportFake(
            responses: initResponses + ["OK\r>", "OK\r>"],
            terminalError: VehicleIdentificationError.connectionFailed
        )
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in transport })
        let targets = [
            PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8),
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C)
        ]

        let observations = try await adapter.sample(PIDDiscoverySamplingPlan(targets: targets), using: endpoint)

        XCTAssertEqual(observations, [.init(target: targets[0], outcome: .transportFailure)])
        XCTAssertEqual(transport.closeCount, 1)
    }

    /// タスク取消発生時に `.cancelled` で中断し、セッションと Transport を閉じることを検証します。
    ///
    /// 責務: 取消エラー時に後続要求を送らずセッション資源を解放することを確認します。
    func testSampleStopsOnCancellationAndClosesSession() async throws {
        let transport = SamplingFaultTransportFake(
            responses: initResponses + ["OK\r>"],
            terminalError: CancellationError()
        )
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in transport })
        let targets = [
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C),
            PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0D)
        ]

        let observations = try await adapter.sample(PIDDiscoverySamplingPlan(targets: targets), using: endpoint)

        XCTAssertEqual(observations, [.init(target: targets[0], outcome: .cancelled)])
        XCTAssertEqual(transport.closeCount, 1)
    }

    /// `endSession()` がアクティブ Transport を 1 回閉じてドレインし、次回 `sample` で再初期化することを検証します。
    ///
    /// 責務: 冪等なセッション終了と、終了後の再利用で新規接続・`ATZ` 初期化が走ることを確認します。
    func testEndSessionDrainsActiveTransportAndAllowsCleanReconnect() async throws {
        let first = ScriptedOBDCommandTransportFake(responses: initResponses + ["OK\r>", "41 0C 1F 40\r>"])
        let second = ScriptedOBDCommandTransportFake(responses: initResponses + ["OK\r>", "41 0C 20 00\r>"])
        let queue = OBDCommandTransportQueue([first, second])
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in try queue.next() })
        let plan = PIDDiscoverySamplingPlan(targets: [PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C)])

        let idleAdapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in try queue.next() })
        await idleAdapter.endSession()
        XCTAssertEqual(queue.makeCount, 0)

        let firstObs = try await adapter.sample(plan, using: endpoint)
        XCTAssertEqual(firstObs.map(\.outcome), [.responded([0x1F, 0x40])])
        XCTAssertEqual(first.closeCount, 0)

        await adapter.endSession()
        await adapter.endSession()
        XCTAssertEqual(first.closeCount, 1)

        let secondObs = try await adapter.sample(plan, using: endpoint)
        XCTAssertEqual(secondObs.map(\.outcome), [.responded([0x20, 0x00])])
        XCTAssertEqual(queue.makeCount, 2)
        XCTAssertEqual(second.openCount, 1)
        XCTAssertEqual(Array(second.commands.prefix(6)), ["ATZ\r", "ATE0\r", "ATL0\r", "ATS1\r", "ATH0\r", "ATSP0\r"])
    }

    /// 指定対象が Transport 生成前に `OBDPIDTelemetryError.unsupportedPID` で拒否されることを検証します。
    ///
    /// 責務: 不正なサンプリング対象ごとに接続生成回数 0 と期待エラーを一貫検証します。
    private func assertUnsupported(
        _ target: PIDDiscoverySamplingTarget,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let queue = OBDCommandTransportQueue([])
        let adapter = OBDLinkEXPIDTelemetryAdapter(makeTransport: { _ in try queue.next() })
        do {
            _ = try await adapter.sample(PIDDiscoverySamplingPlan(targets: [target]), using: endpoint)
            XCTFail("Service \(target.service) PID \(target.pid) は拒否されるべきです", file: file, line: line)
        } catch let error as OBDPIDTelemetryError {
            XCTAssertEqual(error, .unsupportedPID, file: file, line: line)
            XCTAssertEqual(queue.makeCount, 0, file: file, line: line)
        } catch {
            XCTFail("想定外のエラーです: \(error)", file: file, line: line)
        }
    }
}

/// 予約応答が尽きた時点で指定エラーを送出するテスト用 Transport フェイクです。
@MainActor
private final class SamplingFaultTransportFake: OBDCommandTransport {
    private var responses: [String]
    private let terminalError: any Error
    private(set) var closeCount = 0

    /// 予約応答と終端エラーを固定して生成します。
    ///
    /// 責務: 通信切断や取消の再現用応答シーケンスを保持します。
    init(responses: [String], terminalError: any Error) {
        self.responses = responses
        self.terminalError = terminalError
    }

    /// `open` を記録します。
    ///
    /// 責務: 接続開始契約を満たします。
    func open() async throws {}

    /// 送信データを受け付けます。
    ///
    /// 責務: 送信契約を満たします。
    func write(_ data: Data) async throws {}

    /// 予約応答を返し、尽きたら指定エラーを送出します。
    ///
    /// 責務: 初期化やヘッダー設定を通過させた後に切断・取消エラーを発生させます。
    func readUntilPrompt() async throws -> Data {
        guard !responses.isEmpty else { throw terminalError }
        return Data(responses.removeFirst().utf8)
    }

    /// `close` 呼出し回数を記録します。
    ///
    /// 責務: セッション終了による物理切断を観測可能にします。
    func close() async {
        closeCount += 1
    }
}
