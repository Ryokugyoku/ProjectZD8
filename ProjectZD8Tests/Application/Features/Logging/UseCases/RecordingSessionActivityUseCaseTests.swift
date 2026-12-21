import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RecordingSessionActivityUseCase` の開始・前面復帰・システムによる終了のテストです。
@MainActor
final class RecordingSessionActivityUseCaseTests: XCTestCase {
    /// 責務: 前面で記録が始まると表示を1回開始することを確認します。
    func testRecordingStartedInForegroundStartsActivity() async {
        let harness = RecordingSessionActivityUseCaseHarness()
        await harness.send(harness.state(.loaded, speed: 10))
        XCTAssertEqual(harness.activity.startedContents.count, 1)
        XCTAssertTrue(harness.activity.isPresenting)
    }

    /// 責務: バックグラウンドで始まった記録は開始せず、次の前面復帰で開始することを確認します。
    func testRecordingStartedInBackgroundStartsOnNextForeground() async {
        let harness = RecordingSessionActivityUseCaseHarness()
        harness.foreground = false
        await harness.send(harness.state(.loaded, speed: 10))
        XCTAssertEqual(harness.activity.startedContents.count, 0)
        harness.foreground = true
        await harness.enterForeground()
        XCTAssertEqual(harness.activity.startedContents.count, 1)
    }

    /// 責務: 表示が出ている間の前面復帰は二重に開始しないことを確認します。
    func testForegroundWhilePresentingDoesNotStartTwice() async {
        let harness = RecordingSessionActivityUseCaseHarness()
        await harness.send(harness.state(.loaded, speed: 10))
        await harness.enterForeground()
        await harness.enterForeground()
        XCTAssertEqual(harness.activity.startedContents.count, 1)
    }

    /// 責務: 記録していないときの前面復帰は何も開始しないことを確認します。
    func testForegroundWithoutRecordingStartsNothing() async {
        let harness = RecordingSessionActivityUseCaseHarness()
        await harness.enterForeground()
        XCTAssertEqual(harness.activity.startedContents.count, 0)
    }

    /// 責務: システムが表示を終了しても記録は続き、次の前面復帰で再表示することを確認します。
    func testSystemDismissalKeepsRecordingAndRestartsOnForeground() async {
        let harness = RecordingSessionActivityUseCaseHarness()
        await harness.send(harness.state(.loaded, speed: 10))
        harness.activity.simulateSystemDismissal()
        harness.currentDate = harness.currentDate.addingTimeInterval(10)
        await harness.send(harness.state(.loaded, speed: 50))
        XCTAssertEqual(harness.activity.updatedContents.count, 0)
        XCTAssertEqual(harness.activity.endedContents.count, 0)
        XCTAssertTrue(harness.diagnostics.failedOperations.isEmpty)
        await harness.enterForeground()
        XCTAssertEqual(harness.activity.startedContents.count, 2)
        XCTAssertEqual(harness.activity.startedContents[1].vehicleSpeed, .value(50))
    }

    /// 責務: 一時的な開始失敗後は前面下で最短5秒間隔・1回まで自動再試行し、連続失敗時は次回の前面復帰まで待機することを確認します。
    func testTransientStartFailureRetriesAfterMinimumIntervalOncePerForegroundStay() async {
        let harness = RecordingSessionActivityUseCaseHarness()
        harness.activity.startError = RecordingSessionActivityTestError(label: "bg-blocked")
        await harness.send(harness.state(.loaded, speed: 10))
        XCTAssertEqual(harness.activity.startedContents.count, 1)

        // 4.999秒経過時点の状態変化ではスロットリングにより再試行しない
        harness.monotonicClock.advance(byNanoseconds: 4_999_999_999)
        await harness.send(harness.state(.loaded, speed: 20))
        XCTAssertEqual(harness.activity.startedContents.count, 1)

        // 5秒経過後に1回自動再試行し、これも失敗すると同前面滞在中は以後再試行しない
        harness.monotonicClock.advance(byNanoseconds: 1)
        await harness.send(harness.state(.loaded, speed: 30))
        XCTAssertEqual(harness.activity.startedContents.count, 2)

        harness.monotonicClock.advance(byNanoseconds: 10_000_000_000)
        await harness.send(harness.state(.loaded, speed: 40))
        XCTAssertEqual(harness.activity.startedContents.count, 2)

        // 次回の前面復帰でカウントがリセットされ再試行成功する
        harness.activity.startError = nil
        await harness.enterForeground()
        XCTAssertEqual(harness.activity.startedContents.count, 3)
        XCTAssertTrue(harness.activity.isPresenting)
    }

    /// 責務: 許可不足(`.notAuthorized`)での開始失敗時は前面下の状態変化で自動再試行せず、前面復帰時のみ再試行することを確認します。
    func testNotAuthorizedStartFailureDoesNotAutoRetryOnInputChange() async {
        let harness = RecordingSessionActivityUseCaseHarness()
        harness.activity.startError = SessionActivityPortError.notAuthorized
        await harness.send(harness.state(.loaded, speed: 10))
        XCTAssertEqual(harness.activity.startedContents.count, 1)

        harness.activity.startError = nil
        harness.monotonicClock.advance(byNanoseconds: 10_000_000_000)
        await harness.send(harness.state(.loaded, speed: 20))
        XCTAssertEqual(harness.activity.startedContents.count, 1)

        await harness.enterForeground()
        XCTAssertEqual(harness.activity.startedContents.count, 2)
        XCTAssertTrue(harness.activity.isPresenting)
    }

    /// 責務: BG 起動時の車両プロフィール未読込状態で開始した後、車両一覧読込完了で写真と車両名を即座に再解決することを確認します。
    func testBackgroundVehicleResolutionUpdatesAfterProfilesLoad() async {
        let harness = RecordingSessionActivityUseCaseHarness()
        let vehicle = VehicleProfile(vin: "JF1ZD8TEST", name: "My BRZ", photoData: Data([0x10, 0x20]))
        harness.currentDate = Date(timeIntervalSince1970: 1_000)
        await harness.send(harness.state(.loaded, speed: 10, vehicle: vehicle.id, vehicleName: "Fallback Name"))
        XCTAssertEqual(harness.activity.startedContents.first?.vehicle, .named("Fallback Name"))
        XCTAssertNil(harness.activity.startedContents.first?.vehiclePhotoFileName)

        // 3秒未満でもプロフィール解決の変化により即座に写真保存と更新を送る
        harness.profiles[vehicle.id] = vehicle
        harness.currentDate = Date(timeIntervalSince1970: 1_001)
        await harness.send(harness.state(.loaded, speed: 10, vehicle: vehicle.id, vehicleName: "Fallback Name"))

        XCTAssertEqual(harness.photos.storedVehicleIDs, [vehicle.id])
        XCTAssertEqual(harness.activity.updatedContents.last?.vehicle, .named("My BRZ"))
        XCTAssertEqual(harness.activity.updatedContents.last?.vehiclePhotoFileName, "vehicle-photo.jpg")
    }

    /// 責務: 開始・終了時刻が `now()` ではなく入力の `sessionStartedAt` / `sessionEndedAt` 正本に一致することを確認します。
    func testSessionTimestampsComeFromSingleSourceInputRatherThanWallClock() async {
        let harness = RecordingSessionActivityUseCaseHarness()
        let startedAt = Date(timeIntervalSince1970: 500)
        let endedAt = Date(timeIntervalSince1970: 740)
        harness.currentDate = Date(timeIntervalSince1970: 2_000)

        await harness.send(harness.state(.loaded, speed: 20, sessionStartedAt: startedAt))
        XCTAssertEqual(harness.activity.startedContents.first?.startedAt, startedAt)

        harness.currentDate = Date(timeIntervalSince1970: 3_000)
        await harness.send(harness.state(.idle, speed: 20, sessionStartedAt: startedAt, sessionEndedAt: endedAt))

        XCTAssertEqual(harness.activity.endedContents.first?.startedAt, startedAt)
        XCTAssertEqual(harness.activity.endedContents.first?.endedSummary?.drivingDuration, 240)
        XCTAssertEqual(harness.activity.endedDismissDates, [Date(timeIntervalSince1970: 1_040)])
    }
}
