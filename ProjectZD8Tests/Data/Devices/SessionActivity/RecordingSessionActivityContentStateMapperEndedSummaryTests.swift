import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RecordingSessionActivityContentStateMapper` の終了表示(`endedSummary`)の変換を確認します。
@MainActor
final class RecordingSessionActivityContentStateMapperEndedSummaryTests: XCTestCase {
    private let startedAt = Date(timeIntervalSince1970: 1_000)

    private func recording() -> RecordingSessionActivityContent {
        RecordingSessionActivityContent(
            input: RecordingSessionActivityTestSupport.input(.loaded),
            vehicleName: "BRZ", startedAt: startedAt, vehiclePhotoFileName: nil
        )
    }

    private func ended(_ tracker: RecordingSessionActivityMaximumTracker, endedAt: TimeInterval) -> RecordingSessionActivityContent {
        RecordingSessionActivityContent(
            endedInput: RecordingSessionActivityTestSupport.input(.idle),
            vehicleName: "BRZ", startedAt: startedAt, endedAt: Date(timeIntervalSince1970: endedAt),
            maximums: tracker.maximums, vehiclePhotoFileName: nil
        )
    }

    /// 責務: 記録中の内容では `endedSummary` が nil で、JSON にキーが出ないことを確認します。
    func testRecordingContentHasNoEndedSummary() throws {
        let state = RecordingSessionActivityContentStateMapper().contentState(from: recording())
        XCTAssertNil(state.endedSummary)
        XCTAssertFalse(state.isEnded)
        let json = try String(decoding: JSONEncoder().encode(state), as: UTF8.self)
        XCTAssertFalse(json.contains("endedSummary"), json)
    }

    /// 責務: 終了内容では走行秒数と3つの最大値(値あり・unavailable)が写ることを確認します。
    func testEndedContentMapsDurationAndMaximums() {
        var tracker = RecordingSessionActivityMaximumTracker()
        tracker.record([
            RecordingSessionActivityTestSupport.sample(RecordingSessionActivityContent.vehicleSpeedRequest, value: 88),
            RecordingSessionActivityTestSupport.sample(RecordingSessionActivityContent.engineSpeedRequest, value: 6100)
        ])
        let state = RecordingSessionActivityContentStateMapper().contentState(from: ended(tracker, endedAt: 1_450))
        XCTAssertTrue(state.isEnded)
        XCTAssertEqual(state.endedSummary?.drivingSeconds, 450)
        XCTAssertEqual(state.endedSummary?.maximumVehicleSpeed, .value(88))
        XCTAssertEqual(state.endedSummary?.maximumEngineSpeed, .value(6100))
        XCTAssertEqual(state.endedSummary?.maximumThrottlePosition, .unavailable)
    }

    /// 責務: 終了表示を含む `ContentState` が JSON で往復しても保たれることを確認します。
    func testEndedSummarySurvivesJSONRoundTrip() throws {
        let state = RecordingSessionActivityContentStateMapper().contentState(
            from: ended(RecordingSessionActivityMaximumTracker(), endedAt: 1_060)
        )
        let decoded = try JSONDecoder().decode(
            RecordingSessionActivityAttributes.ContentState.self, from: JSONEncoder().encode(state)
        )
        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.endedSummary?.drivingSeconds, 60)
    }

    /// 責務: 負荷注意キーあり/なしの両方が `Attributes.EndedSummary.pollingLoadNoticeKey` へ正確に写像されることを確認します。
    func testEndedSummaryMapsPollingLoadNoticeKey() {
        let degraded = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 200, completedBatchCount: 20, averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5, hasExtendedHeaderPID: true,
            activePIDCount: 25, highFrequencyPIDCount: 8, isRateDegradedOrHighLoad: true
        )
        let normal = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 200, completedBatchCount: 200, averageRoundDurationSeconds: 1.0,
            effectiveStandardHighRateHz: 1.0, hasExtendedHeaderPID: false,
            activePIDCount: 10, highFrequencyPIDCount: 4, isRateDegradedOrHighLoad: false
        )

        let mapper = RecordingSessionActivityContentStateMapper()
        let degradedContent = RecordingSessionActivityContent(
            endedInput: RecordingSessionActivityInput(phase: .idle, acquisitionLoadSummary: degraded),
            vehicleName: "BRZ", startedAt: startedAt, endedAt: Date(timeIntervalSince1970: 1_200),
            maximums: RecordingSessionActivityMaximumTracker().maximums, vehiclePhotoFileName: nil
        )
        let normalContent = RecordingSessionActivityContent(
            endedInput: RecordingSessionActivityInput(phase: .idle, acquisitionLoadSummary: normal),
            vehicleName: "BRZ", startedAt: startedAt, endedAt: Date(timeIntervalSince1970: 1_200),
            maximums: RecordingSessionActivityMaximumTracker().maximums, vehiclePhotoFileName: nil
        )

        XCTAssertEqual(
            mapper.contentState(from: degradedContent).endedSummary?.pollingLoadNoticeKey,
            "live_activity.session.ended.polling_load_notice"
        )
        XCTAssertNil(mapper.contentState(from: normalContent).endedSummary?.pollingLoadNoticeKey)
    }
}
