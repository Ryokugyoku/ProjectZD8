import Foundation
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// 取得ループが応答1件につき次の要求を1件だけ送り、応答が無ければ次を送らないことを検証します。
@MainActor
final class LiveTelemetryAcquisitionLoopTests: XCTestCase {
    /// 各テストのループ部品です。
    private var fixture: LiveTelemetryAcquisitionLoopFixture?

    /// 動いている取得を止めます。
    ///
    /// 責務: テストごとに応答待ちの要求と取得Taskを片付けます。
    override func tearDown() async throws {
        await fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    /// 正応答1件ごとに次の要求がちょうど1件送られます。
    ///
    /// 責務: 正応答で応答駆動の1対1の送信が成り立つことを確認します。
    func testRespondedResultSendsExactlyOneNextRequest() async {
        await assertOneRequestPerResponse(.responded([7]))
    }

    /// タイムアウト1件ごとに次の要求がちょうど1件送られます。
    ///
    /// 責務: タイムアウトでも応答駆動の1対1の送信が成り立つことを確認します。
    func testTimedOutResultSendsExactlyOneNextRequest() async {
        await assertOneRequestPerResponse(.timedOut)
    }

    /// NO DATA 1件ごとに次の要求がちょうど1件送られます。
    ///
    /// 責務: アダプターがNO DATAを未分類応答として返す場合も1対1の送信が成り立つことを確認します。
    func testNoDataResultSendsExactlyOneNextRequest() async {
        await assertOneRequestPerResponse(.unclassifiedResponse)
    }

    /// 明示非対応1件ごとに次の要求がちょうど1件送られます。
    ///
    /// 責務: 明示非対応でも応答駆動の1対1の送信が成り立つことを確認します。
    func testUnsupportedResultSendsExactlyOneNextRequest() async {
        await assertOneRequestPerResponse(.unsupported)
    }

    /// 応答が無い間は次の要求を送りません。
    ///
    /// 責務: 1件目の要求の応答を解放しない限り、送信済み要求・記録・観測が増えないことを確認します。
    func testNoNextRequestIsSentWithoutResponse() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture
        let collector = await fixture.start(definitions: LiveTelemetryTestDefinitions.standard([0x04, 0x0C, 0x0D]))
        await fixture.waitForSentRequests(1)

        await LiveTelemetryBoundedWaiter.settle(polls: 200)

        XCTAssertEqual(fixture.telemetry.sentRequests, [LiveTelemetryTestDefinitions.request(0x04)])
        XCTAssertEqual(fixture.telemetry.pendingRequest, LiveTelemetryTestDefinitions.request(0x04))
        let recorded = await fixture.recorder?.recordedResults
        XCTAssertEqual(recorded, [])
        XCTAssertTrue(collector.samples.isEmpty)
        XCTAssertNil(collector.termination)
    }

    /// 未確定中は全件タイムアウトや途中中断(`abandonRound`)を挟んでも `effectiveTick == 0` で全件要求を続けます。
    ///
    /// 責務: 正応答で確定するまで `policyTick == 0` が維持され、`abandonRound` でも未確定時は `0` のまま `batchOrdinal` のみ進むことを確認します。
    func testEffectiveTickStaysZeroBeforeConfirmationAcrossEmptyAndAbandonedRounds() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture
        fixture.linkRecovery.schedule([true])
        _ = await fixture.start(definitions: LiveTelemetryTestDefinitions.standard([0x04, 0x05, 0x0C]))

        // 周回0: 全3件タイムアウト（未確定）
        await fixture.telemetry.answer(3) { _ in .timedOut }
        // 周回1: 先頭要求でリンク断 → abandonRound（未確定なので tick は 0 のまま）
        await fixture.waitForSentRequests(4)
        await fixture.telemetry.release(.transportFailure)
        // 回復プローブ1件に応答して復帰
        await fixture.waitForSentRequests(5)
        await fixture.telemetry.release(.responded([1]))
        // 周回2: 未確定のまま全3件へ正応答し、周回3（tick=1）先頭まで進む
        await fixture.telemetry.answer(3) { .responded([UInt8(truncatingIfNeeded: $0.pid)]) }
        await fixture.waitForSentRequests(9)

        let rounds = await fixture.recorder?.roundInputs ?? []
        XCTAssertEqual(rounds.map(\.batchOrdinal), [0, 1, 2, 3])
        XCTAssertEqual(rounds.map(\.policyTick), [0, 0, 0, 1])
        let fullOrder = [0x04, 0x0C, 0x05].map(LiveTelemetryTestDefinitions.request)
        XCTAssertEqual(rounds[0].requests, fullOrder)
        XCTAssertEqual(rounds[1].requests, fullOrder)
        XCTAssertEqual(rounds[2].requests, fullOrder)
    }

    /// 確定後に途中中断(`abandonRound`)して復帰したとき、`tick` が進み `max(1, tick)` で次フェーズのインターリーブへ進むことを検証します。
    ///
    /// 責務: 確定後の `abandonRound` が `batchOrdinal` と `policyTick` の双方を進め、復帰後に次位相の要求列が選ばれることを確認します。
    func testEffectiveTickAdvancesWithAbandonRoundAfterConfirmation() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture(pollingPreset: { .comprehensive })
        self.fixture = fixture
        fixture.linkRecovery.schedule([true])
        let definitions = [
            LiveTelemetryTestDefinitions.standard(0x0C),
            LiveTelemetryTestDefinitions.standard(0x05),
            LiveTelemetryTestDefinitions.standard(0x0A),
            LiveTelemetryTestDefinitions.standard(0x0E),
            makeLowDefinition(pid: 0x0B)
        ]
        _ = await fixture.start(definitions: definitions)

        // 周回0（tick=0）: 全5件正応答で確定
        await fixture.telemetry.answer(5) { .responded([UInt8(truncatingIfNeeded: $0.pid)]) }
        // 周回1（tick=1, phase 0: [0x0C, 0x05, 0x0B]）: 1件目正応答後の 0x05 でリンク断 → abandonRound で tick=2 へ
        await fixture.waitForSentRequests(6)
        await fixture.telemetry.release(.responded([0x0C]))
        await fixture.waitForSentRequests(7)
        await fixture.telemetry.release(.transportFailure)
        // 回復プローブ 0x0C に応答して復帰 → 周回2（tick=2, phase 1: [0x0C, 0x0A, 0x0E]）を3件とも送信完了させる
        await fixture.waitForSentRequests(8)
        await fixture.telemetry.release(.responded([0x0C]))
        await fixture.telemetry.answer(2) { .responded([UInt8(truncatingIfNeeded: $0.pid)]) }
        await fixture.waitForSentRequests(11)

        let rounds = await fixture.recorder?.roundInputs ?? []
        XCTAssertEqual(rounds.map(\.batchOrdinal), [0, 1, 2])
        XCTAssertEqual(rounds.map(\.policyTick), [0, 1, 2])
        XCTAssertEqual(rounds[1].requests, [0x0C, 0x05, 0x0B].map(LiveTelemetryTestDefinitions.request))
        XCTAssertEqual(rounds[2].requests, [0x0C, 0x0A, 0x0E].map(LiveTelemetryTestDefinitions.request))
    }

    /// 階層 `.low` の Service 01 テスト定義を生成します。
    ///
    /// 責務: 確定後インターリーブ検証用の低優先PID定義を返します。
    private func makeLowDefinition(pid: UInt8) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x01,
            pid: UInt16(pid),
            nameKey: "test.low.\(pid)",
            requiredByteCount: 1,
            formula: "A",
            unit: "unit",
            minimumValue: 0,
            maximumValue: 255,
            pollingTier: .low,
            sourceURI: "test://pid",
            revision: 1
        )
    }

    /// 指定した結果で応答を解放するたびに送信済み要求がちょうど1件増えることを検証します。
    ///
    /// 責務: 初回周回の先頭2件に指定結果、以後に正応答を返し、6回の解放それぞれで送信件数が1件だけ増えることを確認します。
    /// - Parameters:
    ///   - kind: 初回周回の先頭2件に返す結果。
    ///   - file: 失敗を報告するファイル。
    ///   - line: 失敗を報告する行。
    private func assertOneRequestPerResponse(
        _ kind: OBDPIDRequestTransportOutcome,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture
        _ = await fixture.start(definitions: LiveTelemetryTestDefinitions.standard([0x04, 0x0C, 0x0D]))
        await fixture.waitForSentRequests(1, file: file, line: line)
        await LiveTelemetryBoundedWaiter.settle(polls: 20)
        XCTAssertEqual(fixture.telemetry.sentRequests.count, 1, file: file, line: line)
        let outcomes: [OBDPIDRequestTransportOutcome] = [
            kind, kind, .responded([10]), .responded([11]), .responded([12]), .responded([13])
        ]

        for (index, outcome) in outcomes.enumerated() {
            await fixture.telemetry.release(outcome, file: file, line: line)
            await fixture.waitForSentRequests(index + 2, file: file, line: line)
            await LiveTelemetryBoundedWaiter.settle(polls: 20)
            XCTAssertEqual(fixture.telemetry.sentRequests.count, index + 2, "解放 \(index + 1) 回目", file: file, line: line)
            XCTAssertNotNil(fixture.telemetry.pendingRequest, file: file, line: line)
        }
        XCTAssertEqual(fixture.telemetry.requestCountsPerCall, Array(repeating: 1, count: outcomes.count + 1), file: file, line: line)
    }
}
