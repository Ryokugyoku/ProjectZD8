import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 取得ループの4周回サイクル要求列、初回周回での対象確定、収集トグルの反映を検証します。
@MainActor
final class LiveTelemetryAcquisitionLoopRoundTests: XCTestCase {
    /// 高優先として毎周回要求されるPIDです(service 0x01)。
    private static let highPriorityPIDs: [UInt8] = [0x04, 0x0C, 0x0D, 0x11]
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

    /// 確定後は `.high` 全件に加えて4周回サイクルで `.normal` / `.low` を最大2件インターリーブし、初回無応答PIDは以後除外します。
    ///
    /// 責務: 周回0〜5の要求列と、記録へ渡すbatch番号・周回番号・要求列を4周回サイクル仕様の期待値と照合します。
    func testConfirmedFourRoundCycleInterleavesAndDropsSilentPID() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture(pollingPolicy: OBDPIDPollingPolicy(preset: .comprehensive))
        self.fixture = fixture
        let definitions = [
            LiveTelemetryTestDefinitions.standard(0x04),
            LiveTelemetryTestDefinitions.standard(0x05),
            LiveTelemetryTestDefinitions.standard(0x0A),
            makeDefinition(pid: 0x0B, tier: .low),
            LiveTelemetryTestDefinitions.standard(0x0C),
            LiveTelemetryTestDefinitions.standard(0x0D),
            LiveTelemetryTestDefinitions.standard(0x0E),
            LiveTelemetryTestDefinitions.standard(0x0F),
            LiveTelemetryTestDefinitions.standard(0x11)
        ]
        let collector = await fixture.start(definitions: definitions)
        let expectedRounds = (0...5).map(Self.expectedRound(tick:))
        let silent = LiveTelemetryTestDefinitions.request(0x0F)

        await fixture.telemetry.answer(expectedRounds.joined().count) { request in
            request == silent ? .timedOut : .responded([UInt8(truncatingIfNeeded: request.pid)])
        }
        await fixture.waitForSentRequests(expectedRounds.joined().count + 1)

        let firstOfNextRound = LiveTelemetryTestDefinitions.request(0x04)
        XCTAssertEqual(fixture.telemetry.sentRequests, Array(expectedRounds.joined()) + [firstOfNextRound])
        XCTAssertEqual(fixture.telemetry.sentRequests.filter { $0 == silent }.count, 1)

        let rounds = await fixture.recorder?.roundInputs ?? []
        XCTAssertEqual(rounds.map(\.batchOrdinal), Array(0...6))
        XCTAssertEqual(rounds.map(\.policyTick), Array(0...6))
        XCTAssertEqual(rounds.prefix(6).map(\.requests), expectedRounds)

        let expectedConfirmed = (Self.highPriorityPIDs + [0x05, 0x0A, 0x0E, 0x0B]).map(LiveTelemetryTestDefinitions.request)
        let confirmed = collector.confirmedTargets.map { $0.map(LiveTelemetryTestDefinitions.request) }
        XCTAssertEqual(confirmed, [expectedConfirmed])
    }

    /// 収集トグルを切ったPIDは、取得準備からループまで通しても一度も要求されません。
    ///
    /// 責務: 保存済みcapabilityで収集無効のPIDが、要求・記録開始入力のどちらにも現れないことを確認します。
    func testCollectionDisabledPIDIsNeverRequestedThroughPreparationAndLoop() async throws {
        let fixture = LiveTelemetryAcquisitionLoopFixture(pollingPolicy: OBDPIDPollingPolicy(preset: .comprehensive))
        self.fixture = fixture
        let catalog = LiveTelemetryTestDefinitions.standard([0x05, 0x0C, 0x0D, 0x0F])
        let disabled = LiveTelemetryTestDefinitions.request(0x05)
        let prepare = PrepareLiveTelemetryAcquisitionUseCase(
            readMajorPIDs: ReadMajorOBDPIDsUseCase(
                definitionRepository: StubOBDPIDDefinitionRepository(definitions: catalog),
                telemetry: fixture.telemetry
            ),
            loadVehicleCapabilities: LoadVehiclePIDCapabilitiesUseCase(
                repository: StubVehiclePIDCapabilityRepository(
                    capabilities: catalog.map { StubVehiclePIDCapabilityRepository.capability($0, enabled: $0.pid != 0x05) }
                ),
                telemetry: fixture.telemetry
            ),
            discoverSupportedStandardPIDs: DiscoverSupportedStandardPIDsUseCase(telemetry: fixture.telemetry)
        )
        let prepared = try await prepare.execute(
            vehicle: .registered(LiveTelemetryTestDefinitions.vehicleID, vehicleModelCode: nil),
            endpoint: LiveTelemetryTestDefinitions.endpoint
        )

        _ = await fixture.start(definitions: prepared.definitions, capabilities: prepared.capabilities)
        // 有効3件（high: 0x0C, 0x0D / normal: 0x0F）のため確定後も毎周回全3件が要求される
        await fixture.telemetry.answer(9) { .responded([UInt8(truncatingIfNeeded: $0.pid)]) }
        await fixture.waitForSentRequests(10)

        XCTAssertFalse(fixture.telemetry.sentRequests.contains(disabled))
        XCTAssertEqual(fixture.telemetry.sentRequests.filter { $0 == LiveTelemetryTestDefinitions.request(0x0F) }.count, 3)
        let startInput = await fixture.recorder?.startInputs.first
        XCTAssertEqual(startInput?.definitions.map(LiveTelemetryTestDefinitions.request).contains(disabled), false)
        XCTAssertEqual(startInput?.capabilities.map(\.request).contains(disabled), false)
        XCTAssertEqual(startInput?.orderedRequests.contains(disabled), false)
    }

    /// 4周回サイクル仕様から周回番号ごとの要求列を組み立てます。
    ///
    /// 責務: `tick == 0` は全件、`tick >= 1` は phase 0 で `.normal` 1件＋`.low` 1件、phase 1〜3 で `.normal` 2件を返します。
    /// - Parameter tick: 周回番号。
    /// - Returns: 周回で送られるべき要求列。
    private static func expectedRound(tick: Int) -> [OBDPIDRequest] {
        let high = highPriorityPIDs.map(LiveTelemetryTestDefinitions.request)
        switch tick {
        case 0:
            return high + [0x05, 0x0A, 0x0E, 0x0F, 0x0B].map(LiveTelemetryTestDefinitions.request)
        case 1:
            return high + [0x05, 0x0B].map(LiveTelemetryTestDefinitions.request)
        case 2:
            return high + [0x0A, 0x0E].map(LiveTelemetryTestDefinitions.request)
        case 3:
            return high + [0x05, 0x0A].map(LiveTelemetryTestDefinitions.request)
        case 4:
            return high + [0x0E, 0x05].map(LiveTelemetryTestDefinitions.request)
        default:
            return high + [0x0A, 0x0B].map(LiveTelemetryTestDefinitions.request)
        }
    }

    /// ポーリング階層を指定した Service 01 テスト定義を生成します。
    ///
    /// 責務: `.low` 等の階層検証用テスト定義を返します。
    private func makeDefinition(pid: UInt8, tier: OBDPIDPollingTier) -> OBDPIDDefinition {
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
