import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LiveTelemetrySamplePresentationSupport` の距離抽出・表示順整列・表示リセット・準備失敗変換を検証します。
@MainActor
final class LiveTelemetrySamplePresentationSupportTests: XCTestCase {
    private enum StubError: Error {
        case unknown
    }

    private func makeSample(service: UInt8, pid: UInt8, value: Double, modelCode: String? = nil) -> OBDPIDSample {
        OBDPIDSample(
            request: OBDPIDRequest(service: service, pid: UInt16(pid)),
            nameKey: "pid.\(service).\(pid)",
            value: value,
            unit: "km",
            vehicleModelCode: modelCode,
            observedAt: Date(timeIntervalSince1970: 100)
        )
    }

    /// 累積距離の抽出が `21:02` > `01:A6` > `01:31` > `nil` の優先順位で動作することを検証します。
    ///
    /// 責務: 複数距離 PID が混在しても最高優先度の定義元が選ばれることを確認します。
    func testDistanceObservationPriority() {
        let s31 = makeSample(service: 0x01, pid: 0x31, value: 120)
        let sa6 = makeSample(service: 0x01, pid: 0xA6, value: 240)
        let s2102 = makeSample(service: 0x21, pid: 0x02, value: 360, modelCode: "ZD8")
        let unrelated = makeSample(service: 0x01, pid: 0x0C, value: 1500)

        XCTAssertNil(LiveTelemetrySamplePresentationSupport.distanceObservation(from: [unrelated]))

        let from31 = LiveTelemetrySamplePresentationSupport.distanceObservation(from: [unrelated, s31])
        XCTAssertEqual(from31?.source, .distanceSinceCodesCleared)
        XCTAssertEqual(from31?.kilometers, 120)

        let fromA6 = LiveTelemetrySamplePresentationSupport.distanceObservation(from: [s31, sa6])
        XCTAssertEqual(fromA6?.source, .odometer)
        XCTAssertEqual(fromA6?.kilometers, 240)

        let from2102 = LiveTelemetrySamplePresentationSupport.distanceObservation(from: [s31, sa6, s2102])
        XCTAssertEqual(from2102?.source, .vehicleSpecificOdometer)
        XCTAssertEqual(from2102?.kilometers, 360)
        XCTAssertEqual(from2102?.vehicleModelCode, "ZD8")
    }

    /// `ordered` がポリシー順でサンプルを並べ替え、定義外サンプルを末尾へ送ることを検証します。
    ///
    /// 責務: 高優先 PID が先頭に並び、表示順が安定することを確認します。
    func testOrderedSortsSamplesByPollingPolicyOrder() {
        let defLow = LiveTelemetryTestDefinitions.standard(0x05)
        let defHigh = LiveTelemetryTestDefinitions.standard(0x0C)
        let policy = OBDPIDPollingPolicy()
        let sampleLow = makeSample(service: 0x01, pid: 0x05, value: 80)
        let sampleHigh = makeSample(service: 0x01, pid: 0x0C, value: 3000)
        let unknown = makeSample(service: 0x01, pid: 0x99, value: 1)

        let ordered = LiveTelemetrySamplePresentationSupport.ordered(
            [unknown, sampleLow, sampleHigh],
            supportedDefinitions: [defLow, defHigh],
            pollingPolicy: policy
        )
        let expectedFirst = policy.definitionsToPoll(from: [defLow, defHigh], tick: 0).first.map {
            OBDPIDRequest(service: $0.service, pid: $0.pid)
        }
        XCTAssertEqual(ordered.first?.request, expectedFirst)
        XCTAssertEqual(ordered.last?.request, unknown.request)
    }

    /// `ordered` が `tick == 0` のティアおよびECUヘッダー順整列に沿ってサンプルを並べることを検証します。
    ///
    /// 責務: `.high` → `.normal` → `.low` の各ティア内で `(header ?? 0, responseHeader ?? 0, service, pid)` 順となることを確認します。
    func testOrderedFollowsTickZeroHeaderSortWithinTiers() {
        let stdNormal = LiveTelemetryTestDefinitions.standard(0x05)
        let ecu7E0Normal = OBDPIDDefinition(
            service: 0x22, pid: 0x0010, header: 0x7E0, responseHeader: 0x7E8,
            nameKey: "pid.7e0", requiredByteCount: 1, formula: "A", unit: "u",
            minimumValue: nil, maximumValue: nil, pollingTier: .normal, sourceURI: "test://7e0", revision: 1
        )
        let ecu7A2Normal = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7A2, responseHeader: 0x7AA,
            nameKey: "pid.7a2", requiredByteCount: 1, formula: "A", unit: "u",
            minimumValue: nil, maximumValue: nil, pollingTier: .normal, sourceURI: "test://7a2", revision: 1
        )
        let stdHigh = LiveTelemetryTestDefinitions.standard(0x0C)
        let defs = [ecu7E0Normal, stdNormal, ecu7A2Normal, stdHigh]

        let samples = [
            OBDPIDSample(request: ecu7E0Normal.request, nameKey: "7e0", value: 1, unit: "u", observedAt: Date(timeIntervalSince1970: 100)),
            OBDPIDSample(request: ecu7A2Normal.request, nameKey: "7a2", value: 2, unit: "u", observedAt: Date(timeIntervalSince1970: 100)),
            OBDPIDSample(request: stdNormal.request, nameKey: "std", value: 3, unit: "u", observedAt: Date(timeIntervalSince1970: 100)),
            OBDPIDSample(request: stdHigh.request, nameKey: "high", value: 4, unit: "u", observedAt: Date(timeIntervalSince1970: 100))
        ]

        let ordered = LiveTelemetrySamplePresentationSupport.ordered(
            samples,
            supportedDefinitions: defs,
            pollingPolicy: OBDPIDPollingPolicy()
        )
        XCTAssertEqual(
            ordered.map(\.request),
            [stdHigh.request, stdNormal.request, ecu7A2Normal.request, ecu7E0Normal.request]
        )
    }

    /// `resetDisplayMetrics` が `clearConnectionContext` の真偽に応じて表示メトリクスまたは接続コンテキスト全体を初期化することを検証します。
    ///
    /// 責務: 車両更新再起動（`false`）とサインアウト（`true`）の双方で残留表示が消去されることを確認します。
    func testResetDisplayMetricsWithAndWithoutConnectionContextClear() {
        var state = LiveTelemetryState()
        state.phase = .reading
        state.endpoint = LiveTelemetryTestDefinitions.endpoint
        state.vehicle = .unregistered
        state.failureKey = "some.error"
        state.pauseStatus = LiveTelemetryPauseStatus(.paused(cause: .linkLost))
        state.samples = [makeSample(service: 0x01, pid: 0x0C, value: 1000)]
        state.supportedPIDCount = 5
        state.receivedResponseCount = 10

        LiveTelemetrySamplePresentationSupport.resetDisplayMetrics(in: &state, clearConnectionContext: false)
        XCTAssertNil(state.failureKey)
        XCTAssertNil(state.pauseStatus)
        XCTAssertTrue(state.samples.isEmpty)
        XCTAssertEqual(state.supportedPIDCount, 0)
        XCTAssertEqual(state.receivedResponseCount, 0)
        XCTAssertEqual(state.phase, .reading)
        XCTAssertEqual(state.endpoint, LiveTelemetryTestDefinitions.endpoint)
        XCTAssertEqual(state.vehicle, .unregistered)

        LiveTelemetrySamplePresentationSupport.resetDisplayMetrics(in: &state, clearConnectionContext: true)
        XCTAssertEqual(state.phase, .idle)
        XCTAssertNil(state.endpoint)
        XCTAssertNil(state.vehicle)
        XCTAssertNil(state.adapterProbeEvidence)
    }

    /// `preparationFailureOutcome` が全エラー種別を適切な表示段階・キー・終了理由へ変換することを検証します。
    ///
    /// 責務: 6 つのエラー分岐すべてが仕様通りのタプルへ写像されることを確認します。
    func testPreparationFailureOutcomeCoversAllErrorBranches() {
        let cases: [(Error, LiveTelemetryState.Phase, String, ConnectionSessionEndReason)] = [
            (OBDPIDTelemetryError.definitionCatalogUnavailable, .failed, "telemetry.error.pid_catalog_unavailable", .acquisitionFailed),
            (OBDPIDTelemetryError.onlyExperimentalPIDsSelectable, .failed, "telemetry.error.only_experimental_pids_selectable", .acquisitionFailed),
            (OBDPIDTelemetryError.unavailable, .failed, "telemetry.error.unavailable", .acquisitionFailed),
            (OBDPIDTelemetryError.noVehicleResponse, .idle, "telemetry.disconnected.no_response", .vehicleNoResponse),
            (OBDPIDTelemetryError.connectionLost, .idle, "telemetry.disconnected.connection_lost", .connectionLost),
            (StubError.unknown, .failed, "telemetry.error.read_failed", .acquisitionFailed)
        ]

        for (error, expectedPhase, expectedKey, expectedReason) in cases {
            let outcome = LiveTelemetrySamplePresentationSupport.preparationFailureOutcome(for: error)
            XCTAssertEqual(outcome.phase, expectedPhase, "\(error)")
            XCTAssertEqual(outcome.failureKey, expectedKey, "\(error)")
            XCTAssertEqual(outcome.endReason, expectedReason, "\(error)")
        }
    }
}
