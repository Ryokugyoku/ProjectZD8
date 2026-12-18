import Foundation
import XCTest
@testable import ProjectZD8

/// 後処理における走行環境気象取得ステップ(`.drivingEnvironmentFetch`)の条件・順序・中断・再予約を検証します。
@MainActor
final class RunPostSessionProcessingUseCaseDrivingEnvironmentTests: XCTestCase {
    private typealias Fixture = RunPostSessionProcessingUseCaseFixture
    private let weatherFailure = NSError(domain: "DrivingEnvironmentTestDomain", code: 44)

    /// 責務: 自動気象取得がオンのとき upload → locationTrackUpload → drivingEnvironmentFetch → eviction の順で実行することを確かめます。
    func testAutomaticWeatherFetchOnRunsStepInOrderAndCompletesWithoutReschedule() async {
        let fixture = Fixture()
        fixture.automaticWeatherFetchEnabled = true

        let outcome = await fixture.run()

        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(fixture.stepCalls, [
            .init(step: .upload, accountIdentifier: "account-1"),
            .init(step: .locationTrackUpload, accountIdentifier: "account-1"),
            .init(step: .drivingEnvironmentFetch, accountIdentifier: "account-1"),
            .init(step: .eviction, accountIdentifier: "account-1")
        ])
        XCTAssertEqual(fixture.diagnostics.processingEvents, [
            .started,
            .stepSucceeded(.upload),
            .stepSucceeded(.locationTrackUpload),
            .stepSucceeded(.drivingEnvironmentFetch),
            .stepSucceeded(.eviction),
            .finished(.completed)
        ])
        XCTAssertEqual(fixture.scheduler.requiresNetworkConnectivityRequests, [])
    }

    /// 責務: 自動アップロードがオフでも自動気象取得がオンなら走行環境取得と整理を実行することを確かめます。
    func testAutomaticUploadOffStillRunsDrivingEnvironmentFetchWhenWeatherFetchOn() async {
        let fixture = Fixture()
        fixture.automaticUploadEnabled = false
        fixture.automaticWeatherFetchEnabled = true

        let outcome = await fixture.run()

        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(fixture.calledSteps, [.drivingEnvironmentFetch, .eviction])
        XCTAssertEqual(fixture.diagnostics.processingEvents, [
            .started,
            .stepSkippedForAutomaticUploadOff(.upload),
            .stepSkippedForAutomaticUploadOff(.locationTrackUpload),
            .stepSucceeded(.drivingEnvironmentFetch),
            .stepSucceeded(.eviction),
            .finished(.completed)
        ])
    }

    /// 責務: 自動気象取得がオフならステップを呼ばず省略診断を記録することを確かめます。
    func testAutomaticWeatherFetchOffSkipsStepAndRecordsDiagnostic() async {
        let fixture = Fixture()
        fixture.automaticWeatherFetchEnabled = false

        let outcome = await fixture.run()

        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(fixture.calledSteps, [.upload, .locationTrackUpload, .eviction])
        XCTAssertTrue(
            fixture.diagnostics.processingEvents.contains(.stepSkippedForAutomaticWeatherFetchOff(.drivingEnvironmentFetch))
        )
    }

    /// 責務: 軌跡アップロード後に記録が始まった場合、気象取得と整理を呼ばず記録中で持ち越し・ネットワーク条件付き再予約することを確かめます。
    func testRecordingStartedBeforeDrivingEnvironmentFetchDefersAndReschedules() async {
        let fixture = Fixture()
        fixture.automaticUploadEnabled = true
        fixture.automaticWeatherFetchEnabled = true
        fixture.duringLocationTrackUpload = { fixture.isRecordingActive = true }

        let outcome = await fixture.run()

        XCTAssertEqual(outcome, .deferredForActiveRecording)
        XCTAssertEqual(fixture.calledSteps, [.upload, .locationTrackUpload])
        XCTAssertEqual(fixture.scheduler.requiresNetworkConnectivityRequests, [true])
    }

    /// 責務: 自動アップロードオフ・自動気象取得オンで失敗または中断した場合、ネットワーク条件付き(`true`)で再予約することを確かめます。
    func testFailureAndInterruptionRescheduleWithNetworkWhenWeatherFetchEnabled() async {
        let failFixture = Fixture()
        failFixture.automaticUploadEnabled = false
        failFixture.automaticWeatherFetchEnabled = true
        failFixture.drivingEnvironmentFetchError = weatherFailure

        let failOutcome = await failFixture.run()

        XCTAssertEqual(failOutcome, .stepsFailed([.drivingEnvironmentFetch]))
        XCTAssertEqual(failFixture.calledSteps, [.drivingEnvironmentFetch, .eviction])
        XCTAssertEqual(failFixture.scheduler.requiresNetworkConnectivityRequests, [true])
        XCTAssertEqual(failFixture.diagnostics.processingEvents, [
            .started,
            .stepSkippedForAutomaticUploadOff(.upload),
            .stepSkippedForAutomaticUploadOff(.locationTrackUpload),
            .stepFailed(.drivingEnvironmentFetch, domain: "DrivingEnvironmentTestDomain", code: 44),
            .stepSucceeded(.eviction),
            .finished(.stepsFailed([.drivingEnvironmentFetch]))
        ])

        let cancelFixture = Fixture()
        cancelFixture.automaticUploadEnabled = false
        cancelFixture.automaticWeatherFetchEnabled = true
        cancelFixture.duringDrivingEnvironmentFetch = { Fixture.cancelCurrentTask() }

        let cancelOutcome = await cancelFixture.run()

        XCTAssertEqual(cancelOutcome, .interruptedByExpiration)
        XCTAssertEqual(cancelFixture.calledSteps, [.drivingEnvironmentFetch])
        XCTAssertEqual(cancelFixture.scheduler.requiresNetworkConnectivityRequests, [true])
    }

    /// 責務: 走行環境取得が `CancellationError` を投げた場合は整理を実行せず期限切れ中断として扱い、再予約することを確かめます。
    func testDrivingEnvironmentFetchThrowingCancellationErrorInterruptsBeforeEviction() async {
        let fixture = Fixture()
        fixture.automaticUploadEnabled = false
        fixture.automaticWeatherFetchEnabled = true
        fixture.drivingEnvironmentFetchError = CancellationError()

        let outcome = await fixture.run()

        XCTAssertEqual(outcome, .interruptedByExpiration)
        XCTAssertEqual(fixture.calledSteps, [.drivingEnvironmentFetch])
        XCTAssertEqual(fixture.scheduler.requiresNetworkConnectivityRequests, [true])
        XCTAssertEqual(fixture.diagnostics.processingEvents, [
            .started,
            .stepSkippedForAutomaticUploadOff(.upload),
            .stepSkippedForAutomaticUploadOff(.locationTrackUpload),
            .interruptedByExpiration,
            .finished(.interruptedByExpiration)
        ])
    }

    /// 責務: `requiresAutomaticWeatherFetch` が `.drivingEnvironmentFetch` のみ `true` であることを確かめます。
    func testRequiresAutomaticWeatherFetchPerStep() {
        XCTAssertFalse(PostSessionProcessingStep.upload.requiresAutomaticWeatherFetch)
        XCTAssertFalse(PostSessionProcessingStep.locationTrackUpload.requiresAutomaticWeatherFetch)
        XCTAssertTrue(PostSessionProcessingStep.drivingEnvironmentFetch.requiresAutomaticWeatherFetch)
        XCTAssertFalse(PostSessionProcessingStep.eviction.requiresAutomaticWeatherFetch)
    }
}
