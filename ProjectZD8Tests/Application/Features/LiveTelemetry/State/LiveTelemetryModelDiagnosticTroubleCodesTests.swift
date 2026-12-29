import Foundation
import Synchronization
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LiveTelemetryModel+DiagnosticTroubleCodes` のスキャン状態遷移・キャンセル・世代保護・サインアウト消去順を検証します。
@MainActor
final class LiveTelemetryModelDiagnosticTroubleCodesTests: XCTestCase {
    /// テストから待機・応答・エラーを制御できる診断ポートのフェイクです。
    private final class GatedDiagnosticPortFake: OBDDiagnosticTroubleCodePort, Sendable {
        /// 待機要求の状態です。
        private struct PendingEntry {
            let continuation: CheckedContinuation<DiagnosticTroubleCodeRawSnapshot, any Error>
        }

        /// 排他保護された状態ボックスです。
        private let state = Mutex<(
            pending: [PendingEntry],
            queuedResults: [Result<DiagnosticTroubleCodeRawSnapshot, any Error>],
            callCount: Int,
            ignoresCancellation: Bool
        )>(([], [], 0, false))

        /// これまで受け付けた読取回数です。
        var callCount: Int {
            state.withLock { $0.callCount }
        }

        /// 待機中の要求件数です。
        var pendingCount: Int {
            state.withLock { $0.pending.count }
        }

        /// キャンセルを無視して後から解決される動作に切り替えます。
        ///
        /// 責務: 世代不一致による後着結果破棄を検証するため、タスクキャンセル時にも待機継続を残します。
        func setIgnoresCancellation(_ ignores: Bool) {
            state.withLock { $0.ignoresCancellation = ignores }
        }

        /// 次の `readDiagnosticRawSnapshot` 呼び出しに即座に返す結果を予約します。
        ///
        /// 責務: 非待機経路のエラーやスナップショットを事前設定します。
        func enqueue(_ result: Result<DiagnosticTroubleCodeRawSnapshot, any Error>) {
            state.withLock { $0.queuedResults.append(result) }
        }

        /// 診断読取を受け付け、予約結果がなければテストが解放するまで待機します。
        ///
        /// 責務: `ReadDiagnosticTroubleCodesUseCase` からの実行を捕捉・制御します。
        func readDiagnosticRawSnapshot(
            using endpoint: OBDConnectionEndpoint
        ) async throws -> DiagnosticTroubleCodeRawSnapshot {
            let queued: Result<DiagnosticTroubleCodeRawSnapshot, any Error>? = state.withLock { box in
                box.callCount += 1
                return box.queuedResults.isEmpty ? nil : box.queuedResults.removeFirst()
            }
            if let queued {
                return try queued.get()
            }
            let ignoresCancellation = state.withLock { $0.ignoresCancellation }
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    state.withLock { $0.pending.append(PendingEntry(continuation: continuation)) }
                }
            } onCancel: {
                guard !ignoresCancellation else { return }
                let toCancel = self.state.withLock { box -> [PendingEntry] in
                    let entries = box.pending
                    box.pending.removeAll()
                    return entries
                }
                for entry in toCancel {
                    entry.continuation.resume(throwing: CancellationError())
                }
            }
        }

        /// 待機中の先頭要求を指定結果で解放します。
        ///
        /// 責務: テストからスキャン完了や通信失敗を任意のタイミングで発生させます。
        func releaseFirst(with result: Result<DiagnosticTroubleCodeRawSnapshot, any Error>) {
            let entry = state.withLock { box -> PendingEntry? in
                box.pending.isEmpty ? nil : box.pending.removeFirst()
            }
            entry?.continuation.resume(with: result)
        }
    }

    private let scannedAt = Date(timeIntervalSince1970: 1_700_000_000)
    private var loopFixture: LiveTelemetryAcquisitionLoopFixture?

    /// 使用した取得ループのタスクを停止・解放します。
    ///
    /// 責務: テスト終了時のタスク残留を防止します。
    override func tearDown() async throws {
        await loopFixture?.tearDown()
        loopFixture = nil
        try await super.tearDown()
    }

    /// 正常読取と再読取中に直前スナップショットが維持されることを検証します。
    ///
    /// 責務: `.idle` → `.scanning(nil)` → `.loaded(s1)` → `.scanning(s1)` → `.loaded(s2)` の遷移を確認します。
    func testScanRequestedSucceedsAndPreservesPreviousSnapshotWhileRescanning() async {
        let port = GatedDiagnosticPortFake()
        let model = makeConnectedModel(port: port)
        XCTAssertEqual(model.state.dtcScan, .idle)

        let raw1 = rawSnapshot(code: "P0301", at: scannedAt)
        let raw2 = rawSnapshot(code: "P0420", at: scannedAt.addingTimeInterval(30))

        model.send(.diagnosticTroubleCodesScanRequested)
        XCTAssertEqual(model.state.dtcScan, .scanning(previousSnapshot: nil))
        let arrived1 = await LiveTelemetryBoundedWaiter.waitUntil("1回目スキャン到達") { port.pendingCount == 1 }
        XCTAssertTrue(arrived1)
        port.releaseFirst(with: .success(raw1))

        let loaded1 = await LiveTelemetryBoundedWaiter.waitUntil("1回目スキャン完了") {
            model.state.dtcScan.snapshot?.codes.map(\.code) == ["P0301"]
        }
        XCTAssertTrue(loaded1)
        guard case let .loaded(firstSnapshot) = model.state.dtcScan else {
            XCTFail("loaded 状態であるべき")
            return
        }

        model.send(.diagnosticTroubleCodesScanRequested)
        XCTAssertEqual(model.state.dtcScan, .scanning(previousSnapshot: firstSnapshot))
        let arrived2 = await LiveTelemetryBoundedWaiter.waitUntil("2回目スキャン到達") { port.pendingCount == 1 }
        XCTAssertTrue(arrived2)
        port.releaseFirst(with: .success(raw2))

        let loaded2 = await LiveTelemetryBoundedWaiter.waitUntil("2回目スキャン完了") {
            model.state.dtcScan.snapshot?.codes.map(\.code) == ["P0420"]
        }
        XCTAssertTrue(loaded2)
    }

    /// ユースケース未注入・未接続・切断処理中の読取要求が `.failed("telemetry.dtc.error.unavailable")` になることを検証します。
    ///
    /// 責務: 実行不能条件下で前回結果があれば保持しつつ失敗状態へ遷移することを確認します。
    func testScanRequestedWhenUnavailableOrDisconnectedFailsWithoutInvokingPort() {
        let model = makeConnectedModel(port: nil, phase: .loaded)
        model.send(.diagnosticTroubleCodesScanRequested)
        XCTAssertEqual(
            model.state.dtcScan,
            .failed(failureKey: "telemetry.dtc.error.unavailable", previousSnapshot: nil)
        )

        let port = GatedDiagnosticPortFake()
        let stoppingModel = makeConnectedModel(port: port, phase: .stopping)
        let prev = DiagnosticTroubleCodeSnapshot(scannedAt: scannedAt, serviceOutcomes: [:], codes: [])
        stoppingModel.state.dtcScan = .loaded(prev)
        stoppingModel.send(.diagnosticTroubleCodesScanRequested)
        XCTAssertEqual(
            stoppingModel.state.dtcScan,
            .failed(failureKey: "telemetry.dtc.error.unavailable", previousSnapshot: prev)
        )
        XCTAssertEqual(port.callCount, 0)
    }

    /// 読取中止およびシート閉鎖が進行中タスクを中断し、直前スナップショットを復元して後着結果を遮断することを検証します。
    ///
    /// 責務: キャンセル・シート閉鎖の両操作および世代ズレ保護を確かめます。
    func testScanCancelledAndSheetDismissedRestorePreviousAndIgnoreStaleCompletion() async {
        let port = GatedDiagnosticPortFake()
        port.setIgnoresCancellation(true)
        let model = makeConnectedModel(port: port)
        let previous = DiagnosticTroubleCodeSnapshot(scannedAt: scannedAt, serviceOutcomes: [:], codes: [])
        model.state.dtcScan = .loaded(previous)

        model.send(.diagnosticTroubleCodesScanRequested)
        XCTAssertEqual(model.state.dtcScan, .scanning(previousSnapshot: previous))
        let arrived1 = await LiveTelemetryBoundedWaiter.waitUntil("キャンセル対象スキャン到達") { port.pendingCount == 1 }
        XCTAssertTrue(arrived1)

        model.send(.diagnosticTroubleCodesScanCancelled)
        XCTAssertEqual(model.state.dtcScan, .loaded(previous))

        port.releaseFirst(with: .success(rawSnapshot(code: "P0301", at: scannedAt.addingTimeInterval(10))))
        await LiveTelemetryBoundedWaiter.settle(polls: 20)
        XCTAssertEqual(model.state.dtcScan, .loaded(previous), "旧世代の遅延結果は反映しない")

        model.state.dtcScan = .idle
        model.send(.diagnosticTroubleCodesScanRequested)
        XCTAssertEqual(model.state.dtcScan, .scanning(previousSnapshot: nil))
        let arrived2 = await LiveTelemetryBoundedWaiter.waitUntil("シート閉鎖対象スキャン到達") { port.pendingCount == 1 }
        XCTAssertTrue(arrived2)

        model.send(.diagnosticTroubleCodesSheetDismissed)
        XCTAssertEqual(model.state.dtcScan, .idle)

        port.releaseFirst(with: .success(rawSnapshot(code: "P0420", at: scannedAt.addingTimeInterval(20))))
        await LiveTelemetryBoundedWaiter.settle(polls: 20)
        XCTAssertEqual(model.state.dtcScan, .idle)

        model.state.dtcScan = .loaded(previous)
        model.send(.diagnosticTroubleCodesSheetDismissed)
        XCTAssertEqual(model.state.dtcScan, .loaded(previous), "非スキャン中のシート閉鎖は表示結果を消さない")
    }

    /// 各種エラー（通信断・`.acquisitionPaused`・`DiagnosticTroubleCodeReadError.cancelled`）の状態反映を検証します。
    ///
    /// 責務: 失敗キーマッピングと `.cancelled` 時の非エラー復帰を確かめます。
    func testScanErrorMappingAndExplicitCancelledError() async {
        let port = GatedDiagnosticPortFake()
        let model = makeConnectedModel(port: port)
        let previous = DiagnosticTroubleCodeSnapshot(scannedAt: scannedAt, serviceOutcomes: [:], codes: [])
        model.state.dtcScan = .loaded(previous)

        port.enqueue(.failure(OBDPIDTelemetryError.connectionLost))
        model.send(.diagnosticTroubleCodesScanRequested)
        let lostFailed = await LiveTelemetryBoundedWaiter.waitUntil("connectionLost 失敗反映") {
            model.state.dtcScan.failureKey == "telemetry.dtc.error.connection_lost"
        }
        XCTAssertTrue(lostFailed)
        XCTAssertEqual(model.state.dtcScan.snapshot, previous)

        port.enqueue(.failure(DiagnosticTroubleCodeReadError.acquisitionPaused))
        model.send(.diagnosticTroubleCodesScanRequested)
        let pausedFailed = await LiveTelemetryBoundedWaiter.waitUntil("acquisitionPaused 失敗反映") {
            model.state.dtcScan.failureKey == "telemetry.dtc.error.acquisition_paused"
        }
        XCTAssertTrue(pausedFailed)

        port.enqueue(.failure(DiagnosticTroubleCodeReadError.cancelled))
        model.send(.diagnosticTroubleCodesScanRequested)
        let cancelledRestored = await LiveTelemetryBoundedWaiter.waitUntil("cancelled による復帰") {
            model.state.dtcScan == .loaded(previous)
        }
        XCTAssertTrue(cancelledRestored)
    }

    /// 新規接続開始時のリセットと、サインアウト時および通常停止時の後始末制御を検証します。
    ///
    /// 責務: `resetDiagnosticTroubleCodesOnConnectionStart`、`prepareDiagnosticScanStop`、
    /// および `handleInactiveStopDiagnosticCleanup` の「停止→消去」順序を確認します。
    func testConnectionStartResetAndSignOutInactiveCleanupOrder() async {
        let port = GatedDiagnosticPortFake()
        let resetModel = makeConnectedModel(port: port)
        let previous = DiagnosticTroubleCodeSnapshot(scannedAt: scannedAt, serviceOutcomes: [:], codes: [])
        resetModel.state.dtcScan = .loaded(previous)

        // 1. 新規接続開始で .idle へリセット
        resetModel.send(.startRequested(LiveTelemetryTestDefinitions.endpoint, .unregistered))
        XCTAssertEqual(resetModel.state.dtcScan, .idle)
        resetModel.send(.stopRequested)

        // 2. 非アクティブ時のサインアウト（実行中タスクなし）
        let model = makeConnectedModel(port: port)
        model.state.phase = .idle
        model.state.dtcScan = .loaded(previous)
        model.send(.endRequested(.accountSignedOut))
        XCTAssertEqual(model.state.dtcScan, .idle)

        // 3. 非アクティブ時のサインアウト（実行中 DTC タスク完了待ち後消去）
        model.state.endpoint = LiveTelemetryTestDefinitions.endpoint
        model.state.phase = .loaded
        model.state.dtcScan = .loaded(previous)
        model.send(.diagnosticTroubleCodesScanRequested)
        let arrived = await LiveTelemetryBoundedWaiter.waitUntil("非アクティブ停止前スキャン到達") { port.pendingCount == 1 }
        XCTAssertTrue(arrived)
        model.state.phase = .idle
        model.send(.endRequested(.accountSignedOut))
        let cleared = await LiveTelemetryBoundedWaiter.waitUntil("サインアウト後の DTC 状態消去") {
            model.state.dtcScan == .idle
        }
        XCTAssertTrue(cleared)

        // 4. アクティブ時の通常停止では前回スナップショットが復元される
        model.state.endpoint = LiveTelemetryTestDefinitions.endpoint
        model.state.phase = .loaded
        model.state.dtcScan = .loaded(previous)
        model.send(.diagnosticTroubleCodesScanRequested)
        let arrivedStop = await LiveTelemetryBoundedWaiter.waitUntil("通常停止前スキャン到達") { port.pendingCount == 1 }
        XCTAssertTrue(arrivedStop)
        model.send(.stopRequested)
        let restored = await LiveTelemetryBoundedWaiter.waitUntil("通常停止後の前回結果維持") {
            model.state.phase == .idle && model.state.dtcScan == .loaded(previous)
        }
        XCTAssertTrue(restored)

        // 5. アクティブ中のサインアウト停止
        model.state.endpoint = LiveTelemetryTestDefinitions.endpoint
        model.state.phase = .loaded
        model.state.dtcScan = .loaded(previous)
        model.send(.diagnosticTroubleCodesScanRequested)
        let arrivedActive = await LiveTelemetryBoundedWaiter.waitUntil("サインアウト停止前スキャン到達") {
            port.pendingCount == 1
        }
        XCTAssertTrue(arrivedActive)
        model.send(.endRequested(.accountSignedOut))
        let clearedActive = await LiveTelemetryBoundedWaiter.waitUntil("アクティブサインアウト後の完了と消去") {
            model.state.phase == .idle && model.state.dtcScan == .idle
        }
        XCTAssertTrue(clearedActive)
    }

    /// 指定状態・ポートで `LiveTelemetryModel` を構築します。
    ///
    /// 責務: 診断ユースケースの注入有無を含めテスト対象モデルを用意します。
    private func makeConnectedModel(
        port: (any OBDDiagnosticTroubleCodePort)?,
        phase: LiveTelemetryState.Phase = .loaded
    ) -> LiveTelemetryModel {
        let fixture = LiveTelemetryAcquisitionLoopFixture(recorder: nil)
        loopFixture = fixture
        let readMajor = ReadMajorOBDPIDsUseCase(
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: []),
            telemetry: fixture.telemetry
        )
        let prepare = PrepareLiveTelemetryAcquisitionUseCase(
            readMajorPIDs: readMajor,
            loadVehicleCapabilities: nil,
            discoverSupportedStandardPIDs: DiscoverSupportedStandardPIDsUseCase(telemetry: fixture.telemetry)
        )
        let useCase = port.map {
            ReadDiagnosticTroubleCodesUseCase(
                diagnosticPort: $0,
                acquisitionLoop: fixture.loop,
                definitionRepository: StubOBDPIDDefinitionRepository(definitions: StandardOBDPIDSeed.definitions)
            )
        }
        var initialState = LiveTelemetryState()
        initialState.phase = phase
        initialState.endpoint = LiveTelemetryTestDefinitions.endpoint
        return LiveTelemetryModel(
            state: initialState,
            prepareAcquisition: prepare,
            acquisitionLoop: fixture.loop,
            clock: fixture.clock,
            readDiagnosticTroubleCodes: useCase
        )
    }

    /// 1 件の標準コードを含む生スナップショットを生成します。
    ///
    /// 責務: スキャン結果検証用の最小スナップショットを返します。
    private func rawSnapshot(code: String, at date: Date) -> DiagnosticTroubleCodeRawSnapshot {
        let dtc = DiagnosticTroubleCode(
            code: code,
            kind: .confirmed,
            system: .powertrain,
            isStandardSAEJ2012: true,
            rawBytes: [0x03, 0x01]
        )
        return DiagnosticTroubleCodeRawSnapshot(
            scannedAt: date,
            protocolLabel: "CAN",
            serviceOutcomes: [
                .confirmed: .responded(codes: [dtc], partialFailures: []),
                .pending: .responded(codes: [], partialFailures: []),
                .permanent: .responded(codes: [], partialFailures: [])
            ],
            codes: [dtc],
            rawFreezeFrame: nil
        )
    }
}
