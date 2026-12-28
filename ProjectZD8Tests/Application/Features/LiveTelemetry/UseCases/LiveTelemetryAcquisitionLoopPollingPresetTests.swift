import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LiveTelemetryAcquisitionLoop` のポーリングプリセット（`.fast` / `.balanced` / `.comprehensive`）別送出列と、
/// 取得開始時点でのスナップショット固定を検証します。
@MainActor
final class LiveTelemetryAcquisitionLoopPollingPresetTests: XCTestCase {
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

    /// `.fast` プリセットでは確定後4周回ごとに1回だけ非 `.high` PIDを1件ずつ照会することを検証します。
    ///
    /// 責務: tick 0〜5 の実送出 PID 列および記録開始周回入力が `.fast` 仕様どおりであることを確認します。
    func testFastPresetThrottlesNonHighPIDsToEveryFourthRound() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture(pollingPreset: { .fast })
        await assertPresetRounds(fixture: fixture, expectedRounds: Self.expectedFastRounds())
    }

    /// `.balanced` プリセットでは確定後2周回ごとに1回だけ非 `.high` PIDを1件ずつ照会することを検証します。
    ///
    /// 責務: tick 0〜5 の実送出 PID 列および記録開始周回入力が `.balanced` 仕様どおりであることを確認します。
    func testBalancedPresetThrottlesNonHighPIDsToEverySecondRound() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture(pollingPreset: { .balanced })
        await assertPresetRounds(fixture: fixture, expectedRounds: Self.expectedBalancedRounds())
    }

    /// `pollingPreset` 未指定時の既定プリセット（`.standard`）は `.balanced` と同じ実送出列になることを検証します。
    ///
    /// 責務: `pollingPreset` を省略した既定構成でも `.balanced` 相当の2周回ごと1件間引きで動作することを確認します。
    func testDefaultPollingPresetMatchesBalancedWhenNil() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        await assertPresetRounds(fixture: fixture, expectedRounds: Self.expectedBalancedRounds())
    }

    /// `.comprehensive` プリセットでは確定後も毎周回で非 `.high` PIDを最大2件照会することを検証します。
    ///
    /// 責務: tick 0〜5 の実送出 PID 列および記録開始周回入力が `.comprehensive` 仕様どおりであることを確認します。
    func testComprehensivePresetPollsUpToTwoBackgroundPIDsEveryRound() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture(pollingPreset: { .comprehensive })
        await assertPresetRounds(fixture: fixture, expectedRounds: Self.expectedComprehensiveRounds())
    }

    /// 取得開始後に外部のプリセット値が変更されても実行中セッションには影響せず、次回 `start` から反映されることを検証します。
    ///
    /// 責務: 世代1は開始時の `.fast` スナップショットを維持し、世代2は再開始時の `.comprehensive` を適用することを確認します。
    func testPresetChangeDuringActiveSessionTakesEffectOnNextStart() async {
        let presetBox = MutablePollingPresetBox(.fast)
        let fixture = LiveTelemetryAcquisitionLoopFixture(pollingPreset: { presetBox.value })
        self.fixture = fixture
        let definitions = Self.makeMixedTierDefinitions()
        let fastRounds = Self.expectedFastRounds()
        let comprehensiveRounds = Self.expectedComprehensiveRounds()

        let collector1 = await fixture.start(generation: 1, definitions: definitions)
        // tick 0（7件）完了後、tick 1 先頭到達時点で外部プリセットを `.comprehensive` へ変更する
        await fixture.telemetry.answer(7) { .responded([UInt8(truncatingIfNeeded: $0.pid)]) }
        await fixture.waitForSentRequests(8)
        presetBox.value = .comprehensive

        // 世代1の tick 1〜3（3 + 2 + 2 = 7件）に応答し、tick 4 先頭到達まで進める
        await fixture.telemetry.answer(7) { .responded([UInt8(truncatingIfNeeded: $0.pid)]) }
        await fixture.waitForSentRequests(15)

        let termination1 = await fixture.stopLoop()
        _ = await fixture.waitForTermination(of: collector1)
        XCTAssertEqual(termination1, .stopped)

        let gen1Rounds = (fixture.recorder?.roundInputs ?? []).filter { $0.generation == 1 }
        XCTAssertEqual(gen1Rounds.prefix(4).map(\.requests), Array(fastRounds.prefix(4)))

        let sentCountBeforeGen2 = fixture.telemetry.sentRequests.count
        let collector2 = await fixture.start(generation: 2, definitions: definitions)
        // 世代2の tick 0〜2（7 + 4 + 4 = 15件）に応答し、tick 3 先頭到達まで進める
        await fixture.telemetry.answer(15) { .responded([UInt8(truncatingIfNeeded: $0.pid)]) }
        await fixture.waitForSentRequests(sentCountBeforeGen2 + 16)

        let gen2Sent = Array(fixture.telemetry.sentRequests.dropFirst(sentCountBeforeGen2))
        let nextRoundFirst = LiveTelemetryTestDefinitions.request(0x0C)
        XCTAssertEqual(gen2Sent, Array(comprehensiveRounds.prefix(3).joined()) + [nextRoundFirst])

        let gen2Rounds = (fixture.recorder?.roundInputs ?? []).filter { $0.generation == 2 }
        XCTAssertEqual(gen2Rounds.prefix(3).map(\.requests), Array(comprehensiveRounds.prefix(3)))
        _ = collector2
    }

    /// 期待される周回列と実送出列・記録周回入力が一致することを検証します。
    ///
    /// 責務: `expectedRounds` 全件に応答し、次周回先頭到達時点の送信列・`policyTick`・周回別要求列を照合します。
    private func assertPresetRounds(
        fixture: LiveTelemetryAcquisitionLoopFixture,
        expectedRounds: [[OBDPIDRequest]],
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        self.fixture = fixture
        let definitions = Self.makeMixedTierDefinitions()
        _ = await fixture.start(definitions: definitions)
        let total = expectedRounds.joined().count

        await fixture.telemetry.answer(total, file: file, line: line) {
            .responded([UInt8(truncatingIfNeeded: $0.pid)])
        }
        await fixture.waitForSentRequests(total + 1, file: file, line: line)

        let nextRoundFirst = LiveTelemetryTestDefinitions.request(0x0C)
        XCTAssertEqual(fixture.telemetry.sentRequests, Array(expectedRounds.joined()) + [nextRoundFirst], file: file, line: line)

        let rounds = fixture.recorder?.roundInputs ?? []
        XCTAssertEqual(rounds.map(\.policyTick), Array(0...UInt(expectedRounds.count)), file: file, line: line)
        XCTAssertEqual(rounds.prefix(expectedRounds.count).map(\.requests), expectedRounds, file: file, line: line)
    }

    /// `.high` 2件・`.normal` 3件・`.low` 2件を含む検証用 PID 定義一覧を返します。
    ///
    /// 責務: 3ティアの優先順位と間引き差が表れる固定のテスト定義配列を構築します。
    private static func makeMixedTierDefinitions() -> [OBDPIDDefinition] {
        [
            makeDefinition(pid: 0x0C, tier: .high),
            makeDefinition(pid: 0x0D, tier: .high),
            makeDefinition(pid: 0x05, tier: .normal),
            makeDefinition(pid: 0x0A, tier: .normal),
            makeDefinition(pid: 0x0F, tier: .normal),
            makeDefinition(pid: 0x0B, tier: .low),
            makeDefinition(pid: 0x0E, tier: .low)
        ]
    }

    /// `.fast` プリセットにおける tick 0〜5 の期待要求列を返します。
    ///
    /// 責務: 初回全7件の後、4周回ごと（tick 1, 5）に `.low` / `.normal` を1件ずつ挟む列を返します。
    private static func expectedFastRounds() -> [[OBDPIDRequest]] {
        let requests: (UInt8) -> OBDPIDRequest = { LiveTelemetryTestDefinitions.request($0) }
        return [
            [0x0C, 0x0D, 0x05, 0x0A, 0x0F, 0x0B, 0x0E].map(requests),
            [0x0C, 0x0D, 0x0B].map(requests),
            [0x0C, 0x0D].map(requests),
            [0x0C, 0x0D].map(requests),
            [0x0C, 0x0D].map(requests),
            [0x0C, 0x0D, 0x05].map(requests)
        ]
    }

    /// `.balanced` プリセットにおける tick 0〜5 の期待要求列を返します。
    ///
    /// 責務: 初回全7件の後、2周回ごと（tick 1, 3, 5）に `.low` / `.normal` を1件ずつ挟む列を返します。
    private static func expectedBalancedRounds() -> [[OBDPIDRequest]] {
        let requests: (UInt8) -> OBDPIDRequest = { LiveTelemetryTestDefinitions.request($0) }
        return [
            [0x0C, 0x0D, 0x05, 0x0A, 0x0F, 0x0B, 0x0E].map(requests),
            [0x0C, 0x0D, 0x0B].map(requests),
            [0x0C, 0x0D].map(requests),
            [0x0C, 0x0D, 0x05].map(requests),
            [0x0C, 0x0D].map(requests),
            [0x0C, 0x0D, 0x0A].map(requests)
        ]
    }

    /// `.comprehensive` プリセットにおける tick 0〜5 の期待要求列を返します。
    ///
    /// 責務: 初回全7件の後、毎周回で `.normal` / `.low` を4周回サイクルで2件ずつ挟む列を返します。
    private static func expectedComprehensiveRounds() -> [[OBDPIDRequest]] {
        let requests: (UInt8) -> OBDPIDRequest = { LiveTelemetryTestDefinitions.request($0) }
        return [
            [0x0C, 0x0D, 0x05, 0x0A, 0x0F, 0x0B, 0x0E].map(requests),
            [0x0C, 0x0D, 0x05, 0x0B].map(requests),
            [0x0C, 0x0D, 0x0A, 0x0F].map(requests),
            [0x0C, 0x0D, 0x05, 0x0A].map(requests),
            [0x0C, 0x0D, 0x0F, 0x05].map(requests),
            [0x0C, 0x0D, 0x0A, 0x0E].map(requests)
        ]
    }

    /// ポーリング階層を指定した Service 01 テスト定義を生成します。
    ///
    /// 責務: `.high` / `.normal` / `.low` の各階層検証用テスト定義を返します。
    private static func makeDefinition(pid: UInt8, tier: OBDPIDPollingTier) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x01,
            pid: UInt16(pid),
            nameKey: "test.pid.\(pid)",
            requiredByteCount: 1,
            formula: "A",
            unit: "unit",
            minimumValue: 0,
            maximumValue: 255,
            pollingTier: tier,
            sourceURI: "test://pid",
            revision: 1
        )
    }
}

/// 実行中に外部からプリセット値を切り替えるためのスレッドセーフな保持箱です。
private nonisolated final class MutablePollingPresetBox: @unchecked Sendable {
    /// 保持値を保護するロックです。
    private let lock = NSLock()
    /// 現在のプリセット値です。
    private var current: OBDPollingPreset

    /// 初期プリセットを指定して生成します。
    ///
    /// 責務: 初期のプリセット値を保持するボックスを構築します。
    init(_ initial: OBDPollingPreset) {
        current = initial
    }

    /// 現在のプリセット値を読み書きします。
    var value: OBDPollingPreset {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}
