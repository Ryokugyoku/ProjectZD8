import XCTest
import ZD8Domain
@testable import ProjectZD8

/// 表示状態からパネルのバナー・値の表示・再試行・応答 PID 数・空判定を決める規則を検証します。
@MainActor
final class LiveTelemetryPanelContentTests: XCTestCase {
    private typealias Fixture = LiveTelemetryPanelTestFixture

    private let allPhases: [LiveTelemetryState.Phase] = [.idle, .reading, .loaded, .paused, .stopping, .failed]
    private let connectedPhases: Set<LiveTelemetryState.Phase> = [.reading, .loaded, .paused, .stopping]
    private let samples = [Fixture.sample(pid: 0x0C), Fixture.sample(pid: 0x05)]

    /// 値は接続中の4フェーズでサンプルがある時だけ出し、待機・失敗では古い値を出しません。
    ///
    /// 責務: 6フェーズについて非空サンプルでの `showsSamples` を確かめます。
    func testShowsSamplesOnlyWhileConnected() {
        for phase in allPhases {
            let content = LiveTelemetryPanelContent(state: Fixture.state(phase: phase, samples: samples))

            XCTAssertEqual(content.showsSamples, connectedPhases.contains(phase), "\(phase)")
        }
    }

    /// 接続中でもサンプルが空なら値を出しません。
    ///
    /// 責務: 接続中の4フェーズで空サンプルの `showsSamples` を確かめます。
    func testHidesSamplesWhenEmpty() {
        for phase in connectedPhases {
            XCTAssertFalse(LiveTelemetryPanelContent(state: Fixture.state(phase: phase)).showsSamples, "\(phase)")
        }
    }

    /// 失敗で接続先と車両の両方がある時だけ再試行を出します。
    ///
    /// 責務: failed で両方ありの `showsRetry` を確かめます。
    func testShowsRetryWhenFailedWithEndpointAndVehicle() {
        let state = Fixture.state(phase: .failed, endpoint: Fixture.endpoint, vehicle: Fixture.registeredVehicle)

        XCTAssertTrue(LiveTelemetryPanelContent(state: state).showsRetry)
    }

    /// 未登録の車両でも、車両の文脈があれば再試行できます。
    ///
    /// 責務: vehicle が `.unregistered` の時も非 nil として扱うことを確かめます。
    func testShowsRetryWithUnregisteredVehicle() {
        let state = Fixture.state(phase: .failed, endpoint: Fixture.endpoint, vehicle: .unregistered)

        XCTAssertTrue(LiveTelemetryPanelContent(state: state).showsRetry)
    }

    /// 失敗でも接続先か車両の片方が欠けていれば再試行を出しません。
    ///
    /// 責務: endpoint 欠け・vehicle 欠け・両方欠けの `showsRetry` を確かめます。
    func testHidesRetryWhenEndpointOrVehicleMissing() {
        let states = [
            Fixture.state(phase: .failed, vehicle: Fixture.registeredVehicle),
            Fixture.state(phase: .failed, endpoint: Fixture.endpoint),
            Fixture.state(phase: .failed)
        ]
        for state in states {
            XCTAssertFalse(LiveTelemetryPanelContent(state: state).showsRetry, "\(state)")
        }
    }

    /// 失敗以外のフェーズでは、接続先と車両があっても再試行を出しません。
    ///
    /// 責務: failed 以外の5フェーズで `showsRetry` が偽であることを確かめます。
    func testHidesRetryOutsideFailed() {
        for phase in allPhases where phase != .failed {
            let state = Fixture.state(phase: phase, endpoint: Fixture.endpoint, vehicle: Fixture.registeredVehicle)

            XCTAssertFalse(LiveTelemetryPanelContent(state: state).showsRetry, "\(phase)")
        }
    }

    /// 応答 PID 数は接続中で1以上の時だけ値を持ちます。
    ///
    /// 責務: 6フェーズについて1件の時の `respondingPIDCount` を確かめます。
    func testRespondingPIDCountOnlyWhileConnected() {
        for phase in allPhases {
            let content = LiveTelemetryPanelContent(state: Fixture.state(phase: phase, supportedPIDCount: 1))

            XCTAssertEqual(content.respondingPIDCount, connectedPhases.contains(phase) ? 1 : nil, "\(phase)")
        }
    }

    /// 接続中でも応答 PID 数が0なら値を持ちません。
    ///
    /// 責務: 0件の境界を確かめます。
    func testRespondingPIDCountIsNilWhenZero() {
        XCTAssertNil(LiveTelemetryPanelContent(state: Fixture.state(phase: .loaded, supportedPIDCount: 0)).respondingPIDCount)
        XCTAssertEqual(LiveTelemetryPanelContent(state: Fixture.state(phase: .loaded, supportedPIDCount: 42)).respondingPIDCount, 42)
    }

    /// バナーは表示状態から作った状態バナーで、無い時は nil です。
    ///
    /// 責務: `banner` の有無と中身を確かめます。
    func testBannerFollowsState() {
        let reading = LiveTelemetryPanelContent(state: Fixture.state(phase: .reading))

        XCTAssertEqual(reading.banner?.key, "telemetry.status.reading")
        XCTAssertNil(LiveTelemetryPanelContent(state: Fixture.state(phase: .idle)).banner)
    }

    /// 分類はサンプルから作った分類で、主要6値などをそのまま持ちます。
    ///
    /// 責務: `groups` が表示状態のサンプルから作られることを確かめます。
    func testGroupsAreBuiltFromSamples() {
        let content = LiveTelemetryPanelContent(state: Fixture.state(phase: .loaded, samples: samples))

        XCTAssertEqual(content.groups, LiveTelemetrySampleGroups(samples: samples))
        XCTAssertEqual(content.groups.primarySamples, samples)
    }

    /// バナー・値・再試行のどれも無い時だけ空です。
    ///
    /// 責務: 待機中で何も無い時と、古い値だけが残る時に空となることを確かめます。
    func testIsEmptyWhenNothingToShow() {
        XCTAssertTrue(LiveTelemetryPanelContent(state: Fixture.state(phase: .idle)).isEmpty)
        XCTAssertTrue(LiveTelemetryPanelContent(state: Fixture.state(phase: .idle, samples: samples)).isEmpty)
        XCTAssertTrue(LiveTelemetryPanelContent(state: Fixture.state(phase: .paused)).isEmpty)
    }

    /// バナー・値・再試行のどれか1つでもあれば空ではありません。
    ///
    /// 責務: バナーだけ・値だけ・再試行ありの各組み合わせで空でないことを確かめます。
    func testIsNotEmptyWhenAnythingToShow() {
        let bannerOnly = Fixture.state(phase: .idle, failureKey: "telemetry.disconnected.test")
        let samplesOnly = Fixture.state(phase: .paused, samples: samples)
        let retry = Fixture.state(phase: .failed, endpoint: Fixture.endpoint, vehicle: Fixture.registeredVehicle)

        XCTAssertFalse(LiveTelemetryPanelContent(state: bannerOnly).isEmpty)
        XCTAssertFalse(LiveTelemetryPanelContent(state: samplesOnly).isEmpty)
        XCTAssertFalse(LiveTelemetryPanelContent(state: retry).isEmpty)
    }

    /// `emphasis(for:)` はインスタンスメソッド・静的メソッドともに `LiveTelemetrySampleEmphasis` に委譲します。
    ///
    /// 責務: 通常値と注意値双方で `emphasis(for:)` の判定一致を確かめます。
    func testEmphasisDelegatesToSampleEmphasisPolicy() {
        let content = LiveTelemetryPanelContent(state: Fixture.state(phase: .loaded))
        let normalCoolant = Fixture.sample(pid: 0x05, value: 90.0)
        let cautionCoolant = Fixture.sample(pid: 0x05, value: 105.0)
        let lowVoltage = Fixture.sample(pid: 0x42, value: 11.7)

        XCTAssertEqual(content.emphasis(for: normalCoolant), .normal)
        XCTAssertEqual(content.emphasis(for: cautionCoolant), .caution)
        XCTAssertEqual(content.emphasis(for: lowVoltage), .caution)
        XCTAssertEqual(LiveTelemetryPanelContent.emphasis(for: normalCoolant), .normal)
        XCTAssertEqual(LiveTelemetryPanelContent.emphasis(for: cautionCoolant), .caution)
    }

    /// `cautionCount` は値を表示している間のみ注意件数を数え、非表示時は 0 を返します。
    ///
    /// 責務: 車種専用 PID（`21 17`）を含む注意サンプル数と、`idle`/`failed`/空サンプル時の 0 戻りを確かめます。
    func testCautionCountCountsOnlyWhileSamplesAreShown() {
        let mixedSamples = [
            Fixture.sample(pid: 0x0C, value: 6_500.0),
            Fixture.sample(pid: 0x05, value: 95.0),
            Fixture.sample(pid: 0x42, value: 11.5),
            Fixture.sample(pid: 0x17, service: 0x21, value: 120.0, modelCode: "ZD8")
        ]

        for phase in connectedPhases {
            let content = LiveTelemetryPanelContent(state: Fixture.state(phase: phase, samples: mixedSamples))
            XCTAssertEqual(content.cautionCount, 3, "\(phase)")
        }
        for phase in [LiveTelemetryState.Phase.idle, .failed] {
            let content = LiveTelemetryPanelContent(state: Fixture.state(phase: phase, samples: mixedSamples))
            XCTAssertEqual(content.cautionCount, 0, "\(phase)")
        }
        XCTAssertEqual(LiveTelemetryPanelContent(state: Fixture.state(phase: .loaded, samples: [])).cautionCount, 0)
    }

    /// 応答 PID 数・状態バナー・サンプル表示の整合性をフェーズ横断で確認します。
    ///
    /// 責務: `reading`/`loaded`/`paused`/`failed` でのバナーキーと応答件数・表示可否の組を確かめます。
    func testBannerAndRespondingPIDCountAlignWithPhase() {
        let loaded = LiveTelemetryPanelContent(
            state: Fixture.state(phase: .loaded, samples: samples, supportedPIDCount: 18)
        )
        XCTAssertEqual(loaded.banner?.key, "telemetry.status.polling")
        XCTAssertEqual(loaded.banner?.tone, .healthy)
        XCTAssertEqual(loaded.banner?.showsProgress, false)
        XCTAssertTrue(loaded.showsSamples)
        XCTAssertEqual(loaded.respondingPIDCount, 18)

        let paused = LiveTelemetryPanelContent(
            state: Fixture.state(
                phase: .paused,
                samples: samples,
                pauseStatus: LiveTelemetryPauseStatus(.paused(cause: .linkLost)),
                supportedPIDCount: 18
            )
        )
        XCTAssertEqual(paused.banner?.key, "telemetry.status.paused.link_lost")
        XCTAssertTrue(paused.showsSamples)
        XCTAssertEqual(paused.respondingPIDCount, 18)

        let failed = LiveTelemetryPanelContent(
            state: Fixture.state(phase: .failed, samples: samples, failureKey: "telemetry.failed", supportedPIDCount: 18)
        )
        XCTAssertEqual(failed.banner?.key, "telemetry.failed")
        XCTAssertFalse(failed.showsSamples)
        XCTAssertNil(failed.respondingPIDCount)
    }

    /// `showsExperimentalPIDs` の真偽に応じて `.experimental` サンプルの表示可否が切り替わることを検証します。
    ///
    /// 責務: 既定（`false`）では実験サンプルのみ時に `showsSamples == false` となり、`true` で表示されることを確認します。
    func testShowsExperimentalPIDsControlsExperimentalSampleVisibility() {
        let experimental = OBDPIDSample(
            request: OBDPIDRequest(service: 0x22, pid: 0x10CB, header: 0x7A3),
            nameKey: "obd.pid.zd8.22.10CB.name",
            value: 42,
            unit: "raw",
            vehicleModelCode: "ZD8",
            category: .drivetrain,
            verificationStatus: .experimental,
            rawPayload: [0x2A],
            observedAt: Fixture.observedAt
        )
        let stateOnlyExp = Fixture.state(phase: .loaded, samples: [experimental], supportedPIDCount: 1)
        let defaultContent = LiveTelemetryPanelContent(state: stateOnlyExp)
        XCTAssertFalse(defaultContent.showsExperimentalPIDs)
        XCTAssertFalse(defaultContent.showsSamples)
        XCTAssertTrue(defaultContent.groups.samples.isEmpty)

        let enabledContent = LiveTelemetryPanelContent(state: stateOnlyExp, showsExperimentalPIDs: true)
        XCTAssertTrue(enabledContent.showsExperimentalPIDs)
        XCTAssertTrue(enabledContent.showsSamples)
        XCTAssertEqual(enabledContent.groups.samples, [experimental])
        XCTAssertEqual(enabledContent.groups.experimentalSamples, [experimental])
        XCTAssertEqual(enabledContent.groups.samples(in: .drivetrain), [experimental])
        XCTAssertTrue(enabledContent.groups.primarySamples.isEmpty)
    }
}
